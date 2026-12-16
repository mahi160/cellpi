# 55 — Refresh visible session ages

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Keep relative timestamps accurate when no broker messages arrive.

## Read first

- `docs/design.md` — focus on App screens.
- SessionCard age formatting, SessionsScreen lifecycle.

## Scope

Use one low-frequency refresh shared by visible timestamps, not one timer per row. Do not touch broker ordering or reprocess chat histories. If the contract changes, update the design before implementation.

## Done when

- [ ] Refresh across minute, hour and day boundaries and on resume. Future clock skew never yields negative ages. Stop work when the screen is disposed.
- [ ] Advance test time across each boundary without changing session data. Verify multiple rows update, then remove the screen and check for lingering timers.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
