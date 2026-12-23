# 21 — Signal visual refresh for Android

- **Status:** done
- **Size:** M
- **Depends on:** 17, 20

## Goal

Bring Signal’s routing mark, rounded status controls, and quiet activity journal into the Android app without replacing the full chat.

## Read first

- `docs/design.md`: App screens and Theme
- `docs/prototypes/cellpi/signal.html`

## Done when

- [x] Android shows the Signal mark in the launcher and Sessions header. The status strip filters the journal, and sessions needing a reply still sort first.
- [x] Every row opens the full, themed chat: history, markdown, tools, notices, question controls, slash commands, Steer, Follow-up, and Stop are unchanged. Pairing and connection controls still work as before.
- [x] `flutter analyze`, `flutter test`, and `flutter build apk --debug` pass.

The native typography pass uses larger reading text and action labels while retaining Android font scaling. Device checks remain in ticket 19.
