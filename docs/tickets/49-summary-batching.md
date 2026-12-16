# 49 — Coalesce streaming session summaries

- **Status:** ready-for-agent
- **Size:** M
- **Minimum model:** Terra / Sonnet
- **Blocked by:** None (can start immediately)

## Goal

Reduce full-directory traffic during streaming without delaying actionable state changes.

## Read first

- `docs/design.md` — focus on Session model; Broker ↔ app protocol.
- Registry events, app server broadcasts, notifier and broker socket tests.

## Scope

Document a maximum summary delay before coding. Coalesce item-driven directory updates only. Do not delay live items, registration, status, questions or completion. If the contract changes, update the design before implementation.

## Done when

- [ ] Flush the latest preview within the bound. Immediate events cannot be followed by stale summaries. Initial snapshots stay current and shutdown clears pending work.
- [ ] Use deterministic time and a socket test to compare broadcast counts for a burst, check the final preview and verify immediate questions, status, disconnect and teardown.
- [ ] Pass `vp check` and `vp test` at the repository root.
