# 13 — mobile: connection service in a foreground task

- **Status:** done
- **Size:** L
- **Depends on:** 12

## Goal

While paired, a foreground service keeps one live, authenticated connection to the broker, even with the app in the background, and the UI isolate gets a live state store.

## Read first

- `docs/design.md`: "Broker ↔ app protocol" (handshake), "Pairing and finding the Mac" (host racing, backoff), "Constants"
- `flutter_foreground_task` on pub.dev: README, the example `main.dart`, `TaskHandler`, `initCommunicationPort`, `sendDataToMain` / `sendDataToTask`, Android manifest setup
- Android docs: foreground service type `remoteMessaging` (https://developer.android.com/develop/background-work/services/fgs/service-types)
- `lib/protocol/*` from ticket 12

## Do

1. Add `flutter_foreground_task` and `flutter_secure_storage` (exact versions).
2. Android manifest:
   - permissions `INTERNET`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_REMOTE_MESSAGING`, `POST_NOTIFICATIONS`, `WAKE_LOCK`
   - `android:usesCleartextTraffic="true"` on `<application>` (the transport is `ws://`; frames are NaCl-sealed)
   - the plugin's service with `android:foregroundServiceType="remoteMessaging"`
   - if `targetSdk` is 37 or higher, check the Android docs on the `ACCESS_LOCAL_NETWORK` permission and add or request it as they say
3. `lib/connection/task.dart`, a `TaskHandler` running in the service isolate:
   - Get the pairing payload: read it from `flutter_secure_storage` in the task isolate. If plugins don't work there, the UI sends it with `sendDataToTask` right after start and the task waits for it. Record which one worked in Notes.
   - **Race:** for every host, `WebSocket.connect("ws://$host:${p}/")` (dart:io) with a 3 s timeout, validate the `challenge`, derive that connection's hello key, and send sealed `hello` with `seq 1`. Derive both traffic keys from that hello frame. The first host to authenticate a sealed `theme` reply with its broker traffic key wins; close the others.
   - Track `seq` in both directions; on a mismatch or failed `open`, close and reconnect.
   - Backoff 1 s, 2 s, 5 s, then 10 s; reset after a successful handshake.
   - Forward each opened broker message to the UI as JSON via `sendDataToMain`. Accept `AppMessage` JSON from the UI via `onReceiveData` and send it sealed.
   - Keep the service notification text in sync with the state: "Connected · <host>" / "Connecting…" / "Not paired". Add a "Disconnect" button that stops the service.
   - Expose a `SendPort` via `IsolateNameServer.registerPortWithName(port, "cellpi.task")` that accepts `AppMessage` JSON, for ticket 18's notification actions.
4. `lib/state/store.dart`, a `ChangeNotifier` in the UI isolate: `connection` (state + host), `sessions`, `itemsBySession` (replace by id), `questionsBySession`, `theme`. It applies `BrokerMessage`s from the task and has methods `open(sessionId)`, `prompt(…)`, `abort(…)`, `answer(…)` that send `AppMessage`s to the task.
5. `lib/connection/service.dart`: `startService()` / `stopService()` wrappers, the notification permission request, and the battery-optimization exemption request (the plugin provides it).

## Done when

- [x] `flutter analyze` passes.
- [x] Real WebSocket tests verify `hello`, reconnect after a wrong key, and closure on a bad sequence number.
- [x] `flutter build apk --debug` succeeds.

## Notes

The service engine reads pairing from `flutter_secure_storage`; the plugin registers its background engine before `onStart`. The app targets SDK 36, so the SDK 37 local-network permission is not declared. The APK build passed; with user approval, on-device secure storage, LAN, Tailscale, and screen-off checks remain in ticket 19.
