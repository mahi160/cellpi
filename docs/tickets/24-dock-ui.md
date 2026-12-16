# 24 — Dock: answer questions from the session list

- **Status:** done
- **Size:** M
- **Depends on:** 22

## Goal

Replace the Signal sessions layout with the Dock design: a quiet newest-first list and one answer dock at thumb height, plus a question sheet in place of the chat composer.

## Read first

- `docs/design.md`: Broker ↔ app protocol (handshake step 6) and App screens
- `docs/prototypes/redesign/dock.html`

## Done when

- [x] After `hello`, the broker sends one `question` per pending question after `sessions`, and the app-server test covers a late phone receiving it.
- [x] The foreground task replays pending questions to a newly opened UI, and the store drops questions from an earlier connection.
- [x] Sessions shows the newest-first list with workspace headings, no status strip, and the dock while any question is pending. Answering from the dock sends `answer`; the session name opens the chat.
- [x] Chat shows a pending question as a bottom sheet in place of the composer, with "Write to pi instead" and "Back to the question".
- [x] `vp check`, `vp test`, `flutter analyze`, `flutter test`, and `flutter build apk --debug` pass.

The session model no longer appears in list rows, matching the prototype. Device checks remain in ticket 19.
