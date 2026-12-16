# 19 — End-to-end check and release APK

- **Status:** blocked
- **Size:** M
- **Depends on:** all others

## Goal

A signed release APK on the phone, with v1 checked end to end.

## Read first

- `docs/design.md` in full
- Flutter docs "Build and release an Android app" (signing with a keystore, `key.properties`)

## Do

1. **Human:** create an upload keystore outside the repo (for example `~/.config/fluorine/release.jks`) and a `apps/mobile/android/key.properties` pointing to it. Gitignore `key.properties`. The agent writes the Gradle signing config and never prints passwords.
2. `flutter build apk --release`; install with `adb install -r build/app/outputs/flutter-apk/app-release.apk`.
3. Run the checklist below with the user on the real phone. Write pass/fail per line into Notes.

## Checklist

- [x] Broker runs under launchd (`fluorine-broker status`)
- [ ] An unrelated QR shows `Not a fluorine code`; scanning stays active.
- [x] `/fluorine pair` → scan → connected over LAN (debug APK)
- [ ] Wi-Fi off, Tailscale on → reconnects through Tailscale
- [ ] Two tmux sessions show the correct labels and Working → Idle transitions. A confirmation shows Needs you and appears in the dock. Rows stay newest first, not waiting first.
- [ ] Select a dock question, trigger activity in another session, collapse and reopen. The same question and draft remain selected; only the intended session receives the answer.
- [ ] With TalkBack and 200% text, verify session identity, question navigation, choices and actions are readable and announced. Check both the fallback and a low-contrast Pi theme.
- [ ] With the keyboard open in portrait and landscape, reach the last questionnaire option, custom input, Back, Submit, slash suggestions, Send and Stop without overflow.
- [ ] Move the Mac and phone to another LAN with no paired host reachable and Tailscale off. Confirm Bonjour reconnects to the same Mac without re-pairing.
- [ ] Immediately after first pairing, tap an alert for the second of two pending questions twice. Verify the target and one chat route. Close a question offline and check its alert disappears after reconnect.
- [ ] Interrupt a prompt send; verify the delivery state, recoverable text and no automatic duplicate. Fail a history load, retry and receive live items.
- [ ] Multiple Pi windows in one tmux session share a workspace heading; tapping a Workmux row opens that window’s own chat.
- [ ] Opening chat loads history, and streaming text grows in place without duplicates
- [ ] Prompt from the phone while idle → run starts; steer while working → arrives
- [ ] Typing `/` in chat lists that session's commands. Select and send one while idle → runs. While busy → cannot send it.
- [ ] Stop → run aborts, card shows idle
- [ ] select / confirm / input / questionnaire answered from the chat
- [ ] With the Mac idle for 2+ min and the phone screen off, a finished run notifies and a pi-permissions confirm shows Yes/No; Yes permits the write without opening the app
- [ ] Answering a notified question in the terminal removes its notification
- [ ] With the connection service stopped, the quick answer does not open the app or dismiss the alert; tapping the alert itself opens the chat
- [ ] Mac active → no phone notification
- [ ] `theme` on the Mac → app colours change
- [ ] Re-pair → the old pairing is rejected, the new one connects
- [ ] Screen off for 30 min → still connected; battery use acceptable (Android battery settings). This also covers ticket 13's 10-minute foreground-service check.

- [ ] Repeat the screen-off check with the Mac unavailable. Record duration, battery change, device and Android version for both runs. Check recovery when the Mac returns.

## Done when

- [ ] Every checklist line passes, or has a follow-up ticket filed in `docs/tickets/`.
- [ ] `00-overview.md` is ticked through.

## Notes

- Pass: launchd reports the broker running, the extension socket exists, and port `47821` is listening. The phone paired successfully; the broker has an established LAN connection to the phone, and Android reports the connection service is running in the foreground.
- Pass: the debug APK builds without signing credentials. `:app:validateSigningRelease` rejects missing credentials (`Keystore file not set for signing config release`) instead of using the debug key.
- Pass: the physical Android phone connected over wireless ADB. The debug APK installed successfully, and `MainActivity` cold-launched.
- Pending: run the remaining device checks. A signed release is blocked on the missing, ignored `apps/mobile/android/key.properties`. Follow Flutter’s [signing instructions](https://docs.flutter.dev/deployment/android#sign-the-app) to create the keystore outside the repository and configure the local properties file.
