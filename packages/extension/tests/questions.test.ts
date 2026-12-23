import type { ExtensionUIDialogOptions } from "@earendil-works/pi-coding-agent";
import type { ExtToBroker } from "@cellpi/protocol";
import { expect, test } from "vite-plus/test";
import { Questions } from "../src/questions.ts";

function fixture() {
  const sent: ExtToBroker[] = [];
  let signal: AbortSignal | undefined;
  let resolveTerminal: ((value: string) => void) | undefined;
  const ui = {
    select(_title: string, _options: string[], options?: ExtensionUIDialogOptions) {
      signal = options?.signal;
      return new Promise<string | undefined>((resolve) => {
        resolveTerminal = resolve;
        signal?.addEventListener("abort", () => resolve(undefined), { once: true });
      });
    },
    confirm(_title: string, _message: string, options?: ExtensionUIDialogOptions) {
      signal = options?.signal;
      return new Promise<boolean>((resolve) => {
        signal?.addEventListener("abort", () => resolve(false), { once: true });
      });
    },
    async input() {
      return undefined;
    },
    async editor() {
      return undefined;
    },
    async custom<T>(): Promise<T> {
      throw new Error("Unexpected custom dialog");
    },
  };
  const questions = new Questions((message) => sent.push(message));
  questions.install(ui);
  function questionId() {
    const message = sent.find((message) => message.t === "question");
    if (!message) throw new Error("No question was sent");
    return message.question.id;
  }
  return {
    ui,
    questions,
    sent,
    questionId,
    terminal: () => resolveTerminal?.("Terminal"),
    aborted: () => signal?.aborted,
  };
}

test("a phone answer wins and dismisses the terminal dialog once", async () => {
  const { ui, questions, sent, questionId, aborted } = fixture();
  const result = ui.select("Pick", ["Phone", "Terminal"]);
  const id = questionId();
  questions.answer(id, "Phone");
  expect(await result).toBe("Phone");
  expect(aborted()).toBe(true);
  expect(sent.filter((msg) => msg.t === "question_closed")).toEqual([
    { t: "question_closed", questionId: id },
  ]);
});

test("a terminal answer wins and ignores later phone answers", async () => {
  const { ui, questions, sent, questionId, terminal, aborted } = fixture();
  const result = ui.select("Pick", ["Phone", "Terminal"]);
  const id = questionId();
  terminal();
  expect(await result).toBe("Terminal");
  questions.answer(id, "Phone");
  expect(aborted()).toBe(false);
  expect(sent.filter((msg) => msg.t === "question_closed")).toEqual([
    { t: "question_closed", questionId: id },
  ]);
});

test("a phone cancel resolves confirm as false", async () => {
  const { ui, questions, questionId, aborted } = fixture();
  const result = ui.confirm("Continue?", "Confirm to proceed");
  questions.answer(questionId(), null);
  expect(await result).toBe(false);
  expect(aborted()).toBe(true);
});
