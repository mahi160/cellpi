import { randomUUID } from "node:crypto";
import { basename } from "node:path";
import type {
  ExtensionContext,
  ExtensionFactory,
  MessageStartEvent,
  UIPromptStartEvent,
} from "@earendil-works/pi-coding-agent";
import type {
  BrokerToExt,
  ChatItem,
  ExtToBroker,
  PairingFailure,
  SessionInfo,
  Status,
  ThinkingLevel,
} from "@cellpi/protocol";
import { connectAskBridge } from "./ask-bridge.ts";
import { createLink, thinkingLevels } from "./link.ts";
import {
  clipText,
  entriesToItems,
  messageErrorToItem,
  messageToItem,
  outcomeOf,
  toolEndToItem,
  toolStartToItem,
} from "./map.ts";
import { pairingOverlay, pairingTextOverlay } from "./pairing-overlay.ts";
import { Questions } from "./questions.ts";
import { bundle, nodePath, packageVersion } from "./start-broker.ts";

type Reply = Extract<
  BrokerToExt,
  { t: "pair_result" | "devices_result" | "revoke_result" | "pairing_error" }
>;
type PairingRequest = Extract<ExtToBroker, { t: "pair" | "devices" | "revoke" }>;

const pairingCommand = "cellpi";
const pairingDescription = "Pair a phone with CellPi or check the broker connection";
const usage =
  "Usage: /cellpi [pair [text]|devices|revoke <name>|revoke all|status|service install|service uninstall]";
const pairingFailures: Record<PairingFailure, string> = {
  permissions:
    "~/.config/cellpi must be your own directory with mode 0700, and pairing.json and host-id in it regular files with mode 0600. Fix them and try again.",
  pairing_file:
    "pairing.json or host-id in ~/.config/cellpi is damaged or from a newer version, and was left unchanged. Update pi-cellpi, or move that file aside and pair again.",
  no_address:
    "No reachable address found. Connect this computer to Wi-Fi or Tailscale and try again.",
  failed:
    "The broker couldn't do that. Check that ~/.config/cellpi is writable and the disk has space; see ~/.local/state/cellpi/broker.log.",
};
const commandPriority = { extension: 0, skill: 1, prompt: 2 };

const cellpi: ExtensionFactory = (pi) => {
  if (process.env.PI_CHILD || process.env.CELLPI_DISABLE === "1") return;
  if (process.platform === "win32") {
    pi.registerCommand(pairingCommand, {
      description: pairingDescription,
      handler: async (_, ctx) => ctx.ui.notify("CellPi needs macOS or Linux.", "warning"),
    });
    return;
  }

  const link = createLink();
  const version = packageVersion();
  const questions = new Questions((message) => {
    link.send(message);
    sendStatus();
  });
  const activeMessages = new Map<"assistant" | "user", { id: string; lastSent: number }>();
  const activeTools = new Map<string, ChatItem>();
  let current: ExtensionContext | undefined;
  let restoreNotify: (() => void) | undefined;
  let disconnectAskBridge: (() => void) | undefined;
  let tmux: SessionInfo["tmux"] = null;
  let status: Status = "idle";
  let prompting: UIPromptStartEvent["kind"] | undefined;
  let startedAt: number | undefined;
  let outcome = outcomeOf([]);
  let pending: { id: string; finish: (reply?: Reply) => void } | undefined;

  function updateContext(ctx: ExtensionContext): boolean {
    if (!current) return false;
    current = ctx;
    return true;
  }

  function sendStatus() {
    const usage = current?.getContextUsage();
    link.send({
      t: "status",
      // A custom component counts only when the question wrapper reports it.
      status: (prompting && prompting !== "custom") || questions.hasPending ? "waiting" : status,
      ...(usage ? { context: { tokens: usage.tokens, window: usage.contextWindow } } : {}),
    });
  }

  function register() {
    if (!current) return;
    const { sessionManager, cwd, model } = current;
    link.send({
      t: "register",
      version,
      session: {
        id: sessionManager.getSessionId(),
        pid: process.pid,
        cwd,
        project: basename(cwd),
        tmux,
        model: model ? modelRef(model) : null,
        thinking: pi.getThinkingLevel(),
        images: true,
        control: true,
      },
    });
    sendStatus();
  }

  function notice(text: string) {
    link.send({
      t: "item",
      item: { id: randomUUID(), role: "notice", ...clipText(text), ts: Date.now() },
    });
  }

  function modelRef(model: { provider: string; id: string }) {
    return `${model.provider}/${model.id}`;
  }

  function modelOptions(ctx: ExtensionContext) {
    const scoped = ctx.scopedModels.map((entry) => entry.model);
    return (scoped.length ? scoped : ctx.modelRegistry.getAvailable()).map((model) => ({
      ref: modelRef(model),
      name: model.name,
      // Mirrors pi-ai's getSupportedThinkingLevels, which this package does not depend on.
      levels: model.reasoning
        ? thinkingLevels.filter((level) => {
            const mapped = model.thinkingLevelMap?.[level];
            if (mapped === null) return false;
            return mapped !== undefined || (level !== "xhigh" && level !== "max");
          })
        : ["off" as const],
    }));
  }

  async function configure(ref?: string, thinking?: ThinkingLevel) {
    if (ref) {
      const model = current?.modelRegistry.getAvailable().find((item) => modelRef(item) === ref);
      if (model) {
        pi.events.emit("cellpi:model", { ref });
        await pi.setModel(model).catch(() => false);
      }
      const now = current?.model ? modelRef(current.model) : "no model";
      if (now !== ref) notice(`Couldn't switch to ${ref}; this session is on ${now}.`);
    }
    if (thinking) pi.setThinkingLevel(thinking);
  }

  function catalog() {
    const commands = new Map<string, ReturnType<typeof pi.getCommands>[number]>();
    for (const command of pi.getCommands()) {
      const previous = commands.get(command.name);
      if (!previous || commandPriority[command.source] < commandPriority[previous.source]) {
        commands.set(command.name, command);
      }
    }
    return commands;
  }

  function isLocalCommand(name: string, command?: ReturnType<typeof pi.getCommands>[number]) {
    return (
      name === pairingCommand ||
      (/^cellpi:\d+$/.test(name) &&
        command?.source === "extension" &&
        command.description === pairingDescription)
    );
  }

  link.onMessage((message) => {
    if (!current) return;
    switch (message.t) {
      case "open":
        link.send({
          t: "history",
          requestId: message.requestId,
          ...entriesToItems(current.sessionManager.buildContextEntries()),
          models: modelOptions(current),
          commands: [...catalog().values()]
            .filter((command) => !isLocalCommand(command.name, command))
            .map(({ name, description, source }) => ({ name, description, source })),
        });
        break;
      case "prompt": {
        const { text, deliverAs, requestId, images } = message;
        const result = (error?: string) => {
          if (requestId) link.send({ t: "prompt_result", requestId, error });
          else if (error) notice(error);
        };
        const match = /^\/[^\s]+/.exec(text)?.[0];
        const name = match?.slice(1);
        const command = name ? catalog().get(name) : undefined;
        if (name && isLocalCommand(name, command)) {
          result("Run /cellpi in the terminal.");
          break;
        }
        if (command && images) {
          result("A command can't take images.");
          break;
        }
        const idle = current.isIdle();
        if (command && (!idle || status === "working" || prompting || questions.hasPending)) {
          result("Pi is busy; the command was not run.");
          break;
        }
        const content = images
          ? [
              ...(text ? [{ type: "text" as const, text }] : []),
              ...images.map((image) => ({ type: "image" as const, ...image })),
            ]
          : text;
        try {
          if (command && match) {
            const normalized =
              text.length === match.length ? text : `${match} ${text.slice(match.length + 1)}`;
            pi.sendUserMessage(normalized, { expandPromptTemplates: true });
          } else if (idle) pi.sendUserMessage(content);
          else pi.sendUserMessage(content, { deliverAs });
          result();
        } catch {
          result("Could not deliver the phone prompt");
        }
        break;
      }
      case "abort":
        current.abort();
        break;
      case "new_session": {
        // A dialog blocks pi from replacing the session.
        if (prompting || questions.hasPending) {
          notice("Answer the question first.");
          break;
        }
        // newSession() exists only in a command; ours may be registered as cellpi:N.
        const own = pi
          .getCommands()
          .find((c) => c.source === "extension" && c.description === pairingDescription);
        if (own) pi.sendUserMessage(`/${own.name} new`, { expandPromptTemplates: true });
        break;
      }
      case "end_session":
        for (const question of questions.list()) questions.answer(question.id, null);
        current.abort();
        current.shutdown();
        break;
      case "configure":
        // /new or a reload can replace the session while the model switches.
        configure(message.model, message.thinking).catch(() => {});
        break;
      case "answer":
        questions.answer(message.questionId, message.value);
        break;
      case "pair_result":
      case "devices_result":
      case "revoke_result":
      case "pairing_error":
        if (pending?.id === message.requestId) pending.finish(message);
        break;
      case "paired":
        current.ui.notify(`CellPi: paired ${message.name}.`);
        break;
    }
  });

  const pairingOptions: Parameters<typeof pi.registerCommand>[1] = {
    description: pairingDescription,
    handler: async (args, ctx) => {
      if (!updateContext(ctx)) return;
      const command = args.trim() || "status";
      if (command === "new") {
        await ctx.newSession();
        return;
      }
      if (command === "status") {
        const state = link.connected ? "connected" : "disconnected";
        ctx.ui.notify(
          [
            `CellPi ${version}: ${state}`,
            link.path,
            `session ${ctx.sessionManager.getSessionId()}`,
            ...(link.problem ? [link.problem] : []),
          ].join(" · "),
        );
        return;
      }
      const service = /^service\s+(install|uninstall)$/.exec(command)?.[1];
      if (service) {
        const run = await pi.exec(nodePath(), [bundle, service], { timeout: 20_000 });
        // Otherwise this session would start the broker again.
        if (service === "uninstall" && run.code === 0) link.close();
        const output = (run.code === 0 ? run.stdout : run.stderr || run.stdout).trim();
        ctx.ui.notify(`CellPi: ${output}`, run.code === 0 ? "info" : "error");
        return;
      }
      const asText = /^pair\s+text$/.test(command);
      const revoke = /^revoke\s+(\S+)$/.exec(command)?.[1];
      if (command !== "pair" && !asText && command !== "devices" && !revoke) {
        ctx.ui.notify(usage, "warning");
        return;
      }
      if (!(await link.ready(5_000))) {
        const reason = link.problem ?? "no broker answered";
        ctx.ui.notify(`CellPi: not connected: ${reason}.`, "error");
        return;
      }
      if (pending) {
        ctx.ui.notify("CellPi: pairing request already pending.", "warning");
        return;
      }

      const id = randomUUID();
      const request: PairingRequest = revoke
        ? { t: "revoke", requestId: id, name: revoke }
        : { t: command === "devices" ? "devices" : "pair", requestId: id };
      const result = await new Promise<Reply | undefined>((resolve) => {
        const timer = setTimeout(() => pending?.finish(), 5_000);
        pending = {
          id,
          finish(value) {
            clearTimeout(timer);
            pending = undefined;
            resolve(value);
          },
        };
        link.send(request);
      });
      if (!current) return;
      if (!result) {
        // A broker from before this version ignores what it does not know.
        ctx.ui.notify("CellPi: no response from the broker. Is it up to date?", "error");
        return;
      }
      if (result.t === "pairing_error") {
        ctx.ui.notify(`CellPi: ${pairingFailures[result.reason]}`, "error");
        return;
      }
      if (result.t === "devices_result") {
        const when = (iso: string) => new Date(iso).toLocaleString();
        ctx.ui.notify(
          result.devices.length
            ? result.devices
                .map((d) => `${d.name}: added ${when(d.addedAt)}, last seen ${when(d.lastSeen)}`)
                .join("\n")
            : "CellPi: no paired phones.",
        );
        return;
      }
      if (result.t === "revoke_result") {
        const removed = result.removed.join(", ");
        const all = removed
          ? `removed ${removed} and any unused code`
          : "no paired phones; any unused code is cancelled";
        const one = removed ? `removed ${removed}` : `no paired phone called ${revoke}`;
        ctx.ui.notify(`CellPi: ${revoke === "all" ? all : one}.`);
        return;
      }

      await ctx.ui.custom<void>(
        (tui, _theme, _keys, done) =>
          asText
            ? pairingTextOverlay(result.payload, done)
            : pairingOverlay(result.qr, result.payload.h, tui.terminal, done),
        { overlay: true, overlayOptions: { width: "100%" } },
      );
    },
  };
  pi.registerCommand(pairingCommand, pairingOptions);

  pi.on("session_start", async (_, ctx) => {
    if (ctx.mode !== "tui") return;
    current = ctx;
    const pane = process.env.TMUX_PANE;
    if (pane) {
      try {
        const result = await pi.exec("tmux", ["display-message", "-p", "-t", pane, "#S:#I #W"], {
          timeout: 1_000,
        });
        const label = result.stdout.trim();
        if (result.code === 0 && label) tmux = { pane, label };
      } catch {
        // The pane may disappear while Pi starts.
      }
    }
    if (!current) return;
    const { ui } = current;
    const original = ui.notify.bind(ui);
    const notify: typeof ui.notify = (message, type) => {
      original(message, type);
      notice(message);
    };
    ui.notify = notify;
    restoreNotify = () => {
      if (ui.notify === notify) ui.notify = original;
    };
    questions.install(ui);
    disconnectAskBridge = connectAskBridge(pi.events, questions);
    if (questions.problem) ui.notify(questions.problem, "warning");
    link.start(() => {
      register();
      for (const question of questions.list()) link.send({ t: "question", question });
    });
  });

  pi.on("session_shutdown", () => {
    current = undefined;
    restoreNotify?.();
    link.close();
    pending?.finish();
    disconnectAskBridge?.();
    questions.clear();
  });

  pi.on("model_select", (_, ctx) => {
    if (updateContext(ctx)) register();
  });

  pi.on("thinking_level_select", (_, ctx) => {
    if (updateContext(ctx)) register();
  });

  pi.on("turn_end", (_, ctx) => {
    if (updateContext(ctx)) sendStatus();
  });

  pi.on("session_compact", (_, ctx) => {
    if (updateContext(ctx)) sendStatus();
  });

  pi.on("agent_start", (_, ctx) => {
    if (!updateContext(ctx)) return;
    status = "working";
    // Retries and follow-ups start the agent again within one run.
    startedAt ??= Date.now();
    outcome = outcomeOf([]);
    sendStatus();
  });

  pi.on("agent_end", (event, ctx) => {
    if (updateContext(ctx)) outcome = outcomeOf(event.messages);
  });

  pi.on("agent_settled", (event, ctx) => {
    if (!updateContext(ctx)) return;
    const result =
      event.aborted && outcome.outcome !== "aborted"
        ? { outcome: "aborted" as const, preview: "Agent stopped" }
        : outcome;
    const durationMs = startedAt === undefined ? 0 : Date.now() - startedAt;
    startedAt = undefined;
    status = result.outcome === "error" ? "error" : "idle";
    link.send({ t: "settled", ...result, durationMs });
    sendStatus();
  });

  pi.on("ui_prompt_start", (event, ctx) => {
    if (!updateContext(ctx)) return;
    prompting = event.kind;
    sendStatus();
  });

  pi.on("ui_prompt_end", (_, ctx) => {
    if (!updateContext(ctx)) return;
    prompting = undefined;
    sendStatus();
  });

  function publishMessage(
    message: MessageStartEvent["message"],
    phase: "start" | "update" | "end",
  ) {
    if (message.role !== "user" && message.role !== "assistant") return;
    let stream = phase === "start" ? undefined : activeMessages.get(message.role);
    if (!stream) {
      stream = { id: randomUUID(), lastSent: -Infinity };
      activeMessages.set(message.role, stream);
    }
    if (phase === "end") activeMessages.delete(message.role);
    const now = Date.now();
    if (phase === "update" && now - stream.lastSent < 250) return;
    const item = messageToItem(stream.id, message);
    if (item) {
      stream.lastSent = now;
      link.send({ t: "item", item });
    }
    if (phase === "end") {
      const error = messageErrorToItem(stream.id, message);
      if (error) link.send({ t: "item", item: error });
    }
  }

  pi.on("message_start", (event, ctx) => {
    if (updateContext(ctx)) publishMessage(event.message, "start");
  });
  pi.on("message_update", (event, ctx) => {
    if (updateContext(ctx)) publishMessage(event.message, "update");
  });
  pi.on("message_end", (event, ctx) => {
    if (updateContext(ctx)) publishMessage(event.message, "end");
  });

  pi.on("tool_execution_start", (event, ctx) => {
    if (!updateContext(ctx)) return;
    const item = toolStartToItem(event, Date.now());
    activeTools.set(item.id, item);
    link.send({ t: "item", item });
  });
  pi.on("tool_execution_end", (event, ctx) => {
    if (!updateContext(ctx)) return;
    const item = toolEndToItem(event, Date.now(), activeTools.get(event.toolCallId));
    activeTools.delete(item.id);
    link.send({ t: "item", item });
  });
};

export default cellpi;
