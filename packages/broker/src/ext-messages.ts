import type { ExtToBroker } from "@cellpi/protocol";
import * as v from "valibot";

const thinking = v.picklist(["off", "minimal", "low", "medium", "high", "xhigh", "max"]);
const sessionInfo = v.object({
  id: v.string(),
  pid: v.number(),
  cwd: v.string(),
  project: v.string(),
  tmux: v.nullable(v.object({ pane: v.string(), label: v.string() })),
  model: v.nullable(v.string()),
  thinking: v.optional(thinking),
  images: v.optional(v.literal(true)),
  control: v.optional(v.literal(true)),
});
const status = v.picklist(["idle", "working", "waiting", "error"]);
const item = v.object({
  id: v.string(),
  role: v.picklist(["user", "assistant", "tool", "notice"]),
  text: v.string(),
  clipped: v.optional(v.literal(true)),
  ts: v.number(),
  tool: v.optional(v.object({ name: v.string(), status: v.picklist(["running", "ok", "error"]) })),
});
const questionnaireItem = v.object({
  id: v.string(),
  label: v.string(),
  prompt: v.string(),
  options: v.array(
    v.object({ value: v.string(), label: v.string(), description: v.optional(v.string()) }),
  ),
  allowOther: v.boolean(),
});
const question = v.object({
  id: v.string(),
  kind: v.picklist(["select", "confirm", "input", "questionnaire", "view"]),
  title: v.string(),
  message: v.optional(v.string()),
  options: v.optional(v.array(v.string())),
  placeholder: v.optional(v.string()),
  items: v.optional(v.array(questionnaireItem)),
  answerable: v.boolean(),
});
const command = v.object({
  name: v.string(),
  description: v.optional(v.string()),
  source: v.picklist(["extension", "prompt", "skill"]),
});
const message = v.variant("t", [
  v.object({
    t: v.literal("register"),
    session: sessionInfo,
    version: v.optional(v.string()),
  }),
  v.object({ t: v.literal("shutdown") }),
  v.object({
    t: v.literal("status"),
    status,
    lastLine: v.optional(v.string()),
    context: v.optional(v.object({ tokens: v.nullable(v.number()), window: v.number() })),
  }),
  v.object({ t: v.literal("item"), item }),
  v.object({
    t: v.literal("history"),
    requestId: v.string(),
    items: v.array(item),
    commands: v.array(command),
    models: v.optional(
      v.array(v.object({ ref: v.string(), name: v.string(), levels: v.array(thinking) })),
    ),
    earlier: v.optional(v.literal(true)),
  }),
  v.object({ t: v.literal("question"), question }),
  v.object({ t: v.literal("question_closed"), questionId: v.string() }),
  v.object({
    t: v.literal("settled"),
    outcome: v.picklist(["done", "error", "aborted"]),
    preview: v.string(),
    durationMs: v.number(),
  }),
  v.object({ t: v.literal("pair"), requestId: v.string() }),
  v.object({ t: v.literal("devices"), requestId: v.string() }),
  v.object({ t: v.literal("revoke"), requestId: v.string(), name: v.string() }),
  v.object({
    t: v.literal("prompt_result"),
    requestId: v.string(),
    error: v.optional(v.string()),
  }),
]);

export function parseExtensionLine(line: string): ExtToBroker | null {
  let input: unknown;
  try {
    input = JSON.parse(line);
  } catch {
    return null;
  }
  const result = v.safeParse(message, input);
  return result.success ? result.output : null;
}
