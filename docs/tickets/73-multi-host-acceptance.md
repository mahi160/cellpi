# 73 — Verify CellPi with macOS and Linux over Tailscale

- **Status:** blocked
- **Size:** M
- **Minimum model:** Terra / Sonnet
- **Blocked by:** 66, 72

## Goal

Verify the installed app against real hosts and record the result without publishing a release.

## Read first

- `docs/design.md` — Host setup and pairing, Notifications, App screens.
- `docs/tickets/19-e2e-release.md` and the Linux setup instructions from ticket 66.

## Done when

- [ ] Install a signed CellPi build and pair the Mac. Pair the Linux broker from Pi over SSH; verify the Linux boot service and Mac behavior.
- [ ] Off the hosts' LAN, connect over Tailscale using MagicDNS. Observe sessions and alerts from both hosts, and verify prompt and quick-answer routing. Take one host offline and confirm the other still works.
- [ ] Rename, re-pair and remove one host without disrupting the other. Check light/dark. Record device/OS versions and pass/fail evidence, never pairing codes or keys.
- [x] Pass `vp check` and `vp test` at root; `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

- Passed: CellPi debug APK installed cleanly and launched on an A001 running Android 16 (API 36). The user confirmed Mac pairing; ADB reported an active foreground connection service, and macOS 27.2.1 had an established connection on the broker port.
- Blocked: The clean install does not verify the signed upgrade or pairing retention. A baseline production-signed install and a compatible signed CellPi APK with a version code above the original install's 100 are still needed. Do not uninstall the current debug install just to repeat the clean-install check.
- Pending: Pair the Linux host on this phone, confirm both brokers via MagicDNS while off the LAN, and exercise the remaining device cases above. The Ubuntu systemd smoke test in ticket 66 was not a two-host phone test.
- Passed: `vp check`, `vp test` (43 tests), `flutter analyze`, and `flutter test` (78 tests).
- Ticket 74 changed the application ID, so the upgrade check and command alias are gone. A signed 0.1.1 (code 101) `dev.cellpi.app` APK is installed on the phone and paired with the Mac over the LAN. The Linux, Tailscale and multi-host checks remain.
- Linux host terrorcastle (Arch, Node 26): v0.2.0 broker runs as the `cellpi-broker` systemd user service with linger on, Pi's extension reports connected, and TCP 47821 is reachable from the Mac by tailnet name. Not yet paired with the phone or checked after a reboot.
