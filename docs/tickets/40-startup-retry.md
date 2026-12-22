# 40 — Recover from startup and camera failures

- **Status:** blocked
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Retry failed startup or camera initialization without relaunching Fluorine.

## Read first

- `docs/design.md` — focus on Pairing and finding the Mac; App screens.
- MainApp bootstrap, PairScreen scanner and connection permissions.

## Scope

Use existing platform capabilities. No manual key entry or new dependency. If the contract changes, update the design before implementation.

## Done when

- [x] Startup Retry runs one fresh attempt. Permission denial explains the settings step and permits retry on return. Scanner recovery never starts duplicate scans or saves twice.
- [ ] Widget test failure then success for bootstrap and camera retry. On Android deny camera permission, grant it in Settings, return and scan.
- [x] Pass `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

- Implemented; `flutter analyze` is clean and `flutter test` passes, including failure-then-success tests for startup and the camera.
- Waiting on a person with the phone: deny camera permission, grant it in Settings, return and scan. Then tick the second item and set `Status: done`.
