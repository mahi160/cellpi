# 78 — Start the broker from the extension

- **Status:** done
- **Size:** S

The broker should need no per-platform setup. See "Host setup and pairing" in [`../design.md`](../design.md).

## Done when

- [x] The extension starts the built broker, detached, when nothing is listening on its socket.
- [x] The LaunchAgent and systemd service are documented as optional.
- [x] `vp check` and `vp test` pass.
