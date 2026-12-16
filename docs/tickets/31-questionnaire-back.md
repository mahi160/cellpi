# 31 — Revise previous questionnaire answers

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** 30

## Goal

Review and correct earlier answers before submission.

## Read first

- `docs/design.md` — focus on Questions; App screens.
- QuestionPanel and the question draft from 30.

## Scope

Do not add a separate review screen or change cancellation semantics. If the contract changes, update the design before implementation.

## Done when

- [ ] Back appears after step one, restores the prior choice or custom text and never submits. Editing replaces that step; the final payload has one answer per item in original order.
- [ ] Widget test: advance three steps, edit an earlier answer, return to the end and submit once. Check both option and custom answers.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
