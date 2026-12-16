# 40 — Recover from startup and camera failures

- **Status:** ready-for-agent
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

- [ ] Startup Retry runs one fresh attempt. Permission denial explains the settings step and permits retry on return. Scanner recovery never starts duplicate scans or saves twice.
- [ ] Widget test failure then success for bootstrap and camera retry. On Android deny camera permission, grant it in Settings, return and scan.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
