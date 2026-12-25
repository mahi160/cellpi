import { Buffer } from "node:buffer";
import { writeFileSync } from "node:fs";
import { seal } from "../src/crypto.ts";
import type { Envelope } from "../src/types.ts";

const key = Buffer.alloc(32);
const envelopes: Envelope[] = [
  {
    seq: 1,
    msg: {
      t: "hello",
      c: "AAECAwQFBgcICQoLDA0ODw==",
      e: "j0DFrbaPJWJK5bIU6nZ6bslNgp09e14a0bpvPiE4KF8=",
      client: "cellpi-android/0.1.0",
    },
  },
  {
    seq: 2,
    msg: { t: "prompt", sessionId: "session-1", text: "Review the notes — धन्यवाद" },
  },
  {
    seq: 3,
    msg: {
      t: "notify",
      sessionId: "session-1",
      kind: "done",
      title: "π ✓",
      body: "example · Done",
    },
  },
];

const fixture = {
  key: key.toString("base64"),
  frames: envelopes.map((envelope) => ({ envelope, frame: seal(key, envelope) })),
};
writeFileSync(
  new URL("../fixtures/crypto.json", import.meta.url),
  JSON.stringify(fixture, null, 2) + "\n",
);
