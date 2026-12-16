# 35 — Use current pairing state for notification navigation

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Open a notification immediately after first pairing without restarting the app.

## Read first

- `docs/design.md` — focus on Pairing and finding the Mac; Notifications.
- MainApp bootstrap and alert handling, PairScreen, SessionsScreen.

## Scope

Do not use the completed bootstrap result as permanent authorization. Leave the pairing payload unchanged. If the contract changes, update the design before implementation.

## Done when

- [ ] Cold start waits for initialization. Successful pairing allows navigation and clearing pairing prevents stale notification navigation. Temporary disconnection is not unpairing.
- [ ] Widget test: start unpaired, pair, tap an alert, reset pairing and tap again. Assert route changes, not just entrypoint type.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
