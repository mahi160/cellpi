# 44 — Remove the unused broker chat cache

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Keep live streaming and extension-provided history while removing the broker’s unused item buffer.

## Read first

- `docs/design.md` — focus on Chat items; Extension ↔ broker protocol.
- Registry item and history handling, app server integration tests.

## Scope

Remove only the write-only cache and its search and eviction logic. Keep the response limit, summary preview, questions and request ordering. If the contract changes, update the design before implementation.

## Done when

- [ ] Repeated item IDs still stream as replacements. Live previews update and opening a session still uses the extension snapshot, not previously observed items.
- [ ] Broker test: send repeated live items, request a different extension history and verify snapshot contents, the last-50 cap and subsequent live delivery.
- [ ] Pass `vp check` and `vp test` at the repository root.
