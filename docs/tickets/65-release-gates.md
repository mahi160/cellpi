# 65 — Gate publication on JS and Flutter verification

- **Status:** ready-for-agent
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

- [ ] Run JS checks and tests plus Flutter analysis and tests. A failed or skipped required check blocks signing and publication. Document one complete local verification sequence.
- [ ] Validate workflow syntax and job dependencies, exercise a non-publishing check run and confirm a failing prerequisite cannot schedule publication. Do not create a tag or expose secrets.
- [ ] Pass `vp check` and `vp test` at the repository root; `flutter analyze` and `flutter test` in `apps/mobile`.
