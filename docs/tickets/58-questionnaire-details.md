# 58 — Show questionnaire context and option descriptions

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** 31

## Goal

Understand the current step and trade-offs without returning to the terminal.

## Read first

- `docs/design.md` — focus on Questions; App screens.
- QuestionPanel, QuestionOption and questionnaire draft.

## Scope

Use descriptions already supplied. Do not change questionnaire payloads or repeat the first prompt as a permanent heading. If the contract changes, update the design before implementation.

## Done when

- [ ] Show one current prompt, progress and item label. Described or long choices wrap in selectable rows with clear selected state. Short choices still work.
- [ ] Widget test a two-step form with long descriptions, absent descriptions and Other. Verify Back restores selection and submission preserves original values and labels.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
