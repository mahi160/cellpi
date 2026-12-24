import { execFile } from "node:child_process";
import { statSync } from "node:fs";
import { basename, resolve } from "node:path";
import { promisify } from "node:util";
import type { Registry } from "./registry.ts";

const exec = promisify(execFile);
const candidates = ["tmux", "/opt/homebrew/bin/tmux", "/usr/local/bin/tmux"];
const startTimeout = 20_000;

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

async function openPane(tmux: string, dir: string): Promise<string> {
  // A broker started from inside tmux must still use the default server.
  const env = { ...process.env };
  delete env.TMUX;
  delete env.TMUX_PANE;
  const run = async (args: string[]) => (await exec(tmux, args, { env })).stdout.trim();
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
  // In its own scope, so a tmux server started here outlives a broker service.
  const scoped =
    process.platform === "linux"
      ? await exec("systemd-run", ["--user", "--scope", "--quiet", "--", tmux, ...args], { env })
          .then(({ stdout }) => stdout.trim())
          .catch(() => undefined)
      : undefined;
  return scoped ?? run(args);
}

export async function startPi({
  tmux,
  dir,
  registry,
  command = "pi --approve",
  timeout = startTimeout,
}: {
  tmux: string;
  dir: string;
  registry: Registry;
  command?: string;
  timeout?: number;
}): Promise<{ sessionId: string } | { error: string }> {
  const path = resolve(dir);
  try {
    if (!statSync(path).isDirectory()) return { error: "That is not a folder." };
  } catch {
    return { error: "That folder does not exist." };
  }
  const before = new Set(registry.list().map((session) => session.id));
  let pane: string;
  try {
    pane = await openPane(tmux, path);
    await exec(tmux, ["send-keys", "-t", pane, command, "Enter"]);
  } catch {
    return { error: "tmux could not open the folder." };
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
      timeout,
    );
    registry.on("sessions", check);
    check();
  });
}
