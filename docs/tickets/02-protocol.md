# 02 — protocol: types, validators, crypto, fixtures

- **Status:** done
- **Size:** M
- **Depends on:** 01

## Goal

`@cellpi/protocol` exports every message type from the design, a validator for app→broker messages, NaCl seal/open helpers, and a fixture set that the Dart app (ticket 12) tests against too.

## Read first

- `docs/design.md`: "Session model", "Chat items", "Questions", "Extension ↔ broker protocol", "Broker ↔ app protocol", "Theme", "Pairing and finding the Mac"
- `tweetnacl` README (`secretbox`, `randomBytes`), and `valibot` docs (https://valibot.dev)

## Do

1. Add dependencies `tweetnacl` and `valibot`, exact versions.
2. `src/types.ts`: TS types exactly as in the design: `SessionInfo`, `SessionSummary`, `Status`, `ChatItem`, `Question`, `QuestionnaireItem`, `AnswerValue`, `Theme`, `PairingPayload`; unions `ExtToBroker`, `BrokerToExt`, `AppToBroker`, `BrokerToApp` discriminated on `t`; `Envelope = { seq: number; msg: AppToBroker | BrokerToApp }`.
3. `src/validate.ts`: valibot schemas for `AppToBroker` (the only untrusted input) and `PairingPayload`. Export `parseAppMessage(x: unknown): AppToBroker | null`. Strings are length-capped: `text` ≤ 20 000, ids ≤ 128, `client` ≤ 64.
4. `src/crypto.ts`:
   - `seal(key: Uint8Array, envelope: Envelope): string` → base64(nonce ‖ box)
   - `open(key: Uint8Array, frame: string): { seq: number; msg: unknown } | null` → `null` on bad base64, short input, failed auth, bad JSON, or an invalid outer envelope. Leave message validation to the receiver.
   - `newKey(): Uint8Array`, `newChallenge(): string` (base64 of 16 random bytes)
   - base64 via `Buffer` on Node. The extension never imports this file.
5. `src/index.ts` re-exports types, validators and crypto.
6. `fixtures/` at the package root (plain JSON, consumed by Dart too):
   - `messages.json`: `{ "valid": [ ...one example of every AppToBroker and BrokerToApp message... ], "invalid": [ ...app messages that must be rejected: missing t, unknown t, wrong field type, over-long text... ] }`
   - `crypto.json`: `{ "key": "<base64>", "frames": [ { "envelope": {...}, "frame": "<sealed base64>" } ] }` with 3 frames. Generate it once with a script `scripts/make-crypto-fixture.ts` (kept in the repo) and commit the output.
7. Tests (`src/*.test.ts`):
   - seal → open round trip
   - a flipped byte in the frame → `null`; a wrong key → `null`; garbage input → `null`
   - every `crypto.json` frame opens to its envelope
   - every `valid` app message parses; every `invalid` one returns `null`

## Done when

- [x] `vp check` and `vp test` pass.
- [x] `fixtures/messages.json` contains at least one example of every broker ↔ app message type.
- [x] Nothing in `src/types.ts` differs from `docs/design.md`.
