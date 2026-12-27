export type Status = "idle" | "working" | "waiting" | "error";

export type ThinkingLevel = "off" | "minimal" | "low" | "medium" | "high" | "xhigh" | "max";

export type ModelOption = { ref: string; name: string; levels: ThinkingLevel[] };

export type SessionInfo = {
  id: string;
  pid: number;
  cwd: string;
  project: string;
  tmux: { pane: string; label: string } | null;
  model: string | null;
  thinking?: ThinkingLevel;
  images?: true;
  /** This extension accepts new_session and end_session. */
  control?: true;
};

export type PromptImage = { mimeType: "image/jpeg"; data: string };

export type ContextUsage = { tokens: number | null; window: number };

export type SessionSummary = SessionInfo & {
  context?: ContextUsage;
  status: Status;
  lastLine: string;
  updatedAt: number;
};

export type ChatItem = {
  id: string;
  role: "user" | "assistant" | "tool" | "notice";
  text: string;
  clipped?: true;
  ts: number;
  tool?: { name: string; status: "running" | "ok" | "error" };
};

export type Question = {
  id: string;
  kind: "select" | "confirm" | "input" | "questionnaire" | "view";
  title: string;
  message?: string;
  options?: string[];
  placeholder?: string;
  items?: QuestionnaireItem[];
  answerable: boolean;
};

export type QuestionnaireItem = {
  id: string;
  label: string;
  prompt: string;
  options: { value: string; label: string; description?: string }[];
  allowOther: boolean;
};

export type AnswerValue = string | boolean | { id: string; value: string; label: string }[] | null;

export type PairingPayload = {
  v: 2;
  /** The one-time pairing code. */
  k: string;
  p: number;
  h: string[];
  id: string;
  name: string;
};

export type PairedDevice = { name: string; addedAt: string; lastSeen: string };

export type SlashCommand = {
  name: string;
  description?: string;
  source: "extension" | "prompt" | "skill";
};

export type PromptOutcome = "accepted" | "rejected" | "unknown";

export type ExtToBroker =
  | { t: "register"; session: SessionInfo; version?: string }
  | { t: "shutdown" }
  | { t: "status"; status: Status; lastLine?: string; context?: ContextUsage }
  | { t: "item"; item: ChatItem }
  | {
      t: "history";
      requestId: string;
      items: ChatItem[];
      commands: SlashCommand[];
      models?: ModelOption[];
      earlier?: true;
    }
  | { t: "question"; question: Question }
  | { t: "question_closed"; questionId: string }
  | { t: "settled"; outcome: "done" | "error" | "aborted"; preview: string; durationMs: number }
  | { t: "pair"; requestId: string }
  | { t: "devices"; requestId: string }
  | { t: "revoke"; requestId: string; name: string }
  | { t: "prompt_result"; requestId: string; error?: string };

export type PairingFailure = "permissions" | "pairing_file" | "no_address" | "failed";

export type BrokerToExt =
  | { t: "open"; requestId: string }
  | {
      t: "prompt";
      text: string;
      deliverAs: "steer" | "followUp";
      requestId?: string;
      images?: PromptImage[];
    }
  | { t: "abort" }
  | { t: "new_session" }
  | { t: "end_session" }
  | { t: "configure"; model?: string; thinking?: ThinkingLevel }
  | { t: "answer"; questionId: string; value: AnswerValue }
  | { t: "pair_result"; requestId: string; qr: string; payload: PairingPayload }
  | { t: "paired"; name: string }
  | { t: "devices_result"; requestId: string; devices: PairedDevice[] }
  | { t: "revoke_result"; requestId: string; removed: string[] }
  | { t: "pairing_error"; requestId: string; reason: PairingFailure };

export type AppToBroker =
  | { t: "hello"; c: string; e: string; client: string; visibleChat?: true }
  | { t: "enrol"; key: string; name: string }
  | { t: "open"; sessionId: string; requestId?: string }
  | { t: "close" }
  | {
      t: "prompt";
      sessionId: string;
      text: string;
      deliverAs?: "steer" | "followUp";
      requestId?: string;
      images?: PromptImage[];
    }
  | { t: "abort"; sessionId: string }
  | { t: "new_session"; sessionId: string }
  | { t: "end_session"; sessionId: string }
  | { t: "configure"; sessionId: string; model?: string; thinking?: ThinkingLevel }
  | { t: "answer"; sessionId: string; questionId: string; value: AnswerValue }
  | { t: "folders"; requestId: string; query: string }
  | { t: "start"; requestId: string; path: string; trust?: true };

export type BrokerToApp =
  | { t: "challenge"; v: 2; c: string; e: string }
  | { t: "enrolled" }
  | { t: "sessions"; sessions: SessionSummary[]; visibleChat?: true; canStart?: true }
  | { t: "folders_result"; requestId: string; folders: string[] }
  | { t: "start_result"; requestId: string; sessionId?: string; error?: string; needsTrust?: true }
  | {
      t: "history";
      sessionId: string;
      requestId?: string;
      items: ChatItem[];
      questions: Question[];
      commands: SlashCommand[];
      models?: ModelOption[];
      earlier?: true;
    }
  | { t: "history_error"; sessionId: string; requestId: string }
  | {
      t: "prompt_result";
      sessionId: string;
      requestId: string;
      outcome: PromptOutcome;
      error?: string;
    }
  | { t: "item"; sessionId: string; item: ChatItem }
  | { t: "question"; sessionId: string; question: Question }
  | { t: "question_closed"; sessionId: string; questionId: string }
  | { t: "synced" }
  | {
      t: "notify";
      sessionId: string;
      kind: "done" | "error" | "aborted" | "waiting";
      title: string;
      body: string;
      question?: Question;
    }
  | { t: "error"; message: string };

export type Envelope = { seq: number; msg: AppToBroker | BrokerToApp };
