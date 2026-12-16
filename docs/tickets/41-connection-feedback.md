# 41 — Explain connection failures and recovery

- **Status:** ready-for-agent
- **Size:** M
- **Minimum model:** Terra / Sonnet
- **Blocked by:** None (can start immediately)

## Goal

Distinguish searching, retrying, intentionally stopped and actionable pairing problems.

## Read first

- `docs/design.md` — focus on Pairing and finding the Mac; App screens.
- BrokerConnector host race, FluorineTask, FluorineStore, SessionsScreen.

## Scope

Document connection states first. Do not infer a revoked key from one failed host, expose raw errors or change backoff. If the contract changes, update the design before implementation.

## Done when

- [ ] One losing host cannot override a successful race. Unknown failures give safe network and broker guidance. Intentional stop offers Connect. Success clears stale guidance.
- [ ] Test a failed candidate plus a winner, all unreachable, an ambiguous handshake failure, manual stop and recovery. Verify visible status and actions.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
