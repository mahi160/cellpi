# 30 — Preserve questionnaire progress

- **Status:** ready-for-agent
- **Size:** M
- **Minimum model:** Terra / Sonnet
- **Blocked by:** 28, 29

## Goal

Continue a partially completed questionnaire from either the dock or chat.

## Read first

- `docs/design.md` — focus on Questions; App screens.
- QuestionPanel, QuestionDock, ChatScreen, FluorineStore.

## Scope

Keep one in-memory draft per session/question pair, not two widget-owned copies. No disk persistence or wire changes. If the contract changes, update the design before implementation.

## Done when

- [ ] Preserve completed steps, current choice and custom text on navigation. Drop drafts on authoritative closure, session removal or pairing reset. Never apply a draft to different items.
- [ ] Widget test: complete step one, type Other on step two, switch questions, open chat and return. Verify the final answer payload and cleanup after closure.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
