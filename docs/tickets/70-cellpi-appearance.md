# 70 — Replace Pi theme syncing with CellPi appearance

- **Status:** done
- **Size:** M
- **Minimum model:** Terra / Sonnet
- **Blocked by:** None

## Goal

Give the app a consistent palette that is independent of connected hosts.

## Read first

- `docs/design.md` — Appearance, Broker ↔ app protocol.
- Broker theme code and mobile theme, preferences and contrast tests.

## Done when

- [x] System is the default. Light and Dark overrides persist and do not change when a host connects or reconnects.
- [x] Remove broker theme reading/watching and mobile theme syncing/cache. Legacy broker frames do not interrupt pairing or connection.
- [x] Check contrast and semantic status labels in both variants. Pass `vp check` and `vp test` at root; `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

The connector authenticates a session snapshot, whether a legacy broker sends a theme frame first or the new broker sends sessions immediately. Upgrade Android first if upgrading a paired install. Local contrast, appearance persistence and the system setting are covered by tests. `vp test` passed 43 tests, and Flutter passed 77.
