import { lstatSync, mkdirSync, statSync, truncateSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

export function ensurePrivateStateDir(stateDir: string) {
  mkdirSync(stateDir, { recursive: true, mode: 0o700 });
  const state = lstatSync(stateDir);
  if (!state.isDirectory() || (state.mode & 0o777) !== 0o700) {
    throw new Error("The broker state directory must be a directory with mode 0700");
  }
}

export function capLog(stateDir: string, limit = 5 * 1024 * 1024) {
  const log = join(stateDir, "broker.log");
  try {
    if (statSync(log).size > limit) truncateSync(log);
  } catch {
    // No log file, as under systemd.
  }
}

export function resolvePaths(home = homedir()) {
  const stateDir = join(home, ".local", "state", "cellpi");
  return {
    stateDir,
    configDir: join(home, ".config", "cellpi"),
    socketPath: join(stateDir, "broker.sock"),
  };
}
