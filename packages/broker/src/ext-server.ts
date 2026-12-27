import { once } from "node:events";
import { lstatSync, unlinkSync } from "node:fs";
import { connect, createServer, type Socket } from "node:net";
import { createInterface } from "node:readline";
import type { BrokerToExt } from "@cellpi/protocol";
import { parseExtensionLine } from "./ext-messages.ts";
import type { PairingRequest } from "./pairing.ts";
import { ensurePrivateStateDir, resolvePaths } from "./paths.ts";
import type { Registry } from "./registry.ts";
import { isNewer, version } from "./version.ts";

async function removeStaleSocket(path: string) {
  const existing = lstatSync(path, { throwIfNoEntry: false });
  if (!existing) return;
  if (!existing.isSocket()) throw new Error("Broker socket path is not a socket");

  const probe = connect(path);
  try {
    await once(probe, "connect");
    throw new Error("Broker socket is already listening");
  } catch (error) {
    if (!(error instanceof Error && "code" in error && error.code === "ECONNREFUSED")) throw error;
  } finally {
    probe.destroy();
  }

  const current = lstatSync(path, { throwIfNoEntry: false });
  if (current?.isSocket() && current.ino === existing.ino) unlinkSync(path);
}

function send(socket: Socket, message: BrokerToExt) {
  if (socket.destroyed) return;
  // A hung pi must not grow the broker's memory; it reconnects and registers again.
  if (socket.writableLength > 8 * 1024 * 1024) socket.destroy();
  else socket.write(JSON.stringify(message) + "\n");
}

export async function startExtServer({
  registry,
  paths = resolvePaths(),
  onPairing,
  onExit,
}: {
  registry: Registry;
  paths?: ReturnType<typeof resolvePaths>;
  onPairing?: (message: PairingRequest) => Promise<BrokerToExt>;
  onExit?: (code: number) => void;
}) {
  ensurePrivateStateDir(paths.stateDir);
  await removeStaleSocket(paths.socketPath);

  const sockets = new Set<Socket>();
  // The pi whose request made the current code hears which phone used it.
  let issuer: Socket | undefined;
  const server = createServer((socket) => {
    sockets.add(socket);
    const connection = (message: BrokerToExt) => send(socket, message);
    const lines = createInterface({ input: socket, crlfDelay: Infinity });
    socket.on("error", () => socket.destroy());
    lines.on("error", () => socket.destroy());
    socket.once("close", () => {
      lines.close();
      sockets.delete(socket);
      if (issuer === socket) issuer = undefined;
      registry.disconnect(connection);
    });
    lines.on("line", (line) => {
      const message = parseExtensionLine(line);
      if (!message) return;
      // The rest of the chat stream would fill the log.
      if (message.t !== "item" && message.t !== "status") {
        console.info("extension message", message.t);
      }
      if (message.t === "shutdown") {
        onExit?.(0);
        return;
      }
      // Non-zero, so that a service restarts with the new bundle.
      if (message.t === "register" && message.version && isNewer(message.version, version)) {
        onExit?.(75);
        return;
      }
      if (message.t === "pair" || message.t === "devices" || message.t === "revoke") {
        void onPairing?.(message)
          .then((reply) => {
            if (reply.t === "pair_result") issuer = socket.destroyed ? undefined : socket;
            // Revoking all also cancels the unused code.
            if (reply.t === "revoke_result" && message.t === "revoke" && message.name === "all") {
              issuer = undefined;
            }
            connection(reply);
          })
          .catch(() => {
            console.error("extension pairing request failed");
          });
      } else {
        registry.receive(connection, message);
      }
    });
  });

  const listening = once(server, "listening");
  server.listen(paths.socketPath);
  await listening;
  return {
    paired(name: string) {
      if (issuer) send(issuer, { t: "paired", name });
      issuer = undefined;
    },
    close() {
      for (const socket of sockets) socket.destroy();
      return new Promise<void>((resolve, reject) => {
        server.close((error) => (error ? reject(error) : resolve()));
      });
    },
  };
}
