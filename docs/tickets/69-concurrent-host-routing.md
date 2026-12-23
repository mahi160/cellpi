# 69 — Connect to all hosts and route by host

- **Status:** done
- **Size:** L
- **Minimum model:** Astra / Opus
- **Blocked by:** 68, 50

## Goal

Run one connector per saved host and carry its identity through state, chat, outgoing actions and notifications.

## Read first

- `docs/design.md` — Concurrent connections and routing, Notifications, chat subscriptions.
- Mobile connector/task, store, notification handlers, chat/dock actions, and tickets 35–38 and 50.

## Done when

- [x] Each host reconnects and reconciles its directory and questions independently. Removed/replaced connectors cannot publish stale state. The visible chat alone receives a live subscription.
- [x] Test two hosts with identical session/question IDs: prompts, stops, history, drafts, answers, tap navigation, quick answers and alert cancellation stay on the originating host. Offline actions never fall through to another host.
- [x] Re-pair, removal and loss of one host do not reset the other. Pass `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

The current notification identity design is not safe to carry over to concurrent hosts. Ticket 18 derives the Android notification ID from a session or question ID; `apps/mobile/lib/notifications/alerts.dart` implements this as a 31-bit hash and tags question alerts. The installed `flutter_local_notifications` 22.3.3 Android code keys tap PendingIntents by numeric ID and quick-answer PendingIntents by `id * 16 + actionIndex`, using `FLAG_UPDATE_CURRENT`. Host, revision, and notification tag in extras do not distinguish those PendingIntents. Simply hashing the host into the existing ID or adding a tag could still let a later alert replace an earlier alert's action payload.

Pre-upgrade alert payloads also contain only `sessionId` and optional `questionId`, so CellPi cannot establish which previous pairing revision created them. Do not route these alerts by assuming they belong to the migrated Mac.

Accepted design: clear pre-upgrade alerts during cutover and reject their unscoped callbacks. Allocate persisted, non-reused numeric IDs in the plugin's 28-bit quick-action request-code range, independently of broker IDs. Scope notification records and callbacks by local host, pairing revision, session and optional question. Verify ID allocation and stale callback rejection before enabling concurrent quick answers. Retire the legacy pairing slot only after the saved-host collection is stored and the UI and service read it. The notification allocation and cutover rules are now in `docs/design.md`. The Android plugin boundary tests exercise persisted IDs, migration retry, and cancellation across host, session and revision. The task/store integration test exercises concurrent routing and reconnection with two independent connector boundaries; the phone test remains in ticket 73. `flutter analyze` and all 78 Flutter tests passed.
