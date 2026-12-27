import { Buffer } from "node:buffer";
import { execFile } from "node:child_process";
import { randomUUID } from "node:crypto";
import {
  closeSync,
  constants,
  fstatSync,
  lstatSync,
  mkdirSync,
  openSync,
  readFileSync,
  renameSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { hostname, networkInterfaces } from "node:os";
import { join } from "node:path";
import { promisify } from "node:util";
import {
  type BrokerToExt,
  type ExtToBroker,
  type PairedDevice,
  type PairingFailure,
  type PairingPayload,
  newKey,
  pairingHostIdPattern,
} from "@cellpi/protocol";
import QRCode from "qrcode";
import * as v from "valibot";
import { defaultPort, resolvePaths } from "./paths.ts";

type RunCommand = (command: string, args: string[]) => Promise<string>;
type PairResult = Extract<BrokerToExt, { t: "pair_result" }>;
export type PairingRequest = Extract<ExtToBroker, { t: "pair" | "devices" | "revoke" }>;
export type Candidate = { key: Uint8Array } & ({ deviceId: string } | { deviceId?: never });

const codeLifetime = 10 * 60_000;
// Inside the extension's 5 s wait for a reply.
const discoveryDeadline = 3_000;

class PairingError extends Error {
  // Not a parameter property: tests/e2e.ts runs this file with Node's type stripping.
  readonly reason: PairingFailure;

  constructor(reason: PairingFailure) {
    super(reason);
    this.reason = reason;
  }
}

const errorCode = (error: unknown) =>
  error instanceof Error && "code" in error ? String(error.code) : undefined;

function failureReason(error: unknown): PairingFailure {
  if (error instanceof PairingError) return error.reason;
  return /^(EACCES|ELOOP)$/.test(errorCode(error) ?? "") ? "permissions" : "failed";
}

const execute = promisify(execFile);
const runCommand: RunCommand = async (command, args) => {
  const { stdout } = await execute(command, args, { encoding: "utf8", timeout: 3_000 });
  return stdout;
};

const storedKey = v.pipe(v.string(), v.regex(/^[A-Za-z0-9+/]{43}=$/));
const pairingFile = v.object({
  v: v.literal(2),
  devices: v.array(
    v.object({
      id: v.string(),
      name: v.string(),
      key: storedKey,
      addedAt: v.string(),
      lastSeen: v.string(),
    }),
  ),
  code: v.nullable(v.object({ key: storedKey, expiresAt: v.string() })),
});
type Store = v.InferOutput<typeof pairingFile>;
const legacyPairingFile = v.object({ v: v.literal(1), key: v.string(), createdAt: v.string() });
const bytes = (key: string) => Buffer.from(key, "base64");
const tailscaleStatus = v.object({ Self: v.object({ DNSName: v.string() }) });

async function magicDns(run: RunCommand, platform: NodeJS.Platform): Promise<string | undefined> {
  const args = ["status", "--json"];
  try {
    let output: string;
    try {
      output = await run("tailscale", args);
    } catch (error) {
      if (
        platform !== "darwin" ||
        !(error instanceof Error && "code" in error && error.code === "ENOENT")
      ) {
        throw error;
      }
      output = await run("/Applications/Tailscale.app/Contents/MacOS/Tailscale", args);
    }
    const result = v.safeParse(tailscaleStatus, JSON.parse(output));
    if (result.success) return result.output.Self.DNSName.replace(/\.$/, "");
  } catch {
    return undefined;
  }
}

export function createPairing({
  paths = resolvePaths(),
  run = runCommand,
  platform = process.platform,
  interfaces = networkInterfaces,
  port = defaultPort,
  now = Date.now,
}: {
  paths?: ReturnType<typeof resolvePaths>;
  run?: RunCommand;
  platform?: NodeJS.Platform;
  interfaces?: typeof networkInterfaces;
  port?: number;
  now?: () => number;
} = {}) {
  const keyPath = join(paths.configDir, "pairing.json");
  const hostIdPath = join(paths.configDir, "host-id");

  function readPrivateFile(path: string): string {
    const fd = openSync(path, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
    try {
      const stat = fstatSync(fd);
      if (!stat.isFile() || (stat.mode & 0o777) !== 0o600) {
        throw new PairingError("permissions");
      }
      return readFileSync(fd, "utf8");
    } finally {
      closeSync(fd);
    }
  }

  // Anything but a missing or v1 file throws, so that a write never drops paired phones.
  function load(): Store {
    const empty: Store = { v: 2, devices: [], code: null };
    let text: string;
    try {
      text = readPrivateFile(keyPath);
    } catch (error) {
      if (error instanceof Error && "code" in error && error.code === "ENOENT") return empty;
      throw error;
    }
    let data: unknown;
    try {
      data = JSON.parse(text);
    } catch {
      throw new PairingError("pairing_file");
    }
    const result = v.safeParse(pairingFile, data);
    if (result.success) return result.output;
    // A v1 file: those phones pair again.
    if (v.is(legacyPairingFile, data)) return empty;
    throw new PairingError("pairing_file");
  }

  const save = (store: Store) => writePrivateFile(keyPath, JSON.stringify(store));
  const unexpired = (code: Store["code"]) =>
    code && Date.parse(code.expiresAt) > now() ? code : null;

  /** The keys a hello may be sealed with. */
  function candidates(): Candidate[] {
    try {
      const store = load();
      const code = unexpired(store.code);
      return [
        ...store.devices.map(({ id, key }) => ({ deviceId: id, key: bytes(key) })),
        ...(code ? [{ key: bytes(code.key) }] : []),
      ];
    } catch {
      return [];
    }
  }

  function newCode(key = newKey()): Uint8Array {
    const expiresAt = new Date(now() + codeLifetime).toISOString();
    save({ ...load(), code: { key: Buffer.from(key).toString("base64"), expiresAt } });
    return key;
  }

  /** Spends the code on one phone; null when it was already spent or has expired. */
  function enrol(code: Uint8Array, deviceKey: string, phone: string) {
    const store = load();
    const current = unexpired(store.code);
    if (!current || current.key !== Buffer.from(code).toString("base64")) return null;
    const base = phone.replace(/[^a-zA-Z0-9_.-]/g, "-").slice(0, 60) || "phone";
    const taken = new Set(["all", ...store.devices.map(({ name }) => name)]);
    let name = base;
    for (let n = 2; taken.has(name); n++) name = `${base}-${n}`;
    const at = new Date(now()).toISOString();
    const device = { id: randomUUID(), name, key: deviceKey, addedAt: at, lastSeen: at };
    save({ v: 2, devices: [...store.devices, device], code: null });
    return { deviceId: device.id, name };
  }

  function seen(deviceId: string) {
    const store = load();
    const device = store.devices.find(({ id }) => id === deviceId);
    if (!device) return;
    device.lastSeen = new Date(now()).toISOString();
    save(store);
  }

  function devices(): PairedDevice[] {
    return load().devices.map(({ name, addedAt, lastSeen }) => ({ name, addedAt, lastSeen }));
  }

  function revoke(name: string) {
    const store = load();
    const gone = store.devices.filter((device) => name === "all" || device.name === name);
    save({
      v: 2,
      devices: store.devices.filter((device) => !gone.includes(device)),
      code: name === "all" ? null : store.code,
    });
    return { ids: new Set(gone.map(({ id }) => id)), names: gone.map(({ name }) => name) };
  }

  function writePrivateFile(path: string, value: string) {
    mkdirSync(paths.configDir, { recursive: true, mode: 0o700 });
    const config = lstatSync(paths.configDir);
    if (!config.isDirectory() || (config.mode & 0o777) !== 0o700) {
      throw new PairingError("permissions");
    }

    const temporary = join(paths.configDir, `pairing-${randomUUID()}.tmp`);
    const fd = openSync(temporary, "wx", 0o600);
    try {
      try {
        writeFileSync(fd, value);
      } finally {
        closeSync(fd);
      }
      renameSync(temporary, path);
    } finally {
      rmSync(temporary, { force: true });
    }
  }

  function readOrCreateHostId(): string {
    try {
      const id = readPrivateFile(hostIdPath);
      if (!pairingHostIdPattern.test(id)) throw new PairingError("pairing_file");
      return id;
    } catch (error) {
      if (!(error instanceof Error && "code" in error && error.code === "ENOENT")) throw error;
      const id = randomUUID();
      writePrivateFile(hostIdPath, id);
      return id;
    }
  }

  async function discoverHosts(): Promise<string[]> {
    let timer: ReturnType<typeof setTimeout> | undefined;
    const deadline = new Promise<undefined>((resolve) => {
      timer = setTimeout(() => resolve(undefined), discoveryDeadline);
    });
    const localName = async () => {
      if (platform !== "darwin") return undefined;
      try {
        const name = (await run("scutil", ["--get", "LocalHostName"])).trim();
        return name ? `${name}.local` : undefined;
      } catch {
        // The host list is still useful without a local name.
        return undefined;
      }
    };
    const [dns, local] = await Promise.all([
      Promise.race([magicDns(run, platform), deadline]),
      Promise.race([localName(), deadline]),
    ]);
    clearTimeout(timer);
    const hosts = new Set<string>();
    if (dns) hosts.add(dns);
    for (const network of Object.values(interfaces())) {
      for (const address of network ?? []) {
        if (address.family === "IPv4" && !address.internal) hosts.add(address.address);
      }
    }
    if (local) hosts.add(local);
    return [...hosts];
  }

  async function handlePair(requestId: string): Promise<PairResult> {
    const id = readOrCreateHostId();
    const hosts = await discoverHosts();
    if (!hosts.length) throw new PairingError("no_address");
    const key = newKey();
    const payload: PairingPayload = {
      v: 2,
      k: Buffer.from(key).toString("base64"),
      p: port,
      h: hosts,
      id,
      name:
        hostname()
          .replace(/[^a-zA-Z0-9_.-]/g, "-")
          .slice(0, 64) || "CellPi",
    };
    const qr = await QRCode.toString(JSON.stringify(payload), { type: "utf8" });
    // Saved last, so that a slower request cannot reply with a code already replaced.
    newCode(key);
    return { t: "pair_result", requestId, qr, payload };
  }

  async function handle(
    message: PairingRequest,
    disconnect: (deviceIds: Set<string>) => void,
  ): Promise<BrokerToExt> {
    const { requestId } = message;
    try {
      switch (message.t) {
        case "pair":
          return await handlePair(requestId);
        case "devices":
          return { t: "devices_result", requestId, devices: devices() };
        case "revoke": {
          const { ids, names } = revoke(message.name);
          disconnect(ids);
          return { t: "revoke_result", requestId, removed: names };
        }
      }
    } catch (error) {
      const reason = failureReason(error);
      console.error("pairing request failed:", reason, errorCode(error) ?? "");
      return { t: "pairing_error", requestId, reason };
    }
  }

  return { candidates, newCode, enrol, seen, devices, revoke, discoverHosts, handlePair, handle };
}
