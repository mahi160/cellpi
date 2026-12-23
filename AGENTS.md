# AGENTS.md — cellpi

cellpi: an Android app plus a pi extension and a Mac broker for watching and nudging pi sessions from the phone.

- **Design:** `docs/design.md` is the single source of truth for architecture, protocol, constants and decisions. Read it before any ticket.
- **Work:** tickets live in `docs/tickets/`; `00-overview.md` has the order and dependencies. Do one ticket at a time, and only what it asks.
- **Ticket done:** every "Done when" item is checked, the listed commands pass, the ticket's `Status` is `done`, and its box in `00-overview.md` is ticked.
- **Blocked or the design is wrong:** stop, write what you found under a `## Notes` heading in the ticket, set `Status: blocked`, and report back.

## Rules

- Before using any library API, flag or config key, read its installed source, its docs, or `--help`. When the ticket names a version, pin that exact version.
- Protocol shapes come from `docs/design.md`. Change the design doc first, then the code, in the same ticket.
- Fix code to make tests pass. Tests change only when the design changed.
- Comments: one line, only for a non-obvious why.
- Commit only when the user asks.

## Commands

- JS workspace (root): `vp install`, `vp check`, `vp test`, `vp run <task>`. `vp --help` lists the rest.
- Flutter (`apps/mobile`): `flutter pub get`, `flutter analyze`, `flutter test`, `flutter build apk --release`.
