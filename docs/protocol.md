# CellPi — protocol

The wire and message shapes between the pi extension, the broker and the app. Behaviour and constants are in [design.md](design.md). The TypeScript types are in `packages/protocol`.

## Shared types

`SessionInfo`:

```ts
{ id: string;            // ctx.sessionManager.getSessionId()
  pid: number;           // process.pid
  cwd: string;           // ctx.cwd
  project: string;       // basename(cwd)
  tmux: { pane: string; label: string } | null;  // $TMUX_PANE, `#S:#I #W`
  model: string | null;  // `${ctx.model.provider}/${ctx.model.id}`
  thinking?: ThinkingLevel;  // pi.getThinkingLevel(): "off" | "minimal" | "low" | "medium" | "high" | "xhigh" | "max"
  images?: true;         // this extension accepts prompt images
  control?: true }       // this extension accepts new_session and end_session
```

`SessionSummary` (broker → app) = `SessionInfo` + `{ status: "idle" | "working" | "waiting" | "error"; lastLine: string; updatedAt: number; context?: ContextUsage }`.

`ContextUsage` is `{ tokens: number | null; window: number }`, from `ctx.getContextUsage()`; `tokens` is null when pi does not know it, such as just after compaction.

```ts
type ChatItem = {
  id: string;                       // stable; the same id again means "replace" (streaming)
  role: "user" | "assistant" | "tool" | "notice";
  text: string;                     // markdown for assistant; one-line summary for tool
  clipped?: true;                   // text was cut at 4,000 characters (never set on tool summaries)
  ts: number;                       // epoch ms
  tool?: { name: string; status: "running" | "ok" | "error" };
};
```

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

Other shapes:

```ts
type SlashCommand = { name: string; description?: string; source: "extension" | "prompt" | "skill" }; // name is the invokable name without "/"
type ModelOption = { ref: string; name: string; levels: ThinkingLevel[] };                            // ref is "provider/id"
type PromptImage = { mimeType: "image/jpeg"; data: string };                                          // base64
```

A `prompt` may carry `images`: 1–4 `PromptImage`s, each `data` at most 1,500,000 characters. `text` may then be empty.

## Pairing payload

```json
{ "v": 2, "k": "<base64 pairing code>", "p": <port>, "h": [hosts…], "id": "<host UUID>", "name": "<host display name>" }
```

`k` is a 32-byte code that enrols one phone within 10 minutes. The lowercase v4 UUID belongs to the broker; the suggested name defaults to the machine hostname, limited to 1–64 ASCII letters, digits, dots, underscores and hyphens. All fields are required.

## Extension ↔ broker protocol

Newline-delimited JSON over the Unix socket. Every message has a `t` field. The socket is local and `0700`, so there is no encryption on this hop.

Extension → broker:

| `t` | Fields |
|---|---|
| `register` | `session: SessionInfo`, `version?` (the extension package's) |
| `status` | `status`, `lastLine?`, `context?` |
| `item` | `item: ChatItem` |
| `history` | `requestId`, `items: ChatItem[]`, `commands` (slash command list), `models?`, `earlier?: true` |
| `question` | `question: Question` |
| `question_closed` | `questionId` |
| `settled` | `outcome: "done" \| "error" \| "aborted"`, `preview`, `durationMs` |
| `pair` | `requestId` |
| `devices` | `requestId` |
| `revoke` | `requestId`, `name` (a device name, or `all`) |
| `shutdown` | — (the broker exits; sent by `service install` and `uninstall`) |
| `prompt_result` | `requestId`, `error?` (only for a `prompt` that had a `requestId`; see [Prompt delivery](design.md#prompt-delivery)) |

Broker → extension:

| `t` | Fields |
|---|---|
| `open` | `requestId` (reply with `history`) |
| `prompt` | `text`, `deliverAs: "steer" \| "followUp"`, `requestId?`, `images?` |
| `abort` | — |
| `new_session` | — |
| `end_session` | — |
| `configure` | `model?: "provider/id"`, `thinking?: ThinkingLevel` |
| `answer` | `questionId`, `value: AnswerValue` |
| `pair_result` | `requestId`, `qr: string` (terminal-rendered QR), `payload: PairingPayload` |
| `paired` | `name` (to the pi that asked for the code, when a phone uses it) |
| `devices_result` | `requestId`, `devices: { name, addedAt, lastSeen }[]` |
| `revoke_result` | `requestId`, `removed: string[]` |
| `pairing_error` | `requestId`, `reason` (instead of the result of a failed `pair`, `devices` or `revoke`) |

`reason` is one of `"permissions"` (a config file or directory has the wrong mode, type or access), `"pairing_file"` (`pairing.json` or `host-id` is damaged or newer), `"no_address"` (nothing to put in the payload's `h`) or `"failed"` (anything else). It carries no paths, keys or error text. An older extension ignores the message and times out; an extension reads an unknown reason as `"failed"`, and gets no reply from an older broker.

## Broker ↔ app protocol

WebSocket at `ws://<host>:<port>/`, the port from the pairing payload. Text frames only.

**Handshake**

1. On connect, the broker makes a new X25519 key pair for this connection and sends one plaintext frame: `{"t":"challenge","v":2,"c":"<base64 16 random bytes>","e":"<base64 32-byte public key>"}`.
2. Every later frame in both directions is `base64( nonce(24 bytes) ‖ secretbox(utf8(json), nonce, key) )`, where `json` is an envelope `{ "seq": n, "msg": { "t": ..., ... } }`.
3. The hello key is `HMAC-SHA256(key, utf8("cellpi-v2/hello\0") ‖ utf8(c) ‖ utf8(e))`, using the base64 strings of the challenge as received. `key` is the phone's device key, or the pairing code when it is not enrolled yet. The app sends `hello` `{ t: "hello", c: <the challenge>, e: "<its own new X25519 public key>", client: "cellpi-android/<version>" }` sealed with it. The broker tries each device key and the unexpired code; the one that opens the frame names the phone. No identifier is sent in the clear.
4. `shared` is `nacl.box.before` of the two per-connection keys (`Box.sharedKey` in pinenacl). Both peers derive the traffic keys as `HMAC-SHA256(helloKey, utf8(label) ‖ helloNonce ‖ shared)`, with `helloNonce` the first 24 decoded bytes of the hello frame. Use label `"cellpi-v2/app-to-broker\0"` for subsequent app frames and `"cellpi-v2/broker-to-app\0"` for all sealed broker frames. In all labels, `\0` is one NUL byte. The per-connection secret keys are never stored, so recorded traffic stays unreadable if a device key leaks later.
5. The broker closes with code `4001` when a frame does not open, `hello.c` does not match, `hello` is missing after 10 s, or `seq` is not exactly the previous `seq + 1`. Each direction starts at `seq: 1` per connection. Connection-specific keys prevent replay across connections, and the sequence check prevents replay within a connection.
6. After `hello` (or `enrol`, below), the broker sends `sessions`, then one `question` per pending question, then `synced`, so the app knows every open question without opening each session. A question absent at `synced` is no longer pending for that connection's host.

**Enrolment.** On a connection opened with the code, the broker accepts only `enrol` `{ t: "enrol", key: "<base64 32-byte device key>", name }` as the next frame (`seq: 2`; the app may send it right after `hello`). It stores the phone, deletes the code, replies `enrolled`, and continues as in step 6. The app makes the device key when it saves the pairing, so a lost reply needs no repair: it tries the device key first and the code second. Scanning or pasting the code already saved for that computer keeps the stored device key, whether or not enrolment finished.

Limits, so that a peer without the key cannot exhaust the broker: it refuses requests that carry an `Origin` header (browsers), holds at most 32 unauthenticated connections and 8 per address, drops one that sends more than 8 KiB before authenticating, accepts frames of at most 9 MiB, and destroys a connection 1 s after closing it if the peer does not answer.

Opening a frame authenticates it and checks the envelope has an integer `seq` and a `msg` field. The message remains untrusted until validated. The broker checks the sequence before validating the app message. Invalid messages are dropped with an `error` reply; the connection stays open.

Text limits: the broker accepts at most 20,000 UTF-16 code units per prompt, string answer, or questionnaire answer `value` and `label`; IDs keep their existing bounds. Count each transmitted string using JS/Dart string length (an emoji such as 😀 uses two units). The broker neither trims nor truncates text. The mobile app trims leading/trailing whitespace from prompts and questionnaire custom answers before counting and sending; plain input answers, select options and questionnaire preset values/labels are sent unchanged. Empty trimmed prompts and custom answers cannot be submitted; empty plain input answers remain allowed. Over-limit input stays editable with a visible reason, never silently truncated; buttons and keyboard submission share validation. Broker validation remains authoritative.

`earlier: true` means the conversation has items before the first one in `items`: they fell outside the 50-item window or were compacted. The broker keeps it, and sets it if it drops items itself. `earlier` and `clipped` are optional: a peer that does not know them ignores them, and a peer that does not send them shows no marker.

Chat history: after the first `sessions` snapshot on a connection, the app sends `open` for a live session with a fresh `requestId` (at most 128 characters), including on Retry. The broker uses a separate extension request ID, waits up to 5 s, and echoes the app ID in `history` (even when empty) or `history_error`. Send history before live items. Session removal invalidates requests and subscriptions. The app accepts only the current pending result for that session and connection, invalidates it on removal or disconnect, and offers Retry if no result arrives within 10 s. A missing session is ended only after an authoritative directory snapshot.

A phone requests single-chat subscriptions with `hello.visibleChat: true`; a supporting broker echoes `visibleChat: true` in that peer's `sessions` snapshots. For these peers, `open` supersedes every previous pending open and subscription, and `close` invalidates them all. A late history result cannot send history or subscribe after replacement or close. The broker keeps this state per connection. Older apps keep per-session subscriptions; a phone talking to an older broker still opens and refreshes the visible chat, never sends unsupported `close`, and ignores items for other chats locally.

App → broker:

| `t` | Fields |
|---|---|
| `hello` | `c`, `e`, `client`, `visibleChat?: true` |
| `enrol` | `key`, `name` (at most 64 characters) |
| `open` | `sessionId`, `requestId?` |
| `close` | — (only after `sessions.visibleChat` is true) |
| `prompt` | `sessionId`, `text`, `deliverAs?: "steer" \| "followUp"` (the broker defaults to `followUp`; the extension ignores it when pi is idle), `requestId?`, `images?` |
| `abort` | `sessionId` |
| `new_session` | `sessionId` (only for a session with `control`) |
| `end_session` | `sessionId` (only for a session with `control`) |
| `configure` | `sessionId`, `model?: "provider/id"`, `thinking?: ThinkingLevel` |
| `answer` | `sessionId`, `questionId`, `value: AnswerValue` |
| `folders` | `requestId`, `query` (at most 512 characters; only after `sessions.canStart`) |
| `start` | `requestId`, `path` (at most 4096 characters), `trust?: true`; only after `sessions.canStart` |

Broker → app:

| `t` | Fields |
|---|---|
| `challenge` | plaintext, see above |
| `enrolled` | — (the phone's device key is stored) |
| `sessions` | `sessions: SessionSummary[]`, `visibleChat?: true` (negotiated), `canStart?: true`; full directory sorted by `updatedAt` desc; item-driven updates are coalesced |
| `history` | `sessionId`, `requestId` (when supplied), `items: ChatItem[]`, `questions: Question[]` (pending), `commands` (slash command list), `models?`, `earlier?: true` |
| `history_error` | `sessionId`, `requestId` |
| `prompt_result` | `sessionId`, `requestId`, `outcome: "accepted" \| "rejected" \| "unknown"`, `error?` (only to the connection that sent the prompt) |
| `item` | `sessionId`, `item: ChatItem` (only for sessions this connection has `open`ed) |
| `question` | `sessionId`, `question: Question` (to every connection) |
| `question_closed` | `sessionId`, `questionId` |
| `synced` | — (once per connection, after the replayed questions) |
| `folders_result` | `requestId`, `folders: string[]` (only to the asking connection) |
| `start_result` | `requestId`, `sessionId?`, `error?`, `needsTrust?: true` (only to the asking connection) |
| `notify` | `sessionId`, `kind: "done" \| "error" \| "aborted" \| "waiting"`, `title`, `body`, `question?: Question` |
| `error` | `message` |
