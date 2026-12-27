/*
 * Dialog wrapping adapted from PiRC (https://github.com/pirc-dev/pirc).
 * Copyright (c) 2026 Justino Ltd
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy
 * of this software and associated documentation files (the "Software"), to deal
 * in the Software without restriction, including without limitation the rights
 * to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 * copies of the Software, and to permit persons to whom the Software is
 * furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in all
 * copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 * SOFTWARE.
 */
import { randomBytes } from "node:crypto";
import {
  BorderedLoader,
  type ExtensionUIContext,
  type ExtensionUIDialogOptions,
} from "@earendil-works/pi-coding-agent";
import type { AnswerValue, ExtToBroker, Question, QuestionnaireItem } from "@cellpi/protocol";

const originalsKey = Symbol.for("cellpi.questions.originals");
const dialogKeys = ["select", "confirm", "input", "editor", "custom"] as const;
type Dialogs = Pick<ExtensionUIContext, (typeof dialogKeys)[number]>;
type UI = Dialogs & { [originalsKey]?: { owner: Questions; dialogs: Dialogs } };
type QuestionMessage = Extract<ExtToBroker, { t: "question" | "question_closed" }>;
type Pending = { question: Question; answer?: (value: AnswerValue) => void };

/** Loaders and undeclared overlays do not wait for an answer. */
export function waitsForAnswer(
  component: unknown,
  options: Parameters<ExtensionUIContext["custom"]>[1],
): boolean {
  return Boolean(options?.blocked) || !(options?.overlay || component instanceof BorderedLoader);
}

/** One answer per item, in order: an offered option, or typed text where the item allows it. */
function answersItems(value: AnswerValue, items: QuestionnaireItem[]) {
  return (
    Array.isArray(value) &&
    value.length === items.length &&
    items.every((item, index) => {
      const answer = value[index];
      return (
        answer.id === item.id &&
        (item.options.some((o) => o.value === answer.value && o.label === answer.label) ||
          (item.allowOther && answer.value === answer.label && answer.value.trim() !== ""))
      );
    })
  );
}

export class Questions {
  readonly #pending = new Map<string, Pending>();
  readonly #send: (message: QuestionMessage) => void;
  problem: string | undefined;

  constructor(send: (message: QuestionMessage) => void) {
    this.#send = send;
  }

  get hasPending(): boolean {
    return this.#pending.size > 0;
  }

  list(): Question[] {
    return [...this.#pending.values()].map(({ question }) => question);
  }

  install(ui: UI) {
    const saved = ui[originalsKey];
    if (saved?.owner === this) return;
    const before = Object.getOwnPropertyDescriptors(ui);
    const symbol = before[originalsKey];
    if (
      (symbol ? !symbol.configurable : !Object.isExtensible(ui)) ||
      dialogKeys.some((key) => !before[key]?.writable)
    ) {
      this.problem = "CellPi cannot wrap this Pi UI; answer dialogs in the terminal.";
      return;
    }

    const orig = saved?.dialogs ?? {
      select: ui.select.bind(ui),
      confirm: ui.confirm.bind(ui),
      input: ui.input.bind(ui),
      editor: ui.editor.bind(ui),
      custom: ui.custom.bind(ui),
    };
    const wrappers: Dialogs = {
      select: (title, options, opts) =>
        this.#ask(
          { kind: "select", title, options },
          opts,
          (next) => orig.select(title, options, next),
          (value) => {
            if (value === null) return { value: undefined };
            if (typeof value === "string" && options.includes(value)) return { value };
          },
        ),
      confirm: (title, message, opts) =>
        this.#ask(
          { kind: "confirm", title, message },
          opts,
          (next) => orig.confirm(title, message, next),
          (value) => {
            if (value === null) return { value: false };
            if (typeof value === "boolean") return { value };
          },
        ),
      input: (title, placeholder, opts) =>
        this.#ask(
          { kind: "input", title, placeholder },
          opts,
          (next) => orig.input(title, placeholder, next),
          (value) => {
            if (value === null) return { value: undefined };
            if (typeof value === "string") return { value };
          },
        ),
      editor: (title, prefill) => this.#show(title, () => orig.editor(title, prefill)),
      custom: async (factory, opts) => {
        let viewId: string | undefined;
        let closed = false;
        const inspect = (component: unknown) => {
          if (
            !closed &&
            waitsForAnswer(component, opts) &&
            ![...this.#pending.values()].some(({ question }) => question.kind === "questionnaire")
          ) {
            viewId = this.#addView(opts?.blocked?.message ?? "Custom dialog");
          }
        };
        try {
          return await orig.custom((...args) => {
            const component = factory(...args);
            // Pi reports a rejected factory to the caller.
            if (component instanceof Promise) void component.then(inspect, () => {});
            else inspect(component);
            return component;
          }, opts);
        } finally {
          closed = true;
          if (viewId) this.#remove(viewId);
        }
      },
    };

    try {
      for (const key of dialogKeys) Object.defineProperty(ui, key, { value: wrappers[key] });
      if (dialogKeys.some((key) => ui[key] !== wrappers[key])) throw new Error("UI unchanged");
      Object.defineProperty(ui, originalsKey, {
        value: { owner: this, dialogs: orig },
        configurable: true,
      });
      this.problem = undefined;
    } catch {
      for (const key of dialogKeys) {
        const descriptor = before[key];
        if (descriptor) Reflect.defineProperty(ui, key, descriptor);
      }
      this.problem = "CellPi cannot wrap this Pi UI; answer dialogs in the terminal.";
    }
  }

  answer(questionId: string, value: AnswerValue) {
    this.#pending.get(questionId)?.answer?.(value);
  }

  openQuestionnaire(
    id: string,
    items: QuestionnaireItem[],
    send: (answers: Extract<AnswerValue, unknown[]>) => void,
  ) {
    let answered = false;
    this.#add(
      {
        id,
        kind: "questionnaire",
        title: items[0]?.prompt ?? "Questions",
        items,
        answerable: true,
      },
      (value) => {
        if (answered || !(value === null || answersItems(value, items))) return;
        // The question stays open until the dialog reports that it closed.
        answered = true;
        send(Array.isArray(value) ? value : []);
      },
    );
  }

  closeQuestionnaire(id: string) {
    if (this.#pending.get(id)?.question.kind === "questionnaire") this.#remove(id);
  }

  clear() {
    for (const id of this.#pending.keys()) this.#remove(id);
  }

  #add(question: Question, answer?: Pending["answer"]) {
    this.#pending.set(question.id, { question, answer });
    this.#send({ t: "question", question });
  }

  #remove(id: string) {
    if (this.#pending.delete(id)) this.#send({ t: "question_closed", questionId: id });
  }

  #ask<T>(
    description: Omit<Question, "id" | "answerable">,
    options: ExtensionUIDialogOptions | undefined,
    run: (options: ExtensionUIDialogOptions) => Promise<T>,
    decode: (value: AnswerValue) => { value: T } | undefined,
  ): Promise<T> {
    const remote = new AbortController();
    const signal = options?.signal
      ? AbortSignal.any([options.signal, remote.signal])
      : remote.signal;
    const dialogOptions = { ...options, signal };
    if (signal.aborted) return run(dialogOptions);

    const id = randomBytes(8).toString("hex");
    return new Promise<T>((resolve, reject) => {
      let settled = false;
      const finish = (report: () => void) => {
        if (settled) return;
        settled = true;
        this.#remove(id);
        report();
      };
      this.#add({ ...description, id, answerable: true }, (value) => {
        const decoded = decode(value);
        if (decoded && !signal.aborted) {
          finish(() => {
            remote.abort();
            resolve(decoded.value);
          });
        }
      });
      try {
        void run(dialogOptions).then(
          (value) => finish(() => resolve(value)),
          (error: unknown) => finish(() => reject(error)),
        );
      } catch (error) {
        finish(() => reject(error));
      }
    });
  }

  #addView(title: string): string {
    const id = randomBytes(8).toString("hex");
    this.#add({ id, kind: "view", title, answerable: false });
    return id;
  }

  async #show<T>(title: string, run: () => Promise<T>): Promise<T> {
    const id = this.#addView(title);
    try {
      return await run();
    } finally {
      this.#remove(id);
    }
  }
}
