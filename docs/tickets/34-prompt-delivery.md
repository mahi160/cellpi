# 34 — Report prompt delivery without losing text

- **Status:** blocked
- **Size:** L
- **Minimum model:** Astra / Opus
- **Blocked by:** 26

## Goal

Tell users whether Pi accepted a prompt, rejected it or could not confirm delivery.

## Read first

- `docs/design.md` — focus on Extension ↔ broker protocol; Broker ↔ app protocol; App screens.
- Composer, FluorineStore, FluorineTask, BrokerConnector, app server, Registry and extension prompt dispatch.

## Scope

Specify request IDs, acknowledgement boundary, compatibility and expiry in the design first. Acceptance is not run completion. No durable queue, automatic resend or exactly-once claim. If the contract changes, update the design before implementation.

## Done when

- [ ] Correlate replies to the originating request and phone. Distinguish known rejection from a lost reply. Preserve recoverable text without overwriting newer edits. A second tap cannot duplicate an in-flight submission.
- [ ] Test idle and busy dispatch, slash rejection, absent service, closed socket, unknown session, timeout after dispatch, late replies and reconnect. Verify one dispatch per explicit send across the real broker and a Flutter submission test.
- [ ] Pass `vp check` and `vp test` at the repository root; `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

Pi 1.10.0's public `pi.sendUserMessage()` returns `void`. Its runtime starts an asynchronous submission and reports errors through the extension error emitter, without a request ID or result callback. Returning from the public call does not confirm that Pi queued or started the prompt: input hooks, model/auth checks, and compaction can still prevent submission. The core `AgentSession.prompt()` has a `preflightResult` callback, but the extension API does not expose it. The input and run events do not carry a submission ID and cannot safely correlate both idle and busy submissions.

Do not clear a draft or report acceptance based on the `void` return. Unblock with a supported Pi API for per-submission preflight outcomes, or agree on a weaker contract that reports only handoff to the extension and keeps the draft. No production changes from this ticket were kept.
