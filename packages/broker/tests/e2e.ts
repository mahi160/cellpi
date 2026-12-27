// Runs the app's real enrol and reconnect against a broker on loopback; see scripts/verify.sh.
import { spawn } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { startAppServer } from "../src/app-server.ts";
import { createPairing } from "../src/pairing.ts";
import { resolvePaths } from "../src/paths.ts";
import { Registry } from "../src/registry.ts";

const home = mkdtempSync(join(tmpdir(), "cellpi-e2e-"));
const paths = resolvePaths(home);
let output = "";
for (const level of ["log", "info", "error"] as const) {
  console[level] = (...values: unknown[]) => void (output += `${values.join(" ")}\n`);
}

let child: ReturnType<typeof spawn> | undefined;
function cleanup() {
  // The whole group: flutter leaves its test runner behind when only it is killed.
  if (child?.pid !== undefined && child.exitCode === null) {
    try {
      process.kill(-child.pid, "SIGKILL");
    } catch {
      // Already gone.
    }
  }
  rmSync(home, { recursive: true, force: true });
}
for (const [signal, code] of [
  ["SIGHUP", 129],
  ["SIGINT", 130],
  ["SIGTERM", 143],
] as const) {
  process.once(signal, () => {
    cleanup();
    process.exit(code);
  });
}

function check(ok: boolean, problem: string) {
  if (!ok) throw new Error(problem);
}

let app: Awaited<ReturnType<typeof startAppServer>> | undefined;
try {
  // Loopback only, and no real network or host discovery.
  const options = {
    paths,
    platform: "linux" as const,
    run: async () => Promise.reject(new Error("no helpers")),
    interfaces: () => ({
      lo: [
        {
          address: "127.0.0.1",
          netmask: "255.0.0.0",
          family: "IPv4" as const,
          mac: "00:00:00:00:00:00",
          internal: false,
          cidr: "127.0.0.1/8",
        },
      ],
    }),
  };
  const store = createPairing(options);
  let enrolled = 0;
  let reconnected = 0;
  app = await startAppServer({
    port: 0,
    host: "127.0.0.1",
    registry: new Registry(),
    pairing: {
      candidates: store.candidates,
      enrol: store.enrol,
      seen: (id) => {
        reconnected++;
        store.seen(id);
      },
    },
    onEnrolled: () => enrolled++,
  });
  const { payload } = await createPairing({ ...options, port: app.port }).handlePair("e2e");

  const test = spawn(
    "flutter",
    ["--suppress-analytics", "test", "--no-pub", "test/broker_e2e_test.dart"],
    {
      cwd: fileURLToPath(new URL("../../../apps/mobile", import.meta.url)),
      env: {
        ...process.env,
        PUB_CACHE: process.env.PUB_CACHE ?? join(process.env.HOME ?? "", ".pub-cache"),
        HOME: home,
        CELLPI_E2E_PAYLOAD: JSON.stringify(payload),
      },
      detached: true,
      stdio: ["ignore", "pipe", "pipe"],
    },
  );
  child = test;
  let report = "";
  test.stdout.on("data", (chunk) => (report += chunk));
  test.stderr.on("data", (chunk) => (report += chunk));
  const timer = setTimeout(cleanup, 5 * 60_000);
  const status = await new Promise<number | null>((resolve, reject) => {
    test.once("error", reject);
    test.once("close", resolve);
  });
  clearTimeout(timer);

  const saved = readFileSync(join(paths.configDir, "pairing.json"), "utf8");
  const stored = JSON.parse(saved) as { devices: { key: string }[]; code: unknown };
  const secrets = [payload.k, ...stored.devices.map(({ key }) => key)];
  check(
    !secrets.some((secret) => (output + report).includes(secret)),
    "A secret reached the logs; they are withheld.",
  );
  process.stdout.write(report + output);
  check(status === 0, `The app test failed (exit ${status}).`);
  check(enrolled === 1, `Expected one enrolment, saw ${enrolled}.`);
  check(reconnected === 1, `Expected one device-key reconnect, saw ${reconnected}.`);
  check(
    stored.devices.length === 1 && stored.code === null,
    "Expected one phone and a spent code.",
  );
  process.stdout.write("Broker e2e: 1 enrolment, 1 device reconnect, 1 stored phone.\n");
} catch (error) {
  process.stderr.write(
    `Broker e2e failed: ${error instanceof Error ? error.message : String(error)}\n`,
  );
  process.exitCode = 1;
} finally {
  await app?.close();
  cleanup();
}
