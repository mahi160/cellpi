import { Buffer } from "node:buffer";
import { once } from "node:events";
import {
  type BrokerToApp,
  type ChatItem,
  type Question,
  type SessionSummary,
  deriveHelloKey,
  deriveTrafficKeys,
  newChallenge,
  open,
  parseAppMessage,
  seal,
} from "@cellpi/protocol";
import WebSocket, { WebSocketServer } from "ws";
import type { Registry } from "./registry.ts";

export type Launcher = {
  folders: (query: string) => Promise<string[]>;
  start: (path: string) => Promise<{ sessionId: string } | { error: string }>;
};

type Peer = {
  incomingKey: Uint8Array;
  visibleChat: boolean;
  opened: Set<string>;
  pending: Map<string, object>;
  send: (message: BrokerToApp) => void;
};

export async function startAppServer({
  port,
  host,
  getKey,
  registry,
  launcher,
  onReady,
}: {
  port: number;
  host: string;
  getKey: () => Uint8Array | null;
  registry: Registry;
  launcher?: Launcher;
  onReady?: (port: number) => void;
}) {
  const peers = new Set<Peer>();
  const awaitingPong = new Set<WebSocket>();
  function sendSessions(peer: Peer, sessions: SessionSummary[]) {
    peer.send({
      t: "sessions",
      sessions,
      ...(peer.visibleChat ? { visibleChat: true } : {}),
      ...(launcher ? { canStart: true } : {}),
    });
  }
  const server = new WebSocketServer({ port, host, path: "/" });
  server.on("connection", (socket) => {
    console.info("app connected");
    let helloTimer: ReturnType<typeof setTimeout> | undefined;
    let peer: Peer | undefined;
    socket.on("error", () => socket.terminate());
    socket.on("pong", () => awaitingPong.delete(socket));
    socket.once("close", () => {
      console.info("app disconnected");
      clearTimeout(helloTimer);
      awaitingPong.delete(socket);
      if (peer) peers.delete(peer);
    });

    const challenge = newChallenge();
    socket.send(JSON.stringify({ t: "challenge", v: 1, c: challenge }));
    const pairingKey = getKey();
    const reject = () => socket.close(4001);
    if (!pairingKey || pairingKey.length !== 32) {
      reject();
      return;
    }

    const helloKey = deriveHelloKey(pairingKey, challenge);
    let lastIn = 0;
    helloTimer = setTimeout(reject, 10_000);
    socket.on("message", (data, binary) => {
      if (socket.readyState !== WebSocket.OPEN) return;
      if (binary || !Buffer.isBuffer(data)) {
        reject();
        return;
      }
      const frame = data.toString("utf8");
      const envelope = open(peer?.incomingKey ?? helloKey, frame);
      if (!envelope || envelope.seq !== lastIn + 1) {
        reject();
        return;
      }
      lastIn = envelope.seq;
      const message = parseAppMessage(envelope.msg);
      if (message) console.info("app message", message.t);
      if (!peer) {
        if (message?.t !== "hello" || message.c !== challenge) {
          reject();
          return;
        }
        clearTimeout(helloTimer);
        const keys = deriveTrafficKeys(helloKey, frame);
        let lastOut = 0;
        const send = (msg: BrokerToApp) => {
          if (socket.readyState === WebSocket.OPEN) {
            socket.send(seal(keys.brokerToApp, { seq: ++lastOut, msg }));
          }
        };
        peer = {
          incomingKey: keys.appToBroker,
          visibleChat: message.visibleChat === true,
          opened: new Set(),
          pending: new Map(),
          send,
        };
        peers.add(peer);
        sendSessions(peer, registry.list());
        for (const { sessionId, question } of registry.pendingQuestions()) {
          send({ t: "question", sessionId, question });
        }
        send({ t: "synced" });
        return;
      }
      const { opened, pending, send, visibleChat } = peer;
      const error = (message: string) => send({ t: "error", message });
      if (!message || message.t === "hello") {
        error("Invalid message");
        return;
      }

      switch (message.t) {
        case "open": {
          const { sessionId, requestId } = message;
          if (visibleChat) {
            opened.clear();
            pending.clear();
          }
          const attempt = {};
          pending.set(sessionId, attempt);
          opened.delete(sessionId);
          function takeAttempt() {
            if (pending.get(sessionId) !== attempt) return false;
            pending.delete(sessionId);
            return true;
          }
          void registry
            .requestHistory(sessionId, (snapshot) => {
              if (!takeAttempt()) return;
              send({
                t: "history",
                sessionId,
                ...(requestId === undefined ? {} : { requestId }),
                ...snapshot,
              });
              opened.add(sessionId);
            })
            .catch(() => {
              if (!takeAttempt()) return;
              if (requestId === undefined) error("Could not open session");
              else send({ t: "history_error", sessionId, requestId });
            });
          break;
        }
        case "close":
          if (visibleChat) {
            opened.clear();
            pending.clear();
          }
          break;
        case "prompt": {
          const { sessionId, requestId } = message;
          const delivered = registry.prompt(
            sessionId,
            message.text,
            message.deliverAs ?? "followUp",
            requestId === undefined
              ? undefined
              : (result) => send({ t: "prompt_result", sessionId, requestId, ...result }),
            message.images,
          );
          if (delivered) break;
          if (requestId === undefined) error("Unknown session");
          else {
            send({
              t: "prompt_result",
              sessionId,
              requestId,
              outcome: "rejected",
              error: "This session has ended.",
            });
          }
          break;
        }
        case "folders": {
          const { requestId } = message;
          void launcher
            ?.folders(message.query)
            .catch(() => [])
            .then((folders) => send({ t: "folders_result", requestId, folders }));
          break;
        }
        case "start": {
          const { requestId } = message;
          void launcher
            ?.start(message.path)
            .catch(() => ({ error: "Could not start pi." }))
            .then((result) => send({ t: "start_result", requestId, ...result }));
          break;
        }
        case "abort":
          if (!registry.abort(message.sessionId)) error("Unknown session");
          break;
        case "configure":
          if (!registry.configure(message.sessionId, message.model, message.thinking)) {
            error("Unknown session");
          }
          break;
        case "answer":
          if (!registry.answer(message.sessionId, message.questionId, message.value)) {
            error("Unknown session");
          }
          break;
      }
    });
  });

  await once(server, "listening");
  const address = server.address();
  if (!address || typeof address === "string") throw new Error("Expected a TCP listener");
  const heartbeat = setInterval(() => {
    for (const socket of server.clients) {
      if (socket.readyState !== WebSocket.OPEN) continue;
      if (awaitingPong.has(socket)) socket.terminate();
      else {
        awaitingPong.add(socket);
        socket.ping();
      }
    }
  }, 25_000);

  function broadcast(message: BrokerToApp) {
    for (const peer of peers) peer.send(message);
  }
  let summaryTimer: ReturnType<typeof setTimeout> | undefined;
  const sessions = () => {
    clearTimeout(summaryTimer);
    summaryTimer = undefined;
    const snapshot = registry.list();
    const live = new Set(snapshot.map(({ id }) => id));
    for (const peer of peers) {
      for (const id of peer.opened) if (!live.has(id)) peer.opened.delete(id);
      for (const id of peer.pending.keys()) if (!live.has(id)) peer.pending.delete(id);
      sendSessions(peer, snapshot);
    }
  };
  const item = (sessionId: string, item: ChatItem) => {
    for (const peer of peers) {
      if (peer.opened.has(sessionId)) peer.send({ t: "item", sessionId, item });
    }
    if (peers.size > 0) summaryTimer ??= setTimeout(sessions, 100);
  };
  const question = (sessionId: string, question: Question) =>
    broadcast({ t: "question", sessionId, question });
  const questionClosed = (sessionId: string, questionId: string) =>
    broadcast({ t: "question_closed", sessionId, questionId });
  registry.on("sessions", sessions);
  registry.on("item", item);
  registry.on("question", question);
  registry.on("question_closed", questionClosed);
  onReady?.(address.port);

  return {
    port: address.port,
    broadcast,
    closeAll(code: number) {
      for (const socket of server.clients) socket.close(code);
    },
    close() {
      clearInterval(heartbeat);
      clearTimeout(summaryTimer);
      registry.off("sessions", sessions);
      registry.off("item", item);
      registry.off("question", question);
      registry.off("question_closed", questionClosed);
      for (const socket of server.clients) socket.terminate();
      return new Promise<void>((resolve, reject) => {
        server.close((error) => (error ? reject(error) : resolve()));
      });
    },
  };
}
