import { once } from "node:events";
import { mkdirSync, mkdtempSync, rmSync } from "node:fs";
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
import { expect, test } from "vite-plus/test";
import cellpi from "../src/index.ts";

const model = (id: string, reasoning: boolean) => ({
  id,
  name: id.toUpperCase(),
  reasoning,
  input: ["text" as const],
  cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
  contextWindow: 100_000,
  maxTokens: 1_000,
});

test("lists models with their thinking levels and switches them for the session", async () => {
  const home = mkdtempSync(join(tmpdir(), "cellpi-models-"));
  const state = join(home, ".local", "state", "cellpi");
  const previousHome = process.env.HOME;
  process.env.HOME = home;
  const broker = createServer();
  const picked: unknown[] = [];
  try {
    mkdirSync(state, { recursive: true });
    broker.listen(join(state, "broker.sock"));
    await once(broker, "listening");
    const settingsManager = SettingsManager.inMemory();
    const resourceLoader = new DefaultResourceLoader({
      cwd: home,
      agentDir: home,
      settingsManager,
      noExtensions: true,
      extensionFactories: [
        (pi) => {
          pi.registerProvider("fake", {
            baseUrl: "http://127.0.0.1:1",
            apiKey: "unused",
            api: "openai-completions",
            models: [model("thinker", true), model("plain", false), model("held", false)],
          });
          pi.events.on("cellpi:model", (event) => picked.push(event));
        },
        cellpi,
        (pi) => {
          // Stands in for an extension that holds the session to one model.
          pi.on("model_select", async (event, ctx) => {
            const thinker = ctx.modelRegistry.find("fake", "thinker");
            if (event.model.id === "held" && thinker) await pi.setModel(thinker);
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
      async function until(match: object) {
        for (;;) {
          const line = await iterator.next();
          if (line.done) throw new Error("Extension disconnected");
          const message = JSON.parse(line.value);
          try {
            expect(message).toMatchObject(match);
            return message;
          } catch {
            continue;
          }
        }
      }
      function send(message: BrokerToExt) {
        socket.write(JSON.stringify(message) + "\n");
      }

      try {
        send({ t: "open", requestId: "open" });
        const history = await until({ t: "history" });
        expect(history.models).toContainEqual({
          ref: "fake/thinker",
          name: "THINKER",
          levels: ["off", "minimal", "low", "medium", "high"],
        });
        expect(history.models).toContainEqual({
          ref: "fake/plain",
          name: "PLAIN",
          levels: ["off"],
        });

        send({ t: "configure", model: "fake/thinker" });
        await until({ t: "register", session: { model: "fake/thinker" } });
        send({ t: "configure", thinking: "low" });
        await until({ t: "register", session: { thinking: "low" } });
        send({ t: "configure", model: "fake/plain" });
        await until({ t: "register", session: { model: "fake/plain", thinking: "off" } });
        expect(picked).toContainEqual({ ref: "fake/plain" });

        send({ t: "configure", model: "fake/held" });
        await until({
          t: "item",
          item: { text: "Couldn't switch to fake/held; this session is on fake/thinker." },
        });
        expect(settingsManager.getDefaultModel()).toBeUndefined();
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
}, 10_000);
