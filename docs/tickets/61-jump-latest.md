# 61 — Return to the latest chat activity

- **Status:** done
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

- [x] Show a labelled jump action when away from the bottom and indicate unseen activity only for this chat. Clear at the bottom and keep following when already there.
- [x] Widget test a long variable-height thread, streamed replacement, appended item, unrelated update and jump action. Verify the final item is visible after layout.
- [x] Pass `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

Jump to latest preserves the reading offset until pressed or the reader scrolls back. Matching chat activity marks the action; unrelated updates do not. Scroll metrics correct the final position as variable-height rows are laid out. Analysis and all 88 Flutter tests passed.

Fixed later: while a reply streamed, auto-follow's `jumpTo` cancelled the user's drag, so the chat could not be scrolled up. Following now waits while the list is scrolling, and Jump to latest stops a fling (`test/chat_scroll_test.dart`).
