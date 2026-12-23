#!/usr/bin/env node
import { fileURLToPath } from "node:url";
import { startAppServer } from "./app-server.ts";
import { startBonjour } from "./bonjour.ts";
import { startExtServer } from "./ext-server.ts";
import { macIdleMs } from "./idle.ts";
import { installBroker, printBrokerStatus, uninstallBroker } from "./launch-agent.ts";
import { startNotifier } from "./notifier.ts";
import { createPairing } from "./pairing.ts";
import { Registry } from "./registry.ts";
import { createThemeSource } from "./theme.ts";

const port = 47821;

async function runBroker() {
  const registry = new Registry();
  const pairing = createPairing();
  const theme = createThemeSource();
  const app = await startAppServer({
    port,
    host: "0.0.0.0",
    getKey: pairing.loadKey,
    getTheme: theme.readTheme,
    registry,
  });
  theme.watchTheme((theme) => app.broadcast({ t: "theme", theme }));
  startNotifier({ registry, readIdle: macIdleMs, send: app.broadcast });
  process.once("exit", startBonjour(port));
  process.once("SIGINT", () => process.exit(130));
  process.once("SIGTERM", () => process.exit(143));
  await startExtServer({
    registry,
    onPair: (id) => pairing.handlePair(id, () => app.closeAll(4001)),
  });
}

switch (process.argv[2]) {
  case undefined:
  case "run":
    await runBroker();
    break;
  case "install":
    installBroker(fileURLToPath(import.meta.url));
    break;
  case "uninstall":
    uninstallBroker();
    break;
  case "status":
    await printBrokerStatus(port);
    break;
  default:
    console.error("Usage: fluorine-broker [run|install|uninstall|status]");
    process.exitCode = 1;
}
