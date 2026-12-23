import { randomUUID } from "node:crypto";
import { EventEmitter } from "node:events";
import type {
  AnswerValue,
  BrokerToExt,
  ChatItem,
  ExtToBroker,
  Question,
  SessionSummary,
  SlashCommand,
} from "@fluorine/protocol";

type Connection = (message: BrokerToExt) => void;
type History = { items: ChatItem[]; questions: Question[]; commands: SlashCommand[] };
type HistoryRequest = {
  resolve: (history: History) => void;
  reject: (error: Error) => void;
  timer: ReturnType<typeof setTimeout>;
};
type Entry = {
  summary: SessionSummary;
  items: ChatItem[];
  questions: Map<string, Question>;
  history: Map<string, HistoryRequest>;
};
type Settled = Extract<ExtToBroker, { t: "settled" }>;

type RegistryEvents = {
  sessions: [sessionId: string];
  item: [sessionId: string, item: ChatItem];
  question: [sessionId: string, question: Question, firstPending: boolean];
  question_closed: [sessionId: string, questionId: string];
  settled: [sessionId: string, message: Settled];
};

const historyLimit = 50;

export class Registry extends EventEmitter<RegistryEvents> {
  readonly #entries = new Map<Connection, Entry>();
  readonly #retired = new WeakSet<Connection>();

  receive(connection: Connection, message: ExtToBroker) {
    if (this.#retired.has(connection)) return;
    const entry = this.#entries.get(connection);
    if (message.t === "register") {
      if (entry?.summary.id === message.session.id) {
        Object.assign(entry.summary, message.session, { updatedAt: Date.now() });
      } else {
        if (entry) this.#cancelHistory(entry);
        const replaced = this.#find(message.session.id);
        this.#entries.set(connection, {
          summary: { ...message.session, status: "idle", lastLine: "", updatedAt: Date.now() },
          items: [],
          questions: new Map(),
          history: new Map(),
        });
        if (replaced) {
          const [displaced, previous] = replaced;
          this.#retired.add(displaced);
          this.#entries.delete(displaced);
          this.#cancelHistory(previous);
          for (const questionId of previous.questions.keys()) {
            this.emit("question_closed", message.session.id, questionId);
          }
        }
      }
      this.emit("sessions", message.session.id);
      return;
    }
    if (!entry) return;

    const { summary, items, questions, history } = entry;
    const firstPending = questions.size === 0;
    switch (message.t) {
      case "status":
        summary.status = message.status;
        if (message.lastLine !== undefined) summary.lastLine = message.lastLine.slice(0, 120);
        break;
      case "item": {
        const index = items.findIndex(({ id }) => id === message.item.id);
        if (index === -1) {
          items.push(message.item);
          if (items.length > historyLimit) items.shift();
        } else {
          items[index] = message.item;
        }
        if (message.item.role === "assistant") {
          const text = message.item.text;
          summary.lastLine = text.slice(text.lastIndexOf("\n") + 1).slice(0, 120);
        }
        break;
      }
      case "question":
        questions.set(message.question.id, message.question);
        break;
      case "question_closed":
        if (!questions.delete(message.questionId)) return;
        break;
      case "settled":
        summary.status = message.outcome === "error" ? "error" : "idle";
        break;
      case "history": {
        const request = history.get(message.requestId);
        if (!request) return;
        clearTimeout(request.timer);
        history.delete(message.requestId);
        request.resolve({
          items: message.items.slice(-historyLimit),
          questions: [...questions.values()],
          commands: message.commands,
        });
        return;
      }
      case "pair":
        return;
    }

    summary.updatedAt = Date.now();
    this.emit("sessions", summary.id);
    if (message.t === "item") this.emit("item", summary.id, message.item);
    if (message.t === "question") this.emit("question", summary.id, message.question, firstPending);
    if (message.t === "question_closed")
      this.emit("question_closed", summary.id, message.questionId);
    if (message.t === "settled") this.emit("settled", summary.id, message);
  }

  disconnect(connection: Connection) {
    const entry = this.#entries.get(connection);
    if (!entry) return;
    this.#entries.delete(connection);
    this.#cancelHistory(entry);
    this.emit("sessions", entry.summary.id);
  }

  list(): SessionSummary[] {
    return [...this.#entries.values()]
      .map(({ summary }) => ({ ...summary }))
      .sort((a, b) => b.updatedAt - a.updatedAt);
  }

  pendingQuestions(): { sessionId: string; question: Question }[] {
    return [...this.#entries.values()].flatMap(({ summary, questions }) =>
      [...questions.values()].map((question) => ({ sessionId: summary.id, question })),
    );
  }

  hasQuestion(sessionId: string, questionId: string): boolean {
    return this.#find(sessionId)?.[1].questions.has(questionId) ?? false;
  }

  async requestHistory(
    sessionId: string,
    onSnapshot?: (history: History) => void,
  ): Promise<History> {
    const match = this.#find(sessionId);
    if (!match) throw new Error("Unknown session");
    const [connection, { history }] = match;
    const requestId = randomUUID();
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        history.delete(requestId);
        reject(new Error("History request timed out"));
      }, 5_000);
      history.set(requestId, {
        resolve: (snapshot) => {
          try {
            // Deliver the snapshot before the next extension line can emit a live item.
            onSnapshot?.(snapshot);
            resolve(snapshot);
          } catch (error) {
            reject(error);
          }
        },
        reject,
        timer,
      });
      connection({ t: "open", requestId });
    });
  }

  prompt(sessionId: string, text: string, deliverAs: "steer" | "followUp"): boolean {
    return this.#route(sessionId, { t: "prompt", text, deliverAs });
  }

  abort(sessionId: string): boolean {
    return this.#route(sessionId, { t: "abort" });
  }

  answer(sessionId: string, questionId: string, value: AnswerValue): boolean {
    return this.#route(sessionId, { t: "answer", questionId, value });
  }

  #find(sessionId: string) {
    for (const entry of this.#entries) {
      if (entry[1].summary.id === sessionId) return entry;
    }
  }

  #route(sessionId: string, message: BrokerToExt): boolean {
    const match = this.#find(sessionId);
    if (!match) return false;
    match[0](message);
    return true;
  }

  #cancelHistory({ history }: Entry) {
    for (const request of history.values()) {
      clearTimeout(request.timer);
      request.reject(new Error("Session disconnected or changed"));
    }
    history.clear();
  }
}
