# 34 — Report prompt delivery without losing text

- **Status:** done
- **Size:** L
- **Minimum model:** Astra / Opus
- **Blocked by:** 26

## Goal

Tell users whether Pi accepted a prompt, rejected it or could not confirm delivery.

## Read first

- `docs/design.md` — focus on Extension ↔ broker protocol; Broker ↔ app protocol; App screens.
- Composer, CellPiStore, CellPiTask, BrokerConnector, app server, Registry and extension prompt dispatch.

## Scope

Specify request IDs, acknowledgement boundary, compatibility and expiry in the design first. Acceptance is not run completion. No durable queue, automatic resend or exactly-once claim. If the contract changes, update the design before implementation.

## Done when

- [x] Correlate replies to the originating request and phone. Distinguish known rejection from a lost reply. Preserve recoverable text without overwriting newer edits. A second tap cannot duplicate an in-flight submission.
- [x] Test idle and busy dispatch, slash rejection, absent service, closed socket, unknown session, timeout after dispatch, late replies and reconnect. Verify one dispatch per explicit send across the real broker and a Flutter submission test.
- [x] Pass `vp check` and `vp test` at the repository root; `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

Pi's `pi.sendUserMessage()` returns `void`, so the user chose the weaker contract (design: Prompt delivery): `accepted` means the extension handed the text to Pi, not that Pi ran it. Covered by the real-broker test (one dispatch, accepted, rejected, timeout, late reply, unknown session, closed extension socket), the extension test in a real Pi session, `prompt_delivery_test.dart` (submission, edits while sending, rejection, lost reply, reconnect, leaving the chat) and the two-host task test. An absent service looks like a lost reply. `scripts/verify.sh` passed.
