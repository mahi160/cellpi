# 72 — Rebrand the app and pairing command to CellPi

- **Status:** done
- **Size:** M
- **Minimum model:** Terra / Sonnet
- **Blocked by:** 71

## Goal

Ship the name CellPi and a new logo without making users reinstall or re-pair.

## Read first

- `docs/design.md` — App screens, Host setup and pairing, App updates.
- Android manifest and launcher assets, Pair screen, extension command handler and release workflow.

## Done when

- [x] Show CellPi in the launcher and app, with a new launcher icon and in-app mark. Keep application ID, signing identity, update asset and service/internal paths (superseded by ticket 74).
- [x] Show `/cellpi pair` as the primary Pi command. The earlier command stays an alias (removed in ticket 74); neither is listed or run from the phone.
- [x] Pass `vp check` and `vp test` at root; `flutter analyze`, `flutter test`, and `flutter build apk --release` in `apps/mobile`. Verify the built manifest and icon assets.

## Notes

`vp check`, `vp test` (43 tests), `flutter analyze` and `flutter test` (90 tests) passed. `flutter build apk --release --build-name 0.1.1 --build-number 101` produced an APK signed with the same certificate as the published v0.1.0. Badging shows the application ID of that time, label CellPi, the new launcher drawable and no debuggable flag. The key came from `~/.config/cellpi/signing/`; `android/key.properties` existed only for that build.

Upgrade over an installed release is verified in ticket 73.
