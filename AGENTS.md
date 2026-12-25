# AGENTS.md — cellpi

cellpi: an Android app plus a pi extension and a broker for watching and nudging pi sessions from the phone.

- **Design:** `docs/design.md` is the single source of truth for architecture, constants and decisions; `docs/protocol.md` for the messages. Read them before changing behaviour.
- **Blocked or the design is wrong:** stop and report what you found.

## Rules

- Before using any library API, flag or config key, read its installed source, its docs, or `--help`.
- Protocol shapes come from `docs/protocol.md`. Change the docs first, then the code, in the same change.
- Fix code to make tests pass. Tests change only when the design changed.
- Comments: one line, only for a non-obvious why.
- Commit only when the user asks.

## Commands

- JS workspace (root): `vp install`, `vp check`, `vp test`, `vp run <task>`. `vp --help` lists the rest.
- Flutter (`apps/mobile`): `flutter pub get`, `flutter analyze`, `flutter test`, `flutter build apk --release`.
- Packaged install: `scripts/test-install.sh`.
