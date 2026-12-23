# 03 — broker: extension socket and session registry

- **Status:** done
- **Size:** M
- **Depends on:** 02

## Goal

The broker accepts pi extensions on the Unix socket, keeps a registry of sessions with their status, last line, recent items and pending questions, and exposes events the app server (04) and notifier (06) subscribe to.

## Read first

- `docs/design.md`: "Constants", "Session model", "Chat items", "Extension ↔ broker protocol"
- Node docs: `net.createServer`, `readline` (or manual line splitting), `fs.mkdirSync` modes

## Do

1. `src/paths.ts`: resolves the socket path, state dir and config dir from `os.homedir()`. Tests can override the base dir.
2. `src/ext-server.ts`:
   - Create `~/.local/state/cellpi/` with mode `0700`. Remove a stale socket file before `listen`.
   - One connection = one extension. Parse NDJSON lines; ignore lines that aren't JSON objects with a string `t` (log the type only).
   - `send(conn, msg: BrokerToExt)` writes `JSON.stringify(msg) + "\n"`.
3. `src/registry.ts`: a class `Registry extends EventEmitter` holding, per connection:
   - `info: SessionInfo`, `status`, `lastLine`, `updatedAt`
   - `items`: a ring buffer of the last 50 `ChatItem`s, replacing by `id`
   - `questions: Map<questionId, Question>`
   Handles `register` (upsert, the same connection may change session id), `status`, `item` (also sets `lastLine` from the last line of assistant text, clipped to 120), `question`, `question_closed`, `settled` (sets status), connection close (drop).
   Emits: `sessions` (list changed), `item`, `question`, `question_closed`, `settled` — each with the session id.
   Methods for the app side: `list(): SessionSummary[]` (sorted by `updatedAt` desc), `requestHistory(sessionId): Promise<{ items, questions }>` (sends `open` with a `requestId`, resolves on the matching `history`, rejects after 5 s), `prompt(sessionId, text, deliverAs)`, `abort(sessionId)`, `answer(sessionId, questionId, value)`. Unknown session → returns `false`.
4. `src/main.ts`: starts the ext server with a registry. The app server comes in 04.
5. Test: start the server on a temp dir, connect two fake extensions with `net.connect`, register two sessions, send status/item/question, assert `list()` and emitted events, close one connection and assert it disappears.

## Done when

- [x] `vp check` and `vp test` pass.
- [x] The socket directory is created with mode `0700` (asserted in the test).
