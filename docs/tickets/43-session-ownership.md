# 43 — Route each session to one live runtime

- **Status:** ready-for-agent
- **Size:** M
- **Minimum model:** Terra / Sonnet
- **Blocked by:** None (can start immediately)

## Goal

Prevent duplicate rows and stale routing when two runtimes register the same session ID.

## Read first

- `docs/design.md` — focus on Session model; Extension ↔ broker protocol.
- Registry registration, routing and disconnect; extension socket server.

## Scope

Specify one owner per ID and replacement rules first. Preserve same-socket model re-registration and unrelated sessions. If the contract changes, update the design before implementation.

## Done when

- [ ] A newer registration owns routing. Retire old pending requests and questions. Late messages or disconnects from the displaced socket cannot remove or mutate its replacement.
- [ ] Integration test two sockets sharing an ID. Verify one row, prompt, abort, answer and history routing, old-socket disconnect and unchanged same-owner refresh.
- [ ] Pass `vp check` and `vp test` at the repository root.
