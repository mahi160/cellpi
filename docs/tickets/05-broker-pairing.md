# 05 — broker: pairing, key file, hosts, QR

- **Status:** done
- **Size:** S
- **Depends on:** 03 (04 for `closeAll`; when 04 isn't done yet, leave a `TODO(04)` call site)

## Goal

Handle `pair` from an extension: a fresh key, the host list, and a terminal QR.

## Read first

- `docs/design.md`: "Pairing and finding the Mac", "Constants"
- `qrcode` package README (`toString(text, { type: "utf8" })`)

## Do

1. Add `qrcode` (exact version) and its types.
2. `src/pairing.ts`:
   - `loadKey(): Uint8Array | null` reads `~/.config/cellpi/pairing.json`.
   - `rotateKey(): Uint8Array` writes a new key with `newKey()` to a temp file with mode `0600`, then renames it over `pairing.json`. Creates `~/.config/cellpi/` with mode `0700`.
   - `discoverHosts(): Promise<string[]>`, in the design's order, de-duplicated:
     - MagicDNS: run `tailscale status --json`; if `tailscale` isn't on PATH, try `/Applications/Tailscale.app/Contents/MacOS/Tailscale`. Parse `Self.DNSName` and strip the trailing dot. Any failure → skip.
     - IPv4: `os.networkInterfaces()`, `family === "IPv4"`, `!internal`.
     - `scutil --get LocalHostName` + `.local`. Failure → skip.
   - `handlePair(requestId)`: rotate the key, `closeAll(4001)`, build the payload `{ v: 1, k, p: 47821, h }`, render `qr`, reply `pair_result`.
3. Hook `pair` messages in the ext server to `handlePair`.
4. Test: `rotateKey` writes mode `0600` and a 32-byte key; `handlePair` returns a payload that `PairingPayload` validation accepts. Use an injectable command runner, so the test doesn't depend on Tailscale.

## Done when

- [x] `vp check` and `vp test` pass.
- [x] Running `pair` twice changes the key, and an app connected with the old key is closed (asserted in `app-server.test.ts`).
