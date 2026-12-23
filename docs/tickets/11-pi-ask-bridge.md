# 11 — pi-ask: event-bus bridge (setthemacup repo)

- **Status:** done
- **Size:** M
- **Depends on:** 09

## Goal

The `ask_user_question` questionnaire (local extension `pi-ask` in the setthemacup repo) can be answered from the phone.

## Where

- `~/.setup/dotfiles/pi/.pi/agent/extensions/pi-ask/index.ts` (linked to `~/.pi/agent/extensions/pi-ask/`). Follow `~/.setup/AGENTS.md`.
- `packages/extension/src/questions.ts` in cellpi.

## Read first

- `docs/design.md`: "Questions" (the `pi-ask:*` events and the `questionnaire` question kind)
- pi docs `extensions.md`: "pi.events"
- `pi-ask/index.ts` in full, especially the `ctx.ui.custom<QuestionnaireResult>` call and how `done(...)` builds the result

## Do

1. In `pi-ask`, inside the `custom` factory: emit `pi.events.emit("pi-ask:prompt", { requestId, questions })` with the normalised questions. Subscribe to `pi-ask:answer`; for a matching `requestId`, build the same `QuestionnaireResult` a terminal submit would (answers by question id) and call `done(result)`. On any close (terminal submit, cancel, or remote answer), emit `pi-ask:closed { requestId }` and unsubscribe. Nothing else changes, and pi-ask behaves the same with cellpi absent.
2. In cellpi's extension: on `pi-ask:prompt`, add a `questionnaire` question (id = `requestId`, `items` = questions, `answerable: true`) and send it. On `pi-ask:closed`, send `question_closed`. On a broker `answer` for that id, emit `pi-ask:answer { requestId, answers: value }`; on `null`, emit an empty answers array, which pi-ask treats as cancel. Read pi-ask's cancel shape first and match it.
3. The `custom` wrapper from 09 must not also report this dialog as a `view` question. Skip the view question while a `pi-ask:prompt` is open.

## Done when

- [x] `cd ~/.setup/installer && pnpm typecheck` passes. It does not cover extensions; tested the terminal flow separately.
- [x] CellPi `vp check` and `vp test` pass.
- [x] Manual: a test client answered `ask_user_question`; the questionnaire closed and the tool result included the answer (see Notes).

## Notes

In an isolated Pi/tmux session, the authenticated test client received one `questionnaire` question, not a duplicate `view`. Answering Blue closed the terminal dialog and the tool result reported Blue. In a second session without CellPi loaded, pressing Enter submitted the selected terminal response as before. The companion `setthemacup` commit is `a9f4349`.
