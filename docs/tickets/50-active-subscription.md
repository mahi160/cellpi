# 50 — Stream only the visible conversation

- **Status:** ready-for-agent
- **Size:** L
- **Minimum model:** Astra / Opus
- **Blocked by:** 33, 47

## Goal

Stop sending live chat items for conversations the user has left, while keeping global questions and notifications.

## Read first

- `docs/design.md` — focus on Broker ↔ app protocol; App screens; Notifications.
- App server peer subscriptions, Registry.requestHistory, mobile protocol, FluorineTask, FluorineStore and chat navigation.

## Scope

Design the subscription lifecycle, compatibility and stale-open handling first. Define visibility for covered routes, background UI, reconnect and no visible chat. No offline history feature. If the contract changes, update the design before implementation.

## Done when

- [ ] Scope ownership per phone. A late history result cannot reclaim a superseded subscription. Returning to a chat refreshes history without losing intervening items. Preserve global events with no chat open.
- [ ] Test rapid A→B→back with out-of-order history, pop before reply, two peers, reconnect and background/foreground. Assert item recipients and global event delivery in broker and Flutter tests.
- [ ] Pass `vp check` and `vp test` at the repository root; `flutter analyze` and `flutter test` in `apps/mobile`.
