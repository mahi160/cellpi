import { spawn } from "node:child_process";
import { closeSync, existsSync, mkdirSync, openSync, readFileSync, realpathSync } from "node:fs";
import { homedir } from "node:os";
import { basename, dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

// pi may load this through a symlink in its extensions folder.
const root = join(dirname(realpathSync(fileURLToPath(import.meta.url))), "..");
export const bundle = join(root, "dist/broker.mjs");

export function packageVersion(): string | undefined {
  const manifest: unknown = JSON.parse(readFileSync(join(root, "package.json"), "utf8"));
  if (typeof manifest === "object" && manifest !== null && "version" in manifest) {
    return String(manifest.version);
  }
}

/** A compiled pi is its own `execPath`; spawning that would start an agent, not the broker. */
export function nodePath(execPath = process.execPath) {
  return /^node(\.exe)?$/.test(basename(execPath)) ? execPath : "node";
}

export function startBroker(stateDir: string, report: (problem: string) => void) {
  if (!existsSync(bundle)) return report(`the broker is not built (${bundle} is missing)`);
  const logPath = join(stateDir, "broker.log");
  try {
    mkdirSync(stateDir, { recursive: true, mode: 0o700 });
    const log = openSync(logPath, "a", 0o600);
    // Detached so it outlives the terminal or SSH login that ran pi.
    spawn(nodePath(), [bundle, "run"], {
      cwd: homedir(),
      detached: true,
      stdio: ["ignore", log, log],
    })
      .on("error", (error: NodeJS.ErrnoException) =>
        report(error.code === "ENOENT" ? "Node.js 22.19 or newer is not on PATH" : error.message),
      )
      .on("exit", (code) => {
        if (code) report(`the broker exited with code ${code}; see ${logPath}`);
      })
      .unref();
    closeSync(log);
  } catch (error) {
    // Pi must keep running.
    report(error instanceof Error ? error.message : String(error));
  }
}
