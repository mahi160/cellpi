# 15 — mobile: theme and app shell

- **Status:** done
- **Size:** S
- **Depends on:** 13

## Goal

The app is themed from the Mac's current `theme` (Kanagawa / Gruvbox / Everforest) and has its routes in place.

## Read first

- `docs/design.md`: "Theme" (the ColorScheme mapping), "App screens"
- `lib/state/store.dart`
- `~/.pi/agent/themes/kanagawa-wave.json` (fallback colours)

## Do

1. `lib/ui/theme.dart`: `ThemeData buildTheme(CellPiTheme t)`, Material 3, `Brightness.dark`, `ColorScheme` per the design mapping. Fill the remaining roles from `ColorScheme.fromSeed(seedColor: accent, brightness: dark)`, then override the mapped ones. Rounded shapes: cards 20, buttons and chips stadium, input fields stadium.
2. Fallback `CellPiTheme` constant = Kanagawa Wave, copied from the JSON file. Persist the last received theme with `shared_preferences` so a cold start shows the right colours before connecting.
3. `lib/main.dart`: `MaterialApp` rebuilt by a `ListenableBuilder` on the store's theme. Routes: pair, sessions, chat (`sessionId` argument). The pi accent shows on the app bar title "cellpi".

## Done when

- [x] `flutter analyze`, `flutter test`, and `flutter build apk --debug` pass.

## Notes

The color mapping is covered by a unit test. The connected phone theme check is on ticket 19’s checklist.
