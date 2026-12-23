# 18 — mobile: notifications with actions

- **Status:** done
- **Size:** M
- **Depends on:** 13 (and 17 for tap-to-open)

## Goal

The broker's `notify` messages become Android notifications, and short questions can be answered from the notification itself.

## Read first

- `docs/design.md`: "Notifications"
- `flutter_local_notifications` on pub.dev: Android setup, `AndroidNotificationAction`, `onDidReceiveNotificationResponse`, `onDidReceiveBackgroundNotificationResponse` (top-level, `@pragma('vm:entry-point')`), `getNotificationAppLaunchDetails`
- `lib/connection/task.dart` (the `cellpi.task` port)

## Do

1. Add `flutter_local_notifications` (exact version) with its Android setup.
2. Channels: `alerts` (high importance, sound) for `notify`; the foreground-service notification keeps its own low-importance channel.
3. In the task isolate, on `notify`: show a notification with a deterministic ID derived from the question ID or, for done/error/aborted, the session ID, so repeated notices replace each other. Payload = JSON `{ sessionId, questionId? }`.
   - `confirm` → actions "Yes", "No"
   - `select` with ≤ 3 options → one action per option
   - otherwise no actions
   - Actions use `showsUserInterface: false`.
4. Action handling, both foreground and background responses: look up `IsolateNameServer.lookupPortByName("cellpi.task")` and send the `answer` `AppMessage` JSON. When the port is missing (service stopped), send nothing and leave the notification visible so the user can tap it to open the chat.
5. Tap (not an action) → open the chat for `sessionId`. Handle the cold start with `getNotificationAppLaunchDetails`.
6. On `question_closed` → cancel that question's notification. On opening a chat → cancel that session's done/error notification.

## Done when

- [x] `flutter analyze`, `flutter test` (12 tests), and `flutter build apk --debug` pass.

## Notes

The on-phone checks are on ticket 19’s checklist. The stopped-service fallback leaves the alert available to tap instead of trying to launch the app from the action receiver, which [Android blocks](https://developer.android.com/about/versions/12/behavior-changes-12#notification-trampolines).
