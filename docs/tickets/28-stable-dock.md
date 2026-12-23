# 28 — Stabilize dock question selection

- **Status:** done
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Keep the displayed question and its answer target stable as sessions reorder.

## Read first

- `docs/design.md` — focus on App screens.
- QuestionDock, SessionsScreen, sessionJournal.

## Scope

Track session and question together. Do not freeze the session list or change its sort order. If the contract changes, update the design before implementation.

## Done when

- [x] Start at the first pending question. Preserve selection across insertion and reordering. When it disappears select the next surviving position, clamped to the last, or hide the empty dock.
- [x] Widget test: select B, reorder and insert ahead of B, answer and assert both outgoing IDs. Cover removal, wraparound and identical question IDs in different sessions.
- [x] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
