import { spawn } from "node:child_process";
import { closeSync, existsSync, mkdirSync, openSync, realpathSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

// pi may load this through a symlink in its extensions folder.
const here = dirname(realpathSync(fileURLToPath(import.meta.url)));
const bundle = join(here, "../../broker/dist/broker.mjs");

export function startBroker(stateDir: string) {
  if (!existsSync(bundle)) return;
  try {
    mkdirSync(stateDir, { recursive: true, mode: 0o700 });
    const log = openSync(join(stateDir, "broker.log"), "a", 0o600);
    // Detached so it outlives the terminal or SSH login that ran pi.
    spawn(process.execPath, [bundle, "run"], {
      cwd: homedir(),
      detached: true,
      stdio: ["ignore", log, log],
    })
      .on("error", () => {})
      .unref();
    closeSync(log);
  } catch {
    // Pi must keep running; the link retries and /cellpi status shows disconnected.
  }
}
