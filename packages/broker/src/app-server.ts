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
  newEphemeral,
  open,
  parseAppMessage,
  seal,
} from "@cellpi/protocol";
import WebSocket, { WebSocketServer } from "ws";
import type { createPairing } from "./pairing.ts";
import type { Registry } from "./registry.ts";

export type Launcher = {
  folders: (query: string) => Promise<string[]>;
  start: (
    path: string,
    trust: boolean,
  ) => Promise<{ sessionId: string } | { error: string; needsTrust?: true }>;
};

// Four 1.5 MB images, sealed, stay under this.
const maxFrame = 9 * 1024 * 1024;
const maxHelloBytes = 8 * 1024;
const maxPending = 32;
const maxPendingPerAddress = 8;

type Peer = {
  socket: WebSocket;
  deviceId: string;
  incomingKey: Uint8Array;
  visibleChat: boolean;
  opened: Set<string>;
  pending: Map<string, object>;
  send: (message: BrokerToApp) => void;
};

export async function startAppServer({
  port,
  host,
  pairing,
  registry,
  launcher,
  onEnrolled,
  onReady,
}: {
  port: number;
  host: string;
  pairing: Pick<ReturnType<typeof createPairing>, "candidates" | "enrol" | "seen">;
  onEnrolled?: (name: string) => void;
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
  // Sockets that have not proven they hold the key, with their address.
  const unproven = new Map<WebSocket, string>();
  const server = new WebSocketServer({
    port,
    host,
    path: "/",
    maxPayload: maxFrame,
    // Only browsers send Origin, and no web page has business here.
    verifyClient: (info: { origin?: string }) => !info.origin,
  });
  server.on("connection", (socket, request) => {
    socket.on("error", () => socket.terminate());
    const address = request.socket.remoteAddress ?? "";
    const sameAddress = [...unproven.values()].filter((other) => other === address).length;
    if (unproven.size >= maxPending || sameAddress >= maxPendingPerAddress) {
      socket.terminate();
      return;
    }
    unproven.set(socket, address);
    let received = 0;
    const meter = (chunk: Buffer) => {
      received += chunk.length;
      if (received > maxHelloBytes) socket.terminate();
    };
    // Ahead of ws's own listener, so an oversized hello is dropped before it is parsed.
    request.socket.prependListener("data", meter);
    let helloTimer: ReturnType<typeof setTimeout> | undefined;
    let peer: Peer | undefined;
    socket.on("pong", () => awaitingPong.delete(socket));
    socket.once("close", () => {
      if (peer) console.info("app disconnected");
      clearTimeout(helloTimer);
      unproven.delete(socket);
      awaitingPong.delete(socket);
      if (peer) peers.delete(peer);
    });

    const challenge = newChallenge();
    const ephemeral = newEphemeral();
    socket.send(JSON.stringify({ t: "challenge", v: 2, c: challenge, e: ephemeral.publicKey }));
    const reject = () => {
      socket.close(4001);
      // Do not wait ws's 30 s for a peer that will not answer.
      setTimeout(() => socket.terminate(), 1_000).unref();
    };

    let lastIn = 0;
    let incomingKey: Uint8Array | undefined;
    let lastOut = 0;
    let outgoingKey: Uint8Array | undefined;
    let visibleChat = false;
    // Set while the hello was sealed with the pairing code and no device key is stored yet.
    let code: Uint8Array | undefined;
    const send = (msg: BrokerToApp) => {
      if (outgoingKey && socket.readyState === WebSocket.OPEN) {
        socket.send(seal(outgoingKey, { seq: ++lastOut, msg }));
      }
    };
    function admit(deviceId: string) {
      clearTimeout(helloTimer);
      unproven.delete(socket);
      request.socket.off("data", meter);
      console.info("app connected");
      peer = {
        socket,
        deviceId,
        incomingKey: incomingKey!,
        visibleChat,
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
    }
    function hello(frame: string) {
      for (const candidate of pairing.candidates()) {
        const helloKey = deriveHelloKey(candidate.key, challenge, ephemeral.publicKey);
        const envelope = open(helloKey, frame);
        if (!envelope) continue;
        const message = parseAppMessage(envelope.msg);
        if (envelope.seq !== 1 || message?.t !== "hello" || message.c !== challenge) break;
        const keys = deriveTrafficKeys(helloKey, frame, ephemeral.shared(message.e));
        lastIn = 1;
        incomingKey = keys.appToBroker;
        outgoingKey = keys.brokerToApp;
        visibleChat = message.visibleChat === true;
        if (candidate.deviceId === undefined) code = candidate.key;
        else {
          try {
            pairing.seen(candidate.deviceId);
          } catch {
            console.error("could not record the phone's last connection");
          }
          admit(candidate.deviceId);
        }
        return;
      }
      reject();
    }
    function enrol(pairingCode: Uint8Array, message: ReturnType<typeof parseAppMessage>) {
      let device: ReturnType<typeof pairing.enrol> = null;
      try {
        if (message?.t === "enrol") device = pairing.enrol(pairingCode, message.key, message.name);
      } catch {
        console.error("could not store the paired phone");
      }
      if (!device) {
        reject();
        return;
      }
      code = undefined;
      send({ t: "enrolled" });
      admit(device.deviceId);
      onEnrolled?.(device.name);
    }

    helloTimer = setTimeout(reject, 10_000);
    socket.on("message", (data, binary) => {
      if (socket.readyState !== WebSocket.OPEN) return;
      if (binary || !Buffer.isBuffer(data)) {
        reject();
        return;
      }
      const frame = data.toString("utf8");
      if (!incomingKey) {
        hello(frame);
        return;
      }
      const envelope = open(incomingKey, frame);
      if (!envelope || envelope.seq !== lastIn + 1) {
        reject();
        return;
      }
      lastIn = envelope.seq;
      const message = parseAppMessage(envelope.msg);
      if (!peer) {
        if (code) enrol(code, message);
        return;
      }
      if (message) console.info("app message", message.t);
      const { opened, pending, visibleChat } = peer;
      const error = (message: string) => send({ t: "error", message });
      if (!message || message.t === "hello" || message.t === "enrol") {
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
            ?.start(message.path, message.trust === true)
            .catch(() => ({ error: "Could not start pi." }))
            .then((result) => send({ t: "start_result", requestId, ...result }));
          break;
        }
        case "abort":
          if (!registry.abort(message.sessionId)) error("Unknown session");
          break;
        case "new_session":
        case "end_session":
          if (!registry.control(message.sessionId, message.t)) error("Unknown session");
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
    disconnect: (deviceIds: Set<string>) => {
      for (const { socket, deviceId } of peers) {
        if (!deviceIds.has(deviceId)) continue;
        socket.close(4001);
        setTimeout(() => socket.terminate(), 1_000).unref();
      }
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
