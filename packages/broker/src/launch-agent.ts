import { execFileSync } from "node:child_process";
import { once } from "node:events";
import { existsSync, lstatSync, mkdirSync, rmSync, writeFileSync } from "node:fs";
import { connect } from "node:net";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { ensurePrivateStateDir, resolvePaths } from "./paths.ts";

const label = "dev.cellpi.broker";

function launchAgent() {
  const uid = process.getuid?.();
  if (process.platform !== "darwin" || uid === undefined) {
    throw new Error("LaunchAgents require macOS");
  }
  return {
    domain: `gui/${uid}`,
    plist: join(homedir(), "Library", "LaunchAgents", `${label}.plist`),
  };
}

function xml(value: string): string {
  return value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

function bootout(domain: string) {
  try {
    execFileSync("launchctl", ["bootout", `${domain}/${label}`], { stdio: "ignore" });
  } catch (error) {
    // launchctl returns ESRCH when the service is already unloaded.
    if (!(error instanceof Error && "status" in error && error.status === 3)) throw error;
  }
}

export function installBroker(bundle: string) {
  const { domain, plist } = launchAgent();
  const { stateDir } = resolvePaths();
  ensurePrivateStateDir(stateDir);
  const log = xml(join(stateDir, "broker.log"));
  mkdirSync(dirname(plist), { recursive: true });
  writeFileSync(
    plist,
    `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${label}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${xml(process.execPath)}</string>
    <string>${xml(bundle)}</string>
    <string>run</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${log}</string>
  <key>StandardErrorPath</key>
  <string>${log}</string>
</dict>
</plist>
`,
  );
  try {
    bootout(domain);
  } catch {
    // On a first install, there is no service to unload.
  }
  execFileSync("launchctl", ["bootstrap", domain, plist], { stdio: "inherit" });
  console.log(`Installed ${label} from ${plist}.`);
}

export function uninstallBroker() {
  const { domain, plist } = launchAgent();
  bootout(domain);
  rmSync(plist, { force: true });
  console.log(`Uninstalled ${label}.`);
}

export async function printBrokerStatus(port: number) {
  const { socketPath, configDir } = resolvePaths();
  const listening = await checkListener(port);
  const socket = lstatSync(socketPath, { throwIfNoEntry: false })?.isSocket();
  console.log(`Extension socket: ${socket ? "present" : "absent"}`);
  console.log(`WebSocket port ${port}: ${listening ? "listening" : "not listening"}`);
  console.log(
    `Pairing file: ${existsSync(join(configDir, "pairing.json")) ? "present" : "absent"}`,
  );
}

async function checkListener(port: number): Promise<boolean> {
  const socket = connect({ port, host: "127.0.0.1" });
  try {
    await once(socket, "connect");
    return true;
  } catch {
    return false;
  } finally {
    socket.destroy();
  }
}
