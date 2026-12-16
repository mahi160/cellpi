# 23 — Update the app from GitHub Releases

- **Status:** blocked
- **Size:** M
- **Depends on:** 22

## Goal

The phone notices a newer GitHub release and installs it in a couple of taps.

## Read first

- `docs/design.md`: App updates and Security notes

## Done when

- [ ] `scripts/release.sh X.Y.Z` pushes tag `vX.Y.Z`, and the `Release` workflow builds a signed release APK and publishes it with the asset `fluorine.apk`.
- [x] On launch, the Sessions screen offers a newer release. The menu can check manually and reports when the app is up to date or the check fails.
- [x] Updating downloads the APK with visible progress and opens Android's installer, asking for the install permission first when needed.
- [x] Version comparison and release parsing have unit tests.
- [x] `flutter analyze`, `flutter test`, and `flutter build apk --profile` pass.

## Notes

- Blocked: publishing needs the upload keystore in the four repository secrets named in `docs/design.md` (App updates). No release has been published, so the download and installer flow is unverified on the device.
