# 61 — Return to the latest chat activity

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Know when new activity arrives below the viewport and return with one tap.

## Read first

- `docs/design.md` — focus on App screens; Chat items.
- ChatScreen scroll listener, live item updates and list layout.

## Scope

Preserve reading position when away from the bottom. No persisted unread counts or changes to notifications. If the contract changes, update the design before implementation.

## Done when

- [ ] Show a labelled jump action when away from the bottom and indicate unseen activity only for this chat. Clear at the bottom and keep following when already there.
- [ ] Widget test a long variable-height thread, streamed replacement, appended item, unrelated update and jump action. Verify the final item is visible after layout.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
