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
import type { BrokerToExt } from "@cellpi/protocol";
import { expect, test, vi } from "vite-plus/test";
import cellpi from "../src/index.ts";

test("lists session commands, dispatches idle arguments, and rejects busy or local commands", async () => {
  const home = mkdtempSync(join(tmpdir(), "fl-"));
  const state = join(home, ".local", "state", "cellpi");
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
        cellpi,
        (pi) => {
          pi.registerCommand("echo", {
            description: "Echo arguments",
            handler: async (args, ctx) => ctx.ui.notify(args),
          });
          pi.registerCommand("cellpi", { handler: async () => {} });
          pi.on("input", async ({ text, images }, ctx) => {
            const attached = images?.map((image) => `${image.mimeType} ${image.data}`) ?? [];
            ctx.ui.notify([`Input: ${text}`, ...attached].join(" · "));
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
      const newSession = vi.fn(async () => ({ cancelled: false }));
      const shutdown = vi.fn();
      const unused = async () => ({ cancelled: true });
      await session.bindExtensions({
        mode: "tui",
        shutdownHandler: shutdown,
        commandContextActions: {
          waitForIdle: async () => {},
          newSession,
          fork: unused,
          navigateTree: unused,
          switchSession: unused,
          reload: async () => {},
        },
      });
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
            { name: "cellpi:2", source: "extension" },
            { name: "skill:review", description: "Review changes", source: "skill" },
          ],
          models: expect.any(Array),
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
        for (const name of ["cellpi", "cellpi:1"]) {
          send({ t: "prompt", text: `/${name} pair`, deliverAs: "followUp" });
          expect(await receive()).toMatchObject({
            t: "item",
            item: { role: "notice", text: "Run /cellpi in the terminal." },
          });
        }
        send({ t: "prompt", text: "/cellpi pair", deliverAs: "steer", requestId: "local" });
        expect(await receive()).toEqual({
          t: "prompt_result",
          requestId: "local",
          error: "Run /cellpi in the terminal.",
        });
        send({ t: "prompt", text: "/echo busy", deliverAs: "steer", requestId: "blocked" });
        expect(await receive()).toEqual({
          t: "prompt_result",
          requestId: "blocked",
          error: "Pi is busy; the command was not run.",
        });
        send({ t: "prompt", text: "hello", deliverAs: "steer", requestId: "idle" });
        const replies = [await receive(), await receive()];
        expect(replies).toContainEqual({ t: "prompt_result", requestId: "idle" });
        expect(replies).toContainEqual(
          expect.objectContaining({
            t: "item",
            item: expect.objectContaining({ text: "Input: hello" }),
          }),
        );
        send({ t: "prompt", text: "/cellpi:42", deliverAs: "steer" });
        expect(await receive()).toMatchObject({
          t: "item",
          item: { role: "notice", text: "Input: /cellpi:42" },
        });
        send({ t: "new_session" });
        expect(await receive()).toMatchObject({
          t: "item",
          item: { role: "notice", text: "Answer the question first." },
        });
        await session.extensionRunner.emit({
          type: "ui_prompt_end",
          reason: "ui_prompt",
          kind: "confirm",
        });
        expect(await receive()).toEqual({ t: "status", status: "idle" });
        send({ t: "new_session" });
        await vi.waitFor(() => expect(newSession).toHaveBeenCalledOnce());
        send({ t: "end_session" });
        await vi.waitFor(() => expect(shutdown).toHaveBeenCalledOnce());
        const images = [{ mimeType: "image/jpeg" as const, data: "aGk=" }];
        send({ t: "prompt", text: "look", deliverAs: "steer", requestId: "image", images });
        const pictured = [await receive(), await receive()];
        expect(pictured).toContainEqual({ t: "prompt_result", requestId: "image" });
        expect(pictured).toContainEqual(
          expect.objectContaining({
            item: expect.objectContaining({ text: "Input: look · image/jpeg aGk=" }),
          }),
        );
        // A retry starts the agent again: the run is still timed from its first start.
        const now = vi.spyOn(Date, "now").mockReturnValue(0);
        await session.extensionRunner.emit({ type: "agent_start" });
        now.mockReturnValue(10_000);
        await session.extensionRunner.emit({ type: "agent_start" });
        await session.extensionRunner.emit({ type: "agent_settled", aborted: false });
        now.mockRestore();
        let settled = await receive();
        while (settled.t !== "settled") settled = await receive();
        expect(settled.durationMs).toBe(10_000);
        while ((await receive()).t !== "status");
        send({ t: "prompt", text: "/echo hi", deliverAs: "steer", requestId: "both", images });
        expect(await receive()).toEqual({
          t: "prompt_result",
          requestId: "both",
          error: "A command can't take images.",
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
