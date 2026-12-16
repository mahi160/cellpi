# 45 — Read one session without copying all histories

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Opening one conversation reads only that session’s items and questions.

## Read first

- `docs/design.md` — focus on Chat items; Questions.
- FluorineStore history and question getters, ChatScreen, SessionsScreen.

## Scope

Replace whole-map reads at every caller. Keep ordered, read-only results and existing notifications. No retention changes. If the contract changes, update the design before implementation.

## Done when

- [ ] Missing IDs return empty results. Updating an item preserves its position. Building one chat does not materialize unrelated histories; the dock still follows journal order.
- [ ] Store tests with two sessions cover replacement, read-only results, missing IDs and session removal. Check callers for remaining whole-store copies.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
