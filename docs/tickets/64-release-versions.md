# 64 — Reject invalid or colliding Android versions

- **Status:** done
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Reject ambiguous releases before creating a tag and apply the same rules to direct tag builds.

## Read first

- `docs/design.md` — focus on App updates.
- Release tag script, Release workflow and newerRelease tests.

## Scope

Document canonical decimal components first. Keep the existing encoding; minor and patch must be 0–99. Reject leading zeros and build numbers outside the supported positive Android range. If the contract changes, update the design before implementation.

## Done when

- [x] Local and CI validation agree and run before tagging or signing. Valid versions compare in the same order on Android and in the updater.
- [x] Run non-publishing boundary cases for 1.0.99 → 1.1.0, 1.0.100, 1.100.0, leading zeros, zero build and overflow. No real tag, push or release.
- [x] Pass `vp check` and `vp test` at the repository root; `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

Local tagging and CI share the validator; the updater compares the same Android version codes. Shell and Flutter boundary checks passed, including the rollover, malformed components, zero and overflow. `actionlint`, 43 JS tests and 90 Flutter tests passed. Nothing was tagged or published.
