# 27 — Scope writing mode to question identity

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Let users defer only the question they chose to write past.

## Read first

- `docs/design.md` — focus on App screens.
- ChatScreen, QuestionPanel.

## Scope

Do not change question ordering or draft storage. If the contract changes, update the design before implementation.

## Done when

- [ ] Deferral survives updates to the same question. Back clears it. Closing the deferred question or switching to another shows the appropriate panel.
- [ ] Widget test: defer A, close A remotely, then receive B. B appears without another tap, including when both updates arrive before a frame.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
