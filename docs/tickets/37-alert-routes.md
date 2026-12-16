# 37 — Avoid duplicate chat routes on notification taps

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** 35

## Goal

Repeated alerts for the visible chat leave one chat route and preserve reading position.

## Read first

- `docs/design.md` — focus on Notifications; App screens.
- MainApp navigator, SessionsScreen chat navigation, ChatScreen.

## Scope

Do not change normal back navigation or background quick actions. If the contract changes, update the design before implementation.

## Done when

- [ ] Reuse the active route for the same session, including rapid taps. A different session opens the correct chat. Preserve targeted-question behavior when present.
- [ ] Widget test: open a chat manually, tap its alert twice, press Back once and reach Sessions. Cover a different-session tap.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
