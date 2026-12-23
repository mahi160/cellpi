# 66 — Run the broker on headless Linux

- **Status:** done
- **Size:** M
- **Minimum model:** Terra / Sonnet
- **Blocked by:** None

## Goal

Run the broker on a systemd Linux host as the same non-root user as Pi. Pair from a Pi session over SSH; use the existing network protocol on LAN and Tailscale.

## Read first

- `docs/design.md` — Pieces, Notifications, Host setup and pairing.
- `packages/broker/src/{main,launch-agent,bonjour,idle,pairing,paths}.ts` and broker build scripts.

## Done when

- [x] Document building/installing the broker and extension, enabling the systemd service at boot, checking status/logs, and pairing from SSH. Verify the service and Pi share the socket and home directory.
- [x] Linux never starts Bonjour or runs macOS hostname/idle commands; normal notifications still send. macOS keeps launchd, Bonjour, and its idle check.
- [x] Pairing advertises MagicDNS when available and works without the Tailscale CLI when there is a reachable address. Do not require a tailnet-only bind or add a Tailscale SDK.
- [x] Pass `vp check` and `vp test`. On Linux verify service start/restart, Pi registration, and QR output.

## Notes

Verified in an Ubuntu 24.04 ARM64 VM with Node 24.24.0 and Pi 1.7.0: a transient systemd user service started and restarted with a new PID, Pi registered over the per-user socket, and `/fluorine pair` rendered the QR without logging it. `vp check`, `vp test` (44 tests), and the broker bundle build passed. A real phone over Tailscale remains part of ticket 73.
