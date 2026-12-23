# 08 — extension: register, status, chat items, history, prompt, abort

- **Status:** done
- **Size:** L
- **Depends on:** 02 (types). Runs against the broker from 03/04, but doesn't need them for its own tests.

## Goal

Every interactive pi session reports itself to the broker and obeys `open`, `prompt` and `abort`.

## Read first

- `docs/design.md`: "Session model", "Chat items", "Extension ↔ broker protocol", "Constants"
- pi docs in the installed package (`dirname "$(readlink -f "$(which pi)")"`, then find `docs/`): `extensions.md` sections "Long-lived resources and shutdown", "session_start", "session_shutdown", "agent_start / agent_end / agent_before_settle / agent_settled", "ui_prompt_start / ui_prompt_end", "message_start / message_update / message_end", "tool_execution_start / …", "model_select", "ctx.sessionManager", "ctx.isIdle() / ctx.abort()", "pi.sendUserMessage", "pi.exec"; plus `message-types.md` and `session-format.md`
- Reference implementation for outcome and preview: `~/.pi/agent/extensions/pi-notify/index.ts` (`assistantOutcome`)

## Constraints

- External runtime imports are limited to Node built-ins and host-provided `@earendil-works/*` modules. Relative imports within this extension are allowed. Use `import type` for anything from `@cellpi/protocol`. pi loads this package from a local path and installs nothing for it.
- Start nothing in the factory. Open a fresh connection in `session_start` and close it in `session_shutdown` (idempotent), including when pi switches sessions.
- Stay silent in child pi processes (`process.env.PI_CHILD`) and when `ctx.mode !== "tui"`.
- A missing broker must never break pi: retry the socket every 5 s quietly, and drop outgoing messages while disconnected (re-`register` on reconnect).

## Do

1. `src/link.ts`: a socket client to `~/.local/state/cellpi/broker.sock` with NDJSON framing, `send(msg: ExtToBroker)`, `onMessage(cb)`, auto-reconnect.
2. `src/index.ts`, the extension factory:
   - Keep the latest `ctx` from every handler in a variable; socket handlers act through it.
   - `session_start` → connect; `register` with `SessionInfo`. The tmux label comes from `pi.exec("tmux", ["display-message", "-p", "-t", process.env.TMUX_PANE, "#S:#I #W"])` when `TMUX_PANE` is set; on failure, `tmux: null`.
   - `model_select` → `register` again.
   - `agent_start` → `status: working`, remember the start time.
   - `agent_end` → compute the outcome and preview like pi-notify does.
   - `agent_settled` → `settled { outcome, preview, durationMs }` and `status` per the design table.
   - `ui_prompt_start` / `ui_prompt_end` → `status: waiting` / back (coalescing as the pi docs describe).
   - `message_start` / `message_update` / `message_end` → `item`s per "Chat items"; throttle updates to 250 ms per message id; always send on `message_end`.
   - `tool_execution_start` / `tool_execution_end` → tool `item`s with `id = toolCallId`.
   - Broker `open` → build up to 50 items from `ctx.sessionManager.buildContextEntries()` with the same mapping → `history`.
   - Broker `prompt` → `pi.sendUserMessage(text)` when `ctx.isIdle()`, else `pi.sendUserMessage(text, { deliverAs })`.
   - Broker `abort` → `ctx.abort()`.
3. `src/map.ts`: pure functions `messageToItem`, `toolStartToItem`, `toolEndToItem`, `entriesToItems`, `outcomeOf`. Unit test these with small hand-made inputs shaped like the pi docs' message types.
4. Manual check: add the package path to `~/.pi/agent/settings.json` `packages` **only after asking the user**, run the broker from 03, start pi in tmux, and confirm the broker logs `register`, `status` and `item`.

## Done when

- [x] `vp check` and `vp test` pass.
- [x] Runtime imports in `packages/extension/src/*.ts` are relative, `node:`, or host-provided `@earendil-works/` imports.
- [x] The manual check is recorded in Notes.

## Notes

Pi 1.7.0 recreates extension runtimes on `/new`, `/resume`, and `/fork`. The design now follows this lifecycle: the new session registers on a fresh socket, while model changes re-register on the existing socket.

With user approval, installed the local package via `pi install` and ran a separate tmux session with `--no-session --no-tools`. The running broker logged `register`, `status`, `item`, and `settled`. The test session exited cleanly; the extension remains enabled.
