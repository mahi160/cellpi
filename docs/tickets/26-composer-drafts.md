# 26 — Preserve composer drafts

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Keep unsent text and selection while a question replaces the composer.

## Read first

- `docs/design.md` — focus on App screens.
- ChatScreen, Composer.

## Scope

Keep the draft local to its chat route. Do not persist it to disk or change send semantics. If the contract changes, update the design before implementation.

## Done when

- [ ] Returning via “Write to pi instead” restores text and cursor. Switching back and forth does not duplicate text or send anything.
- [ ] Widget test: type a draft, inject a question, toggle twice, close the question remotely and verify the draft. Another session starts empty.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
