# 72 — Rebrand the app and pairing command to CellPi

- **Status:** blocked
- **Size:** M
- **Minimum model:** Terra / Sonnet
- **Blocked by:** 71

## Goal

Ship the name CellPi and a new logo without making users reinstall or re-pair.

## Read first

- `docs/design.md` — App screens, Host setup and pairing, App updates.
- Android manifest and launcher assets, Pair screen, extension command handler and release workflow.

## Done when

- [x] Show CellPi in the launcher and app, with a new launcher icon and in-app mark. Keep application ID, signing identity, update asset and service/internal paths.
- [x] Show `/cellpi pair` as the primary Pi command. `/fluorine pair` stays an alias; neither is listed or run from the phone.
- [ ] Pass `vp check` and `vp test` at root; `flutter analyze`, `flutter test`, and `flutter build apk --release` in `apps/mobile`. Verify the built manifest and icon assets.

## Notes

`vp check`, `vp test` (43 tests), `flutter analyze`, and `flutter test` (78 tests) passed. The release manifest intermediate contains `dev.fluorine.fluorine`, the CellPi label, and the launcher drawable reference; the new vector was compiled. `flutter build apk --release` timed out without producing an APK. Gradle's `:app:validateSigningRelease` confirmed `Keystore file not set for signing config release`; `apps/mobile/android/key.properties` is absent locally. Verify the final APK using the existing production signing configuration. Do not substitute a new key.

A clean debug build was installed and launched on the phone. APK badging confirmed the existing application ID, the CellPi label, and the new launcher drawable. This does not verify the production-signed release.
