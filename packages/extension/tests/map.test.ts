import type { MessageStartEvent, SessionEntry } from "@earendil-works/pi-coding-agent";
import { expect, test } from "vite-plus/test";
import {
  entriesToItems,
  messageToItem,
  outcomeOf,
  toolEndToItem,
  toolStartToItem,
} from "../src/map.ts";

type Assistant = Extract<MessageStartEvent["message"], { role: "assistant" }>;
const assistant: Assistant = {
  role: "assistant",
  content: [
    { type: "thinking", thinking: "Hidden" },
    { type: "text", text: "Visible" },
    { type: "toolCall", id: "tool-1", name: "read", arguments: { path: "notes.md" } },
  ],
  api: "anthropic-messages",
  provider: "anthropic",
  model: "claude",
  timestamp: 10,
  stopReason: "toolUse",
  usage: {
    input: 0,
    output: 0,
    cacheRead: 0,
    cacheWrite: 0,
    totalTokens: 0,
    cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0 },
  },
};

test("maps visible content and summarizes the final assistant outcome", () => {
  expect(messageToItem("message-1", assistant)).toEqual({
    id: "message-1",
    role: "assistant",
    text: "Visible",
    ts: 10,
  });
  expect(outcomeOf([assistant])).toEqual({ outcome: "done", preview: "Visible" });
  const error = { ...assistant, stopReason: "error", errorMessage: "Failed" } as const;
  expect(outcomeOf([assistant, error])).toEqual({ outcome: "error", preview: "Failed" });
});

test("keeps partial assistant text and its error notice in history", () => {
  const entries: SessionEntry[] = [
    {
      type: "message",
      id: "answer",
      parentId: null,
      timestamp: "2026-01-01T00:00:00Z",
      message: {
        ...assistant,
        content: [{ type: "text", text: "Partial text" }],
        stopReason: "error",
        errorMessage: "Connection lost",
      },
    },
  ];
  expect(entriesToItems(entries).items).toEqual([
    { id: "answer", role: "assistant", text: "Partial text", ts: 10 },
    { id: "answer:error", role: "notice", text: "Connection lost", ts: 10 },
  ]);
});

test("replaces a running tool with the completed result using its call ID", () => {
  const event = { toolCallId: "tool-1", toolName: "bash" };
  const running = toolStartToItem({ ...event, args: { command: "ls\n pwd" } }, 10);
  expect(running).toEqual({
    id: "tool-1",
    role: "tool",
    text: "bash: ls pwd",
    ts: 10,
    tool: { name: "bash", status: "running" },
  });
  expect(toolEndToItem({ ...event, isError: true }, 11, running)).toEqual({
    ...running,
    tool: { name: "bash", status: "error" },
  });
});

test("rebuilds the active context as up to 50 recent items without tool output", () => {
  const base = { type: "message", parentId: null, timestamp: "2026-01-01T00:00:00Z" } as const;
  const entries: SessionEntry[] = Array.from({ length: 50 }, (_, index) => ({
    ...base,
    id: `entry-${index}`,
    message: { role: "user", content: "Question", timestamp: index },
  }));
  entries.push(
    { ...base, id: "answer", message: assistant },
    {
      ...base,
      id: "result",
      message: {
        role: "toolResult",
        toolCallId: "tool-1",
        toolName: "read",
        content: [{ type: "text", text: "Do not show this output" }],
        isError: false,
        timestamp: 11,
      },
    },
  );
  const { items, earlier } = entriesToItems(entries);
  expect(earlier).toBe(true);
  expect(items).toHaveLength(50);
  expect(items[0]?.id).toBe("entry-2");
  expect(items.at(-1)).toEqual({
    id: "tool-1",
    role: "tool",
    text: "read: notes.md",
    ts: 10,
    tool: { name: "read", status: "ok" },
  });
});

test("keeps exact recent history with late results on both sides of the cutoff", () => {
  const base = { type: "message", parentId: null, timestamp: "2026-01-01T00:00:00Z" } as const;
  const oldUsers: SessionEntry[] = Array.from({ length: 5_000 }, (_, i) => ({
    ...base,
    id: `old-${i}`,
    message: { role: "user", content: "Old text", timestamp: i },
  }));
  const recent = Array.from({ length: 47 }, (_, i) => ({
    id: `recent-${i}`,
    role: "user" as const,
    text: `Recent ${i}`,
    ts: 6_000 + i,
  }));
  const empty: SessionEntry[] = Array.from({ length: 80 }, (_, i) => ({
    ...base,
    id: `empty-${i}`,
    message: { ...assistant, content: [{ type: "thinking", thinking: "Hidden" }] },
  }));

  const entries: SessionEntry[] = [
    { ...base, id: "old-call", message: assistant },
    ...oldUsers,
    {
      ...base,
      id: "kept-call",
      message: {
        ...assistant,
        content: [
          { type: "toolCall", id: "kept-tool", name: "read", arguments: { path: "kept.md" } },
        ],
        timestamp: 5_999,
      },
    },
    ...recent.map(({ id, text, ts }) => ({
      ...base,
      id,
      message: { role: "user" as const, content: text, timestamp: ts },
    })),
    {
      ...base,
      id: "partial",
      message: {
        ...assistant,
        content: [{ type: "text", text: "Partial answer" }],
        stopReason: "error",
        errorMessage: "Failed",
        timestamp: 6_050,
      },
    },
    ...empty,
    ...["kept-tool", "tool-1"].map((toolCallId) => ({
      ...base,
      id: `result-${toolCallId}`,
      message: {
        role: "toolResult" as const,
        toolCallId,
        toolName: "read",
        content: [{ type: "text" as const, text: "Do not show output" }],
        isError: toolCallId === "kept-tool",
        timestamp: 7_000,
      },
    })),
  ];
  expect(entriesToItems(entries).items).toEqual([
    {
      id: "kept-tool",
      role: "tool",
      text: "read: kept.md",
      ts: 5_999,
      tool: { name: "read", status: "error" },
    },
    ...recent,
    { id: "partial", role: "assistant", text: "Partial answer", ts: 6_050 },
    { id: "partial:error", role: "notice", text: "Failed", ts: 6_050 },
  ]);
});

test("marks each image of a phone or terminal prompt", () => {
  const image = { type: "image" as const, data: "aGk=", mimeType: "image/jpeg" };
  const content = [{ type: "text" as const, text: "Look" }, image, image];
  const text = (parts: (typeof content)[number][]) =>
    messageToItem("1", { role: "user", content: parts, timestamp: 1 })?.text;
  expect(text(content)).toBe("Look\n[Image]\n[Image]");
  expect(text([image])).toBe("[Image]");
});

test("marks only text cut at the limit and history with items left out", () => {
  const user = (content: string) => messageToItem("1", { role: "user", content, timestamp: 1 });
  expect(user("x".repeat(4_000))).toEqual({
    id: "1",
    role: "user",
    text: "x".repeat(4_000),
    ts: 1,
  });
  expect(user("x".repeat(4_001))).toMatchObject({ text: "x".repeat(4_000), clipped: true });

  const base = { type: "message", parentId: null, timestamp: "2026-01-01T00:00:00Z" } as const;
  const entries: SessionEntry[] = Array.from({ length: 50 }, (_, index) => ({
    ...base,
    id: `entry-${index}`,
    message: { role: "user", content: "Question", timestamp: index },
  }));
  expect(entriesToItems(entries).earlier).toBeUndefined();
  const compaction: SessionEntry = {
    type: "compaction",
    id: "compaction",
    parentId: null,
    timestamp: "2026-01-01T00:00:00Z",
    summary: "Summary",
    firstKeptEntryId: "entry-49",
    tokensBefore: 10,
  };
  expect(entriesToItems([compaction, entries[49]!]).earlier).toBe(true);
});
