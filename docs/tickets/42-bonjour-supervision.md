# 42 — Supervise Bonjour advertising

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Recover advertising after an unexpected advertiser exit while keeping existing connections usable.

## Read first

- `docs/design.md` — focus on Pairing and finding the Mac.
- Broker startup, dns-sd process lifecycle and LaunchAgent ownership.

## Scope

Supervise only the advertiser. No changes to phone discovery or broker port. If the contract changes, update the design before implementation.

## Done when

- [ ] Handle spawn failure and later exit without double scheduling. Bound restart frequency, log failure without secrets and stop the child and pending restart on shutdown.
- [ ] Use controlled child lifecycle events and timers to test exit, repeated failure, recovery and shutdown. On macOS verify one advertisement and no duplicate child.
- [ ] Pass `vp check` and `vp test` at the repository root.
