# 58 — Show questionnaire context and option descriptions

- **Status:** done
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

- [x] Show one current prompt, progress and item label. Described or long choices wrap in selectable rows with clear selected state. Short choices still work.
- [x] Widget test a two-step form with long descriptions, absent descriptions and Other. Verify Back restores selection and submission preserves original values and labels.
- [x] Pass `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

The shared question panel shows one current prompt and uses wrapping radio rows for described or wide choices. Compact choices remain chips. The two-step widget test verifies descriptions, a long choice without a description, Back, Other, and the original submitted values and labels. Analysis and all 84 Flutter tests passed.
