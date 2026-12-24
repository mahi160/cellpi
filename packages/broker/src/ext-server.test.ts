import { once } from "node:events";
import { mkdtempSync, rmSync, statSync } from "node:fs";
import { connect, type Socket } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import type { ExtToBroker } from "@cellpi/protocol";
import { expect, test } from "vite-plus/test";
import { startExtServer } from "./ext-server.ts";
import { resolvePaths } from "./paths.ts";
import { Registry } from "./registry.ts";

const session = {
  id: "one",
  pid: 123,
  cwd: "/example",
  project: "example",
  tmux: null,
  model: null,
};

function write(socket: Socket, message: ExtToBroker) {
  socket.write(JSON.stringify(message) + "\n");
}

test("tracks sessions on separate sockets and routes history to the current session", async () => {
  const home = mkdtempSync(join(tmpdir(), "cellpi-"));
  const paths = resolvePaths(home);
  const registry = new Registry();
  try {
    const server = await startExtServer({ paths, registry });
    try {
      expect(statSync(paths.stateDir).mode & 0o777).toBe(0o700);
      const first = connect(paths.socketPath);
      const second = connect(paths.socketPath);
      await Promise.all([once(first, "connect"), once(second, "connect")]);

      let changed = once(registry, "sessions");
      first.write('not JSON\nnull\n{"t":"register"}\n');
      write(first, { t: "register", session });
      expect(await changed).toEqual([session.id]);
      changed = once(registry, "sessions");
      write(second, { t: "register", session: { ...session, id: "two" } });
      expect(await changed).toEqual(["two"]);
      expect(
        registry
          .list()
          .map(({ id }) => id)
          .sort(),
      ).toEqual(["one", "two"]);

      changed = once(registry, "sessions");
      write(first, { t: "status", status: "working", context: { tokens: null, window: 200_000 } });
      await changed;
      const item = {
        id: "item-1",
        role: "assistant",
        ts: 10,
        text: "Older line\n" + "x".repeat(130),
      } as const;
      const itemEvent = once(registry, "item");
      write(first, { t: "item", item });
      expect(await itemEvent).toEqual(["one", item]);

      const question = { id: "q", kind: "confirm", title: "Continue?", answerable: true } as const;
      const questionEvent = once(registry, "question");
      write(first, { t: "question", question });
      expect(await questionEvent).toEqual(["one", question, true]);

      changed = once(registry, "sessions");
      write(first, { t: "register", session: { ...session, model: "provider/model" } });
      expect(await changed).toEqual(["one"]);
      expect(registry.list().find(({ id }) => id === "one")).toMatchObject({
        model: "provider/model",
        status: "working",
        context: { tokens: null, window: 200_000 },
        lastLine: "x".repeat(120),
      });

      const lines = createInterface({ input: first });
      try {
        const request = once(lines, "line");
        const result = registry.requestHistory("one");
        const [line] = await request;
        if (typeof line !== "string") throw new Error("Expected a history request");
        const message: unknown = JSON.parse(line);
        if (
          typeof message !== "object" ||
          message === null ||
          !("t" in message) ||
          message.t !== "open" ||
          !("requestId" in message) ||
          typeof message.requestId !== "string"
        ) {
          throw new Error("Expected an open message with a request ID");
        }
        write(first, { t: "history", requestId: message.requestId, items: [item], commands: [] });
        expect(await result).toEqual({ items: [item], questions: [question], commands: [] });
      } finally {
        lines.close();
      }

      changed = once(registry, "sessions");
      write(first, { t: "register", session: { ...session, id: "three" } });
      expect(await changed).toEqual(["three"]);
      expect(registry.abort("one")).toBe(false);

      changed = once(registry, "sessions");
      first.end();
      expect(await changed).toEqual(["three"]);
      expect(registry.list().map(({ id }) => id)).toEqual(["two"]);
    } finally {
      await server.close();
    }
  } finally {
    rmSync(home, { recursive: true, force: true });
  }
});
