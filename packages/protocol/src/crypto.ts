import { Buffer } from "node:buffer";
import { createHmac } from "node:crypto";
import { TextDecoder } from "node:util";
import nacl from "tweetnacl";
import type { Envelope } from "./types.ts";

const { secretbox } = nacl;
const decoder = new TextDecoder("utf-8", { fatal: true });

export function seal(key: Uint8Array, envelope: Envelope): string {
  const nonce = nacl.randomBytes(secretbox.nonceLength);
  const box = secretbox(Buffer.from(JSON.stringify(envelope), "utf8"), nonce, key);
  return Buffer.concat([nonce, box]).toString("base64");
}

export function open(key: Uint8Array, frame: string): { seq: number; msg: unknown } | null {
  if (key.length !== secretbox.keyLength) return null;

  const bytes = Buffer.from(frame, "base64");
  if (
    bytes.length < secretbox.nonceLength + secretbox.overheadLength ||
    bytes.toString("base64") !== frame
  ) {
    return null;
  }

  const nonce = bytes.subarray(0, secretbox.nonceLength);
  const plaintext = secretbox.open(bytes.subarray(secretbox.nonceLength), nonce, key);
  if (plaintext === null) return null;

  let envelope: unknown;
  try {
    envelope = JSON.parse(decoder.decode(plaintext));
  } catch {
    return null;
  }

  if (
    typeof envelope !== "object" ||
    envelope === null ||
    !("seq" in envelope) ||
    typeof envelope.seq !== "number" ||
    !Number.isSafeInteger(envelope.seq) ||
    !("msg" in envelope)
  ) {
    return null;
  }

  return { seq: envelope.seq, msg: envelope.msg };
}

/** `key` is a device key or a pairing code; the last two are as sent in the challenge. */
export function deriveHelloKey(key: Uint8Array, challenge: string, ephemeral: string): Uint8Array {
  return createHmac("sha256", key)
    .update("cellpi-v2/hello\0", "utf8")
    .update(challenge, "utf8")
    .update(ephemeral, "utf8")
    .digest();
}

/** A key pair for one connection, so that a key leaked later opens no recorded traffic. */
export function newEphemeral(secretKey?: Uint8Array) {
  const pair = secretKey ? nacl.box.keyPair.fromSecretKey(secretKey) : nacl.box.keyPair();
  return {
    publicKey: Buffer.from(pair.publicKey).toString("base64"),
    shared: (theirs: string): Uint8Array =>
      nacl.box.before(Buffer.from(theirs, "base64"), pair.secretKey),
  };
}

export function deriveTrafficKeys(helloKey: Uint8Array, helloFrame: string, shared: Uint8Array) {
  const nonce = Buffer.from(helloFrame, "base64").subarray(0, secretbox.nonceLength);
  const derive = (label: string): Uint8Array =>
    createHmac("sha256", helloKey).update(label, "utf8").update(nonce).update(shared).digest();
  return {
    appToBroker: derive("cellpi-v2/app-to-broker\0"),
    brokerToApp: derive("cellpi-v2/broker-to-app\0"),
  };
}

export function newKey(): Uint8Array {
  return nacl.randomBytes(secretbox.keyLength);
}

export function newChallenge(): string {
  return Buffer.from(nacl.randomBytes(16)).toString("base64");
}
