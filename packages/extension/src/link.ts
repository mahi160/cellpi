import { connect, type Socket } from "node:net";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { createInterface } from "node:readline";
import type {
  AnswerValue,
  BrokerToExt,
  ExtToBroker,
  PairingPayload,
  PromptImage,
  ThinkingLevel,
} from "@cellpi/protocol";
import { startBroker } from "./start-broker.ts";

type Action = Extract<
  BrokerToExt,
  { t: "open" | "prompt" | "abort" | "configure" | "answer" | "pair_result" }
>;

const thinkingLevels: readonly unknown[] = [
  "off",
  "minimal",
  "low",
  "medium",
  "high",
  "xhigh",
  "max",
] satisfies ThinkingLevel[];

function isThinkingLevel(value: unknown): value is ThinkingLevel {
  return thinkingLevels.includes(value);
}

function parsePairingPayload(input: unknown): PairingPayload | null {
  if (
    typeof input !== "object" ||
    input === null ||
    !("v" in input) ||
    input.v !== 1 ||
    !("k" in input) ||
    typeof input.k !== "string" ||
    !("p" in input) ||
    input.p !== 47821 ||
    !("h" in input) ||
    !Array.isArray(input.h) ||
    !input.h.every((host: unknown): host is string => typeof host === "string")
  ) {
    return null;
  }
  return { v: input.v, k: input.k, p: input.p, h: input.h };
}

function isAnswer(value: unknown): value is AnswerValue {
  if (value === null || typeof value === "boolean" || typeof value === "string") return true;
  return (
    Array.isArray(value) &&
    value.every(
      (entry: unknown) =>
        typeof entry === "object" &&
        entry !== null &&
        "id" in entry &&
        typeof entry.id === "string" &&
        "value" in entry &&
        typeof entry.value === "string" &&
        "label" in entry &&
        typeof entry.label === "string",
    )
  );
}

function isImage(value: unknown): value is PromptImage {
  return (
    typeof value === "object" &&
    value !== null &&
    "mimeType" in value &&
    value.mimeType === "image/jpeg" &&
    "data" in value &&
    typeof value.data === "string"
  );
}

function parseAction(line: string): Action | null {
  let value: unknown;
  try {
    value = JSON.parse(line);
  } catch {
    return null;
  }
  if (typeof value !== "object" || value === null || !("t" in value)) return null;
  switch (value.t) {
    case "open":
      if ("requestId" in value && typeof value.requestId === "string") {
        return { t: "open", requestId: value.requestId };
      }
      break;
    case "prompt":
      if (
        "text" in value &&
        typeof value.text === "string" &&
        "deliverAs" in value &&
        (value.deliverAs === "steer" || value.deliverAs === "followUp")
      ) {
        return {
          t: "prompt",
          text: value.text,
          deliverAs: value.deliverAs,
          ...("requestId" in value && typeof value.requestId === "string"
            ? { requestId: value.requestId }
            : {}),
          ...("images" in value && Array.isArray(value.images) && value.images.every(isImage)
            ? { images: value.images }
            : {}),
        };
      }
      break;
    case "abort":
      return { t: "abort" };
    case "configure":
      return {
        t: "configure",
        ...("model" in value && typeof value.model === "string" ? { model: value.model } : {}),
        ...("thinking" in value && isThinkingLevel(value.thinking)
          ? { thinking: value.thinking }
          : {}),
      };
    case "answer":
      if (
        "questionId" in value &&
        typeof value.questionId === "string" &&
        "value" in value &&
        isAnswer(value.value)
      ) {
        return { t: "answer", questionId: value.questionId, value: value.value };
      }
      break;
    case "pair_result":
      if (
        "requestId" in value &&
        typeof value.requestId === "string" &&
        "qr" in value &&
        typeof value.qr === "string" &&
        /^[ █▀▄\n]+$/.test(value.qr) &&
        "payload" in value
      ) {
        const payload = parsePairingPayload(value.payload);
        if (payload) return { t: "pair_result", requestId: value.requestId, qr: value.qr, payload };
      }
      break;
  }
  return null;
}

export function createLink(
  path = join(homedir(), ".local", "state", "cellpi", "broker.sock"),
  start: (stateDir: string) => void = startBroker,
) {
  let started = false;
  let socket: Socket | undefined;
  let retry: ReturnType<typeof setTimeout> | undefined;
  let register: (() => void) | undefined;
  let onAction: ((message: Action) => void) | undefined;
  let connected = false;

  function open() {
    const conn = connect(path);
    socket = conn;
    const lines = createInterface({ input: conn, crlfDelay: Infinity });
    conn.on("error", (error: NodeJS.ErrnoException) => {
      // Nobody is listening: no socket file, or a stale one.
      if (socket === conn && !started && /^(ENOENT|ECONNREFUSED)$/.test(error.code ?? "")) {
        started = true;
        start(dirname(path));
      }
      conn.destroy();
    });
    lines.on("error", () => conn.destroy());
    conn.on("connect", () => {
      if (socket !== conn) return;
      connected = true;
      started = false;
      register?.();
    });
    lines.on("line", (line) => {
      const message = parseAction(line);
      if (socket === conn && message) onAction?.(message);
    });
    conn.once("close", () => {
      lines.close();
      if (socket !== conn) return;
      socket = undefined;
      connected = false;
      retry = setTimeout(open, 5_000).unref();
    });
  }

  return {
    path,
    get connected() {
      return connected;
    },
    start(onConnect: () => void) {
      if (register) return;
      register = onConnect;
      open();
    },
    close() {
      clearTimeout(retry);
      const conn = socket;
      socket = undefined;
      register = undefined;
      connected = false;
      conn?.destroy();
    },
    onMessage(handler: (message: Action) => void) {
      onAction = handler;
    },
    send(message: ExtToBroker) {
      if (connected && socket?.writable) socket.write(JSON.stringify(message) + "\n");
    },
  };
}
