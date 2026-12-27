import { Buffer } from "node:buffer";
import { on, once } from "node:events";
import { mkdtempSync, rmSync, statSync } from "node:fs";
import { connect } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import {
  type AppToBroker,
  type ExtToBroker,
  type PromptImage,
  deriveHelloKey,
  deriveTrafficKeys,
  newEphemeral,
  newKey,
  open,
  parsePairingPayload,
  seal,
} from "@cellpi/protocol";
import { expect, test, vi } from "vite-plus/test";
import WebSocket from "ws";
import { startAppServer } from "./app-server.ts";
import { startExtServer } from "./ext-server.ts";
import { createPairing } from "./pairing.ts";
import { resolvePaths } from "./paths.ts";
import { Registry } from "./registry.ts";

async function fixture(
  run: (args: {
    registry: Registry;
    path: string;
    url: string;
    key: Uint8Array;
    pairing: ReturnType<typeof createPairing>;
    closeAppServer: () => Promise<void>;
    configDir: string;
  }) => Promise<void>,
) {
  const home = mkdtempSync(join(tmpdir(), "cellpi-"));
  const paths = resolvePaths(home);
  const registry = new Registry();
  try {
    const pairing = createPairing({
      paths,
      platform: "darwin",
      run: async (command) => {
        if (command === "tailscale") throw Object.assign(new Error(), { code: "ENOENT" });
        if (command === "/Applications/Tailscale.app/Contents/MacOS/Tailscale") {
          return JSON.stringify({ Self: { DNSName: "cellpi.tailnet.test." } });
        }
        return "cellpi\n";
      },
    });
    // One phone that is already paired.
    const key = newKey();
    pairing.enrol(pairing.newCode(), Buffer.from(key).toString("base64"), "test");
    let extensions: Awaited<ReturnType<typeof startExtServer>> | undefined;
    const app = await startAppServer({
      registry,
      host: "127.0.0.1",
      port: 0,
      pairing,
      onEnrolled: (name) => extensions?.paired(name),
    });
    let closing: Promise<void> | undefined;
    const closeAppServer = () => (closing ??= app.close());
    try {
      extensions = await startExtServer({
        paths,
        registry,
        onPairing: (message) => pairing.handle(message, app.disconnect),
      });
      try {
        await run({
          registry,
          path: paths.socketPath,
          url: `ws://127.0.0.1:${app.port}/`,
          key,
          pairing,
          closeAppServer,
          configDir: paths.configDir,
        });
      } finally {
        await extensions.close();
      }
    } finally {
      await closeAppServer();
    }
  } finally {
    rmSync(home, { recursive: true, force: true });
  }
}

async function extension(
  path: string,
  registry: Registry,
  sessionId: string,
  model: string | null = null,
) {
  const socket = connect(path);
  await once(socket, "connect");
  const lines = on(createInterface({ input: socket }), "line", { close: ["close"] });
  function send(...messages: ExtToBroker[]) {
    socket.write(messages.map((message) => JSON.stringify(message) + "\n").join(""));
  }
  const session = {
    id: sessionId,
    pid: 123,
    cwd: "/example",
    project: "example",
    tmux: null,
    model,
  };
  const registered = once(registry, "sessions");
  send({ t: "register", session });
  await registered;
  return {
    session,
    send,
    close: () => socket.end(),
    closed: () => once(socket, "close"),
    async receive(): Promise<unknown> {
      const next = await lines.next();
      const line: unknown = next.value?.[0];
      if (typeof line !== "string") throw new Error("Expected an extension message");
      return JSON.parse(line);
    },
  };
}

async function phone(url: string, key: Uint8Array, autoPong = true) {
  const socket = new WebSocket(url, { autoPong });
  const messages = on(socket, "message", { close: ["close"] });
  let incoming = 0;
  let outgoing = 0;
  async function nextFrame(): Promise<string> {
    const next = await messages.next();
    const raw: unknown = next.value?.[0];
    if (!Buffer.isBuffer(raw) || next.value?.[1] !== false)
      throw new Error("Expected a text frame");
    return raw.toString("utf8");
  }
  let keys: ReturnType<typeof deriveTrafficKeys> | undefined;
  const ephemeral = newEphemeral();
  const challenge: unknown = JSON.parse(await nextFrame());
  if (
    typeof challenge !== "object" ||
    challenge === null ||
    !("c" in challenge) ||
    typeof challenge.c !== "string" ||
    !("e" in challenge) ||
    typeof challenge.e !== "string"
  ) {
    throw new Error("Expected a challenge");
  }
  expect(challenge).toMatchObject({ t: "challenge", v: 2 });
  const challengeValue = challenge.c;
  const brokerEphemeral = challenge.e;
  return {
    socket,
    hello(pairingKey = key, c = challengeValue, visibleChat = false) {
      const helloKey = deriveHelloKey(pairingKey, challengeValue, brokerEphemeral);
      const msg: AppToBroker = {
        t: "hello",
        c,
        e: ephemeral.publicKey,
        client: "cellpi-android/test",
        ...(visibleChat ? { visibleChat: true } : {}),
      };
      const frame = seal(helloKey, { seq: ++outgoing, msg });
      keys = deriveTrafficKeys(helloKey, frame, ephemeral.shared(brokerEphemeral));
      socket.send(frame);
    },
    send(msg: AppToBroker) {
      if (!keys) throw new Error("Send hello before sending an app message");
      const frame = seal(keys.appToBroker, { seq: ++outgoing, msg });
      socket.send(frame);
      return frame;
    },
    async receive() {
      if (!keys) throw new Error("Send hello before reading a sealed message");
      const envelope = open(keys.brokerToApp, await nextFrame());
      expect(envelope?.seq).toBe(++incoming);
      return envelope?.msg;
    },
  };
}

test("authenticates a phone and sends the registered sessions first", async () => {
  await fixture(async ({ key, url, path, registry }) => {
    await extension(path, registry, "one");
    const app = await phone(url, key);
    app.hello();
    expect(await app.receive()).toMatchObject({ t: "sessions", sessions: [{ id: "one" }] });
    expect(await app.receive()).toEqual({ t: "synced" });
  });
});

test("closes connections with the wrong key or a replayed sequence", async () => {
  await fixture(async ({ key, url }) => {
    const wrongKey = key.slice();
    wrongKey[0] ^= 1;
    const rejected = await phone(url, key);
    const unauthorizedClose = once(rejected.socket, "close");
    rejected.hello(wrongKey);
    expect((await unauthorizedClose)[0]).toBe(4001);

    const mismatched = await phone(url, key);
    const mismatchClose = once(mismatched.socket, "close");
    mismatched.hello(key, "not the challenge");
    expect((await mismatchClose)[0]).toBe(4001);

    const app = await phone(url, key);
    app.hello();
    await app.receive();
    await app.receive();
    const frame = app.send({ t: "abort", sessionId: "unknown" });
    expect(await app.receive()).toEqual({ t: "error", message: "Unknown session" });
    const replayClose = once(app.socket, "close");
    app.socket.send(frame);
    expect((await replayClose)[0]).toBe(4001);

    const next = await phone(url, key);
    next.hello();
    await next.receive();
    await next.receive();
    const oldConnectionClose = once(next.socket, "close");
    next.socket.send(frame);
    expect((await oldConnectionClose)[0]).toBe(4001);
  });
});

test("routes commands and questions and keeps a connection alive after an invalid message", async () => {
  await fixture(async ({ key, url, path, registry }) => {
    const first = await extension(path, registry, "one");
    const second = await extension(path, registry, "two");
    const app = await phone(url, key);
    const observer = await phone(url, key);
    for (const client of [app, observer]) {
      client.hello();
      expect(await client.receive()).toMatchObject({ t: "sessions" });
      expect(await client.receive()).toEqual({ t: "synced" });
    }

    app.send({ t: "prompt", sessionId: "two", text: "Try again" });
    expect(await second.receive()).toEqual({
      t: "prompt",
      text: "Try again",
      deliverAs: "followUp",
    });

    const question = { id: "q", kind: "confirm", title: "Continue?", answerable: true } as const;
    first.send({ t: "question", question });
    for (const client of [app, observer]) {
      expect(await client.receive()).toMatchObject({ t: "sessions" });
      expect(await client.receive()).toEqual({ t: "question", sessionId: "one", question });
    }
    const late = await phone(url, key);
    late.hello();
    expect(await late.receive()).toMatchObject({ t: "sessions" });
    expect(await late.receive()).toEqual({ t: "question", sessionId: "one", question });
    expect(await late.receive()).toEqual({ t: "synced" });
    late.socket.close();

    app.send({ t: "answer", sessionId: "one", questionId: "q", value: true });
    expect(await first.receive()).toEqual({ t: "answer", questionId: "q", value: true });

    app.send({ t: "prompt", sessionId: "one", text: "x".repeat(20_001) });
    expect(await app.receive()).toEqual({ t: "error", message: "Invalid message" });
    app.send({ t: "abort", sessionId: "one" });
    expect(await first.receive()).toEqual({ t: "abort" });
    for (const t of ["new_session", "end_session"] as const) {
      app.send({ t, sessionId: "one" });
      expect(await first.receive()).toEqual({ t });
    }

    app.send({ t: "open", sessionId: "one" });
    const request = await first.receive();
    expect(request).toMatchObject({ t: "open" });
    if (
      typeof request !== "object" ||
      request === null ||
      !("requestId" in request) ||
      typeof request.requestId !== "string"
    ) {
      throw new Error("Expected a history request ID");
    }
    const item = { id: "item", role: "assistant", text: "Ready", ts: 1 } as const;
    const commands = [
      { name: "skill:review", description: "Review changes", source: "skill" },
    ] as const;
    first.send(
      { t: "history", requestId: request.requestId, items: [], commands: [...commands] },
      { t: "item", item },
    );
    expect(await app.receive()).toEqual({
      t: "history",
      sessionId: "one",
      items: [],
      questions: [question],
      commands,
    });
    expect(await app.receive()).toEqual({ t: "item", sessionId: "one", item });
    expect(await app.receive()).toMatchObject({ t: "sessions" });
    expect(await observer.receive()).toMatchObject({ t: "sessions" });

    first.send({ t: "question_closed", questionId: "q" });
    for (const client of [app, observer]) {
      expect(await client.receive()).toMatchObject({ t: "sessions" });
      expect(await client.receive()).toEqual({
        t: "question_closed",
        sessionId: "one",
        questionId: "q",
      });
    }
  });
});

test("streams repeated item IDs but uses only extension history on open", async () => {
  await fixture(async ({ key, url, path, registry }) => {
    const ext = await extension(path, registry, "one");
    const app = await phone(url, key);
    app.hello();
    await app.receive();
    await app.receive();

    async function openChat(requestId: string) {
      app.send({ t: "open", sessionId: "one", requestId });
      const request = await ext.receive();
      if (
        typeof request !== "object" ||
        request === null ||
        !("t" in request) ||
        request.t !== "open" ||
        !("requestId" in request) ||
        typeof request.requestId !== "string"
      ) {
        throw new Error("Expected an extension history request");
      }
      return request.requestId;
    }

    const initial = await openChat("initial");
    ext.send({ t: "history", requestId: initial, items: [], commands: [] });
    expect(await app.receive()).toMatchObject({ t: "history", requestId: "initial", items: [] });

    const item = { id: "stream", role: "assistant", text: "Draft", ts: 1 } as const;
    const revision = { ...item, text: "Details\nUpdated preview" };
    ext.send({ t: "item", item }, { t: "item", item: revision });
    expect(await app.receive()).toEqual({ t: "item", sessionId: "one", item });
    expect(await app.receive()).toEqual({ t: "item", sessionId: "one", item: revision });
    expect(await app.receive()).toMatchObject({
      t: "sessions",
      sessions: [{ lastLine: "Updated preview" }],
    });

    const reopened = await openChat("reopened");
    const history = Array.from({ length: 52 }, (_, i) => ({ ...item, id: `history-${i}`, ts: i }));
    const latest = { ...item, text: "Final" };
    ext.send(
      { t: "history", requestId: reopened, items: history, commands: [] },
      { t: "item", item: latest },
    );
    expect(await app.receive()).toEqual({
      t: "history",
      requestId: "reopened",
      sessionId: "one",
      earlier: true,
      items: history.slice(2),
      questions: [],
      commands: [],
    });
    expect(await app.receive()).toEqual({ t: "item", sessionId: "one", item: latest });
    expect(await app.receive()).toMatchObject({ t: "sessions", sessions: [{ lastLine: "Final" }] });
  });
});

test("a second runtime takes over a session without inheriting old requests or questions", async () => {
  await fixture(async ({ key, url, path, registry }) => {
    const first = await extension(path, registry, "one", "old");
    await extension(path, registry, "two");
    const oldQuestion = { id: "q", kind: "confirm", title: "Old?", answerable: true } as const;
    const waiting = once(registry, "question");
    first.send({ t: "question", question: oldQuestion });
    await waiting;

    const app = await phone(url, key);
    app.hello();
    expect(await app.receive()).toMatchObject({ t: "sessions" });
    expect(await app.receive()).toEqual({ t: "question", sessionId: "one", question: oldQuestion });
    expect(await app.receive()).toEqual({ t: "synced" });

    async function openOn(ext: typeof first, requestId: string) {
      app.send({ t: "open", sessionId: "one", requestId });
      const request = await ext.receive();
      if (
        typeof request !== "object" ||
        request === null ||
        !("t" in request) ||
        request.t !== "open" ||
        !("requestId" in request) ||
        typeof request.requestId !== "string"
      ) {
        throw new Error("Expected an extension history request");
      }
      return request.requestId;
    }

    const oldRequest = await openOn(first, "old");
    const replacement = await extension(path, registry, "one", "new");
    expect(await app.receive()).toEqual({
      t: "question_closed",
      sessionId: "one",
      questionId: "q",
    });
    const takeover = await app.receive();
    expect(takeover).toMatchObject({
      t: "sessions",
      sessions: expect.arrayContaining([
        expect.objectContaining({ id: "one", model: "new" }),
        expect.objectContaining({ id: "two" }),
      ]),
    });
    expect(takeover).toHaveProperty("sessions.length", 2);
    expect(await app.receive()).toEqual({ t: "history_error", sessionId: "one", requestId: "old" });

    const question = { ...oldQuestion, title: "New?" };
    replacement.send(
      { t: "question", question },
      { t: "status", status: "working", lastLine: "Still working" },
    );
    expect(await app.receive()).toMatchObject({ t: "sessions" });
    expect(await app.receive()).toEqual({ t: "question", sessionId: "one", question });
    expect(await app.receive()).toMatchObject({ t: "sessions" });

    app.send({ t: "prompt", sessionId: "one", text: "Continue" });
    app.send({ t: "abort", sessionId: "one" });
    app.send({ t: "answer", sessionId: "one", questionId: "q", value: false });
    expect(await replacement.receive()).toEqual({
      t: "prompt",
      text: "Continue",
      deliverAs: "followUp",
    });
    expect(await replacement.receive()).toEqual({ t: "abort" });
    expect(await replacement.receive()).toEqual({ t: "answer", questionId: "q", value: false });
    const currentRequest = await openOn(replacement, "current");

    const disconnected = first.closed();
    first.send(
      { t: "register", session: first.session },
      { t: "status", status: "error", lastLine: "Stale" },
      { t: "question_closed", questionId: "q" },
      { t: "history", requestId: oldRequest, items: [], commands: [] },
    );
    first.close();
    await disconnected;

    replacement.send(
      { t: "register", session: { ...replacement.session, model: "refreshed" } },
      { t: "history", requestId: currentRequest, items: [], commands: [] },
    );
    const refreshed = await app.receive();
    expect(refreshed).toMatchObject({
      t: "sessions",
      sessions: expect.arrayContaining([
        expect.objectContaining({
          id: "one",
          model: "refreshed",
          status: "working",
          lastLine: "Still working",
        }),
        expect.objectContaining({ id: "two" }),
      ]),
    });
    expect(refreshed).toHaveProperty("sessions.length", 2);
    expect(await app.receive()).toEqual({
      t: "history",
      sessionId: "one",
      requestId: "current",
      items: [],
      questions: [question],
      commands: [],
    });
  });
});

test("reports each prompt's outcome only to the phone that sent it", async () => {
  vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
  try {
    await fixture(async ({ key, url, path, registry }) => {
      const ext = await extension(path, registry, "one");
      const app = await phone(url, key);
      const observer = await phone(url, key);
      for (const client of [app, observer]) {
        client.hello();
        await client.receive();
        await client.receive();
      }

      async function prompt(requestId: string, images?: PromptImage[]) {
        const extra = images ? { images } : {};
        app.send({ t: "prompt", sessionId: "one", text: "Go", requestId, ...extra });
        const message = await ext.receive();
        if (
          typeof message !== "object" ||
          message === null ||
          !("requestId" in message) ||
          typeof message.requestId !== "string"
        ) {
          throw new Error("Expected an extension prompt request");
        }
        expect(message).toMatchObject({ t: "prompt", text: "Go", ...extra });
        expect(message.requestId).not.toBe(requestId);
        return message.requestId;
      }
      const result = (requestId: string, outcome: string) => ({
        t: "prompt_result",
        sessionId: "one",
        requestId,
        outcome,
      });

      ext.send({ t: "prompt_result", requestId: await prompt("ok") });
      expect(await app.receive()).toEqual(result("ok", "accepted"));

      ext.send({ t: "prompt_result", requestId: await prompt("busy"), error: "Pi is busy" });
      expect(await app.receive()).toEqual({ ...result("busy", "rejected"), error: "Pi is busy" });

      const late = await prompt("slow");
      await vi.advanceTimersByTimeAsync(5_000);
      expect(await app.receive()).toEqual(result("slow", "unknown"));
      ext.send({ t: "prompt_result", requestId: late });
      ext.send({ t: "prompt_result", requestId: await prompt("next") });
      expect(await app.receive()).toEqual(result("next", "accepted"));

      const image = await prompt("image", [{ mimeType: "image/jpeg", data: "aGk=" }]);
      ext.send({ t: "prompt_result", requestId: image });
      expect(await app.receive()).toEqual(result("image", "accepted"));

      app.send({ t: "prompt", sessionId: "missing", text: "Go", requestId: "gone" });
      expect(await app.receive()).toEqual({
        t: "prompt_result",
        sessionId: "missing",
        requestId: "gone",
        outcome: "rejected",
        error: "This session has ended.",
      });

      await prompt("dropped");
      ext.close();
      expect(await app.receive()).toEqual(result("dropped", "unknown"));
      expect(await app.receive()).toEqual({ t: "sessions", sessions: [] });
      expect(await observer.receive()).toEqual({ t: "sessions", sessions: [] });
    });
  } finally {
    vi.useRealTimers();
  }
});

test("correlates a timed-out open, retry, and session removal on one connection", async () => {
  vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
  try {
    await fixture(async ({ key, url, path, registry }) => {
      const ext = await extension(path, registry, "one");
      const app = await phone(url, key);
      app.hello();
      await app.receive();
      await app.receive();

      async function request(requestId: string) {
        app.send({ t: "open", sessionId: "one", requestId });
        const message = await ext.receive();
        if (
          typeof message !== "object" ||
          message === null ||
          !("requestId" in message) ||
          typeof message.requestId !== "string"
        ) {
          throw new Error("Expected an extension history request");
        }
        return message.requestId;
      }

      const first = await request("first");
      await vi.advanceTimersByTimeAsync(5_000);
      expect(await app.receive()).toEqual({
        t: "history_error",
        sessionId: "one",
        requestId: "first",
      });
      const retry = await request("retry");
      const item = { id: "live", role: "assistant", text: "Ready", ts: 1 } as const;
      ext.send(
        { t: "history", requestId: first, items: [item], commands: [] },
        { t: "history", requestId: retry, items: [], commands: [] },
        { t: "item", item },
      );
      expect(await app.receive()).toEqual({
        t: "history",
        sessionId: "one",
        requestId: "retry",
        items: [],
        questions: [],
        commands: [],
      });
      expect(await app.receive()).toEqual({ t: "item", sessionId: "one", item });

      const removed = await request("removed");
      ext.close();
      expect(await app.receive()).toEqual({ t: "sessions", sessions: [] });
      const replacement = await extension(path, registry, "one");
      expect(await app.receive()).toMatchObject({ t: "sessions", sessions: [{ id: "one" }] });
      replacement.send(
        { t: "history", requestId: removed, items: [item], commands: [] },
        { t: "item", item },
      );
      replacement.send({ t: "status", status: "working" });
      expect(await app.receive()).toMatchObject({ t: "sessions" });
      app.send({ t: "open", sessionId: "missing", requestId: "missing" });
      expect(await app.receive()).toEqual({
        t: "history_error",
        sessionId: "missing",
        requestId: "missing",
      });
    });
  } finally {
    vi.useRealTimers();
  }
});

test("visible-chat peers supersede pending opens and close without affecting other peers", async () => {
  vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
  try {
    await fixture(async ({ key, url, path, registry }) => {
      const one = await extension(path, registry, "one");
      const two = await extension(path, registry, "two");
      async function connectVisible(pending: unknown[] = []) {
        const app = await phone(url, key);
        app.hello(key, undefined, true);
        expect(await app.receive()).toMatchObject({ t: "sessions", visibleChat: true });
        for (const question of pending) expect(await app.receive()).toEqual(question);
        expect(await app.receive()).toEqual({ t: "synced" });
        return app;
      }
      const app = await connectVisible();
      const other = await connectVisible();
      async function openChat(client: typeof app, ext: typeof one, requestId: string) {
        client.send({ t: "open", sessionId: ext.session.id, requestId });
        const request = await ext.receive();
        if (
          typeof request !== "object" ||
          request === null ||
          !("requestId" in request) ||
          typeof request.requestId !== "string"
        ) {
          throw new Error("Expected a history request ID");
        }
        return request.requestId;
      }
      const otherOpen = await openChat(other, two, "other");
      two.send({ t: "history", requestId: otherOpen, items: [], commands: [] });
      expect(await other.receive()).toMatchObject({ t: "history", requestId: "other" });

      const a = await openChat(app, one, "a");
      const b = await openChat(app, two, "b");
      const back = await openChat(app, one, "back");
      const item = { id: "live", role: "assistant", text: "Ready", ts: 1 } as const;
      two.send({ t: "history", requestId: b, items: [], commands: [] }, { t: "item", item });
      expect(await other.receive()).toEqual({ t: "item", sessionId: "two", item });
      one.send(
        { t: "history", requestId: a, items: [], commands: [] },
        { t: "history", requestId: back, items: [item], commands: [] },
        { t: "item", item },
      );
      expect(await app.receive()).toMatchObject({ t: "history", requestId: "back", items: [item] });
      expect(await app.receive()).toEqual({ t: "item", sessionId: "one", item });

      app.send({ t: "close" });
      app.send({ t: "abort", sessionId: "one" });
      expect(await one.receive()).toEqual({ t: "abort" });
      const popped = await openChat(app, two, "popped");
      app.send({ t: "close" });
      app.send({ t: "abort", sessionId: "two" });
      expect(await two.receive()).toEqual({ t: "abort" });
      const question = { id: "q", kind: "confirm", title: "Continue?", answerable: true } as const;
      two.send(
        { t: "history", requestId: popped, items: [], commands: [] },
        { t: "item", item },
        { t: "question", question },
      );
      expect(await other.receive()).toEqual({ t: "item", sessionId: "two", item });
      for (const client of [app, other]) {
        expect(await client.receive()).toMatchObject({ t: "sessions", visibleChat: true });
        expect(await client.receive()).toEqual({ t: "question", sessionId: "two", question });
      }

      const finalOpen = await openChat(app, two, "final");
      two.send({ t: "history", requestId: finalOpen, items: [], commands: [] });
      expect(await app.receive()).toMatchObject({ t: "history", requestId: "final" });
      const closed = once(app.socket, "close");
      app.socket.close();
      await closed;
      const reconnected = await connectVisible([{ t: "question", sessionId: "two", question }]);
      two.send({ t: "item", item }, { t: "question_closed", questionId: question.id });
      expect(await other.receive()).toEqual({ t: "item", sessionId: "two", item });
      expect(await reconnected.receive()).toMatchObject({ t: "sessions", visibleChat: true });
      expect(await reconnected.receive()).toEqual({
        t: "question_closed",
        sessionId: "two",
        questionId: question.id,
      });
    });
  } finally {
    vi.useRealTimers();
  }
});

test("coalesces item summaries without delaying actionable updates", async () => {
  vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
  try {
    await fixture(async ({ key, url, path, registry, closeAppServer }) => {
      const ext = await extension(path, registry, "one");
      const app = await phone(url, key);
      app.hello();
      await app.receive();
      await app.receive();
      app.send({ t: "open", sessionId: "one", requestId: "chat" });
      const request = await ext.receive();
      if (
        typeof request !== "object" ||
        request === null ||
        !("requestId" in request) ||
        typeof request.requestId !== "string"
      ) {
        throw new Error("Expected a history request ID");
      }
      ext.send({ t: "history", requestId: request.requestId, items: [], commands: [] });
      expect(await app.receive()).toMatchObject({ t: "history", requestId: "chat" });

      async function live(text: string) {
        const item = { id: "live", role: "assistant", text, ts: 1 } as const;
        ext.send({ t: "item", item });
        expect(await app.receive()).toEqual({ t: "item", sessionId: "one", item });
      }
      async function barrier() {
        app.send({ t: "open", sessionId: "missing", requestId: "barrier" });
        expect(await app.receive()).toEqual({
          t: "history_error",
          sessionId: "missing",
          requestId: "barrier",
        });
      }

      await live("First");
      await vi.advanceTimersByTimeAsync(90);
      await live("Second");
      await live("Latest");
      const newcomer = await phone(url, key);
      newcomer.hello();
      expect(await newcomer.receive()).toMatchObject({
        t: "sessions",
        sessions: [{ lastLine: "Latest" }],
      });
      expect(await newcomer.receive()).toEqual({ t: "synced" });
      await vi.advanceTimersByTimeAsync(9);
      await barrier();
      await vi.advanceTimersByTimeAsync(1);
      expect(vi.getTimerCount()).toBe(0);
      expect(await app.receive()).toMatchObject({
        t: "sessions",
        sessions: [{ lastLine: "Latest" }],
      });
      await barrier();

      await live("Before question");
      const question = { id: "q", kind: "confirm", title: "Continue?", answerable: true } as const;
      ext.send({ t: "question", question });
      expect(await app.receive()).toMatchObject({
        t: "sessions",
        sessions: [{ lastLine: "Before question" }],
      });
      expect(await app.receive()).toEqual({ t: "question", sessionId: "one", question });
      expect(vi.getTimerCount()).toBe(0);

      await live("Before status");
      ext.send({ t: "status", status: "working" });
      expect(await app.receive()).toMatchObject({
        t: "sessions",
        sessions: [{ status: "working", lastLine: "Before status" }],
      });
      expect(vi.getTimerCount()).toBe(0);

      await live("Before completion");
      ext.send({ t: "settled", outcome: "done", preview: "Done", durationMs: 4_000 });
      expect(await app.receive()).toMatchObject({
        t: "sessions",
        sessions: [{ status: "idle", lastLine: "Before completion" }],
      });
      expect(vi.getTimerCount()).toBe(0);

      await live("Before disconnect");
      ext.close();
      expect(await app.receive()).toEqual({ t: "sessions", sessions: [] });
      await vi.advanceTimersByTimeAsync(100);
      await barrier();

      const other = await extension(path, registry, "two");
      const itemReceived = once(registry, "item");
      other.send({ t: "item", item: { id: "tail", role: "assistant", text: "Late", ts: 1 } });
      await itemReceived;
      expect(vi.getTimerCount()).toBe(1);
      await closeAppServer();
      expect(vi.getTimerCount()).toBe(0);
    });
  } finally {
    vi.useRealTimers();
  }
});

test("times out missing hello and terminates a client that misses a pong", async () => {
  vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout", "setInterval", "clearInterval"] });
  try {
    await fixture(async ({ key, url }) => {
      const missing = await phone(url, key);
      const timedOut = once(missing.socket, "close");
      await vi.advanceTimersByTimeAsync(10_000);
      expect((await timedOut)[0]).toBe(4001);

      const app = await phone(url, key, false);
      app.hello();
      await app.receive();
      await app.receive();
      const ping = once(app.socket, "ping");
      await vi.advanceTimersByTimeAsync(15_000);
      await ping;
      const unresponsive = once(app.socket, "close");
      await vi.advanceTimersByTimeAsync(25_000);
      expect((await unresponsive)[0]).toBe(1006);
    });
  } finally {
    vi.useRealTimers();
  }
});

async function pairThrough(ext: Awaited<ReturnType<typeof extension>>, requestId: string) {
  ext.send({ t: "pair", requestId });
  const message = await ext.receive();
  if (typeof message !== "object" || message === null || !("payload" in message)) {
    throw new Error("Expected a pairing result");
  }
  expect(message).toMatchObject({ t: "pair_result", requestId, qr: expect.stringMatching(/\S/) });
  const payload = parsePairingPayload(message.payload);
  if (!payload) throw new Error("Expected a valid pairing payload");
  expect(payload.h[0]).toBe("cellpi.tailnet.test");
  expect(payload.h.at(-1)).toBe("cellpi.local");
  return Buffer.from(payload.k, "base64");
}

const base64 = (key: Uint8Array) => Buffer.from(key).toString("base64");

test("a code enrols one phone, which then connects with its own key until revoked", async () => {
  await fixture(async ({ key, url, path, registry, configDir }) => {
    const ext = await extension(path, registry, "one");
    const paired = await phone(url, key);
    paired.hello();
    await paired.receive();
    await paired.receive();

    const code = await pairThrough(ext, "first");
    expect(statSync(configDir).mode & 0o777).toBe(0o700);
    expect(statSync(join(configDir, "pairing.json")).mode & 0o777).toBe(0o600);
    const device = newKey();
    const app = await phone(url, code);
    app.hello();
    app.send({ t: "enrol", key: base64(device), name: "Pixel 8" });
    expect(await app.receive()).toEqual({ t: "enrolled" });
    expect(await app.receive()).toMatchObject({ t: "sessions", sessions: [{ id: "one" }] });
    expect(await app.receive()).toEqual({ t: "synced" });
    expect(await ext.receive()).toEqual({ t: "paired", name: "Pixel-8" });

    const spent = await phone(url, code);
    spent.hello();
    expect(await closeCode(spent.socket)).toBe(4001);

    ext.send({ t: "devices", requestId: "list" });
    expect(await ext.receive()).toMatchObject({
      t: "devices_result",
      devices: [{ name: "test" }, { name: "Pixel-8" }],
    });

    const gone = closeCode(app.socket);
    ext.send({ t: "revoke", requestId: "drop", name: "Pixel-8" });
    expect(await ext.receive()).toEqual({
      t: "revoke_result",
      requestId: "drop",
      removed: ["Pixel-8"],
    });
    expect(await gone).toBe(4001);
    const revoked = await phone(url, device);
    revoked.hello();
    expect(await closeCode(revoked.socket)).toBe(4001);

    // The other phone was never disturbed.
    paired.send({ t: "abort", sessionId: "unknown" });
    expect(await paired.receive()).toEqual({ t: "error", message: "Unknown session" });
  });
});

test("refuses a hello made for a swapped broker key", async () => {
  await fixture(async ({ key, url }) => {
    const socket = new WebSocket(url);
    const [raw] = await once(socket, "message");
    const challenge: unknown = JSON.parse(String(raw));
    if (typeof challenge !== "object" || challenge === null || !("c" in challenge)) {
      throw new Error("Expected a challenge");
    }
    const c = String(challenge.c);
    // What the phone would see with someone in the middle.
    const swapped = newEphemeral().publicKey;
    const closed = closeCode(socket);
    socket.send(
      seal(deriveHelloKey(key, c, swapped), {
        seq: 1,
        msg: { t: "hello", c, e: newEphemeral().publicKey, client: "cellpi-android/test" },
      }),
    );
    expect(await closed).toBe(4001);
  });
});

test("a code connection can only enrol", async () => {
  await fixture(async ({ key, url, pairing }) => {
    const app = await phone(url, pairing.newCode());
    app.hello();
    app.send({ t: "abort", sessionId: "one" });
    expect(await closeCode(app.socket)).toBe(4001);
    expect(pairing.devices()).toHaveLength(1);
    // The paired phone is still the only way in without the code.
    const paired = await phone(url, key);
    paired.hello();
    expect(await paired.receive()).toMatchObject({ t: "sessions" });
  });
});

async function closeCode(socket: WebSocket): Promise<unknown> {
  socket.on("error", () => {});
  return (await once(socket, "close"))[0];
}

test("limits what a peer without the key can do", async () => {
  await fixture(async ({ key, url }) => {
    const browser = new WebSocket(url, { origin: "https://evil.example" });
    const [refusal] = await once(browser, "error");
    expect(String(refusal)).toContain("401");

    const big = new WebSocket(url);
    await once(big, "open");
    big.send("x".repeat(9_000));
    expect(await closeCode(big)).toBe(1006);

    const waiting = [];
    for (let i = 0; i < 8; i++) waiting.push(await phone(url, key));
    expect(await closeCode(new WebSocket(url))).toBe(1006);

    // Proving the key frees a slot and lifts the size limit up to one full frame.
    waiting[0].hello();
    await waiting[0].receive();
    await waiting[0].receive();
    const app = await phone(url, key);
    app.hello();
    await app.receive();
    await app.receive();
    app.send({ t: "prompt", sessionId: "unknown", text: "x".repeat(20_000) });
    expect(await app.receive()).toEqual({ t: "error", message: "Unknown session" });
    const oversized = closeCode(app.socket);
    app.socket.send("x".repeat(9 * 1024 * 1024 + 1));
    // Dropped for its size, not for failing to open (4001).
    expect([1006, 1009]).toContain(await oversized);
    for (const { socket } of waiting) socket.terminate();
  });
});
