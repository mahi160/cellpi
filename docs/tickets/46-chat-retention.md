# 46 — Bound live chat retention

- **Status:** ready-for-agent
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** 45

## Goal

Keep a bounded recent conversation even during long foreground-service connections.

## Read first

- `docs/design.md` — focus on Constants; Chat items.
- FluorineStore history replacement and live item handling.

## Scope

Document the live limit first, using the existing 50-item history window. Do not change broker subscriptions or evict pending questions. If the contract changes, update the design before implementation.

## Done when

- [ ] Evict the oldest distinct item when the limit is exceeded. Replacing a retained ID neither grows the list nor moves it. Sessions remain independent.
- [ ] Test history at capacity, repeated streaming replacements, overflow by many items, reopening and removal. Assert exact retained order and length.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
