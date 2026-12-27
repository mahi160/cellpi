# CellPi — design

The single source of truth for how cellpi works. The wire protocol and message shapes are in [protocol.md](protocol.md).

## What it is

CellPi is a small Android app plus a Pi extension and a broker for macOS and Linux, including headless hosts. One app connects to all saved hosts, shows their running Pi sessions together, notifies when a session finishes or needs you, and lets you answer Pi's questions, send a prompt, or stop a turn. It is a status-and-quick-action app with a chat view, not a terminal.

Out of scope: Pi's built-in interactive commands, reach from outside the home network without Tailscale, iOS, Play Store.

## Pieces

```
pi + extension ─┐  NDJSON over Unix socket        WebSocket, NaCl-sealed frames
pi + extension ─┼──────────────────────────► broker ◄──────────────────────────── Android app (Flutter)
pi + extension ─┘  ~/.local/state/cellpi/     (started by pi)     ws://<host>:<port>/  foreground service
                   broker.sock
```

| Path | Language | Role |
|---|---|---|
| `packages/protocol` | TypeScript | Message types, validators for app→broker messages, NaCl seal/open, shared JSON fixtures |
| `packages/extension` | TypeScript | pi extension, published to npm as `pi-cellpi` with the built broker in `dist/`. One per pi process. Reports its session to the broker, carries phone actions back into pi. No runtime dependencies (type-only imports from protocol) |
| `packages/broker` | TypeScript (Node 22.19+, as pi) | Per-user process, started by the extension when none is running; optionally a launchd or systemd service. Owns the host identity, pairing code and device keys, session registry, phone connections and notification decisions. Bundled with `vp pack` to one file |
| `apps/mobile` | Dart (Flutter) | Android app. A foreground-service isolate owns the host connections and notifications; the UI isolate renders the inbox, chat, host management and pairing screens |

The JS packages live in a Vite+ (`vp`) pnpm monorepo. `apps/mobile` is a Flutter project in the same repo, with its own `flutter` commands.

## Constants

| Name | Value |
|---|---|
| Broker WebSocket port | `47821` by default, bound to `0.0.0.0` |
| Broker settings | `~/.config/cellpi/config.json`, optional: `{"port": 1024–65535}` |
| Extension socket | `~/.local/state/cellpi/broker.sock` (dir mode `0700`) |
| Pairing file | `~/.config/cellpi/pairing.json` (mode `0600`): `{"v":2,"devices":[{"id","name","key","addedAt","lastSeen"}],"code":{"key","expiresAt"}\|null}` |
| Pairing code lifetime | 10 minutes, one phone |
| Host identity file | `~/.config/cellpi/host-id` (mode `0600`), one UUID retained across broker restarts and re-pairing |
| LaunchAgent label | `dev.cellpi.broker` |
| Bonjour service | `cellpi._cellpi._tcp.local.`, the broker's port |
| Discovery window | 5 s per connection attempt |
| History sent on open / mobile chat retention | 50 chat items per session |
| Mac "active" threshold | HID idle time < 120 000 ms |
| Min run length to notify | 3 000 ms (same as pi-notify) |
| Clip lengths | item text 4 000 chars (marked `clipped`), `lastLine` 120, notify preview 100 |
| Handshake timeout | 10 s |
| Broker WebSocket ping | every 25 s |
| Unsent extension-socket data | over 8 MiB queued, the next write drops the connection (both ends) |
| Item-driven session summary delay | at most 100 ms |

## Session model

Each pi extension runtime in an interactive (TUI) session opens one Unix-socket connection and registers at most one session. A pi with `PI_CHILD` set or `CELLPI_DISABLE=1` stays out. On `/new`, `/resume`, or fork, pi shuts down the old runtime and starts a new one. The broker drops an owned registration when its socket closes; the new extension registers on a fresh connection. A model change re-registers the same session on its existing connection, updating metadata without resetting status, questions or pending history.

Each session ID has one owner. When another socket registers that ID, it takes over the existing row and all commands route to it. The broker resets runtime state, rejects the old owner's pending history, and sends `question_closed` for its pending questions. Existing live subscriptions remain keyed by session ID. The displaced socket stays open so it does not automatically reconnect, but all further session messages (including registrations) and its eventual disconnect are ignored. Other sessions are unaffected.

The `SessionInfo`, `SessionSummary` and `ContextUsage` shapes are in [protocol.md](protocol.md#shared-types). The extension puts context usage on every `status` message, which follows each registration and is also sent on `turn_end` and `session_compact`. The broker keeps the last one. A broker or extension without it simply shows no usage.

Status rules (extension computes, broker stores):

| pi event | status |
|---|---|
| `agent_start` | `working` |
| `ui_prompt_start` (not `custom`), or a question is added | `waiting` |
| `ui_prompt_end` and no question pending | back to `working` if a run is active, else `idle` |
| `agent_settled` with outcome `done` / `aborted` | `idle` |
| `agent_settled` with outcome `error` | `error` (until the next `agent_start`) |

Live items are sent immediately. Item-driven directory updates share a 100 ms window starting at the first unsent item; the broker reads the latest directory when it flushes. Registration, status, questions, completion and disconnect still send the directory immediately and cancel any pending flush. A new peer's initial snapshot is current even during a pending flush. Shutdown cancels the pending flush.

## Chat items

- User and assistant messages come from `message_start` / `message_update` / `message_end` (see pi docs `extensions.md`, "message_start / message_update / message_end"). Assistant text is the joined `text` content blocks; thinking blocks are dropped. Streaming updates are throttled to one `item` per 250 ms per message, plus a final one on `message_end`.
- Tool items come from `tool_execution_start` / `tool_execution_end`. `id` = `toolCallId`. `text` = tool name plus a one-line argument summary (e.g. `bash: pnpm test`, `read: src/x.ts`), clipped to 120 chars.
- `notice` is for `ctx.ui.notify` messages and errors.
- Cut-off content is marked, never fetched. Text longer than 4,000 characters is cut and carries `clipped: true` (exactly 4,000 is not cut). `history` carries `earlier: true` when older items fell outside the window or the context was compacted.
- History (on `open`) is built from `ctx.sessionManager.buildContextEntries()`, mapped with the same rules, last 50 distinct items in first-occurrence order. A tool result updates its existing item; it does not bring an older item back into the window. The extension retains only the window of mapped items and remembers older IDs during transformation.
- The mobile store returns ordered, read-only item and question snapshots for the requested session only. No stored entries for that ID means an empty list. A history snapshot replaces the retained items. Each new live item appends in arrival order and evicts the oldest retained item if the 50-item window is full. Updating a retained ID keeps its position and does not evict anything. While the reader is away from the end, the chat keeps showing up to 50 evicted items so their place does not move; following or Jump to latest drops them. Pending questions are not part of this window. The chat says "Earlier items aren't shown." above its first item when that item is not the start of the conversation, including after the phone evicts items live, and "Cut off here. The rest is on the computer." under a clipped item.

## Questions

pi gives extensions no API to answer another extension's dialog. The extension therefore wraps the session's shared `ctx.ui` object's `select`, `confirm` and `input` (the approach PiRC uses, MIT, `extension/src/questions.ts` in github.com/pirc-dev/pirc). The terminal dialog still shows. An answer from the phone resolves the caller's promise and aborts the terminal dialog through the `signal` option pi's dialogs take. Whichever side answers first wins. Generic confirmations show equally emphasized Yes and No; a separate Cancel would also resolve false, so the phone omits it. Other answerable dialogs retain Cancel. `editor` and `custom` are reported as view-only questions (`answerable: false`), except a `custom` component that does not wait for an answer: a `BorderedLoader`, or an overlay, unless it declares `blocked`. A factory that returns a promise is judged by the component it resolves to. Pi 1.7.0 gives keyboard-shortcut handlers a separate UI object; dialogs opened by those handlers remain terminal-only.

A dialog drawn with `ctx.ui.custom`, such as that of an `ask_user_question` tool, can be offered to the phone as a questionnaire. Any extension can use these optional hooks on pi's shared event bus (`pi.events`):

- The extension emits `pi-ask:prompt` `{ requestId, questions: [{ id, label, prompt, options: [{ value, label, description? }], allowOther }] }` when its dialog opens, and `pi-ask:closed` `{ requestId }` when it closes for any reason.
- cellpi emits `pi-ask:answer` `{ requestId, answers: [{ id, value, label }] }`; `answers` is empty when the phone cancels. The extension closes its dialog with those answers.

The `Question` shape is in [protocol.md](protocol.md#shared-types).

Questionnaire progress lives in one in-memory draft per `(localHostId, sessionId, questionId)`, shared by the inbox cards and chat. Preserve completed steps, the current choice and custom text while navigating or deferring the question. Keep drafts across reconnect until authoritative question state arrives; discard them on `question_closed`, omission from session history, session removal or pairing reset. Changed questionnaire items (including their order, prompts, options or `allowOther`) invalidate the draft. After the first step, Back restores the previous step's choice or custom text without submitting. Moving between steps preserves later drafts; editing replaces that item's answer. Submit sends exactly one answer per item in the original order. The extension passes on only the first valid reply (that shape, each an offered option or, where `allowOther`, non-empty text) or cancel; the question stays open until `pi-ask:closed`. Sending an answer does not clear the draft before the broker confirms closure. A plain `input` answer is kept the same way, separate from the composer, and a changed title, message or placeholder discards it. The service tells the screen when it could not hand an answer to the host's socket ("Not connected. Not sent."); with no word from it in 5 s the screen says it couldn't confirm. Neither is Pi's acceptance, the input stays until the question closes, and nothing is resent. No separate review screen or disk persistence. Each step shows its position, item label, and current prompt once. Long or described choices use wrapping selectable rows; short choices can use chips. Descriptions are display-only and do not change the submitted value or label.

## Slash commands

The phone can run extension commands, prompt templates, and `/skill:<name>` commands available in the current Pi session. Pi's built-in interactive commands are not dispatched. `/cellpi` is terminal-only: never list or execute it from the phone, including when typed manually.

On chat open (including reopen on reconnect), the extension lists the current session's commands from `pi.getCommands()`, excluding `/cellpi` and its `/cellpi:N` aliases. List each name once, preferring extension commands, then skills, then prompt templates, as Pi does at dispatch. Each entry is a [`SlashCommand`](protocol.md#shared-types).

Commands use the existing `prompt` message. The extension checks the leading slash command name against Pi's live list and refuses `/cellpi`. For a match, check that Pi is idle and no dialog visible to CellPi is pending, then send it via `pi.sendUserMessage(text, { expandPromptTemplates: true })` without `deliverAs`. Normalize the first separator to a space for Pi's command parser, preserving the remaining argument text. On Pi 1.7.0, keyboard-shortcut dialogs remain terminal-only and cannot block remote command dispatch. If busy, reject it (a chat notice when the prompt has no `requestId`) and do not queue the command or send it as plain text. An unmatched name stays on the ordinary prompt path, so text like `/usr/bin` still works.

## Prompt delivery

The phone learns whether a prompt reached the extension, not whether Pi ran it: `pi.sendUserMessage()` returns nothing, so input hooks, auth checks or compaction can still stop it. There is no durable queue, automatic resend or exactly-once guarantee.

- The app gives each prompt a fresh `requestId` (at most 128 characters). The broker forwards it to the extension under its own ID and answers only the sending connection.
- `accepted`: the extension handed the text to Pi. `rejected`: nothing was sent to Pi, and `error` says why (ended session, `/cellpi`, busy command, unreadable images, or a failed hand-off). `unknown`: the session disconnected or changed owner, or did not reply within 5 s.
- The app also treats 10 s without a result, or losing that host's connection, as unknown, and ignores results that arrive afterwards. An older broker or extension never replies, so the phone reports unknown even though the prompt may have arrived.
- The composer keeps the text until the result. `accepted` clears it unless the user has edited it since sending, whitespace included; otherwise it stays with the reason, or with a warning to check the chat before sending again. A rejection's reason belongs to the text that was sent: it is not shown on different text, and editing clears it. The warning stays until the next send. Send is disabled while that session has a prompt in flight. Drafts and delivery state are kept in memory per session, so leaving the chat does not lose them; removing or replacing a pairing discards them. An ended session's draft is released once it is empty, has nothing in flight and no chat shows it.

### New and close

- The chat's menu offers **New session** (pi's `/new`) and **Close session** (pi quits), for a session with `control: true`. Neither deletes the conversation pi saved.
- `newSession()` exists only inside a command, so the extension sends itself `/cellpi new` under whatever name pi gave its command. The new session registers with the same `pid`, and the app moves the chat to it. **New session** is off while a question waits: pi cannot replace a session until the dialog is answered. The app checks the session again when it is chosen and after confirmation, and a successor that registers while another screen covers the chat is followed on return.
- Closing cancels pending questions, stops the run and calls `ctx.shutdown()`.
- Neither message has a reply; the session list shows the outcome. The app gives up on a new session after 10 s.
- Closing always asks first; a new session asks only while pi is working.

### Voice input

- A mic button in the composer opens Android's speech recognition dialog (`RecognizerIntent`). The recognised text is inserted at the cursor for the user to check; it is never sent by itself.
- The phone's speech service records, so CellPi needs no microphone permission and receives only text. With no such service, the app says so.

### Prompt images

- A `prompt` may carry images; their shape and limits are in [protocol.md](protocol.md#shared-types).
- The app offers attaching only for a session with `images: true`, so an older broker or extension, which would drop the images, is never sent any. Images already attached when that support disappears stay in the draft and block sending until removed.
- Sources are Android's system image picker, **Paste image** from the clipboard and images inserted by the keyboard. Android scales each to at most 1568 px on the long side, applies the EXIF orientation (mirrored ones too) and encodes JPEG, lowering quality and then size until it fits. Images are converted one at a time, and a source over 32 MiB is not read. The draft keeps the images that made it, and the composer says what was left out (more than four, unreadable or too large, no image picker). No new dependency.
- The extension passes the text and image blocks to `pi.sendUserMessage()`. A slash command with images is rejected, and the composer blocks it first for a listed command. In chat history each image of a user message reads `[Image]`.
- The app waits 30 s instead of 10 s for the result of a prompt with images. Images stay in the draft like the text; `accepted` removes the ones that were sent.

## Model and thinking

- `history` may carry `models: { ref: "provider/id", name, levels: ThinkingLevel[] }[]`: the session's scoped models, or every model with a login when none are scoped, each with the thinking levels it supports. The app offers switching only when this list is not empty, so an older broker or extension is never sent `configure`.
- `configure` changes one session through `pi.setModel()` and `pi.setThinkingLevel()`; neither becomes Pi's saved default. There is no reply: the extension re-registers on `model_select` and `thinking_level_select`. If the session ends up on another model than the one picked, it sends a notice saying so. That notice is live-only, so the app also says it couldn't confirm the switch if the session is not on the picked model 10 s after sending; nothing is resent. A session with no current model still offers the picker. The extension ignores the whole `configure` if either field is malformed.
- Before `setModel()` the extension emits `cellpi:model` `{ ref }` on `pi.events`, so an extension that holds a session to a model can accept the user's pick.

## Starting pi from the phone

The phone can start pi in any folder on a host. The broker does it, so it needs no running pi.

- A broker that finds `tmux` at startup (`PATH`, `/opt/homebrew/bin`, `/usr/local/bin`) adds `canStart: true` to `sessions`. The app offers **+** only for connected hosts that sent it, so an older broker is never sent `folders` or `start`.
- `folders` searches directories under the broker user's home, at most 4 levels deep and 20,000 directories, shallow first. It skips symlinks, hidden directories, `node_modules`, `build`, `dist`, `target`, `vendor` and macOS's `Library`, `Movies`, `Music` and `Pictures`. A scan is reused for 30 s and stops after 6 s with what it has found. Every space-separated term of the query must match the path, at least as a case-insensitive subsequence; matches in the folder's own name, even as a subsequence, rank above matches elsewhere. Results are at most 50 paths, shown as `~/…`, recent ones first among equals. An empty query lists recent folders, then shallow ones. A query that is itself an existing directory (`/…` or `~/…`) comes first.
- Recent folders are the last 20 `cwd`s of registered sessions, newest registration first (status traffic and re-registering on the same connection don't reorder them), kept in `~/.local/state/cellpi/recent-folders.json` (mode `0600`).
- **Trust is asked once per folder.** `start` may carry `trust: true`, sent after the user confirms it in the app. The broker keeps confirmed folders (real paths) in `~/.local/state/cellpi/trusted-folders.json` (mode `0600`). For any other folder without `trust`, it starts nothing and answers `needsTrust: true`, with an `error` that asks an older app to update.
- `start` needs an existing directory. The tmux session is named after the folder, with `.`, `:`, `#`, `;` and whitespace replaced by `_`; if it exists, the broker adds a window to it. tmux opens the home folder when it cannot use a path, so the broker closes the pane and reports an error unless the pane is in the requested folder. The broker types `test "$(pwd -P)" = '<folder>' && pi --approve` (the approved physical folder, quoted) into the new pane's shell, so the user's own shell setup finds pi and the pane stays open if it fails. A startup file that left that folder therefore never starts pi there, and the same line prints why. Inside the quotes there is no `'` or `\`; each is written outside them as `\'` or `\\`, which bash, zsh and fish read alike. A folder whose real path has a control character is refused. fish needs 3.4 or newer; a shell that cannot read the line starts nothing. On Linux it launches tmux through `systemd-run --user --scope` when it can, so a tmux server started by a broker service outlives that service.
- **`--approve` trusts the folder's project settings and extensions.** Nobody is at the terminal to answer pi's trust question, so the app asks it instead.
- In the app, Enter uses a typed path (`/…` or `~…`) as typed, and otherwise the first result.
- The broker waits up to 20 s for a session registered from that pane and answers `start_result` with its `sessionId`, or an `error`. The CellPi extension must be installed for pi (`pi install`), not only passed with `-e`. Because the app gives up after 30 s, nothing is typed once 15 s have passed since the request (the pane is closed or never opened), and the broker answers within about 25 s. After typing, a missing session means unknown: the broker says where to look and never retries.

## Protocol

[protocol.md](protocol.md) defines the extension↔broker socket messages, the app↔broker WebSocket with its handshake, encryption and limits, the pairing payload and the shared types.

## Notifications

The broker decides; the app only displays. It sends `notify` when:

- `settled` arrives with `durationMs >= 3000`. Kind = outcome. Title = `π ✓` / `π ✗` / `π ■`. Body = `<tmux label or project> · <preview>`.
- `question` arrives while that session had no pending question. The registry includes that pre-update state in its `question` event. Kind = `waiting`, title `π ?`, body `<label> · <question.title>`, plus the question.

On macOS, send only when idle: HID idle time ≥ 120 000 ms, read from `ioreg -c IOHIDSystem` (`HIDIdleTime`, nanoseconds). When the read fails, treat the Mac as idle (notify). On Linux, do not check desktop or SSH activity; send whenever the event meets the rules above.

The app shows a notification for each `notify`, labeled with the source host. Notification identity, taps, quick answers and cancellation are scoped to the originating pairing; an old alert from a replaced or removed pairing cannot dispatch an action. Alerts that carry no host scope, left by older versions, are cleared once. Reject callbacks that lack host or pairing revision. Android alert IDs are allocated by the foreground service, persisted before use, and never reused across different alerts. Allocate in `1..0x0fffffff` so the notification plugin's `id * 16 + actionIndex` request codes cannot alias; fail closed if IDs are exhausted. Use the full host, pairing revision, session and optional question identity for replacement and cancellation, not a hash of a broker ID. Answerable `confirm` questions get Yes / No; answerable `select` questions with ≤ 3 options get one button per option; an option over 20,000 UTF-16 units gets none and is never sent from a notification. While the phone is locked (`KeyguardManager.isDeviceLocked`, read by the in-repo `device_lock` plugin) a quick answer sends nothing, shows "Unlock your phone to answer" and leaves the alert; if the lock state cannot be read, it also sends nothing. Tapping the notification itself opens the chat after app initialization, only while its named pairing is still current. While CellPi is disconnected by choice and was launched that way, a tap stays on Sessions, which offers Connect; it never reconnects. A tap during a failed startup waits for a successful retry. A chat opened by a tap stays on screen when a start sheet or pairing page beneath it finishes. Successful first pairing enables this immediately; replacing or removing a pairing clears only its notifications. A temporary connection loss does not clear pairing. When the notification names a question, the chat selects that question, showing no other in its place while the conversation loads; if it has closed, the chat says so and stays on the same session. A tap for the chat already on screen reuses it, keeping the reading position and selecting any named question there. Quick answers never open the app: when the connection service is stopped, they send nothing and leave the alert available to tap. An alert's Android tag carries its full local identity. The connection service cancels it on `question_closed`, when the first `sessions` snapshot after connecting or a later one that drops a session no longer lists it, and on `synced` when its question was not replayed. A disconnect cancels nothing, and completion notifications are never cancelled this way. Just after a broker restart, a session that has not re-registered yet looks closed; its question is sent again when it does, with a new `notify` if the Mac is idle.

## Host setup and pairing

Install with `pi install npm:pi-cellpi`; macOS and Linux only (on Windows the extension says so and does nothing). No other step is needed: when the extension finds nothing listening on the broker socket (missing, or refusing connections), it starts `dist/broker.mjs run` from its own package, detached in its own session so it outlives the terminal or SSH login that ran pi, appending to `~/.local/state/cellpi/broker.log`. It runs it with pi's own `node`; when pi is a compiled binary, it uses `node` from `PATH`, never the pi executable. It reconnects every 250 ms for 5 s after starting it, then every 5 s, and starts it again at most once a minute. `/cellpi status` and `/cellpi pair` say why when it cannot: the bundle is not built, there is no `node`, or the broker exited. A broker that finds another one on its socket, or loses the port to one starting at the same moment, exits successfully.

**Updates.** A broker that receives `register` with a newer `version` than its own exits with status 75, and the extension or service starts the new bundle. An older extension never replaces a newer broker.

Whatever starts it, the broker keeps only `HOME`, `USER`, `LOGNAME`, `SHELL`, `PATH`, `LANG`, `LANGUAGE`, `LC_*`, `TERM`, `TMPDIR`, `TMUX_TMPDIR`, `SSH_AUTH_SOCK`, `DBUS_SESSION_BUS_ADDRESS` and `XDG_*` from its environment, so one project's secrets do not reach pi started from the phone.

A service is optional, for a host that must be reachable after a reboot before any pi runs. `/cellpi service install` writes and starts the LaunchAgent on macOS or the `cellpi-broker` systemd user unit on Linux (which also needs lingering), first asking a running broker to `shutdown`; both restart the broker only after a failure. On Linux, install first checks that the user manager reads `~/.config/systemd/user` (it does not when its `XDG_CONFIG_HOME` points elsewhere) and otherwise changes nothing. `/cellpi service uninstall` removes it and stops the broker; if the broker is still running afterwards, it fails and says so, and pi keeps its connection. A service and pi must use the same non-root account and home. One account per host can use the default port; another sets `port` in its settings.

The broker keeps a session only while its pi process lives. CellPi does not keep pi alive: to outlast an SSH disconnect, run pi inside tmux or similar.

On macOS the broker uses Bonjour. Do not run macOS helpers on Linux. No distro package, Linux LAN discovery service, or Tailscale install automation is required.

CellPi does not detect or manage Tailscale on Android. The phone connects to the QR's endpoints using ordinary name resolution and WebSockets. When the phone can resolve the MagicDNS name and reach the broker's TCP port under tailnet policy, that name works like any other endpoint. LAN endpoints still work; do not forward the port publicly.

`/cellpi pair` in Pi asks the broker (`pair`); `/cellpi pair text` shows the payload as text instead of a QR, for a phone that cannot scan the screen it is using. `/cellpi` is not listed or executed remotely. The broker:

1. generates a new 32-byte pairing code, valid for 10 minutes and one phone, and writes it to `pairing.json` (`0600`), replacing any unused code. Paired phones stay paired and connected;
2. builds the [`PairingPayload`](protocol.md#pairing-payload). Hosts, in this order: Tailscale MagicDNS name (`tailscale status --json` → `Self.DNSName`, trailing dot removed; skipped when unavailable), every non-internal IPv4 from `os.networkInterfaces()` (including Tailscale IPv4), and on macOS `<scutil --get LocalHostName>.local`;
3. returns `qr` (the payload JSON rendered as a terminal QR with the `qrcode` package, `type: "utf8"`) and the payload. The extension shows the QR and instructions together only when both fit the terminal; otherwise it shows resize guidance. Resizing restores the full display, and any key dismisses it.

Discovery runs the helpers concurrently with one 3 s deadline, inside the extension's 5 s wait. With no address at all the broker reports that and keeps any unused code. A new code replaces the old one only once its QR is ready.

A missing `pairing.json` is an empty store, and so is a v1 file (those phones pair again). A malformed or unknown one is an error: `pair`, `devices` and `revoke` change nothing. Every failure reaches that pi as one of the [`pairing_error`](protocol.md#extension--broker-protocol) reasons, shown with how to recover.

When a phone uses the code, the broker stores its device key and tells that pi, which shows "CellPi: paired <name>". Only the pi whose request made the current code is told. The name is the phone's model, limited to the host-name characters, with a number added if taken (`all` is reserved). `/cellpi devices` lists each phone's name, when it was added and when it last connected. `/cellpi revoke <name>` removes a phone's key and closes its connections; `/cellpi revoke all` removes every phone and any unused code.

While running, the broker advertises itself over Bonjour with `/usr/bin/dns-sd -R cellpi _cellpi._tcp local <port>`, so the Mac stays findable after it joins a new network and gets a new IP. If the advertiser fails to spawn or exits unexpectedly, the broker logs a generic failure and retries after 5 s without changing existing connections. It owns at most one advertiser and one pending restart. On shutdown it cancels the restart and terminates the child. A LaunchAgent, when installed, owns the broker, not the advertiser separately.

Store a collection of pairings in `flutter_secure_storage`. Each has a stable app-local ID, editable display name, the scanned or pasted payload, the phone's device key for that computer (made when the pairing is saved) and the phone's model name. **Add Host** never replaces credentials: a known UUID or code is a duplicate. **Re-pair** (also from Sessions when only one host is saved) targets one saved entry, preserves its app-local ID, user-edited name and colour, makes a new device key, and rejects a conflicting UUID or a code already saved elsewhere. **Re-pair** with the code already saved for that entry changes nothing (same device key and pairing revision) and counts as a successful retry, so a lost enrolment reply is recovered with the stored key and code. An entry saved before pairing v2 has no device key: it is not connected, and says to pair again. Cancel leaves the entry and connection untouched. **Remove** forgets just that host on the phone; it does not revoke its key on the computer. Re-pair enrols a new device, so the old entry may stay on the computer and the new one gets a number added to its name. The Remove dialog and the re-pair screen say so and name `/cellpi devices` and `/cellpi revoke <name>`; the app never shows keys or claims to have revoked anything.

A saved pairing counts as paired once its host has listed sessions. The connection service records that per pairing revision. Until then Sessions and Hosts say "Saved, not yet paired" with a hint for that host: unreachable, a refused or expired code, an outdated broker, or disconnected. An entry saved by an older app is recorded the first time it connects. Unreadable saved hosts (locked storage or a damaged entry) are never overwritten, dropped or reported as not paired: the Sessions and Hosts screens say so and offer Retry, and connections already running stay up. A damaged entry does not stop the others: they load and connect, and add, rename, re-pair and remove keep it as stored. When nothing can be read, startup says so and offers Retry. With nothing saved, Sessions offers Add host instead of Connect or Re-pair.

### Concurrent connections and routing

The foreground service connects to every saved host that has a device key, independently. Each connector races that pairing's endpoint candidates and may add IPv4 addresses resolved by Android NSD during the discovery window. On each endpoint it tries the device key and, if refused, enrols with the pairing code. The first authenticated endpoint wins for that pairing only. Reconnect backoff is 1, 2, 5, 10, 30, 60 and 120 s, then every 300 s, per host; opening or returning to the app retries at once. A host that does not answer is offline, not a pairing problem: handshake trouble is reported only when a broker answered and refused or garbled the handshake on every endpoint that answered; the app then says to run `/cellpi pair` again. A challenge with `v: 1` means the computer is outdated, and the app says to update `pi-cellpi` there. Discovered addresses may be IPv4 or non-link-local IPv6. Expose search, winning endpoint, retry, handshake trouble and stopped state per host; a losing candidate cannot overwrite a success. One host failing, being added, removed or re-paired does not reset the others. Disconnect/Connect for the whole service remains separate from host management.

**Disconnect**, from the menu or the notification button, is remembered until the user chooses **Connect**: a cold launch, boot or app update does not start the service, and Sessions offers Connect. Adding or re-pairing a host is a deliberate connect and clears it. The service never starts with no saved host.

App state and dispatch use `(localHostId, sessionId)` for conversations and add `questionId` for question state. Tag each incoming event with its connector's host, route actions back through that exact connector, and ignore callbacks from replaced connections. Never fall back to another host when the intended host is offline. After a reconnect, nothing is sent to a session until that host's directory lists it, and a cached question cannot be answered until it is replayed or arrives in fresh history. Session snapshots and `synced` are authoritative only for their source host. Keep at most one visible chat subscription across hosts; close the previous one when supported and ignore its late frames locally. Broker WebSocket session and question identifiers remain unchanged.

## Appearance

Use one CellPi "console" palette with Material 3 light and dark variants: soft slate in dark (lifted, not near-black), pale grey-blue in light, with generous spacing. Default to **System**, with persisted **Light** and **Dark** overrides. The broker does not read or watch Pi theme files, and the app does not sync a theme. Maintain at least 4.5:1 contrast for normal semantic text, text labels for statuses, and support system font scaling.

Type is IBM Plex Sans for text and IBM Plex Mono for names, headings and code, bundled with their OFL licence. Status colours: amber is needs you, cyan is working, red is error, grey is idle. The app accent and launcher icon are amber on navy.

Each saved host has a device colour, one of four (violet, pink, lime, blue). Assign the least used on add, keep it through rename and re-pair, and store it with the pairing; entries saved without one get one on load. The host name is always written beside its colour.

## App screens

1. **Sessions** — a **+** button, shown when the host the inbox is filtered to (under All, any connected host) can start pi, opens a sheet: the host choice, naming the destination even when only one can, a search field, and matching folders. Tapping a folder, or pressing Enter for the first one, starts pi there and opens its chat; a failure stays in the sheet until the text is edited or the start retried. The chosen host is one pairing: if it is removed, replaced or can no longer start pi, nothing is sent and the sheet never switches to another by itself. Searches over 512 characters and paths over 4,096 are not sent. The screen is also a conversation inbox, grouped into the sections below and newest first (`updatedAt` desc) across hosts within each. Every section shows until a state filter is chosen. The header shows CellPi branding and access to host management. Each row leads with the project and a trailing relative time, then the state and latest preview, then the host (only with more than one saved host) and tmux context when there is one; a row with neither has two lines. Rows carry no model and no coloured edge. Long project, tmux and preview text truncate independently; time and state stay visible. The full row is one button that opens the chat. One 15-second clock refreshes displayed ages while Sessions is visible; returning to Sessions or resuming the app refreshes immediately. Future timestamps show "now".
   The inbox has up to three sections, in this order: **Needs you**, **Working** and **Earlier**; an empty section has no heading. Needs you starts with one card per pending question, in the order the app received the questions: new cards join below existing ones, so an arrival never moves an answer control already on screen. A card shows the project, host and tmux label (tapping them opens the chat, the only way to reach view-only questions), the question and its answer controls; answering sends the same `answer` as the chat. A session with a card has no row. A connected session that is `waiting` without a known question gets a row under Needs you. Connected `working` sessions go under Working. All others, including every session on a disconnected host, go under Earlier. A disconnected host's questions have no card and count nowhere until it is back; what was typed into them is kept. A typed answer survives scrolling and device filtering until its question closes.
   A row of state filters, **Needs you**, **Working** and **Earlier**, shows that section alone; tapping the chosen one again shows all three. **Needs you** carries the number of sessions needing you on the selected host, so another filter never hides that one is waiting. Hidden question cards keep what was typed. The filter is not persisted and combines with the host segment.
   With more than one saved host, a segment under the header filters the inbox: **All**, then one per host in colour-slot order. Each segment shows how many of that host's sessions need you, so a filtered view never hides that another device is waiting. With up to three hosts the segment fits the screen width, long names truncating and, in a narrow tab, the count moving under the name; only with more does it scroll sideways. The filter is not persisted and returns to All if its host is removed.
   Within a section, when multiple connected Pi sessions on the same host share a tmux session, show them under one expandable workspace heading. Use the session name from the existing `#S:#I #W` label; don’t infer relationships from window prefixes or worktree paths. Workspaces and their rows follow the same newest-first order, a workspace placed by its newest session. Equal timestamps keep directory order. Unshared or unlabeled sessions stay as individual rows. A Workmux window appears only if it has a registered Pi session.
2. **Chat** — the header shows the project, then the provider and model, then the thinking level and context used of the window (`high · 42k / 200k (21%)`); tapping it opens a sheet to change model or thinking. Under it are the status and both the host and the tmux label when there are both, on two lines on a narrow screen, so two chats of one project can be told apart; a long press shows them in full. A short screen (a landscape keyboard) drops the thinking and context line. A console-style thread: user prompts as full-width panels with a coloured left edge, assistant markdown unboxed below (`flutter_markdown_plus`), tool items as compact one-line entries with their status, notices small and muted. A pending question replaces the composer with a bottom sheet (drag handle, one header row with its position, previous/next and hide) holding its buttons, text field (input), or stepped form (questionnaire). The conversation distinguishes waiting for the directory, loading history, loaded-empty, loaded, failed (with Retry), and ended. Within a chat, select one pending question at a time, initially the first, preserving the selection by question ID across insertions and reordering; if it disappears, select the item at its previous position, clamped to the last. Previous/next wrap around. Show position and labelled previous/next controls when multiple questions are pending, including view-only questions. Swiping the handle down or tapping the hide button (labelled "Write to pi instead") defers only the displayed question by ID and swaps its sheet for the composer; updates to that question preserve deferral. "Back to the question" clears deferral and restores the sheet. A question named by a notification stays the target until this opening's history settles it or it closes; meanwhile no other question takes its place, and if it is gone the chat says it has closed. Closing the deferred question or displaying a different question clears deferral, including when updates arrive before the next frame. Pill composer at the bottom: a text field, a steer/follow-up toggle shown only while the session is `working`, a send button, and a stop button while `working`. When the buttons would leave the field too narrow they move under it. When space is short (less than 200 logical pixels, scaled with the text size) the whole composer scrolls, starting at its end with the caret in view, so attached images, "Back to the question", errors, the field and Send can all be reached; Stop stays fixed beside it.

Only the top chat route is visible, including while the app is inactive but still on screen. A covering route (including a dialog), a pop, or the app becoming hidden, paused or detached stops the subscription. Returning to a chat opens it again with a fresh request after the directory is authoritative; reconnect opens only the visible chat. A fresh UI attaching to an already-running task starts with no subscription. History supplies the latest snapshot and subsequent items follow it in order. With no visible chat there is no item subscription on any host; directories, questions and notifications still flow independently.

The browser listens for directory and pending-question changes, not live item frames. A chat listens for its own items, history, questions and header changes; unrelated sessions and preview-only directory updates do not refresh it. Connection and appearance changes reach both screens. Mounted chats attach local store listeners and remove them on disposal; the broker's live item subscription follows only the visible chat. Chat follows new items and streamed replacements when at the end. Away from the end it preserves the reading position and shows Jump to latest, marking activity from that conversation until the user returns. A directory snapshot still distinguishes waiting for the directory from an ended session after reconnect.

Typing `/` at the start of the chat composer shows the current session's commands, filtered by name as you type, with descriptions when available. Selecting a suggestion fills the command without sending it. Add arguments as text and press Send to run it. While working or waiting for a dialog visible to CellPi, a matching command cannot be sent and the composer shows why; normal prompts keep their existing behavior.

**Inbox and hosts:** rows are ordered newest first within their section, across hosts. Each row has two or three lines: project and age; status and latest preview; host and tmux when they add something. Workspaces group by host and tmux session, never across machines. Host management shows each host's colour and status and offers Add Host, Rename, Re-pair and Remove. Chat shows the source host, in its colour, and the tmux label in its header. Selected filters and the focused one have an outline, not only a fill, and announce that they are selected. Keep Pi-specific prompt, stop, history and question controls and the inbox's question actions; visual changes must not weaken draft handling or hide state from assistive technology.

The **Pair** screen shows `/cellpi pair` above two choices, **Scan QR code** (primary) and **Paste code**, and tells the user whether they are adding a host or replacing a named host. No scanner is created and no camera permission is asked until the user chooses to scan; the camera preview then replaces that button and **Paste code** stays below it. Keep progress, camera permission and retry guidance; returning from Android settings tries the camera again. A startup retry makes one new attempt. With no saved host it also shows how to set up the computer: `pi install npm:pi-cellpi`, then `/cellpi pair` in pi, with copy buttons and the repository link. **Paste code** accepts the text shown by `/cellpi pair text`, checked exactly like a scanned code.

Alerts need Android's notification permission. While it is denied, the Sessions screen says so and offers to open the setting. After a reboot or an app update the connection service starts again, unless the user chose Disconnect or no host is saved; a cold launch follows the same rule, and removing the last host stops it. An answer that could not be sent says so and keeps what was typed.

The app is **CellPi** everywhere: visible name, Android application ID `dev.cellpi.app`, update asset `cellpi.apk`, package names, paths, service names and protocol labels. Releases keep the same signing key.

## App updates

Releases are published on GitHub (`mahi160/cellpi`, public) as tag `vX.Y.Z`. The same tag publishes `pi-cellpi` `X.Y.Z` to npm (when the repository variable `NPM_PUBLISH` is `true`) with provenance, through npm trusted publishing (no token), and creates the release with one asset named `cellpi.apk`, signed with the upload keystore. The APK carries `arm64-v8a` native code only, so 32-bit and x86 Android devices cannot install it; the workflow refuses to publish any other set. `scripts/release.sh X.Y.Z` tags the pushed `main` commit and pushes the tag. The `Release` GitHub Actions workflow (`.github/workflows/release.yml`) runs on that tag, builds with `--build-name X.Y.Z --build-number X*10000+Y*100+Z`, and runs `gh release create`. The keystore lives only in repository secrets: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`.

Versions use three canonical ASCII decimal components (`0` or a nonzero digit followed by digits). Minor and patch are 0–99. The encoded build number must be 1–2,100,000,000 inclusive (Android release tooling’s supported range for this project). The local tag script and CI use the same validator before creating a tag or accessing signing credentials. The updater validates both versions and compares these encoded numbers.

The release workflow runs the same verification on pull requests, pushes to `main`, and release tags. A tag must point to a commit in `main` history, name a valid version (checked once, and reused by both publishers) and its own revision must pass verification before the publishing job can access signing secrets or a write token. Workflow actions are pinned to full commit SHAs. Run `bash scripts/verify.sh` locally from the workspace with `vp` and Flutter 3.50.1 on `PATH`; it installs from both lockfiles, tests version boundaries, runs the JS `ready` task, runs Flutter analysis and tests, then enrols and reconnects the app's real connector against a broker on loopback with a temporary home (`packages/broker/tests/e2e.ts`). It never signs or publishes. CI's `verify` job also runs `scripts/test-install.sh` (needs `pi` and `tmux`) and, outside release tags, an arm64 debug APK build.

On launch the Sessions screen fetches `https://api.github.com/repos/mahi160/cellpi/releases/latest` once; a check asked for while one runs shares its result. When `tag_name` without the `v` is a newer `X.Y.Z` than the installed version name and the release has `cellpi.apk`, a card offers the update. The menu has "Check for updates", which says "up to date" only when nothing newer exists: unusable release metadata, an unusable installed version or a newer release without the APK count as a failed check. Updating first checks that Android allows installs from CellPi and, if not, opens that setting without downloading; the user taps Update again after allowing it. The APK downloads to a partial file in the app cache and is renamed only when complete, then Android's package installer opens. Connecting and any gap between received data are each limited to 30 seconds. The download pauses while storage catches up. A failed download leaves no file and can be retried, and an installer that cannot open is reported as such; only one download runs at a time, and its progress redraws only the progress bar. Android always asks for confirmation; there are no silent installs. Android rejects an APK signed with a different key, so a debug or profile build must be replaced by a release build once (uninstalling clears pairing).

## Security notes

- A paired phone can list folder names under your home and start pi in any folder. It can grant project trust to a new folder, so the lock on the phone matters as much as the key.
- Prompts and extension commands from the phone run with your user's permissions. A device key is the only gate, so treat a paired phone like an SSH key. `/cellpi revoke` removes one; it cannot undo what a phone already did, including copying keys.
- Nothing listens publicly unless your router forwards the broker's port; don't forward it.
- The broker logs message types from authenticated peers, never message bodies or the key, and not the high-volume `item` and `status`. At startup it empties `broker.log` once it passes 5 MB.
- Assistant Markdown is selectable, including code without fences. Tapping a link shows the actual destination; the app only offers to copy web URLs and never opens a destination or fetches remote images from the conversation.
- Updates come over HTTPS from GitHub. Android only installs an update signed with the same key as the installed app, so a tampered APK cannot replace it.

## Testing (critical only)

- `packages/protocol`: seal/open round trip, tamper and wrong-key rejection, validator accepts every fixture and rejects malformed ones, cross-language fixtures (a frame sealed in TS opens in Dart and vice versa).
- `packages/broker`: one integration test over real sockets with a fake extension and a fake app: handshake, wrong key, replayed `seq`, prompt routed to the right session, question → answer round trip, notify suppressed while the Mac is active (idle reader injected).
- `packages/extension`: dialog wrapper unit test with a fake `ui` object (a phone answer resolves `select` and aborts the terminal dialog; the terminal answer removes the question).
- `apps/mobile`: protocol models and crypto against the shared fixtures. Focused widget regression tests for route-local composer drafts, question-scoped deferral, and stable inbox question cards and answer routing, device filtering, and shared questionnaire progress and cleanup across question transitions.
