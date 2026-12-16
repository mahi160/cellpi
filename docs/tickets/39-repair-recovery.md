# 39 — Make re-pairing recoverable

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** 35

## Goal

Let a user cancel re-pairing without needlessly losing a working connection.

## Read first

- `docs/design.md` — focus on Pairing and finding the Mac; Security notes.
- SessionsScreen re-pair action, PairScreen, pairing storage and service lifecycle.

## Scope

Explain that issuing a new Mac pairing code can revoke the old key. Never promise rollback of Mac-side rotation or retain extra key copies. If the contract changes, update the design before implementation.

## Done when

- [ ] Confirm before disruption. Keep the original saved payload until a valid replacement is accepted. Cancellation restores the prior usable state. On success restart against the new pairing and clear old session data.
- [ ] Test cancel before scanning, invalid QR, failed save and successful replacement. Verify no stale session data appears under the new pairing.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
