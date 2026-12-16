# 53 — Keep semantic text readable across Pi themes

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Read previews, timestamps, statuses and controls even when Pi supplies low-contrast colors.

## Read first

- `docs/design.md` — focus on Theme.
- buildTheme, contrastInk, session status colors and theme tests.

## Scope

Document accessible semantic mapping first. Preserve already readable colors and the original Pi palette; adjust rendered foregrounds rather than stored theme data. If the contract changes, update the design before implementation.

## Done when

- [ ] Normal text reaches 4.5:1 on its actual surface, including muted text on background and container. Keep status words, not color alone.
- [ ] Calculate contrast in tests for fallback, low-contrast and already compliant palettes, including button ink. Verify a live theme change updates the result.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
