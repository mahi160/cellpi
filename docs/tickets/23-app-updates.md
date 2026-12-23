# 23 — Update the app from GitHub Releases

- **Status:** blocked
- **Size:** M
- **Depends on:** 22

## Goal

The phone notices a newer GitHub release and installs it in a couple of taps.

## Read first

- `docs/design.md`: App updates and Security notes

## Done when

- [x] `scripts/release.sh X.Y.Z` pushes tag `vX.Y.Z`, and the `Release` workflow builds a signed release APK and publishes it with the asset `cellpi.apk`.
- [x] On launch, the Sessions screen offers a newer release. The menu can check manually and reports when the app is up to date or the check fails.
- [x] Updating downloads the APK with visible progress and opens Android's installer, asking for the install permission first when needed.
- [x] Version comparison and release parsing have unit tests.
- [x] `flutter analyze`, `flutter test`, and `flutter build apk --profile` pass.

## Notes

- v0.2.0 was published by `scripts/release.sh` and the `Release` workflow as `cellpi.apk` (`dev.cellpi.app`, code 200, signed with the upload key). Blocking: the in-app download and installer have not been run on the device.
