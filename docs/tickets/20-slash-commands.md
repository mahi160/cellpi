# 20 — Run Pi slash commands from chat

- **Status:** done
- **Size:** L
- **Depends on:** 04, 08, 09, 10, 12, 17

## Goal

Discover and run commands from the phone without turning chat into a terminal.

## Read first

- `docs/design.md`: "Slash commands", both protocol tables, and "App screens" (Chat)
- The pinned Pi extension docs: `pi.getCommands()` and `pi.sendUserMessage()`
- `packages/extension/src/index.ts`, `packages/broker/src/registry.ts`, `apps/mobile/lib/screens/chat_screen.dart`, and `apps/mobile/lib/widgets/composer.dart`

## Do

1. Add the command list to `history` on both protocol hops. Update the broker's extension-message validation and history routing, the Dart decoder and chat state, and the shared fixtures.
2. Build the list from the current Pi session when the chat opens. Keep command dispatch on the existing `prompt` route. Check the live command list and Pi's busy state at dispatch time; keep `/cellpi` local-only.
3. Add command-name autocomplete to the composer. Selection fills the editor; only Send executes. Disable sending matched commands while Pi is working or waiting for a dialog visible to CellPi.

## Done when

- [x] History carries only the selected session's command names, descriptions, and sources; reopening after reconnect refreshes the list.
- [x] An idle extension command runs with its arguments, and prompt templates and skills expand. `/cellpi` is neither listed nor executable from the phone.
- [x] A matched command sent against stale idle state produces a chat notice, not a queued prompt. Unknown slash-prefixed text and normal steer/follow-up behavior are unchanged.
- [x] Typing `/` shows suggestions; selecting one does not send it. The composer explains why a matched command cannot be sent when busy.
- [x] `vp check`, `vp test`, `flutter analyze`, and `flutter test` pass.

The physical phone smoke test is on ticket 19's checklist.

## Notes

Pi 1.7.0 shortcut dialogs bypass the shared UI context and dialog lifecycle events. Command blocking covers observable dialogs only. The device smoke test is pending.
