#!/usr/bin/env node
import { setTimeout as sleep } from "node:timers/promises";
import { fileURLToPath } from "node:url";
import { startAppServer } from "./app-server.ts";
import { startBonjour } from "./bonjour.ts";
import { startExtServer } from "./ext-server.ts";
import { createFolders } from "./folders.ts";
import { macIdleMs } from "./idle.ts";
import { startNotifier } from "./notifier.ts";
import { createPairing } from "./pairing.ts";
import { capLog, loadPort, resolvePaths } from "./paths.ts";
import { Registry } from "./registry.ts";
import { canConnect, installService, printBrokerStatus, uninstallService } from "./service.ts";
import { createTrust, findTmux, scrubEnv, startPi } from "./start.ts";

const isMac = process.platform === "darwin";

async function brokerAppears(path: string) {
  for (let attempt = 0; attempt < 40; attempt++) {
    if (await canConnect({ path })) return true;
    await sleep(50);
  }
  return false;
}

async function runBroker() {
  scrubEnv(process.env);
  const { stateDir, configDir, socketPath } = resolvePaths();
  // Exit cleanly, so that a service does not restart into a broker that already runs.
  if (await canConnect({ path: socketPath })) {
    console.log("A CellPi broker is already running.");
    return;
  }
  capLog(stateDir);
  const port = loadPort(configDir);
  const registry = new Registry();
  const pairing = createPairing({ port });
  const folders = createFolders({ stateDir });
  const trusted = createTrust(stateDir);
  registry.on("registered", (cwd) => folders.remember(cwd));
  const tmux = await findTmux();
  let extensions: Awaited<ReturnType<typeof startExtServer>> | undefined;
  const app = await startAppServer({
    port,
    host: "0.0.0.0",
    pairing,
    onEnrolled: (name) => extensions?.paired(name),
    registry,
    launcher: tmux
      ? {
          folders: (query) => folders.search(query),
          start: (path, trust) =>
            startPi({ tmux, dir: folders.expand(path), trust, trusted, registry }),
        }
      : undefined,
  }).catch(async (error: NodeJS.ErrnoException) => {
    // The winner of a simultaneous start takes the port just before its socket.
    if (error.code === "EADDRINUSE" && (await brokerAppears(socketPath))) return undefined;
    throw error;
  });
  if (!app) {
    console.log("A CellPi broker is already running.");
    return;
  }
  startNotifier({ registry, readIdle: isMac ? macIdleMs : async () => null, send: app.broadcast });
  if (isMac) process.once("exit", startBonjour(port));
  process.once("SIGINT", () => process.exit(130));
  process.once("SIGTERM", () => process.exit(143));
  extensions = await startExtServer({
    registry,
    onPairing: (message) => pairing.handle(message, app.disconnect),
    onExit: (code) => process.exit(code),
  });
}

switch (process.argv[2]) {
  case undefined:
  case "run":
    await runBroker();
    break;
  case "install":
    await installService(fileURLToPath(import.meta.url));
    break;
  case "uninstall":
    await uninstallService();
    break;
  case "status":
    await printBrokerStatus(loadPort(resolvePaths().configDir));
    break;
  default:
    console.error("Usage: cellpi-broker [run|install|uninstall|status]");
    process.exitCode = 1;
}
