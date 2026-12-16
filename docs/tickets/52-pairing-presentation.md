# 52 — Separate pairing presentation from session lifecycle

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Keep terminal pairing behavior unchanged while separating QR rendering and sizing from runtime coordination.

## Read first

- `docs/design.md` — focus on Pairing and finding the Mac; Security notes.
- Extension pairing command handler, QR overlay and command tests.

## Scope

Extract the cohesive presentation logic only. Keep request ownership, timeout, command registration and session shutdown in their existing lifecycle. Do not log QR contents. If the contract changes, update the design before implementation.

## Done when

- [ ] The full QR and instructions appear only when they fit. A narrow or short terminal shows resize guidance, resizing restores the QR and any key dismisses it.
- [ ] Test synthetic QR output at exact fit, too narrow and too short, plus resize and dismissal. Retain command and pending-request behavior.
- [ ] Pass `vp check` and `vp test` at the repository root.
