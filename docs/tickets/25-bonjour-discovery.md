# 25 — Find the Mac over Bonjour after a network change

- **Status:** done
- **Size:** M
- **Depends on:** 05, 13

## Goal

The pairing QR freezes the Mac's addresses. After the Mac joins a new network, it gets a new IP and the app can't reach it until you re-pair, and re-pairing rotates the key. With Bonjour the app finds the Mac on any LAN without re-pairing.

## Read first

- `docs/design.md`: "Constants", "Pairing and finding the Mac"
- `nsd` 5.0.1 README (Android needs `CHANGE_WIFI_MULTICAST_STATE`)

## Done when

- [x] The broker keeps `dns-sd -R fluorine _fluorine._tcp local 47821` running while it runs.
- [x] The app adds the IPv4 addresses it finds for `_fluorine._tcp` to each connection race, alongside the paired hosts.
- [x] A connector test covers a broker reachable only through a discovered host.
- [x] `vp check`, `vp test`, `flutter analyze`, and `flutter test` pass.
