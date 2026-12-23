import { parseAppMessage, parsePairingPayload } from "@fluorine/protocol";
import { expect, test } from "vite-plus/test";
import messages from "../fixtures/messages.json" with { type: "json" };

const appMessageTypes = new Set<string>(["hello", "open", "close", "prompt", "abort", "answer"]);

test("accepts every valid app message fixture unchanged", () => {
  const appMessages = messages.valid.filter(({ t }) => appMessageTypes.has(t));
  expect(new Set(appMessages.map(({ t }) => t))).toEqual(appMessageTypes);
  for (const message of appMessages) {
    expect(parseAppMessage(message)).toEqual(message);
  }
});

test("rejects malformed app message fixtures", () => {
  for (const message of messages.invalid) {
    expect(parseAppMessage(message)).toBeNull();
  }
});

test("accepts input at the ID and client limits", () => {
  const prompt = { t: "prompt", sessionId: "a".repeat(128), text: "hello" };
  const hello = { t: "hello", c: "AAECAwQFBgcICQoLDA0ODw==", client: "c".repeat(64) };
  expect(parseAppMessage(prompt)).toEqual(prompt);
  expect(parseAppMessage(hello)).toEqual(hello);
});

test("bounds every text field by UTF-16 units without trimming", () => {
  const cases = [
    { text: "x".repeat(20_000), valid: true },
    { text: "x".repeat(20_001), valid: false },
    { text: "x".repeat(19_998) + "😀", valid: true },
    { text: "x".repeat(19_999) + "😀", valid: false },
    { text: " ".repeat(20_001), valid: false },
  ];
  for (const { text, valid } of cases) {
    const answer = { t: "answer", sessionId: "s", questionId: "q" };
    const messages = [
      { t: "prompt", sessionId: "s", text },
      { ...answer, value: text },
      { ...answer, value: [{ id: "i", value: text, label: "Label" }] },
      { ...answer, value: [{ id: "i", value: "value", label: text }] },
    ];
    for (const message of messages) {
      expect(parseAppMessage(message)).toEqual(valid ? message : null);
    }
  }
});

test("validates pairing payloads", () => {
  const payload = {
    v: 1,
    k: "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
    p: 47821,
    h: ["fluorine.local"],
  };
  expect(parsePairingPayload(payload)).toEqual(payload);
  const identified = { ...payload, id: "b6f535e4-ce71-40b3-ae66-06b102aeeb28", name: "server" };
  expect(parsePairingPayload(identified)).toEqual(identified);
  expect(parsePairingPayload({ ...identified, id: "not-a-uuid" })).toBeNull();
  expect(parsePairingPayload({ ...identified, name: "" })).toBeNull();
  expect(parsePairingPayload({ ...payload, k: "AAAA" })).toBeNull();
  expect(parsePairingPayload({ ...payload, p: 47822 })).toBeNull();
});
