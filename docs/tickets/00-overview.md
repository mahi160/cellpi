# CellPi — ticket overview

- **Status:** open

The first tickets track the single-host baseline. Tickets 66–73 track the CellPi multi-host release described in [`../design.md`](../design.md).

## Model guide

Each ticket has a **Size** field: `S` fits a small model (Haiku / Luna), `M` a mid model (Sonnet / Terra), `L` a mid model with care, or the strongest. A ticket's "Read first" list is everything it needs; nothing else in the repo matters to it.

## Order

Work one ticket at a time. For 26–65, choose any unchecked ticket whose blockers are done. The headings group related work, not sequential gates. `ready-for-agent` means the brief is ready; check **Blocked by** before starting. For these tickets S = Luna / Haiku, M = Terra / Sonnet, L = Astra / Opus.

| Group | Tickets |
|---|---|
| A | 01 |
| B | 02, 12 (after 01) |
| C | 03 (after 02) |
| D | 04, 05, 06, 07 (after 03) · 08 (after 02) · 13 (after 12) |
| E | 09, 10 (after 08) · 11 (after 09) · 14, 15 (after 13) |
| F | 16, 17, 18 (after 15) |
| G | 20 (after 04, 08, 09, 10, 12, 17) |
| H | 21 (after 20) |
| I | 22 (after 21) |
| J | 23 (after 22) |
| K | 24 (after 22), 25 (after 05, 13) |
| Audit | 26–65 (individual blockers below; 63 also waits for 23) |
| Baseline release | 19 (after the original v1 work) |
| CellPi | 66–73 (individual blockers below) |

## Tickets

- [x] [01 — Scaffold the monorepo and the Flutter app](01-scaffold.md) · S
- [x] [02 — protocol: types, validators, crypto, fixtures](02-protocol.md) · M
- [x] [03 — broker: extension socket and session registry](03-broker-registry.md) · M
- [x] [04 — broker: app WebSocket, handshake, routing, integration test](04-broker-app-server.md) · L
- [x] [05 — broker: pairing, key file, hosts, QR](05-broker-pairing.md) · S
- [x] [06 — broker: theme and notification decisions](06-broker-theme-notify.md) · M
- [x] [07 — broker: bundle and LaunchAgent install](07-broker-launchd.md) · S
- [x] [08 — extension: register, status, chat items, history, prompt, abort](08-extension-core.md) · L
- [x] [09 — extension: answer dialogs from the phone](09-extension-questions.md) · L
- [x] [10 — extension: /cellpi pair](10-extension-pair.md) · S
- [x] [11 — pi-ask: event-bus bridge (setthemacup repo)](11-pi-ask-bridge.md) · M
- [x] [12 — mobile: protocol models and crypto](12-mobile-protocol.md) · M
- [x] [13 — mobile: connection service in a foreground task](13-mobile-connection.md) · L
- [x] [14 — mobile: pairing screen](14-mobile-pairing.md) · S
- [x] [15 — mobile: theme and app shell](15-mobile-theme-shell.md) · S
- [x] [16 — mobile: sessions screen](16-mobile-sessions.md) · M
- [x] [17 — mobile: chat screen](17-mobile-chat.md) · L
- [x] [18 — mobile: notifications with actions](18-mobile-notifications.md) · M
- [x] [20 — Run Pi slash commands from chat](20-slash-commands.md) · L
- [x] [21 — Signal visual refresh for Android](21-signal-ui.md) · M
- [x] [22 — Group Pi sessions by tmux workspace](22-tmux-workspaces.md) · M
- [ ] [23 — Update the app from GitHub Releases](23-app-updates.md) · M
- [x] [24 — Dock: answer questions from the session list](24-dock-ui.md) · M
- [x] [25 — Find the Mac over Bonjour after a network change](25-bonjour-discovery.md) · M

### Correctness and data preservation

- [x] [26 — Preserve composer drafts](26-composer-drafts.md) · S
- [x] [27 — Scope writing mode to question identity](27-defer-question.md) · S
- [x] [28 — Stabilize dock question selection](28-stable-dock.md) · S
- [x] [29 — Navigate multiple questions in chat](29-chat-questions.md) · S · blocked by 28
- [x] [30 — Preserve questionnaire progress](30-question-drafts.md) · M · blocked by 28, 29
- [x] [31 — Revise previous questionnaire answers](31-questionnaire-back.md) · S · blocked by 30
- [x] [32 — Validate prompt and answer limits consistently](32-input-limits.md) · S
- [x] [33 — Make chat history loading and retry explicit](33-history-states.md) · M
- [x] [34 — Report prompt delivery without losing text](34-prompt-delivery.md) · L · blocked by 26

### Notifications and connection reliability

- [x] [35 — Use current pairing state for notification navigation](35-live-pairing.md) · S
- [x] [36 — Open the question named by a notification](36-alert-question.md) · S · blocked by 29, 35
- [x] [37 — Avoid duplicate chat routes on notification taps](37-alert-routes.md) · S · blocked by 35
- [x] [38 — Reconcile stale question notifications](38-stale-alerts.md) · M
- [x] [39 — Make re-pairing recoverable](39-repair-recovery.md) · S · blocked by 35
- [ ] [40 — Recover from startup and camera failures](40-startup-retry.md) · S
- [x] [41 — Explain connection failures and recovery](41-connection-feedback.md) · M
- [x] [42 — Supervise Bonjour advertising](42-bonjour-supervision.md) · S
- [x] [43 — Route each session to one live runtime](43-session-ownership.md) · M

### Performance and architecture

- [x] [44 — Remove the unused broker chat cache](44-remove-item-cache.md) · S
- [x] [45 — Read one session without copying all histories](45-session-accessors.md) · S
- [x] [46 — Bound live chat retention](46-chat-retention.md) · S · blocked by 45
- [x] [47 — Rebuild only affected conversations](47-scoped-updates.md) · M · blocked by 45
- [x] [48 — Reuse the ordered session journal](48-journal-cache.md) · S · blocked by 47
- [x] [49 — Coalesce streaming session summaries](49-summary-batching.md) · M
- [x] [50 — Stream only the visible conversation](50-active-subscription.md) · L · blocked by 33, 47
- [x] [51 — Bound extension history transformation](51-bounded-history.md) · M · blocked by 44
- [x] [52 — Separate pairing presentation from session lifecycle](52-pairing-presentation.md) · S

### Mobile UI and accessibility

- [x] [53 — Keep semantic text readable across Pi themes](53-theme-contrast.md) · S
- [x] [54 — Make session rows easier to scan](54-session-hierarchy.md) · S · blocked by 53
- [x] [55 — Refresh visible session ages](55-relative-time.md) · S
- [x] [56 — Fit answer sheets above the keyboard](56-responsive-sheets.md) · S
- [x] [57 — Fit the composer and command suggestions to available space](57-responsive-composer.md) · S
- [x] [58 — Show questionnaire context and option descriptions](58-questionnaire-details.md) · S · blocked by 31
- [x] [59 — Balance generic confirmation choices](59-confirm-actions.md) · S
- [x] [60 — Select and copy assistant responses](60-assistant-interaction.md) · S
- [x] [61 — Return to the latest chat activity](61-jump-latest.md) · S
- [x] [62 — Collapse and reopen the question dock](62-collapse-dock.md) · S · blocked by 28, 56

### Updates and tooling

- [ ] [63 — Recover interrupted installs without downloading twice](63-update-recovery.md) · S · blocked by 23
- [x] [64 — Reject invalid or colliding Android versions](64-release-versions.md) · S
- [x] [65 — Gate publication on JS and Flutter verification](65-release-gates.md) · S

### Device acceptance

- [ ] [19 — End-to-end check and release APK](19-e2e-release.md) · M · human runs it on the phone

### CellPi: multi-host and Linux

- [x] [66 — Run the broker on headless Linux](66-linux-broker.md) · M
- [x] [67 — Add stable broker identity to pairing QR codes](67-pairing-host-identity.md) · M
- [x] [68 — Store and manage saved hosts](68-saved-hosts.md) · M · blocked by 67
- [x] [69 — Connect to all hosts and route by host](69-concurrent-host-routing.md) · L · blocked by 68, 50
- [x] [70 — Replace Pi theme syncing with CellPi appearance](70-cellpi-appearance.md) · M
- [x] [71 — Redesign the inbox, chat and host management](71-messenger-inbox.md) · L · blocked by 69, 70
- [x] [72 — Rebrand the app and pairing command to CellPi](72-cellpi-brand.md) · M · blocked by 71
- [ ] [73 — Verify CellPi with macOS and Linux over Tailscale](73-multi-host-acceptance.md) · M · blocked by 66, 72 · human runs it on real devices
- [x] [74 — Remove the old name everywhere](74-rename-to-cellpi.md) · M
- [ ] [75 — Send screenshots from the phone](75-phone-images.md)
- [ ] [76 — Show and change model and thinking level](76-model-thinking.md)
- [ ] [77 — Console redesign for v0.3](77-console-ui.md)
- [x] [78 — Start the broker from the extension](78-broker-autostart.md) · S
- [x] [79 — Start pi from the phone](79-start-from-phone.md) · L

## Deferred audit proposals

Not release gates: typed question variants across languages, structured tmux workspace identity, durable completion replay and stable live/history message IDs. Keep the current Flutter state primitives unless evidence warrants a broader replacement.

## After v1

- Wire the broker LaunchAgent and the extension path into setthemacup (Extras step, `settings.json`).
- v2: start new sessions in a tmux window from the phone, model/thinking switching.
