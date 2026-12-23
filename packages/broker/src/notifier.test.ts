import type { BrokerToApp } from "@cellpi/protocol";
import { expect, test } from "vite-plus/test";
import { startNotifier } from "./notifier.ts";
import { Registry } from "./registry.ts";

test("notifies only for qualifying runs and the first pending question while idle", async () => {
  const registry = new Registry();
  const connection = () => {};
  registry.receive(connection, {
    t: "register",
    session: { id: "one", pid: 1, cwd: "/dev", project: "dev", tmux: null, model: null },
  });
  let idle: number | null = 120_000;
  const sent: BrokerToApp[] = [];
  const stop = startNotifier({
    registry,
    readIdle: async () => idle,
    send: (message) => sent.push(message),
  });
  try {
    registry.receive(connection, {
      t: "settled",
      outcome: "done",
      preview: "too short",
      durationMs: 2_999,
    });
    registry.receive(connection, {
      t: "settled",
      outcome: "done",
      preview: "x".repeat(101),
      durationMs: 3_000,
    });
    await Promise.resolve();
    expect(sent).toEqual([
      {
        t: "notify",
        sessionId: "one",
        kind: "done",
        title: "π ✓",
        body: `dev · ${"x".repeat(100)}`,
      },
    ]);

    idle = 119_999;
    registry.receive(connection, {
      t: "settled",
      outcome: "error",
      preview: "error",
      durationMs: 4_000,
    });
    await Promise.resolve();
    expect(sent).toHaveLength(1);

    idle = null;
    const question = { id: "q1", kind: "confirm", title: "Continue?", answerable: true } as const;
    registry.receive(connection, { t: "question", question });
    registry.receive(connection, { t: "question", question: { ...question, id: "q2" } });
    await Promise.resolve();
    expect(sent).toHaveLength(2);
    expect(sent[1]).toEqual({
      t: "notify",
      sessionId: "one",
      kind: "waiting",
      title: "π ?",
      body: "dev · Continue?",
      question,
    });
  } finally {
    stop();
  }
});
