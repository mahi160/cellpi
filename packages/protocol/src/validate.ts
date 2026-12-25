import * as v from "valibot";
import type { AppToBroker, PairingPayload } from "./types.ts";

const id = v.pipe(v.string(), v.maxLength(128));
const text = v.pipe(v.string(), v.maxLength(20_000));
const images = v.pipe(
  v.array(
    v.object({
      mimeType: v.literal("image/jpeg"),
      data: v.pipe(v.string(), v.maxLength(1_500_000), v.base64()),
    }),
  ),
  v.minLength(1),
  v.maxLength(4),
);
// 32 bytes in base64: a key, a pairing code or a public key.
const key = v.pipe(v.string(), v.regex(/^[A-Za-z0-9+/]{43}=$/));
const answerValue = v.union([
  text,
  v.boolean(),
  v.array(v.object({ id, value: text, label: text })),
  v.null_(),
]);

const appMessage = v.variant("t", [
  v.object({
    t: v.literal("hello"),
    c: v.string(),
    e: key,
    client: v.pipe(v.string(), v.maxLength(64)),
    visibleChat: v.optional(v.literal(true)),
  }),
  v.object({ t: v.literal("enrol"), key, name: v.pipe(v.string(), v.maxLength(64)) }),
  v.object({ t: v.literal("open"), sessionId: id, requestId: v.optional(id) }),
  v.object({ t: v.literal("close") }),
  v.object({
    t: v.literal("prompt"),
    sessionId: id,
    text,
    deliverAs: v.optional(v.picklist(["steer", "followUp"])),
    requestId: v.optional(id),
    images: v.optional(images),
  }),
  v.object({ t: v.literal("abort"), sessionId: id }),
  v.object({ t: v.literal("new_session"), sessionId: id }),
  v.object({ t: v.literal("end_session"), sessionId: id }),
  v.object({
    t: v.literal("configure"),
    sessionId: id,
    model: v.optional(v.pipe(v.string(), v.maxLength(300))),
    thinking: v.optional(v.picklist(["off", "minimal", "low", "medium", "high", "xhigh", "max"])),
  }),
  v.object({ t: v.literal("answer"), sessionId: id, questionId: id, value: answerValue }),
  v.object({ t: v.literal("folders"), requestId: id, query: v.pipe(v.string(), v.maxLength(512)) }),
  v.object({
    t: v.literal("start"),
    requestId: id,
    path: v.pipe(v.string(), v.maxLength(4_096)),
    trust: v.optional(v.literal(true)),
  }),
]);

export const pairingHostIdPattern =
  /^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/;

const pairingPayload = v.object({
  v: v.literal(2),
  k: key,
  p: v.pipe(v.number(), v.integer(), v.minValue(1024), v.maxValue(65_535)),
  h: v.array(v.string()),
  id: v.pipe(v.string(), v.regex(pairingHostIdPattern)),
  name: v.pipe(v.string(), v.regex(/^[a-zA-Z0-9_.-]{1,64}$/)),
});

export function parseAppMessage(input: unknown): AppToBroker | null {
  const result = v.safeParse(appMessage, input);
  return result.success ? result.output : null;
}

export function parsePairingPayload(input: unknown): PairingPayload | null {
  const result = v.safeParse(pairingPayload, input);
  return result.success ? result.output : null;
}
