# 67 — Add stable broker identity to pairing QR codes

- **Status:** done
- **Size:** M
- **Minimum model:** Terra / Sonnet
- **Blocked by:** None

## Goal

Recognize the same broker after reconnect and key rotation without relying on IP addresses or display names.

## Read first

- `docs/design.md` — Constants, Host setup and pairing.
- `packages/broker/src/pairing.ts`, `packages/protocol`, and the mobile pairing payload parser.

## Done when

- [x] Persist the private host ID file and include the UUID and suggested name in the v1 QR. The UUID is stable across restarts and rotations; the key still rotates and old connections still close.
- [x] Validate new fields and retain legacy QR decoding in Android. Verify updated QR codes still pair with the existing app baseline.
- [x] Pass `vp check` and `vp test` at root; `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

The baseline Android decoder accepted a payload emitted by the updated broker and preserved the key, port and hosts. The real-socket integration test still verifies that re-pairing disconnects old connections. `vp test` passed 45 tests; Flutter passed 67.
