#!/usr/bin/env node
import { spawn } from "node:child_process";
import { fileURLToPath } from "node:url";
import { startAppServer } from "./app-server.ts";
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
  const bonjour = spawn(
    "/usr/bin/dns-sd",
    ["-R", "fluorine", "_fluorine._tcp", "local", String(port)],
    { stdio: "ignore" },
  );
  bonjour.on("error", (error) => console.error(`Bonjour advertising failed: ${error.message}`));
  process.on("exit", () => bonjour.kill());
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
