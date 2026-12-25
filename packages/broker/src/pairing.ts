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
  type PairingPayload,
  newKey,
  pairingHostIdPattern,
} from "@cellpi/protocol";
import QRCode from "qrcode";
import * as v from "valibot";
import { defaultPort, resolvePaths } from "./paths.ts";

type RunCommand = (command: string, args: string[]) => Promise<string>;
type PairResult = Extract<BrokerToExt, { t: "pair_result" }>;

const execute = promisify(execFile);
const runCommand: RunCommand = async (command, args) => {
  const { stdout } = await execute(command, args, { encoding: "utf8", timeout: 3_000 });
  return stdout;
};

const pairingFile = v.object({ v: v.literal(1), key: v.string(), createdAt: v.string() });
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
}: {
  paths?: ReturnType<typeof resolvePaths>;
  run?: RunCommand;
  platform?: NodeJS.Platform;
  interfaces?: typeof networkInterfaces;
  port?: number;
} = {}) {
  const keyPath = join(paths.configDir, "pairing.json");
  const hostIdPath = join(paths.configDir, "host-id");
  let pending = Promise.resolve();

  function readPrivateFile(path: string): string {
    const fd = openSync(path, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
    try {
      const stat = fstatSync(fd);
      if (!stat.isFile() || (stat.mode & 0o777) !== 0o600) {
        throw new Error("The broker config file must be a regular file with mode 0600");
      }
      return readFileSync(fd, "utf8");
    } finally {
      closeSync(fd);
    }
  }

  function loadKey(): Uint8Array | null {
    try {
      const result = v.safeParse(pairingFile, JSON.parse(readPrivateFile(keyPath)));
      if (!result.success) return null;
      const key = Buffer.from(result.output.key, "base64");
      return key.length === 32 && key.toString("base64") === result.output.key ? key : null;
    } catch {
      return null;
    }
  }

  function writePrivateFile(path: string, value: string) {
    mkdirSync(paths.configDir, { recursive: true, mode: 0o700 });
    const config = lstatSync(paths.configDir);
    if (!config.isDirectory() || (config.mode & 0o777) !== 0o700) {
      throw new Error("The broker config directory must be a directory with mode 0700");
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
      if (!pairingHostIdPattern.test(id)) throw new Error("Invalid broker host ID");
      return id;
    } catch (error) {
      if (!(error instanceof Error && "code" in error && error.code === "ENOENT")) throw error;
      const id = randomUUID();
      writePrivateFile(hostIdPath, id);
      return id;
    }
  }

  function rotateKey(): Uint8Array {
    const key = newKey();
    writePrivateFile(
      keyPath,
      JSON.stringify({
        v: 1,
        key: Buffer.from(key).toString("base64"),
        createdAt: new Date().toISOString(),
      }),
    );
    return key;
  }

  async function discoverHosts(): Promise<string[]> {
    const hosts = new Set<string>();
    const dns = await magicDns(run, platform);
    if (dns) hosts.add(dns);
    for (const network of Object.values(interfaces())) {
      for (const address of network ?? []) {
        if (address.family === "IPv4" && !address.internal) hosts.add(address.address);
      }
    }
    if (platform === "darwin") {
      try {
        const name = (await run("scutil", ["--get", "LocalHostName"])).trim();
        if (name) hosts.add(`${name}.local`);
      } catch {
        // The host list is still useful without a local name.
      }
    }
    return [...hosts];
  }

  function handlePair(requestId: string, revokeApps: () => void): Promise<PairResult> {
    // Serialize rotations so a slow host lookup cannot return a superseded key.
    const result = pending.then(async (): Promise<PairResult> => {
      const id = readOrCreateHostId();
      const key = rotateKey();
      revokeApps();
      const payload: PairingPayload = {
        v: 1,
        k: Buffer.from(key).toString("base64"),
        p: port,
        h: await discoverHosts(),
        id,
        name:
          hostname()
            .replace(/[^a-zA-Z0-9_.-]/g, "-")
            .slice(0, 64) || "CellPi",
      };
      const qr = await QRCode.toString(JSON.stringify(payload), { type: "utf8" });
      return { t: "pair_result", requestId, qr, payload };
    });
    pending = result.then(
      () => {},
      () => {},
    );
    return result;
  }

  return { loadKey, rotateKey, discoverHosts, handlePair };
}
