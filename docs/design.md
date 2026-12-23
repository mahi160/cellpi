# fluorine — design

The single source of truth for how fluorine works. Tickets point here; when a ticket and this file disagree, this file wins, and the ticket gets fixed.

## What it is

A small Android app plus a pi extension and a Mac-side broker. It shows every running pi session (pi runs in tmux), notifies when a session finishes or needs you, and lets you answer pi's questions, send a prompt, or stop a turn. It is a status-and-quick-action app with a chat view, not a terminal.

Out of scope for v1: starting new sessions from the phone, model/thinking switching, Pi's built-in interactive commands, reach from outside the home network without Tailscale, iOS, Play Store.

## Pieces

```
pi + extension ─┐  NDJSON over Unix socket        WebSocket, NaCl-sealed frames
pi + extension ─┼──────────────────────────► broker ◄──────────────────────────── Android app (Flutter)
pi + extension ─┘  ~/.local/state/fluorine/       (LaunchAgent)   ws://<host>:47821/   foreground service
                   broker.sock
```

| Path | Language | Role |
|---|---|---|
| `packages/protocol` | TypeScript | Message types, validators for app→broker messages, NaCl seal/open, shared JSON fixtures |
| `packages/extension` | TypeScript | pi extension. One per pi process. Reports its session to the broker, carries phone actions back into pi. No runtime dependencies (type-only imports from protocol) |
| `packages/broker` | TypeScript (Node 24) | Always-on process under launchd. Owns the pairing key, the session registry, the phone connection, theme and notification decisions. Bundled with `vp pack` to one file |
| `apps/mobile` | Dart (Flutter) | Android app. A foreground-service isolate owns the connection and the notifications; the UI isolate renders two screens |

The JS packages live in a Vite+ (`vp`) pnpm monorepo. `apps/mobile` is a Flutter project in the same repo, with its own `flutter` commands.

## Constants

| Name | Value |
|---|---|
| Broker WebSocket port | `47821`, bound to `0.0.0.0` |
| Extension socket | `~/.local/state/fluorine/broker.sock` (dir mode `0700`) |
| Pairing file | `~/.config/fluorine/pairing.json` (mode `0600`): `{"v":1,"key":"<base64 32 bytes>","createdAt":"<ISO>"}` |
| LaunchAgent label | `dev.fluorine.broker` |
| Bonjour service | `fluorine._fluorine._tcp.local.`, port `47821` |
| Discovery window | 5 s per connection attempt |
| History sent on open / mobile chat retention | 50 chat items per session |
| Mac "active" threshold | HID idle time < 120 000 ms |
| Min run length to notify | 3 000 ms (same as pi-notify) |
| Clip lengths | item text 4 000 chars, `lastLine` 120, notify preview 100 |
| Handshake timeout | 10 s |
| Broker WebSocket ping | every 25 s |

## Session model

Each active pi extension runtime opens one Unix-socket connection and registers at most one session. On `/new`, `/resume`, or fork, pi shuts down the old runtime and starts a new one. The broker drops an owned registration when its socket closes; the new extension registers on a fresh connection. A model change re-registers the same session on its existing connection, updating metadata without resetting status, questions or pending history.

Each session ID has one owner. When another socket registers that ID, it takes over the existing row and all commands route to it. The broker resets runtime state, rejects the old owner's pending history, and sends `question_closed` for its pending questions. Existing live subscriptions remain keyed by session ID. The displaced socket stays open so it does not automatically reconnect, but all further session messages (including registrations) and its eventual disconnect are ignored. Other sessions are unaffected. No wire changes.

`SessionInfo`:

```ts
{ id: string;            // ctx.sessionManager.getSessionId()
  pid: number;           // process.pid
  cwd: string;           // ctx.cwd
  project: string;       // basename(cwd)
  tmux: { pane: string; label: string } | null;  // $TMUX_PANE, `#S:#I #W`
  model: string | null } // `${ctx.model.provider}/${ctx.model.id}`
```

`SessionSummary` (broker → app) = `SessionInfo` + `{ status: "idle" | "working" | "waiting" | "error"; lastLine: string; updatedAt: number }`.

Status rules (extension computes, broker stores):

| pi event | status |
|---|---|
| `agent_start` | `working` |
| `ui_prompt_start`, or a question is added | `waiting` |
| `ui_prompt_end` and no question pending | back to `working` if a run is active, else `idle` |
| `agent_settled` with outcome `done` / `aborted` | `idle` |
| `agent_settled` with outcome `error` | `error` (until the next `agent_start`) |

## Chat items

```ts
type ChatItem = {
  id: string;                       // stable; the same id again means "replace" (streaming)
  role: "user" | "assistant" | "tool" | "notice";
  text: string;                     // markdown for assistant; one-line summary for tool
  ts: number;                       // epoch ms
  tool?: { name: string; status: "running" | "ok" | "error" };
};
```

- User and assistant messages come from `message_start` / `message_update` / `message_end` (see pi docs `extensions.md`, "message_start / message_update / message_end"). Assistant text is the joined `text` content blocks; thinking blocks are dropped. Streaming updates are throttled to one `item` per 250 ms per message, plus a final one on `message_end`.
- Tool items come from `tool_execution_start` / `tool_execution_end`. `id` = `toolCallId`. `text` = tool name plus a one-line argument summary (e.g. `bash: pnpm test`, `read: src/x.ts`), clipped to 120 chars.
- `notice` is for `ctx.ui.notify` messages and errors.
- History (on `open`) is built from `ctx.sessionManager.buildContextEntries()`, mapped with the same rules, last 50 items.
- The mobile store returns ordered, read-only item and question snapshots for the requested session only. No stored entries for that ID means an empty list. A history snapshot replaces the retained items. Each new live item appends in arrival order and evicts the oldest retained item if the 50-item window is full. Updating a retained ID keeps its position and does not evict anything. Pending questions are not part of this window.

## Questions

pi gives extensions no API to answer another extension's dialog. The extension therefore wraps the session's shared `ctx.ui` object's `select`, `confirm` and `input` (the approach PiRC uses, MIT, `extension/src/questions.ts` in github.com/pirc-dev/pirc). The terminal dialog still shows. An answer from the phone resolves the caller's promise and aborts the terminal dialog through the `signal` option pi's dialogs take. Whichever side answers first wins. `editor` and `custom` are reported as view-only questions (`answerable: false`). Pi 1.7.0 gives keyboard-shortcut handlers a separate UI object; dialogs opened by those handlers remain terminal-only.

`ask_user_question` (the local `pi-ask` extension in the setthemacup repo) draws its own `ctx.ui.custom` dialog. It joins through pi's shared event bus (`pi.events`), see ticket 11:

- `pi-ask` emits `pi-ask:prompt` `{ requestId, questions: [{ id, label, prompt, options: [{ value, label, description? }], allowOther }] }` when it opens, and `pi-ask:closed` `{ requestId }` when it closes for any reason.
- fluorine emits `pi-ask:answer` `{ requestId, answers: [{ id, value, label }] }`. `pi-ask` closes its dialog with those answers.

```ts
type Question = {
  id: string;
  kind: "select" | "confirm" | "input" | "questionnaire" | "view";
  title: string;
  message?: string;              // confirm body
  options?: string[];            // select
  placeholder?: string;          // input
  items?: QuestionnaireItem[];   // questionnaire (pi-ask)
  answerable: boolean;
};
type QuestionnaireItem = { id: string; label: string; prompt: string;
  options: { value: string; label: string; description?: string }[]; allowOther: boolean };
type AnswerValue =
  | string                                           // select (the option text), input
  | boolean                                          // confirm
  | { id: string; value: string; label: string }[]   // questionnaire
  | null;                                            // cancel
```

Questionnaire progress lives in one in-memory draft per `(sessionId, questionId)`, shared by the dock and chat. Preserve completed steps, the current choice and custom text while navigating or deferring the question. Keep drafts across reconnect until authoritative question state arrives; discard them on `question_closed`, omission from session history, session removal or pairing reset. Changed questionnaire items (including their order, prompts, options or `allowOther`) invalidate the draft. After the first step, Back restores the previous step's choice or custom text without submitting. Moving between steps preserves later drafts; editing replaces that item's answer. Submit sends exactly one answer per item in the original order. Sending an answer does not clear the draft before the broker confirms closure. No separate review screen, disk persistence or wire changes.

## Slash commands

The phone can run extension commands, prompt templates, and `/skill:<name>` commands available in the current Pi session. Pi's built-in interactive commands are not dispatched. `/fluorine` is terminal-only: never list or execute it from the phone, including when it is typed manually.

On chat open (including reopen on reconnect), the extension lists the current session's commands from `pi.getCommands()`, excluding `/fluorine` and its aliases. List each name once, preferring extension commands, then skills, then prompt templates, as Pi does at dispatch. Send only `{ name: string, description?: string, source: "extension" | "prompt" | "skill" }` per entry; `name` is the invokable name without `/`.

Commands use the existing `prompt` message. The extension checks the leading slash command name against Pi's live list and refuses `/fluorine`. For a match, check that Pi is idle and no dialog visible to Fluorine is pending, then send it via `pi.sendUserMessage(text, { expandPromptTemplates: true })` without `deliverAs`. Normalize the first separator to a space for Pi's command parser, preserving the remaining argument text. On Pi 1.7.0, keyboard-shortcut dialogs remain terminal-only and cannot block remote command dispatch. If busy, emit a chat notice and do not queue the command or send it as plain text. An unmatched name stays on the ordinary prompt path, so text like `/usr/bin` still works.

## Extension ↔ broker protocol

Newline-delimited JSON over the Unix socket. Every message has a `t` field. The socket is local and `0700`, so there is no encryption on this hop.

Extension → broker:

| `t` | Fields |
|---|---|
| `register` | `session: SessionInfo` |
| `status` | `status`, `lastLine?` |
| `item` | `item: ChatItem` |
| `history` | `requestId`, `items: ChatItem[]`, `commands` (slash command list) |
| `question` | `question: Question` |
| `question_closed` | `questionId` |
| `settled` | `outcome: "done" \| "error" \| "aborted"`, `preview`, `durationMs` |
| `pair` | `requestId` |

Broker → extension:

| `t` | Fields |
|---|---|
| `open` | `requestId` (reply with `history`) |
| `prompt` | `text`, `deliverAs: "steer" \| "followUp"` |
| `abort` | — |
| `answer` | `questionId`, `value: AnswerValue` |
| `pair_result` | `requestId`, `qr: string` (terminal-rendered QR), `payload: PairingPayload` |

## Broker ↔ app protocol

WebSocket at `ws://<host>:47821/`. Text frames only.

**Handshake**

1. On connect, the broker sends one plaintext frame: `{"t":"challenge","v":1,"c":"<base64 16 random bytes>"}`.
2. Every later frame in both directions is `base64( nonce(24 bytes) ‖ secretbox(utf8(json), nonce, key) )`, where `json` is an envelope `{ "seq": n, "msg": { "t": ..., ... } }`. The pairing key is not used directly to seal any frame.
3. Both peers derive the hello key as `HMAC-SHA256(pairingKey, utf8("fluorine-v1/hello\0") ‖ utf8(c))`, using the base64 challenge string as received. The app sends `hello` `{ t: "hello", c: <the challenge>, client: "fluorine-android/<version>" }` with this key and a fresh secretbox nonce.
4. Both peers derive the traffic keys as `HMAC-SHA256(helloKey, utf8(label) ‖ helloNonce)`, with `helloNonce` the first 24 decoded bytes of the hello frame. Use label `"fluorine-v1/app-to-broker\0"` for subsequent app frames and `"fluorine-v1/broker-to-app\0"` for all sealed broker frames. In all labels, `\0` is one NUL byte. The fresh nonce binds broker replies to this app's hello even if the plaintext challenge was replayed.
5. The broker closes with code `4001` when a frame does not open, `hello.c` does not match, `hello` is missing after 10 s, or `seq` is not exactly the previous `seq + 1`. Each direction starts at `seq: 1` per connection. Connection-specific keys prevent replay across connections, and the sequence check prevents replay within a connection.
6. After `hello`, the broker sends `theme`, then `sessions`, then one `question` per pending question, then `synced`, so the app knows every open question without opening each session. A question absent at `synced` is no longer pending.

Opening a frame authenticates it and checks the envelope has an integer `seq` and a `msg` field. The message remains untrusted until validated. The broker checks the sequence before validating the app message. Invalid messages are dropped with an `error` reply; the connection stays open.

Text limits: the broker accepts at most 20,000 UTF-16 code units per prompt, string answer, or questionnaire answer `value` and `label`; IDs keep their existing bounds. Count each transmitted string using JS/Dart string length (an emoji such as 😀 uses two units). The broker neither trims nor truncates text. The mobile app trims leading/trailing whitespace from prompts and questionnaire custom answers before counting and sending; plain input answers, select options and questionnaire preset values/labels are sent unchanged. Empty trimmed prompts and custom answers cannot be submitted; empty plain input answers remain allowed. Over-limit input stays editable with a visible reason, never silently truncated; buttons and keyboard submission share validation. Broker validation remains authoritative; no wire changes.

Chat history: after the first `sessions` snapshot on a connection, the app sends `open` for a live session with a fresh `requestId` (at most 128 characters), including on Retry. The broker uses a separate extension request ID, waits up to 5 s, and echoes the app ID in `history` (even when empty) or `history_error`. Only the latest pending open per peer and session can subscribe to live items; send history before those items. Session removal invalidates requests and subscriptions. The app accepts only the current pending result for that session and connection, invalidates it on removal or disconnect, and offers Retry if no result arrives within 10 s. A missing session is ended only after an authoritative directory snapshot. Still accept legacy opens without a request ID for older apps; correlated history requires the updated broker.

App → broker:

| `t` | Fields |
|---|---|
| `hello` | `c`, `client` |
| `open` | `sessionId`, `requestId` (optional for legacy clients) |
| `prompt` | `sessionId`, `text`, `deliverAs?: "steer" \| "followUp"` (the broker defaults to `followUp`; the extension ignores it when pi is idle) |
| `abort` | `sessionId` |
| `answer` | `sessionId`, `questionId`, `value: AnswerValue` |

Broker → app:

| `t` | Fields |
|---|---|
| `challenge` | plaintext, see above |
| `sessions` | `sessions: SessionSummary[]`, sent in full on every change, sorted by `updatedAt` desc |
| `history` | `sessionId`, `requestId` (when supplied), `items: ChatItem[]`, `questions: Question[]` (pending), `commands` (slash command list) |
| `history_error` | `sessionId`, `requestId` |
| `item` | `sessionId`, `item: ChatItem` (only for sessions this connection has `open`ed) |
| `question` | `sessionId`, `question: Question` (to every connection) |
| `question_closed` | `sessionId`, `questionId` |
| `synced` | — (once per connection, after the replayed questions) |
| `notify` | `sessionId`, `kind: "done" \| "error" \| "aborted" \| "waiting"`, `title`, `body`, `question?: Question` |
| `theme` | `theme: Theme` |
| `error` | `message` |

## Notifications

The broker decides; the app only displays. It sends `notify` when:

- `settled` arrives with `durationMs >= 3000`. Kind = outcome. Title = `π ✓` / `π ✗` / `π ■`. Body = `<tmux label or project> · <preview>`.
- `question` arrives while that session had no pending question. The registry includes that pre-update state in its `question` event. Kind = `waiting`, title `π ?`, body `<label> · <question.title>`, plus the question.

…and only when the Mac is idle: HID idle time ≥ 120 000 ms, read from `ioreg -c IOHIDSystem` (`HIDIdleTime`, nanoseconds). When the read fails, treat the Mac as idle (notify).

The app shows a notification for each `notify`. Answerable `confirm` questions get Yes / No; answerable `select` questions with ≤ 3 options get one button per option. Tapping the notification itself opens the chat after app initialization, only while the app is currently paired. Successful first pairing enables this immediately; replacing a pairing removes the old pairing's notifications. A temporary connection loss does not clear pairing. When the notification names a question, the chat selects that question, showing no other in its place while the conversation loads; if it has closed, the chat says so and stays on the same session. A tap for the chat already on screen reuses it, keeping the reading position and selecting any named question there. Quick answers never open the app: when the connection service is stopped, they send nothing and leave the alert available to tap. A question notification is tagged with its question ID. The connection service cancels it on `question_closed`, when a `sessions` snapshot drops its session, and on `synced` when its question was not replayed. A disconnect cancels nothing, and completion notifications are never cancelled this way. Just after a broker restart, a session that has not re-registered yet looks closed; its question is sent again when it does, with a new `notify` if the Mac is idle.

## Pairing and finding the Mac

`/fluorine pair` in pi asks the broker (`pair`), which:

1. generates a new 32-byte key, writes `pairing.json` (`0600`), and closes all app connections (the old key stops working);
2. builds `PairingPayload` `{ "v": 1, "k": "<base64 key>", "p": 47821, "h": [hosts…] }`. Hosts, in this order: Tailscale MagicDNS name (`tailscale status --json` → `Self.DNSName`, trailing dot removed; skipped when the CLI is missing), every non-internal IPv4 from `os.networkInterfaces()` (this includes the Tailscale `100.x` address), `<scutil --get LocalHostName>.local`;
3. returns `qr` (the payload JSON rendered as a terminal QR with the `qrcode` package, `type: "utf8"`) and the payload. The extension shows the QR in pi.

While running, the broker advertises itself over Bonjour with `/usr/bin/dns-sd -R fluorine _fluorine._tcp local 47821`, so the Mac stays findable after it joins a new network and gets a new IP. If the advertiser fails to spawn or exits unexpectedly, the broker logs a generic failure and retries after 5 s without changing existing connections. It owns at most one advertiser and one pending restart. On shutdown it cancels the restart and terminates the child. LaunchAgent still owns the broker, not the advertiser separately.

The app scans the QR, stores the payload in `flutter_secure_storage`, and from then on races a connection to every host at once. Each attempt also browses `_fluorine._tcp` (Android NSD, `nsd` package) for the discovery window and adds every resolved IPv4 address to the race. The first to finish the handshake wins and the others close; a Mac with another key fails the handshake. Reconnect backoff: 1 s, 2 s, 5 s, then every 10 s.

The Sessions header and service notification show **Searching for the Mac** on the initial host race, **Connected** with the winning host, and **Retrying connection** after a lost connection or an exhausted race. The Sessions header shows **Connection stopped** when the service stops. Retry feedback stays visible through the next race and clears on success or stop. An exhausted race reports a handshake problem only if at least one candidate opened a WebSocket but did not complete the handshake; a losing candidate never changes the status of a successful race. The app shows safe network and broker guidance, with an explicit Re-pair action after a handshake problem for users who know they made a new code. It never claims the saved key was revoked or shows raw errors. Disconnect stops automatic retries; Connect starts searching again with the saved pairing. These are app-local states, with no wire or backoff changes.

Re-pair on the phone asks first, then opens the Pair screen over the Sessions screen. The saved pairing and its connection stay until a valid code is saved, so Back changes nothing. Saving the new code stops the connection, drops the old sessions and notifications, and connects with the new key. The phone keeps no second key: once `/fluorine pair` has run on the Mac, the old one no longer works.

## Theme

The broker reads `~/.config/theme` (name, e.g. `kanagawa-wave`) and `~/.pi/agent/themes/current.json` (the pi theme the `theme` command writes). It watches both and sends `theme` on change.

```ts
type Theme = { name: string; bg: string; surface: string; text: string; muted: string;
               accent: string; success: string; warning: string; error: string };
```

Mapping from the pi theme JSON: `resolve(x)` = `vars[x]` when `x` is a var name, `x` itself when it starts with `#`. `bg` = `vars.bg0`; `surface` = `resolve(colors.userMessageBg)`; `text` = `resolve(colors.userMessageText)`; `muted` = `resolve(colors.muted)`; `accent` / `success` / `warning` / `error` = `resolve(colors.<same>)`. Any missing value falls back to the Kanagawa Wave value from `~/.pi/agent/themes/kanagawa-wave.json`, hard-coded in the broker.

The app builds a Material 3 dark `ColorScheme` from it: `surface` = bg, `surfaceContainer` = surface, `primary` = accent, `error` = error, `onSurface` = text, `onSurfaceVariant` = muted. Use Android's native sans-serif with 18 sp reading text, 15 sp secondary text and action labels, and 20 sp row and question titles. Respect system font scaling.

## App screens

1. **Sessions** — the Dock layout (`docs/prototypes/redesign/dock.html`). The header shows the routing mark, connection state, and connected host, then the session count. The list is quiet and newest first (`updatedAt` desc), with no status filter. Each row shows the project, tmux label (or "No tmux"), relative time, and the state word followed by the latest line. Tap a row to open the full chat.
   When any session has a pending question, a dock pinned to the bottom holds them one at a time, ordered as the list, with previous/next when there are several. Initially select the first question; preserve selection by the pair of session ID and question ID across insertions and reordering. If the selected pair disappears, select the item at its previous position, clamped to the last remaining item, or hide the empty dock. Previous/next wrap around. It shows the session's tmux label (or project), the question, and its answer controls; answering sends the same `answer` as the chat. Tapping the session name opens the chat, which is the only way to reach view-only questions.
   When multiple connected Pi sessions share a tmux session, show them under one expandable workspace heading. Use the session name from the existing `#S:#I #W` label; don’t infer relationships from window prefixes or worktree paths. Workspaces and their rows follow the same newest-first order, a workspace placed by its newest session. Equal timestamps keep directory order. The browser reuses this journal until a new directory snapshot or reset. Unshared or unlabeled sessions stay as individual rows. A Workmux window appears only if it has a registered Pi session.
2. **Chat** — Gemini-style thread: user bubbles right, assistant markdown left (`flutter_markdown_plus`), tool items as one-line chips, notices small and muted. A pending question replaces the composer with a bottom sheet holding its buttons, text field (input), or stepped form (questionnaire). The conversation distinguishes waiting for the directory, loading history, loaded-empty, loaded, failed (with Retry), and ended. Within a chat, use the dock's question identity, removal and wrapping navigation rules for that session only; show position and labelled previous/next controls when multiple questions are pending, including view-only questions. "Write to pi instead" defers only the displayed question by ID and swaps its sheet for the composer; updates to that question preserve deferral. "Back to the question" clears deferral and restores the sheet. Closing the deferred question or displaying a different question clears deferral, including when updates arrive before the next frame. Pill composer at the bottom: a text field, a steer/follow-up toggle shown only while the session is `working`, a send button, and a stop button while `working`.

The browser listens for directory and pending-question changes, not live item frames. A chat listens for its own items, history, questions and header changes; unrelated sessions and preview-only directory updates do not refresh it. Connection and theme changes reach both screens. Chats subscribe while mounted and unsubscribe when disposed. A directory snapshot still distinguishes waiting for the directory from an ended session after reconnect.

Typing `/` at the start of the chat composer shows the current session's commands, filtered by name as you type, with descriptions when available. Selecting a suggestion fills the command without sending it. Add arguments as text and press Send to run it. While working or waiting for a dialog visible to Fluorine, a matching command cannot be sent and the composer shows why; normal prompts keep their existing behavior.

Plus a **Pair** screen that shows the `/fluorine pair` command above a camera preview, with pairing progress and recovery messages visible on screen. When the camera cannot start, it says why and offers Retry; a denied permission also points to Android settings, and coming back to the app tries the camera again. When startup fails, the app offers Retry, which makes one new attempt. Signal changes the visual treatment, not the pairing flow or connection controls. The routing mark is used for the Android launcher and app header; app colors continue to follow Pi's theme.

## App updates

Releases are published on GitHub (`mahi160/fluorine`, public) as tag `vX.Y.Z` with one asset named `fluorine.apk`, signed with the upload keystore. `scripts/release.sh X.Y.Z` tags the pushed `main` commit and pushes the tag. The `Release` GitHub Actions workflow (`.github/workflows/release.yml`) runs on that tag, builds with `--build-name X.Y.Z --build-number X*10000+Y*100+Z`, and runs `gh release create`. The keystore lives only in repository secrets: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`.

On launch the Sessions screen fetches `https://api.github.com/repos/mahi160/fluorine/releases/latest` once. When `tag_name` without the `v` is a newer `X.Y.Z` than the installed version name and the release has `fluorine.apk`, a card offers the update. The menu has "Check for updates". Updating downloads the APK into the app cache and opens Android's package installer. The first time, Android asks to allow installs from Fluorine. Android always asks for confirmation; there are no silent installs. Android rejects an APK signed with a different key, so a debug or profile build must be replaced by a release build once (uninstalling clears pairing).

## Security notes

- Prompts and extension commands from the phone run with your user's permissions. The pairing key is the only gate, so treat it like an SSH key. Re-pair to revoke.
- Nothing listens publicly unless your router forwards `47821`; don't forward it.
- The broker logs message types, never message bodies or the key.
- Updates come over HTTPS from GitHub. Android only installs an update signed with the same key as the installed app, so a tampered APK cannot replace it.

## Testing (critical only)

- `packages/protocol`: seal/open round trip, tamper and wrong-key rejection, validator accepts every fixture and rejects malformed ones, cross-language fixtures (a frame sealed in TS opens in Dart and vice versa).
- `packages/broker`: one integration test over real sockets with a fake extension and a fake app: handshake, wrong key, replayed `seq`, prompt routed to the right session, question → answer round trip, notify suppressed while the Mac is active (idle reader injected).
- `packages/extension`: dialog wrapper unit test with a fake `ui` object (a phone answer resolves `select` and aborts the terminal dialog; the terminal answer removes the question).
- `apps/mobile`: protocol models and crypto against the shared fixtures. Focused widget regression tests for route-local composer drafts, question-scoped deferral, and stable dock selection and answer routing, and shared questionnaire progress and cleanup across question transitions.
