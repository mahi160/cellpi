# 54 — Make session rows easier to scan

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** 53

## Goal

Distinguish project, workspace, time, status and preview at a glance.

## Read first

- `docs/design.md` — focus on App screens; Theme.
- SessionCard, session status labels, workspace rows.

## Scope

Keep the quiet Dock list, grouping and newest-first order. Do not add filters, badges or a model line. If the contract changes, update the design before implementation.

## Done when

- [ ] Give project and state clear priority. Long tmux labels and previews cannot push time or status off-screen. The full row remains tappable and accessible.
- [ ] Widget test long similar names, No tmux, missing preview and all statuses at 320 and 412 logical pixels with normal and 200% text. Assert no overflow and correct tap target.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
