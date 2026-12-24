# 76 — Show and change model and thinking level

- **Status:** blocked
- **Size:** M
- **Blocked by:** A check on the phone

## Goal

See each session's model and thinking level on the phone, and change either from the chat.

## Scope

The contract is in the design under Model and thinking. The level only, not the thinking text.

## Done when

- [x] The inbox rows and the chat header show the model and thinking level.
- [x] The chat header's sheet changes either for that session, without changing Pi's saved default.
- [x] A pick that Pi or another extension refuses is reported in the chat; `orca` accepts picks among its own subscriptions.
- [x] Pass `vp check` and `vp test` at the root; `flutter analyze` and `flutter test` in `apps/mobile`.
- [ ] Checked on the phone against a live session.

## Notes

`scripts/verify.sh` passed. The `orca` change is in `~/.setup`, where its `switching.test.mjs` passed (13 tests).
