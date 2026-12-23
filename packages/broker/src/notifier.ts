import type { BrokerToApp, ExtToBroker, Question } from "@cellpi/protocol";
import type { Registry } from "./registry.ts";

type Notify = Extract<BrokerToApp, { t: "notify" }>;
type Settled = Extract<ExtToBroker, { t: "settled" }>;

const titles = { done: "π ✓", error: "π ✗", aborted: "π ■" };

export function startNotifier({
  registry,
  readIdle,
  send,
}: {
  registry: Registry;
  readIdle: () => Promise<number | null>;
  send: (message: Notify) => void;
}) {
  let running = true;
  function label(sessionId: string) {
    const session = registry.list().find(({ id }) => id === sessionId);
    return session?.tmux?.label ?? session?.project;
  }
  async function deliver(message: Notify) {
    const idle = await readIdle();
    if (!running || (idle !== null && idle < 120_000)) return;
    if (message.question && !registry.hasQuestion(message.sessionId, message.question.id)) return;
    send(message);
  }
  function settled(sessionId: string, message: Settled) {
    if (message.durationMs < 3_000) return;
    const name = label(sessionId);
    if (name === undefined) return;
    void deliver({
      t: "notify",
      sessionId,
      kind: message.outcome,
      title: titles[message.outcome],
      body: `${name} · ${message.preview.slice(0, 100)}`,
    });
  }
  function questionAdded(sessionId: string, question: Question, firstPending: boolean) {
    if (!firstPending) return;
    const name = label(sessionId);
    if (name === undefined) return;
    void deliver({
      t: "notify",
      sessionId,
      kind: "waiting",
      title: "π ?",
      body: `${name} · ${question.title}`,
      question,
    });
  }

  registry.on("settled", settled);
  registry.on("question", questionAdded);
  return () => {
    running = false;
    registry.off("settled", settled);
    registry.off("question", questionAdded);
  };
}
