# 48 — Reuse the ordered session journal

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** 47

## Goal

Group and order sessions only when the session directory changes.

## Read first

- `docs/design.md` — focus on App screens; Session model.
- sessionJournal, SessionsScreen, Registry.list and journal tests.

## Scope

Keep newest-first workspace placement and existing support for unsorted journal inputs. Avoid redundant sorting when input is already ordered. Do not change tmux parsing. If the contract changes, update the design before implementation.

## Done when

- [ ] Reuse the journal across theme, download, question-only and local UI updates. Refresh on directory change or reset. Keep expansion identity and dock order stable.
- [ ] Test workspace membership changes, newest activity moving a group, ties and removal. Verify an unrelated rebuild does not recompute the journal.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
