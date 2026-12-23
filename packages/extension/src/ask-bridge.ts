import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import type { QuestionnaireItem } from "@cellpi/protocol";
import type { Questions } from "./questions.ts";

function isOption(value: unknown): value is QuestionnaireItem["options"][number] {
  return (
    typeof value === "object" &&
    value !== null &&
    "value" in value &&
    typeof value.value === "string" &&
    "label" in value &&
    typeof value.label === "string" &&
    (!("description" in value) || typeof value.description === "string")
  );
}

function isItem(value: unknown): value is QuestionnaireItem {
  return (
    typeof value === "object" &&
    value !== null &&
    "id" in value &&
    typeof value.id === "string" &&
    "label" in value &&
    typeof value.label === "string" &&
    "prompt" in value &&
    typeof value.prompt === "string" &&
    "options" in value &&
    Array.isArray(value.options) &&
    value.options.every(isOption) &&
    "allowOther" in value &&
    typeof value.allowOther === "boolean"
  );
}

export function connectAskBridge(events: ExtensionAPI["events"], questions: Questions) {
  const closePrompt = events.on("pi-ask:prompt", (data) => {
    if (
      typeof data !== "object" ||
      data === null ||
      !("requestId" in data) ||
      typeof data.requestId !== "string" ||
      !("questions" in data) ||
      !Array.isArray(data.questions) ||
      !data.questions.every(isItem)
    ) {
      return;
    }
    const requestId = data.requestId;
    questions.openQuestionnaire(requestId, data.questions, (answers) => {
      events.emit("pi-ask:answer", { requestId, answers });
    });
  });
  const closeClosed = events.on("pi-ask:closed", (data) => {
    if (
      typeof data === "object" &&
      data !== null &&
      "requestId" in data &&
      typeof data.requestId === "string"
    ) {
      questions.closeQuestionnaire(data.requestId);
    }
  });
  return () => {
    closePrompt();
    closeClosed();
  };
}
