# 71 — Redesign the inbox, chat and host management

- **Status:** done
- **Size:** L
- **Minimum model:** Astra / Opus
- **Blocked by:** 69, 70

## Goal

Make CellPi feel like a modern messenger while keeping Pi's session and question controls.

## Read first

- `docs/design.md` — App screens, Appearance, Host setup and pairing.
- Mobile Sessions, Chat and Pair screens; tickets 24, 29, 54–62 for interactions to preserve.

## Done when

- [x] One newest-first inbox shows host names, previews, time and status. Tmux groups never cross hosts. Chat shows its host and preserves answer, draft, prompt, stop and history behavior.
- [x] Host management shows independent connection status and offers Add Host, Rename, Re-pair and Remove. Scan and recovery copy explain the target operation.
- [x] Verify both appearances and large text; exercise multi-host inbox, dock and chat navigation. Pass `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

Used the Achromatic ledger direction (seed 312734065) with CellPi's local palette. Host initials and labels identify the source; chat shows that host above the conversation. Widget checks cover both appearances, up to 2× text, the mixed-host inbox and dock, chat navigation, and host management. `flutter analyze` and all 78 Flutter tests passed. On-device checks remain in ticket 73.
