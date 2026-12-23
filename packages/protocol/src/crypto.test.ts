import { Buffer } from "node:buffer";
import {
  type Envelope,
  deriveHelloKey,
  deriveTrafficKeys,
  newChallenge,
  newKey,
  open,
  seal,
} from "@cellpi/protocol";
import nacl from "tweetnacl";
import { expect, test } from "vite-plus/test";
import dartFixture from "../fixtures/crypto-from-dart.json" with { type: "json" };
import fixture from "../fixtures/crypto.json" with { type: "json" };
import handshake from "../fixtures/handshake.json" with { type: "json" };

test("derives the hello key and separate traffic keys from the shared vector", () => {
  const helloKey = deriveHelloKey(Buffer.from(handshake.pairingKey, "base64"), handshake.challenge);
  expect(Buffer.from(helloKey).toString("base64")).toBe(handshake.helloKey);
  expect(open(helloKey, handshake.helloFrame)).toMatchObject({
    seq: 1,
    msg: { t: "hello", c: handshake.challenge },
  });
  const keys = deriveTrafficKeys(helloKey, handshake.helloFrame);
  expect(Buffer.from(keys.appToBroker).toString("base64")).toBe(handshake.appToBroker);
  expect(Buffer.from(keys.brokerToApp).toString("base64")).toBe(handshake.brokerToApp);
});

test("a fresh hello nonce rejects old broker replies even with the same challenge", () => {
  const helloKey = deriveHelloKey(Buffer.from(handshake.pairingKey, "base64"), handshake.challenge);
  const previous = deriveTrafficKeys(helloKey, handshake.helloFrame);
  const reply = seal(previous.brokerToApp, { seq: 1, msg: { t: "sessions", sessions: [] } });
  const newHello = seal(helloKey, {
    seq: 1,
    msg: { t: "hello", c: handshake.challenge, client: "cellpi-android/fixture" },
  });
  const current = deriveTrafficKeys(helloKey, newHello);
  expect(open(current.brokerToApp, reply)).toBeNull();
  expect(open(previous.appToBroker, reply)).toBeNull();
});

const envelope: Envelope = {
  seq: 1,
  msg: { t: "prompt", sessionId: "session-1", text: "Review the notes — धन्यवाद" },
};

test("seals and opens an envelope with a fresh nonce each time", () => {
  const key = newKey();
  const frame = seal(key, envelope);
  const nextFrame = seal(key, envelope);
  expect(nextFrame).not.toBe(frame);
  expect(open(key, frame)).toEqual(envelope);
  expect(open(key, nextFrame)).toEqual(envelope);
});

test("rejects tampered frames and the wrong key", () => {
  const key = newKey();
  const frame = seal(key, envelope);
  const bytes = Buffer.from(frame, "base64");
  bytes[bytes.length - 1] ^= 1;
  const wrongKey = key.slice();
  wrongKey[0] ^= 1;

  expect(open(key, bytes.toString("base64"))).toBeNull();
  expect(open(wrongKey, frame)).toBeNull();
  expect(open(new Uint8Array(31), frame)).toBeNull();
});

test("rejects garbage, short frames and non-canonical base64", () => {
  const key = newKey();
  const frame = seal(key, envelope);
  expect(open(key, "not a frame")).toBeNull();
  expect(open(key, "AA==")).toBeNull();
  expect(open(key, frame + "!")).toBeNull();
});

test("rejects malformed JSON and invalid envelope headers without validating the message", () => {
  const key = newKey();
  const encrypt = (json: string) => {
    const nonce = nacl.randomBytes(24);
    const box = nacl.secretbox(Buffer.from(json, "utf8"), nonce, key);
    return Buffer.concat([nonce, box]).toString("base64");
  };
  expect(open(key, encrypt("{"))).toBeNull();
  expect(open(key, encrypt('{"seq":1}'))).toBeNull();
  expect(open(key, encrypt('{"seq":"1","msg":null}'))).toBeNull();
  expect(open(key, encrypt('{"seq":1,"msg":null}'))).toEqual({ seq: 1, msg: null });
});

test("opens the committed cross-language fixture frames", () => {
  const key = Buffer.from(fixture.key, "base64");
  for (const { envelope, frame } of fixture.frames) {
    expect(open(key, frame)).toEqual(envelope);
  }
});

test("opens a frame sealed by the Dart app", () => {
  expect(open(Buffer.alloc(32), dartFixture.frame)).toEqual(dartFixture.envelope);
});

test("encodes a 16-byte challenge in base64", () => {
  const challenge = newChallenge();
  const bytes = Buffer.from(challenge, "base64");
  expect(bytes.length).toBe(16);
  expect(bytes.toString("base64")).toBe(challenge);
});
