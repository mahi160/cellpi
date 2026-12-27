import { execFile } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { realpath, stat } from "node:fs/promises";
import { basename, join, resolve } from "node:path";
import { promisify } from "node:util";
import type { Registry } from "./registry.ts";

const execute = promisify(execFile);
// A hung tmux must not leave a request unanswered.
const exec = (file: string, args: string[]) => execute(file, args, { timeout: 5_000 });
const candidates = ["tmux", "/opt/homebrew/bin/tmux", "/usr/local/bin/tmux"];
const startTimeout = 20_000;
// The phone gives up after 30 s: nothing is typed after 15 s, and the answer is due by 25 s.
const launchTimeout = 15_000;
const registrationGrace = 10_000;

const keptEnv = new Set([
  "HOME",
  "USER",
  "LOGNAME",
  "SHELL",
  "PATH",
  "LANG",
  "LANGUAGE",
  "TERM",
  "TMPDIR",
  "TMUX_TMPDIR",
  "SSH_AUTH_SOCK",
  "DBUS_SESSION_BUS_ADDRESS",
]);

/** Drops what the broker inherited from whichever project's shell started it. */
export function scrubEnv(env: NodeJS.ProcessEnv) {
  for (const name of Object.keys(env)) {
    if (!keptEnv.has(name) && !name.startsWith("LC_") && !name.startsWith("XDG_")) delete env[name];
  }
}

export function createTrust(stateDir: string) {
  const file = join(stateDir, "trusted-folders.json");
  const load = (): string[] => {
    try {
      const stored: unknown = JSON.parse(readFileSync(file, "utf8"));
      return Array.isArray(stored) ? stored.filter((path) => typeof path === "string") : [];
    } catch {
      return [];
    }
  };
  return {
    has: (dir: string) => load().includes(dir),
    add(dir: string) {
      writeFileSync(file, JSON.stringify([...new Set([...load(), dir])]), { mode: 0o600 });
    },
  };
}

export async function findTmux(): Promise<string | undefined> {
  for (const path of candidates) {
    try {
      await exec(path, ["-V"]);
      return path;
    } catch {
      // Try the next location; a service has a short PATH.
    }
  }
}

// tmux expands formats in names and paths, and reads a trailing ";" as a command separator.
const literal = (value: string) => value.replace(/#/g, "##").replace(/;$/, "\\;");

// Single quotes, with "'" and "\" outside them: bash, zsh and fish all read that the same way.
export const quote = (value: string) =>
  value
    .split(/(['\\])/)
    .map((part) => (part === "'" || part === "\\" ? `\\${part}` : part && `'${part}'`))
    .join("");

// Checked by the pane's own shell, so a startup file that changed directory cannot move pi.
function launchLine(dir: string, command: string) {
  const inside = `test "$(pwd -P)" = ${quote(dir)}`;
  const refusal = "CellPi did not start pi: this shell is not in the approved folder.";
  return `${inside} && ${command} || ${inside} || echo '${refusal}'`;
}

let opening: Promise<unknown> = Promise.resolve();

/** One at a time: two starts for one folder would race to create its session. */
function openPane(tmux: string, dir: string, late: () => boolean): Promise<string> {
  const pane = opening.then(() => createPane(tmux, dir, late));
  opening = pane.catch(() => {});
  return pane;
}

async function createPane(tmux: string, dir: string, late: () => boolean): Promise<string> {
  const inTime = () => {
    if (late()) throw new Error("Too late to open a pane");
  };
  inTime();
  const run = async (args: string[]) => (await exec(tmux, args)).stdout.trim();
  const name = basename(dir).replace(/[.:#;\s]+/g, "_") || "pi";
  const exists = await run(["has-session", "-t", `=${name}`]).then(
    () => true,
    () => false,
  );
  const args = [
    ...(exists ? ["new-window", "-t", `=${name}:`] : ["new-session", "-d", "-s", name]),
    "-c",
    literal(dir),
    "-P",
    "-F",
    "#{pane_id}",
  ];
  inTime();
  // In its own scope, so a tmux server started here outlives a broker service.
  const scoped =
    process.platform === "linux"
      ? await exec("systemd-run", ["--user", "--scope", "--quiet", "--", tmux, ...args])
          .then(({ stdout }) => stdout.trim())
          .catch(() => undefined)
      : undefined;
  if (scoped !== undefined) return scoped;
  inTime();
  return run(args);
}

async function paneIsIn(tmux: string, pane: string, dir: string) {
  // The new shell may not have changed directory yet.
  for (let attempt = 0; attempt < 10; attempt++) {
    const args = ["display-message", "-p", "-t", pane, "#{pane_current_path}"];
    if ((await exec(tmux, args)).stdout.replace(/\n$/, "") === dir) return true;
    await new Promise((done) => setTimeout(done, 100));
  }
  return false;
}

export async function startPi({
  tmux,
  dir,
  trust,
  trusted,
  registry,
  command = "pi --approve",
  timeout = startTimeout,
}: {
  tmux: string;
  dir: string;
  trust: boolean;
  trusted: ReturnType<typeof createTrust>;
  registry: Registry;
  command?: string;
  timeout?: number;
}): Promise<{ sessionId: string } | { error: string; needsTrust?: true }> {
  const path = resolve(dir);
  const cutoff = Date.now() + launchTimeout;
  let abandoned = false;
  const late = () => abandoned || Date.now() >= cutoff;
  const tooSlow = { error: "The host was too slow, so pi was not started. Try again." };

  type Refusal = { error: string; needsTrust?: true };
  async function prepare(): Promise<Refusal | { pane: string; before: Set<string>; line: string }> {
    let real: string;
    try {
      if (!(await stat(path)).isDirectory()) return { error: "That is not a folder." };
      real = await realpath(path);
    } catch {
      return { error: "That folder does not exist." };
    }
    // A terminal acts on these instead of typing them.
    if (/\p{Cc}/u.test(real)) return { error: "pi can't be started in a folder with that name." };
    if (late()) return tooSlow;
    if (!trusted.has(real)) {
      if (!trust) {
        return {
          needsTrust: true,
          error: "Update the CellPi app to start pi in a new folder.",
        };
      }
      trusted.add(real);
    }
    const before = new Set(registry.list().map((session) => session.id));
    try {
      const pane = await openPane(tmux, path, late);
      const inside = await paneIsIn(tmux, pane, real);
      if (late() || !inside) {
        await exec(tmux, ["kill-pane", "-t", pane]);
        return late() ? tooSlow : { error: "tmux could not open that folder." };
      }
      return { pane, before, line: launchLine(real, command) };
    } catch {
      return late() ? tooSlow : { error: "tmux could not open the folder." };
    }
  }

  let deadline: NodeJS.Timeout | undefined;
  const ready = await Promise.race([
    prepare(),
    new Promise<Refusal>((done) => {
      deadline = setTimeout(() => {
        abandoned = true;
        done(tooSlow);
      }, launchTimeout);
    }),
  ]).finally(() => clearTimeout(deadline));
  if (!("pane" in ready)) return ready;
  const { pane, before, line } = ready;
  try {
    await exec(tmux, ["send-keys", "-t", pane, line, "Enter"]);
  } catch {
    return {
      error: `Couldn't confirm that pi started. Look in tmux session "${basename(path)}" on the host.`,
    };
  }
  return new Promise((done) => {
    const check = () => {
      const session = registry
        .list()
        .find((item) => item.tmux?.pane === pane && !before.has(item.id));
      if (session) finish({ sessionId: session.id });
    };
    const finish = (result: { sessionId: string } | { error: string }) => {
      clearTimeout(timer);
      registry.off("sessions", check);
      done(result);
    };
    const timer = setTimeout(
      () =>
        finish({
          error: `pi did not connect. Look in tmux session "${basename(path)}" on the host, and check that the CellPi extension is installed.`,
        }),
      Math.min(timeout, cutoff + registrationGrace - Date.now()),
    );
    registry.on("sessions", check);
    check();
  });
}
