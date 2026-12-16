# 36 — Open the question named by a notification

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** 29, 35

## Goal

Show the notified question instead of the first question in its session.

## Read first

- `docs/design.md` — focus on Notifications; App screens.
- AlertTarget, MainApp alert routing, ChatScreen.

## Scope

Keep quick answers in the background. Do not automatically answer or switch to another session. If the contract changes, update the design before implementation.

## Done when

- [ ] Carry both IDs through navigation. Wait for pending questions to load. If the target has closed, open the session with an explanation rather than presenting another question as the target.
- [ ] Test a tap for the second question before history arrives, a closed target and a completion alert without a question ID.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
