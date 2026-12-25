import { lstatSync, mkdirSync, readFileSync, statSync, truncateSync } from "node:fs";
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

export const defaultPort = 47821;

/** The port from `config.json`; a broken file is an error, not a silent default. */
export function loadPort(configDir: string): number {
  let text: string;
  try {
    text = readFileSync(join(configDir, "config.json"), "utf8");
  } catch (error) {
    if (error instanceof Error && "code" in error && error.code === "ENOENT") return defaultPort;
    throw error;
  }
  const config: unknown = JSON.parse(text);
  const port =
    typeof config === "object" && config !== null && "port" in config ? config.port : defaultPort;
  if (typeof port !== "number" || !Number.isInteger(port) || port < 1024 || port > 65_535) {
    throw new Error("config.json: port must be a whole number from 1024 to 65535");
  }
  return port;
}

export function resolvePaths(home = homedir()) {
  const stateDir = join(home, ".local", "state", "cellpi");
  return {
    stateDir,
    configDir: join(home, ".config", "cellpi"),
    socketPath: join(stateDir, "broker.sock"),
  };
}
