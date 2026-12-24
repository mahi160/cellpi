# 77 — Console redesign for v0.3

- **Status:** in progress
- **Size:** L
- **Blocked by:** None

## Goal

Replace the stock Material look with a console look that shows at a glance which session needs you and on which device.

## Read first

- `docs/design.md` — App screens, Appearance.
- `docs/prototypes/refresh/index.html`, variant A.

## Done when

- [x] One palette and the bundled IBM Plex type in light and dark, with 4.5:1 text contrast, including status and device colours.
- [x] The inbox shows Needs you, Working and Earlier; pending questions are answered from cards in the inbox and replace the dock.
- [x] With two or more saved hosts, the device segment filters the inbox and shows how many sessions need you on each.
- [x] Each host keeps its colour through rename and re-pair; old saved entries get one.
- [x] Chat, composer, Hosts screen and launcher icon use the new look.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`; the APK builds.
- [ ] Checked on the phone against live sessions.

## Notes

- v0.3.0 was released before the phone check, at the user's request.
- `flutter analyze` is clean and all 119 tests pass; screens were checked as rendered images with the real fonts.
- No APK was built locally: the Android SDK on this Mac has not accepted the NDK licence, and there is no `android/key.properties`.
