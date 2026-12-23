# 59 — Balance generic confirmation choices

- **Status:** done
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Make Yes and No equally reachable without a misleading third equivalent action.

## Read first

- `docs/design.md` — focus on Questions; App screens.
- QuestionPanel confirmation controls and extension confirmation decoding.

## Scope

Confirm that No and Cancel both resolve false for confirmation dialogs. Remove the redundant action only there. Preserve cancellation for other question kinds. If the contract changes, update the design before implementation.

## Done when

- [x] Use balanced emphasis, readable labels and distinct accessible targets. Disabled or view-only questions cannot submit.
- [x] Widget test Yes and No each send exactly one correct boolean, disconnected controls send nothing and select/input cancellation still sends the existing cancel value.
- [x] Pass `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

The extension maps both `false` and legacy Cancel (`null`) to false for confirmation. The phone now shows equal Yes/No buttons without a third action. The widget test covers both values, disabled controls, and Cancel on select and input. Analysis and all 85 tests passed.
