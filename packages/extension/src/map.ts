import type { MessageStartEvent, SessionEntry } from "@earendil-works/pi-coding-agent";
import type { ChatItem, ExtToBroker } from "@cellpi/protocol";

type Message = MessageStartEvent["message"];
type Content = Extract<Message, { role: "user" | "assistant" }>["content"];
type ToolEvent = { toolCallId: string; toolName: string };
type Outcome = Pick<Extract<ExtToBroker, { t: "settled" }>, "outcome" | "preview">;

function textParts(content: Content): string[] {
  if (typeof content === "string") return [content];
  return content.flatMap((part) => (part.type === "text" ? [part.text] : []));
}

export function clipText(text: string): Pick<ChatItem, "text" | "clipped"> {
  return text.length > 4_000 ? { text: text.slice(0, 4_000), clipped: true } : { text };
}

export function messageToItem(id: string, message: Message): ChatItem | null {
  if (message.role !== "assistant" && message.role !== "user") return null;
  const parts = textParts(message.content);
  if (message.role === "user" && typeof message.content !== "string") {
    for (const part of message.content) if (part.type === "image") parts.push("[Image]");
  }
  const text = parts.join("\n");
  return text ? { id, role: message.role, ...clipText(text), ts: message.timestamp } : null;
}

export function messageErrorToItem(id: string, message: Message): ChatItem | null {
  if (message.role !== "assistant" || message.stopReason !== "error" || !message.errorMessage) {
    return null;
  }
  return {
    id: `${id}:error`,
    role: "notice",
    ...clipText(message.errorMessage),
    ts: message.timestamp,
  };
}

function toolArgs(args: unknown): string {
  if (typeof args === "string") return args;
  if (args === null || typeof args !== "object") return "";
  if ("command" in args && typeof args.command === "string") return args.command;
  if ("path" in args && typeof args.path === "string") return args.path;
  return Object.keys(args).join(", ");
}

export function toolStartToItem(event: ToolEvent & { args: unknown }, ts: number): ChatItem {
  const args = toolArgs(event.args).replace(/\s+/g, " ").trim();
  return {
    id: event.toolCallId,
    role: "tool",
    text: (args ? `${event.toolName}: ${args}` : event.toolName).slice(0, 120),
    ts,
    tool: { name: event.toolName, status: "running" },
  };
}

export function toolEndToItem(
  event: ToolEvent & { isError: boolean },
  ts: number,
  start?: ChatItem,
): ChatItem {
  return {
    id: event.toolCallId,
    role: "tool",
    text: start?.text ?? event.toolName.slice(0, 120),
    ts: start?.ts ?? ts,
    tool: { name: event.toolName, status: event.isError ? "error" : "ok" },
  };
}

export function entriesToItems(entries: SessionEntry[]): { items: ChatItem[]; earlier?: true } {
  const items = new Map<string, ChatItem>();
  const seen = new Set<string>();
  function retain(item: ChatItem | null) {
    if (!item) return;
    if (!items.has(item.id)) {
      // An evicted ID stays in its original position, outside the window.
      if (seen.has(item.id)) return;
      seen.add(item.id);
      if (items.size === 50) {
        const oldest = items.keys().next();
        if (!oldest.done) items.delete(oldest.value);
      }
    }
    items.set(item.id, item);
  }
  let compacted = false;
  for (const entry of entries) {
    compacted ||= entry.type === "compaction";
    if (entry.type !== "message") continue;
    const { message } = entry;
    retain(messageToItem(entry.id, message));
    retain(messageErrorToItem(entry.id, message));
    if (message.role === "assistant") {
      for (const part of message.content) {
        if (part.type !== "toolCall") continue;
        retain(
          toolStartToItem(
            { toolCallId: part.id, toolName: part.name, args: part.arguments },
            message.timestamp,
          ),
        );
      }
    } else if (message.role === "toolResult") {
      retain(toolEndToItem(message, message.timestamp, items.get(message.toolCallId)));
    }
  }
  const omitted = compacted || seen.size > items.size;
  return { items: [...items.values()], ...(omitted ? { earlier: true as const } : {}) };
}

export function outcomeOf(messages: Message[]): Outcome {
  const assistant = messages.findLast((message) => message.role === "assistant");
  if (assistant?.stopReason === "aborted" || assistant?.stopReason === "error") {
    return {
      outcome: assistant.stopReason,
      preview: (assistant.errorMessage ?? "Agent stopped").slice(0, 100),
    };
  }
  if (!assistant) return { outcome: "done", preview: "Ready for input" };
  const preview = textParts(assistant.content)
    .join(" ")
    .replace(/\*\*Touched:\*\*[\s\S]*$/, "")
    .trim()
    .slice(0, 100);
  return { outcome: "done", preview: preview || "Ready for input" };
}
