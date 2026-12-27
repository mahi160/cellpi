import { execFileSync } from "node:child_process";
import { once } from "node:events";
import { existsSync, lstatSync, mkdirSync, rmSync, writeFileSync } from "node:fs";
import { connect } from "node:net";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { ensurePrivateStateDir, resolvePaths } from "./paths.ts";

const label = "dev.cellpi.broker";
const unit = "cellpi-broker.service";

export async function canConnect(target: { path: string } | { port: number; host: string }) {
  const socket = connect(target);
  try {
    await once(socket, "connect");
    return true;
  } catch {
    return false;
  } finally {
    socket.destroy();
  }
}

/** Asks a running broker to exit; false when one is still there afterwards. */
async function stopRunning(): Promise<boolean> {
  const { socketPath } = resolvePaths();
  const socket = connect(socketPath);
  try {
    await once(socket, "connect");
  } catch {
    return true;
  }
  socket.resume();
  socket.on("error", () => {});
  const closed = once(socket, "close").then(() => true);
  socket.write(JSON.stringify({ t: "shutdown" }) + "\n");
  const timeout = new Promise<boolean>((done) => setTimeout(done, 2_000, false).unref());
  const stopped = await Promise.race([closed, timeout]);
  socket.destroy();
  return stopped;
}

const xml = (value: string) =>
  value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

export function launchAgentPlist(node: string, bundle: string, log: string) {
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${label}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${xml(node)}</string>
    <string>${xml(bundle)}</string>
    <string>run</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <dict>
    <key>SuccessfulExit</key>
    <false/>
  </dict>
  <key>StandardOutPath</key>
  <string>${xml(log)}</string>
  <key>StandardErrorPath</key>
  <string>${xml(log)}</string>
</dict>
</plist>
`;
}

export function systemdUnit(node: string, bundle: string) {
  // systemd reads "%" as a specifier and "$" as a variable, even inside quotes.
  const quote = (value: string) =>
    `"${value.replace(/[\\"]/g, "\\$&").replace(/%/g, "%%").replace(/\$/g, "$$$$")}"`;
  return `[Unit]
Description=CellPi broker

[Service]
ExecStart=${quote(node)} ${quote(bundle)} run
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
`;
}

function quietly(command: string, args: string[]) {
  try {
    execFileSync(command, args, { stdio: "ignore" });
  } catch {
    // Not installed or not loaded yet.
  }
}

function servicePaths() {
  if (process.platform === "darwin") {
    return join(homedir(), "Library", "LaunchAgents", `${label}.plist`);
  }
  if (process.platform === "linux") return join(homedir(), ".config", "systemd", "user", unit);
  throw new Error("A CellPi service needs macOS or Linux");
}

const domain = () => `gui/${process.getuid?.()}`;

/** A manager with its own XDG_CONFIG_HOME never reads a unit written under `~/.config`. */
function checkUnitDir(dir: string) {
  const args = ["--user", "show", "--property=UnitPath", "--value"];
  const searched = execFileSync("systemctl", args, { encoding: "utf8" }).trim();
  if (!` ${searched} `.includes(` ${dir} `)) {
    throw new Error(
      `The systemd user manager does not read units from ${dir}. Unset its XDG_CONFIG_HOME to install the service; nothing was changed.`,
    );
  }
}

function stopService() {
  if (process.platform === "darwin") quietly("launchctl", ["bootout", `${domain()}/${label}`]);
  else quietly("systemctl", ["--user", "disable", "--now", unit]);
}

export async function installService(bundle: string) {
  const file = servicePaths();
  if (process.platform === "linux") checkUnitDir(dirname(file));
  const { stateDir } = resolvePaths();
  ensurePrivateStateDir(stateDir);
  stopService();
  if (!(await stopRunning())) {
    throw new Error("An older broker is still running. Stop it, then run install again.");
  }
  mkdirSync(dirname(file), { recursive: true });
  if (process.platform === "darwin") {
    const log = join(stateDir, "broker.log");
    writeFileSync(file, launchAgentPlist(process.execPath, bundle, log));
    execFileSync("launchctl", ["bootstrap", domain(), file], { stdio: "inherit" });
    console.log(`Installed ${label} from ${file}.`);
  } else {
    writeFileSync(file, systemdUnit(process.execPath, bundle));
    execFileSync("systemctl", ["--user", "daemon-reload"], { stdio: "inherit" });
    execFileSync("systemctl", ["--user", "enable", "--now", unit], { stdio: "inherit" });
    console.log(`Installed ${unit}. Run "loginctl enable-linger" to keep it up after logout.`);
  }
}

export async function uninstallService() {
  const file = servicePaths();
  const installed = existsSync(file);
  stopService();
  rmSync(file, { force: true });
  if (process.platform === "linux") quietly("systemctl", ["--user", "daemon-reload"]);
  const removed = installed ? "Removed the CellPi service" : "No CellPi service was installed";
  if (!(await stopRunning())) {
    console.error(
      `${removed}, but the broker is still running. End its "broker.mjs run" process, then run uninstall again.`,
    );
    process.exitCode = 1;
    return;
  }
  console.log(`${removed}; no broker is running.`);
}

export async function printBrokerStatus(port: number) {
  const { socketPath, configDir } = resolvePaths();
  const listening = await canConnect({ port, host: "127.0.0.1" });
  const socket = lstatSync(socketPath, { throwIfNoEntry: false })?.isSocket();
  console.log(`Extension socket: ${socket ? "present" : "absent"}`);
  console.log(`WebSocket port ${port}: ${listening ? "listening" : "not listening"}`);
  console.log(
    `Pairing file: ${existsSync(join(configDir, "pairing.json")) ? "present" : "absent"}`,
  );
}
