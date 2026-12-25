import {
  chmodSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  realpathSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { expect, test } from "vite-plus/test";
import { Registry } from "./registry.ts";
import { createTrust, scrubEnv, startPi } from "./start.ts";

// Logs each call, and reports the pane as being in whatever "cwd" holds.
function fakeTmux(dir: string) {
  const path = join(dir, "tmux");
  writeFileSync(
    path,
    `#!/bin/sh
echo "$*" >> "${dir}/calls"
case "$1" in
  has-session) exit 1 ;;
  new-session) echo %7 ;;
  display-message) cat "${dir}/cwd" ;;
esac
`,
  );
  chmodSync(path, 0o700);
  return path;
}

test("starts pi only in a confirmed folder that tmux really opened", async () => {
  const home = realpathSync(mkdtempSync(join(tmpdir(), "cellpi-start-")));
  try {
    const project = join(home, "project");
    mkdirSync(project);
    const tmux = fakeTmux(home);
    const trusted = createTrust(home);
    const options = { tmux, dir: project, registry: new Registry(), trusted, timeout: 10 };
    const calls = () => readFileSync(join(home, "calls"), "utf8");

    expect(await startPi({ ...options, trust: false })).toMatchObject({ needsTrust: true });
    expect(() => calls()).toThrow();

    writeFileSync(join(home, "cwd"), home);
    expect(await startPi({ ...options, trust: true })).toEqual({
      error: "tmux could not open that folder.",
    });
    expect(calls()).toContain("kill-pane -t %7");
    expect(calls()).not.toContain("send-keys");

    // The folder stays confirmed, so the next start needs no flag.
    writeFileSync(join(home, "cwd"), project);
    await startPi({ ...options, trust: false });
    expect(calls()).toContain("send-keys -t %7 pi --approve Enter");
  } finally {
    rmSync(home, { recursive: true, force: true });
  }
});

test("keeps only the environment a shell needs", () => {
  const env: NodeJS.ProcessEnv = {
    HOME: "/home/a",
    LC_ALL: "C",
    XDG_RUNTIME_DIR: "/run/a",
    AWS_SECRET_ACCESS_KEY: "secret",
    NODE_OPTIONS: "--inspect",
    TMUX: "/tmp/tmux",
  };
  scrubEnv(env);
  expect(Object.keys(env)).toEqual(["HOME", "LC_ALL", "XDG_RUNTIME_DIR"]);
});
