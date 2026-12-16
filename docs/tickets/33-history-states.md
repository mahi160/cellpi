# 33 — Make chat history loading and retry explicit

- **Status:** ready-for-agent
- **Size:** M
- **Minimum model:** Terra / Sonnet
- **Blocked by:** None (can start immediately)

## Goal

Distinguish loading, loaded-empty, loaded, failed and ended chats, with Retry on failure.

## Read first

- `docs/design.md` — focus on Broker ↔ app protocol; App screens.
- ChatScreen, FluorineStore, app server open handling, Registry.requestHistory.

## Scope

Document how open results are correlated before changing the wire. Keep prompt acknowledgements out of scope. If the contract changes, update the design before implementation.

## Done when

- [ ] Do not treat “open sent” as loaded. Retry works on the same connection. Ignore stale responses after reconnect or removal. A missing session before the first directory snapshot is not yet ended.
- [ ] Test a timed-out open followed by successful retry and live items. Cover empty success, session removal and late results in broker and Flutter tests.
- [ ] Pass `vp check` and `vp test` at the repository root; `flutter analyze` and `flutter test` in `apps/mobile`.
