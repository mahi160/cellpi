# 38 — Reconcile stale question notifications

- **Status:** ready-for-agent
- **Size:** M
- **Minimum model:** Terra / Sonnet
- **Blocked by:** None (can start immediately)

## Goal

Remove notifications for questions that disappeared while the phone was offline or a session ended.

## Read first

- `docs/design.md` — focus on Notifications; Broker ↔ app protocol.
- FluorineTask, alert IDs and cancellation, Registry.disconnect, app server question replay.

## Scope

Document a reliable snapshot-complete boundary before relying on absence. Do not cancel all alerts on disconnect or assume replay is complete after a delay. If the contract changes, update the design before implementation.

## Done when

- [ ] Cancel only obsolete question alerts after authoritative removal or completed replay. Preserve live alerts, completion notifications and the stopped-service quick-answer behavior.
- [ ] Test disconnect with a pending question, offline closure, reconnect with one still pending, session removal and repeated snapshots. Verify exact cancellation IDs.
- [ ] Pass `vp check` and `vp test` at the repository root; `flutter analyze` and `flutter test` in `apps/mobile`.
