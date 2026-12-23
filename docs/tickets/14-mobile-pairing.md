# 14 — mobile: pairing screen

- **Status:** done
- **Size:** S
- **Depends on:** 13

## Goal

First launch scans the QR from `/cellpi pair`, stores it securely, and starts the connection service.

## Read first

- `docs/design.md`: "Pairing and finding the Mac", "App screens"
- `mobile_scanner` README on pub.dev (camera permission setup on Android)
- `lib/protocol/models.dart` (`PairingPayload`), `lib/connection/service.dart`

## Do

1. Add `mobile_scanner` (exact version) and the camera permission.
2. `lib/screens/pair_screen.dart`: full-screen scanner with the hint "Run /cellpi pair in pi". On a barcode: parse JSON → `PairingPayload`, check `v == 1`, a base64 key that decodes to 32 bytes, a non-empty `h`, and the design's broker port `47821`. Invalid → snackbar "Not a cellpi code" and keep scanning. Valid → write it to `flutter_secure_storage` under `pairing`, start the service, replace the route with the sessions screen.
3. App start: if `pairing` exists → start the service and show sessions; else → pair screen.
4. Settings entry (the sessions screen app bar's overflow menu, wired in 16): "Re-pair" (deletes `pairing`, stops the service, opens the pair screen).

## Done when

- [x] `flutter analyze` passes.
- [x] A test validates CellPi QR data and rejects unrelated or incomplete data; `flutter build apk --debug` succeeds.

## Notes

With user approval, physical valid and invalid QR scans are on the ticket 19 checklist. Flutter tests passed and the Android debug APK built.
