# 29 — Navigate multiple questions in chat

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** 28

## Goal

Reach every pending question in the current chat, even behind a terminal-only one.

## Read first

- `docs/design.md` — focus on App screens.
- ChatScreen, QuestionDock, QuestionPanel.

## Scope

Use the dock’s identity and navigation rules within this session. Do not navigate between sessions. If the contract changes, update the design before implementation.

## Done when

- [ ] Show an accurate position and labelled previous/next controls only for multiple questions. A view-only panel never offers an answer.
- [ ] Widget test: move from a view-only question to an answerable one, answer it, then remove the remaining question and verify the composer returns.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
