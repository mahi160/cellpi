# 68 — Store and manage saved hosts

- **Status:** done
- **Size:** M
- **Minimum model:** Terra / Sonnet
- **Blocked by:** 67

## Goal

Migrate existing credentials and implement the saved-host collection and management operations. Expose the multi-host flow in ticket 71, after ticket 69 makes routing safe.

## Read first

- `docs/design.md` — Host setup and pairing.
- `apps/mobile/lib/connection/pairing_store.dart`, `apps/mobile/lib/screens/pair_screen.dart`, and tickets 35 and 39.

## Done when

- [x] Existing single-host credentials migrate idempotently; persistence failure never deletes the old record first.
- [x] Add, rename, re-pair and remove operate on stable local IDs. Duplicate scans, conflicting IDs, legacy adoption, and cancel follow the design without changing unrelated hosts.
- [x] Cover migration and mutation behavior without printing credentials. Pass `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

The collection store and migration are tested; the single-host UI stays on its existing record until ticket 69 wires the collection into startup and the service. The new collection is authoritative once written, even when empty. Ticket 69 must retire the legacy slot after the service and pairing UI stop using it.
