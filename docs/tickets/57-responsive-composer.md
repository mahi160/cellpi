# 57 — Fit the composer and command suggestions to available space

- **Status:** ready-for-agent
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

- [ ] Keep input and actions reachable with keyboard open. Suggestions scroll within remaining space and yield when none remains. Busy explanations remain readable.
- [ ] Widget test narrow landscape, multiline input, many commands, long descriptions, a working session and large text. Selecting a suggestion fills but never sends.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
