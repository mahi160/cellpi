# 51 — Bound extension history transformation

- **Status:** ready-for-agent
- **Size:** M
- **Minimum model:** Terra / Sonnet
- **Blocked by:** 44

## Goal

Open long sessions without building a full transformed history just to return 50 items.

## Read first

- `docs/design.md` — focus on Chat items; Extension ↔ broker protocol.
- entriesToItems, message and tool mapping, extension open handler and mapping tests.

## Scope

Bound transformed storage, not Pi’s own context construction. Do not simply take 50 raw entries: tool pairs, notices and empty messages change output count. If the contract changes, update the design before implementation.

## Done when

- [ ] Preserve output order, IDs, errors, tool start summaries and final tool status even across the window boundary. Avoid repeated full-history scans.
- [ ] Compare exact output against existing mapping semantics on mixed long fixtures. Record retained-item or allocation evidence for a long session and a tool spanning the cutoff.
- [ ] Pass `vp check` and `vp test` at the repository root.
