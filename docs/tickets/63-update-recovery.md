# 63 — Recover interrupted installs without downloading twice

- **Status:** blocked
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** 23

## Goal

Install an update after granting permission without fetching the same APK twice, and recover from a stalled transfer.

## Read first

- `docs/design.md` — focus on App updates; Security notes.
- Update check and installer, SessionsScreen progress and Android install channel.

## Scope

Check permission before downloading or reuse a verified complete download for that release. Keep installer confirmation and signing requirements. Do not change release publication. If the contract changes, update the design before implementation.

## Done when

- [ ] Bound connection and inactivity waits. Clean up incomplete files, allow retry, prevent overlapping transfers and isolate progress from session-list rebuilds.
- [ ] Test permission round trip with one download, interrupted transfer, timeout and successful retry. On Android verify the installer opens only for a complete APK.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

Ticket 23 is still blocked on verifying the production-signed release and Android installer path. The clean debug install cannot validate that update path. No implementation changes were made for this ticket.
