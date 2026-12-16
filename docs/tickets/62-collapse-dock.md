# 62 — Collapse and reopen the question dock

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** 28, 56

## Goal

Minimize the dock to browse sessions and reopen the same pending question.

## Read first

- `docs/design.md` — focus on App screens.
- QuestionDock, AnswerSheet and SessionsScreen.

## Scope

Make the handle an actual accessible control with a labelled tap alternative to any drag. Limit collapse to Sessions, not chat. If the contract changes, update the design before implementation.

## Done when

- [ ] Collapsed state shows the pending count and frees list space. Preserve active identity and in-progress fields. Handle removal while collapsed and hide when empty.
- [ ] Widget test collapse, scroll the list, reorder pending questions, reopen and check selection and input. Cover keyboard dismissal and last-question closure.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
