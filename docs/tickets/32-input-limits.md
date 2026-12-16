# 32 — Validate prompt and answer limits consistently

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Explain an over-limit prompt or text answer before the user sends it.

## Read first

- `docs/design.md` — focus on Broker ↔ app protocol; Questions.
- Composer, QuestionPanel, parseAppMessage.

## Scope

Match the broker’s 20,000 UTF-16 code-unit text bound, including questionnaire text. Keep broker validation authoritative. No protocol expansion. If the contract changes, update the design before implementation.

## Done when

- [ ] Document counting and trimming rules first. Display a reason and retain editable input when invalid. Apply the same rule to keyboard submit and buttons.
- [ ] Test at the limit and one unit over in TS and Dart, including a multi-unit emoji. Verify no invalid send and successful correction.
- [ ] Pass `vp check` and `vp test` at the repository root; `flutter analyze` and `flutter test` in `apps/mobile`.
