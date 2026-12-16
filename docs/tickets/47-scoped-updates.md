# 47 — Rebuild only affected conversations

- **Status:** ready-for-agent
- **Size:** M
- **Minimum model:** Terra / Sonnet
- **Blocked by:** 45

## Goal

An item update in A does not rebuild chat B or the session browser merely because the item arrived.

## Read first

- `docs/design.md` — focus on App screens; Chat items.
- FluorineStore notifications, SessionsScreen, ChatScreen and MainApp theme listener.

## Scope

Use existing Flutter primitives. Separate directory, per-session and connection interests without adding another state framework or changing the protocol. If the contract changes, update the design before implementation.

## Done when

- [ ] Relevant session status, questions, theme and connection changes still reach their consumers. Removed chats and disposed routes release listeners. Preserve scroll-follow behavior.
- [ ] Instrument widget builds or listener counts for two sessions. Verify item-only isolation, question visibility, reconnect, reset and repeated route disposal.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
