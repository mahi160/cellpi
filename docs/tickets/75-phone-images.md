# 75 — Send screenshots from the phone

- **Status:** blocked
- **Size:** M
- **Blocked by:** A check on the phone

## Goal

Paste or pick a screenshot in a chat and send it to Pi.

## Scope

The contract is in the design under Prompt images. No new dependency.

## Done when

- [x] An image-only or captioned prompt reaches Pi as image blocks; older extensions and brokers are never sent images.
- [x] Pass `vp check` and `vp test` at the root; `flutter analyze` and `flutter test` in `apps/mobile`.
- [ ] The APK builds, and on the phone **Paste image**, **Choose image** and keyboard insertion each deliver a readable screenshot.

## Notes

`scripts/verify.sh` passed with the image paths covered in broker, extension and widget tests. The v0.2.2 release build compiled the Kotlin. This Mac no longer has the Android SDK command-line tools, so nothing was run on a device.
