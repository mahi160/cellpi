# 57 — Fit the composer and command suggestions to available space

- **Status:** done
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Type multiline prompts and select slash commands without hiding Send or Stop.

## Read first

- `docs/design.md` — focus on App screens; Slash commands.
- Composer suggestions, delivery controls and ChatScreen layout.

## Scope

Remove guessed height offsets. Use parent constraints, preserve command matching and avoid changing delivery behavior. If the contract changes, update the design before implementation.

## Done when

- [x] Keep input and actions reachable with keyboard open. Suggestions scroll within remaining space and yield when none remains. Busy explanations remain readable.
- [x] Widget test narrow landscape, multiline input, many commands, long descriptions, a working session and large text. Selecting a suggestion fills but never sends.
- [x] Pass `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

The composer uses the resized chat body's constraints. It lays out the controls before allocating space to suggestions and uses an inline delivery menu in compact layouts. The landscape widget test covers 200% text, two keyboard heights, scrolling through 24 commands, selection without sending, the busy notice, multiline Steer and Stop. `flutter analyze` and all 83 Flutter tests passed.
