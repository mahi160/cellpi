# 56 — Fit answer sheets above the keyboard

- **Status:** done
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Reach question content and actions in short windows and with the keyboard open.

## Read first

- `docs/design.md` — focus on App screens.
- AnswerSheet, QuestionDock, SessionsScreen and ChatScreen layout.

## Scope

Use actual remaining constraints rather than a percentage of the full display. Keep the existing sheet interaction; collapse is separate. If the contract changes, update the design before implementation.

## Done when

- [x] Both surfaces allow scrolling to every action without overflow. Focused inputs stay reachable with a keyboard, large text and the update banner present.
- [x] Widget test long input and questionnaire content in portrait and landscape with simulated keyboard insets and 200% text. Scroll to and activate the last action.
- [x] Pass `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

The dock and chat sheet use the space Flutter leaves above the keyboard and scroll independently. The inbox update and connection banners scroll with the session list so they cannot crowd out the dock. Widget tests reached and submitted both kinds of answers at 200% text in portrait and landscape; `flutter analyze` and all 82 Flutter tests passed.
