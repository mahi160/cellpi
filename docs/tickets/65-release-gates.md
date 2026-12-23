# 65 — Gate publication on JS and Flutter verification

- **Status:** done
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Check pull requests and main, and publish only after the exact tagged revision passes both project suites.

## Read first

- `docs/design.md` — focus on App updates; Testing (critical only).
- Release workflow, workspace readiness script and Flutter project checks.

## Scope

Reuse verification steps across triggers. Pin release actions to reviewed commit SHAs. Keep signing secrets and write permissions exclusive to trusted tag publication. If the contract changes, update the design before implementation.

## Done when

- [x] Run JS checks and tests plus Flutter analysis and tests. A failed or skipped required check blocks signing and publication. Document one complete local verification sequence.
- [x] Validate workflow syntax and job dependencies, exercise a non-publishing check run and confirm a failing prerequisite cannot schedule publication. Do not create a tag or expose secrets.
- [x] Pass `vp check` and `vp test` at the repository root; `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

Implemented: `.github/workflows/release.yml` runs `scripts/verify.sh` on pull requests, `main` and release tags. `apk` needs `verify`, runs only for a pushed tag, and is the only job with secrets or `contents: write`. It restores no SDK or pub cache. Actions are pinned by commit SHA; `flutter-action` itself references `actions/cache@v5` by tag, used only in `verify`.

Checked locally: `bash scripts/verify.sh` passed (43 JS tests, 90 Flutter tests), it exits 1 when `flutter` fails, and `actionlint` and `shellcheck` pass. The publication gate is confirmed only by reading the workflow: `needs` skips `apk` when `verify` fails or is skipped.

Hosted run: [run 51372958387](https://github.com/mahi160/fluorine/actions/runs/51372958387) on pull request #1 passed `verify` (43 JS tests, 90 Flutter tests) and skipped `apk`. A failing hosted `verify` was not exercised, and no tag was created.
