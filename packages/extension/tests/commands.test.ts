import { once } from "node:events";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { createServer } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import {
  createAgentSession,
  DefaultResourceLoader,
  SessionManager,
  SettingsManager,
} from "@earendil-works/pi-coding-agent";
import type { BrokerToExt } from "@fluorine/protocol";
import { expect, test } from "vite-plus/test";
import fluorine from "../src/index.ts";

test("lists session commands, dispatches idle arguments, and rejects busy or local commands", async () => {
  const home = mkdtempSync(join(tmpdir(), "fl-"));
  const state = join(home, ".local", "state", "fluorine");
  const previousHome = process.env.HOME;
  process.env.HOME = home;
  mkdirSync(state, { recursive: true });
  const promptPath = join(home, "echo.md");
  const skillDir = join(home, "review");
  mkdirSync(skillDir);
  writeFileSync(promptPath, "An echo template.");
  writeFileSync(
    join(skillDir, "SKILL.md"),
    "---\nname: review\ndescription: Review changes\n---\nReview the change.\n",
  );
  const broker = createServer();
  broker.listen(join(state, "broker.sock"));
  try {
    await once(broker, "listening");
    const settingsManager = SettingsManager.inMemory();
    const resourceLoader = new DefaultResourceLoader({
      cwd: home,
      agentDir: home,
      settingsManager,
      noExtensions: true,
      additionalPromptTemplatePaths: [promptPath],
      additionalSkillPaths: [skillDir],
      extensionFactories: [
        fluorine,
        (pi) => {
          pi.registerCommand("echo", {
            description: "Echo arguments",
            handler: async (args, ctx) => ctx.ui.notify(args),
          });
          pi.registerCommand("fluorine", { handler: async () => {} });
          pi.on("input", async ({ text }, ctx) => {
            ctx.ui.notify(`Input: ${text}`);
            return { action: "handled" };
          });
        },
      ],
    });
    await resourceLoader.reload();
    const { session } = await createAgentSession({
      cwd: home,
      agentDir: home,
      settingsManager,
      resourceLoader,
      sessionManager: SessionManager.inMemory(),
    });
    try {
      const connected = once(broker, "connection", { signal: AbortSignal.timeout(3_000) });
      await session.bindExtensions({ mode: "tui" });
      const [socket] = await connected;
      const lines = createInterface({ input: socket });
      const iterator = lines[Symbol.asyncIterator]();
      async function receive() {
        const line = await iterator.next();
        if (line.done) throw new Error("Extension disconnected");
        return JSON.parse(line.value);
      }
      function send(message: BrokerToExt) {
        socket.write(JSON.stringify(message) + "\n");
      }

      try {
        expect(await receive()).toMatchObject({ t: "register" });
        expect(await receive()).toEqual({ t: "status", status: "idle" });
        send({ t: "open", requestId: "open" });
        expect(await receive()).toEqual({
          t: "history",
          requestId: "open",
          items: [],
          commands: [
            { name: "echo", description: "Echo arguments", source: "extension" },
            { name: "fluorine:2", source: "extension" },
            { name: "skill:review", description: "Review changes", source: "skill" },
          ],
        });

        send({ t: "prompt", text: "/echo\ttwo words", deliverAs: "followUp" });
        expect(await receive()).toMatchObject({
          t: "item",
          item: { role: "notice", text: "two words" },
        });
        await session.extensionRunner.emit({
          type: "ui_prompt_start",
          reason: "ui_prompt",
          kind: "confirm",
        });
        expect(await receive()).toEqual({ t: "status", status: "waiting" });
        send({ t: "prompt", text: "/echo\nbusy", deliverAs: "steer" });
        expect(await receive()).toMatchObject({
          t: "item",
          item: { role: "notice", text: "Pi is busy; the command was not run." },
        });
        for (const name of ["cellpi", "fluorine", "fluorine:1"]) {
          send({ t: "prompt", text: `/${name} pair`, deliverAs: "followUp" });
          expect(await receive()).toMatchObject({
            t: "item",
            item: { role: "notice", text: "Run /cellpi pair in the terminal." },
          });
        }
        send({ t: "prompt", text: "/fluorine:42", deliverAs: "steer" });
        expect(await receive()).toMatchObject({
          t: "item",
          item: { role: "notice", text: "Input: /fluorine:42" },
        });
      } finally {
        lines.close();
        socket.destroy();
      }
    } finally {
      await session.extensionRunner.emit({ type: "session_shutdown", reason: "quit" });
      session.dispose();
    }
  } finally {
    broker.close();
    if (previousHome === undefined) delete process.env.HOME;
    else process.env.HOME = previousHome;
    rmSync(home, { recursive: true, force: true });
  }
});
