# 10 — extension: /cellpi pair

- **Status:** done
- **Size:** S
- **Depends on:** 08 (and 05 for a real run)

## Goal

`/cellpi pair` in pi shows the pairing QR; `/cellpi status` says whether the broker is connected.

## Read first

- `docs/design.md`: "Pairing and finding the Mac"
- pi docs `extensions.md`: "pi.registerCommand", "Custom Components", "ctx.ui.custom"
- `~/.pi/agent/extensions/pi-ask/index.ts` for a working `ctx.ui.custom` with `Text` from `@earendil-works/pi-tui`

## Do

1. `pi.registerCommand("cellpi", …)` with subcommands `pair` and `status` (no argument → status).
2. `pair`: when not connected, `ctx.ui.notify("cellpi: broker not running …", "error")`. Otherwise send `pair` with a `requestId`, wait up to 5 s for `pair_result`, then show `ctx.ui.custom` with the `qr` lines, the host list, and "Scan with cellpi · any key to close". Any key closes it.
3. `status`: notify with `connected`/`disconnected`, the socket path, and the session id.

## Done when

- [x] `vp check` passes.
- [x] Manual: `/cellpi pair` shows a QR that decodes to the pairing JSON (see Notes).

## Notes

In an isolated Pi/tmux session, `/cellpi status` reported a connected broker, and `/cellpi pair` displayed a QR. With user approval, used macOS Vision instead of a physical phone camera: Vision decoded the captured terminal QR and verified it matched the temporary broker's pairing data. A short pane showed a resize hint; after enlarging it, the same QR decoded successfully. A keypress closed the dialog. No real pairing key was changed.
