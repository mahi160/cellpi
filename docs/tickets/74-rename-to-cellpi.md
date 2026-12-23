# 74 — Remove the old name everywhere

- **Status:** done
- **Size:** M
- **Blocked by:** None

## Goal

CellPi is the only name in the code, the docs, the machine paths and the GitHub repository.

## Scope

New Android application ID `dev.cellpi.app` and a repository rename, both chosen by the user. Keep the signing key. No compatibility with earlier builds and no migration code; move this Mac's existing state by hand.

## Done when

- [x] No tracked file or file name carries the old name.
- [x] Pass `vp check` and `vp test` at the root; `flutter analyze`, `flutter test` and a signed `flutter build apk --release` in `apps/mobile`.
- [x] The Mac broker runs under the new service and paths with the same pairing and host identity, and the phone pairs with it.
- [x] The GitHub repository is renamed and the remote points to it.

## Notes

`scripts/verify.sh` passed (43 JS tests, 90 Flutter tests) and a signed 0.1.1 APK built as `dev.cellpi.app`. The crypto labels changed, so `handshake.json` was recomputed from the design formula and `crypto.json` regenerated. The Mac moved to `~/.config/cellpi`, `~/.local/state/cellpi` and `dev.cellpi.broker` with pairing and host ID unchanged, and the Pi extension symlink is now `cellpi`. The signing key alias inside the keystore is unchanged, as is the local checkout folder name, which shows up in local APKs as a build path.

The signed 0.1.1 replaced the old app on the phone (A001, Android 16). After `/cellpi pair` the foreground service held a connection to the Mac broker and a prompt from the phone reached it.
