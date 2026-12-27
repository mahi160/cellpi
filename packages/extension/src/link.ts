import { connect, type Socket } from "node:net";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { createInterface } from "node:readline";
import type {
  AnswerValue,
  BrokerToExt,
  ExtToBroker,
  PairedDevice,
  PairingFailure,
  PairingPayload,
  PromptImage,
  ThinkingLevel,
} from "@cellpi/protocol";
import { startBroker } from "./start-broker.ts";

type Action = Extract<
  BrokerToExt,
  {
    t:
      | "open"
      | "prompt"
      | "abort"
      | "new_session"
      | "end_session"
      | "configure"
      | "answer"
      | "pair_result"
      | "paired"
      | "devices_result"
      | "revoke_result"
      | "pairing_error";
  }
>;

export const thinkingLevels = [
  "off",
  "minimal",
  "low",
  "medium",
  "high",
  "xhigh",
  "max",
] as const satisfies readonly ThinkingLevel[];

const pairingFailures: readonly unknown[] = [
  "permissions",
  "pairing_file",
  "no_address",
  "failed",
] satisfies PairingFailure[];

function isPairingFailure(value: unknown): value is PairingFailure {
  return pairingFailures.includes(value);
}

function isThinkingLevel(value: unknown): value is ThinkingLevel {
  return (thinkingLevels as readonly unknown[]).includes(value);
}

function parsePairingPayload(input: unknown): PairingPayload | null {
  if (
    typeof input !== "object" ||
    input === null ||
    !("v" in input) ||
    input.v !== 2 ||
    !("k" in input) ||
    typeof input.k !== "string" ||
    !("p" in input) ||
    typeof input.p !== "number" ||
    !Number.isInteger(input.p) ||
    !("h" in input) ||
    !Array.isArray(input.h) ||
    !input.h.every((host: unknown): host is string => typeof host === "string") ||
    !("id" in input) ||
    typeof input.id !== "string" ||
    !("name" in input) ||
    typeof input.name !== "string"
  ) {
    return null;
  }
  return {
    v: input.v,
    k: input.k,
    p: input.p,
    h: input.h,
    id: input.id,
    name: input.name,
  };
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

function isDevice(value: unknown): value is PairedDevice {
  return (
    typeof value === "object" &&
    value !== null &&
    "name" in value &&
    typeof value.name === "string" &&
    "addedAt" in value &&
    typeof value.addedAt === "string" &&
    "lastSeen" in value &&
    typeof value.lastSeen === "string"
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

type Rejection = Extract<ExtToBroker, { t: "prompt_result" }>;

function parseAction(line: string): Action | Rejection | null {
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
        if ("images" in value && !(Array.isArray(value.images) && value.images.every(isImage))) {
          return "requestId" in value && typeof value.requestId === "string"
            ? {
                t: "prompt_result",
                requestId: value.requestId,
                error: "Pi couldn't read the images; nothing was sent.",
              }
            : null;
        }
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
    case "new_session":
    case "end_session":
      return { t: value.t };
    case "configure":
      // Applying only the valid half would leave a choice nobody made.
      if (
        ("model" in value && typeof value.model !== "string") ||
        ("thinking" in value && !isThinkingLevel(value.thinking))
      ) {
        break;
      }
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
    case "paired":
      if ("name" in value && typeof value.name === "string") {
        return { t: "paired", name: value.name };
      }
      break;
    case "devices_result":
      if (
        "requestId" in value &&
        typeof value.requestId === "string" &&
        "devices" in value &&
        Array.isArray(value.devices) &&
        value.devices.every(isDevice)
      ) {
        return { t: "devices_result", requestId: value.requestId, devices: value.devices };
      }
      break;
    case "pairing_error":
      if ("requestId" in value && typeof value.requestId === "string" && "reason" in value) {
        const reason = isPairingFailure(value.reason) ? value.reason : "failed";
        return { t: "pairing_error", requestId: value.requestId, reason };
      }
      break;
    case "revoke_result":
      if (
        "requestId" in value &&
        typeof value.requestId === "string" &&
        "removed" in value &&
        Array.isArray(value.removed) &&
        value.removed.every((name: unknown): name is string => typeof name === "string")
      ) {
        return { t: "revoke_result", requestId: value.requestId, removed: value.removed };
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
  start: (stateDir: string, report: (problem: string) => void) => void = startBroker,
) {
  let startedAt = 0;
  let problem: string | undefined;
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
      const nobody = /^(ENOENT|ECONNREFUSED)$/.test(error.code ?? "");
      if (socket === conn && nobody && Date.now() - startedAt >= 60_000) {
        startedAt = Date.now();
        problem = undefined;
        start(dirname(path), (reason) => (problem = reason));
      }
      conn.destroy();
    });
    lines.on("error", () => conn.destroy());
    conn.on("connect", () => {
      if (socket !== conn) return;
      connected = true;
      startedAt = 0;
      problem = undefined;
      register?.();
    });
    lines.on("line", (line) => {
      const message = parseAction(line);
      try {
        if (socket !== conn || !message) return;
        if (message.t === "prompt_result") conn.write(JSON.stringify(message) + "\n");
        else onAction?.(message);
      } catch {
        // A throw in a socket callback would end pi.
      }
    });
    conn.once("close", () => {
      lines.close();
      if (socket !== conn) return;
      socket = undefined;
      connected = false;
      // A broker just started is usually listening within a second.
      retry = setTimeout(open, Date.now() - startedAt < 5_000 ? 250 : 5_000).unref();
    });
  }

  return {
    path,
    get connected() {
      return connected;
    },
    /** Why the last attempt to start a broker failed. */
    get problem() {
      return problem;
    },
    async ready(timeout: number) {
      const until = Date.now() + timeout;
      while (!connected && !problem && Date.now() < until) {
        await new Promise((done) => setTimeout(done, 100));
      }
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
      if (!connected || !socket?.writable) return;
      // A hung broker must not grow pi's memory; reconnecting sends everything again.
      if (socket.writableLength > 8 * 1024 * 1024) socket.destroy();
      else socket.write(JSON.stringify(message) + "\n");
    },
  };
}
