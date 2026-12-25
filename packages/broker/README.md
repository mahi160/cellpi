# CellPi broker

From the workspace root, run `vp install`, then `vp run @cellpi/broker#build`. That is the whole setup: the pi extension starts the broker when none is running, and it stays up after the terminal or SSH login closes. The broker writes its logs to `~/.local/state/cellpi/broker.log`.

Launch pi with `pi -e "$PWD/packages/extension/src/index.ts"`, run `/cellpi pair` and scan the QR in Android. If only resize guidance is shown, enlarge the terminal. Treat the pairing QR like a password; running the command again rotates this broker's key.

To start pi from the app, the host needs `tmux`, and the extension must be installed for pi so a plain `pi` loads it: `pi install "$PWD/packages/extension"` (then drop `-e`). The app's **+** searches folders under your home and starts `pi --approve` in a tmux session named after the folder. `--approve` trusts that folder's project settings and extensions, so the app asks you to confirm the first time you start pi in a folder.

A pi session lives only as long as its pi process. On a remote machine, run pi inside `tmux` so it survives an SSH disconnect.

The phone needs to reach the host on TCP `47821`, over the LAN or Tailscale. The QR carries the host's IPv4 addresses, and its MagicDNS name when the `tailscale` CLI is on the broker's `PATH`. Linux does not advertise over Bonjour. Do not forward the port publicly.

A rebuilt broker takes over once the old one stops: `pkill -f 'broker.mjs run'`, and any open pi starts the new one.

From `packages/broker`, you can also use:

- `node dist/broker.mjs run` to start it in the foreground.
- `node dist/broker.mjs install` to start it as a macOS LaunchAgent.
- `node dist/broker.mjs status` to check the socket, port, and pairing file.
- `node dist/broker.mjs uninstall` to stop and remove the LaunchAgent.

## Optional: start at boot

Only needed if the host must be reachable after a reboot before any pi has run. On macOS, use `install` above.
The LaunchAgent uses the Node executable that ran `install` (`process.execPath`).
If you upgrade the active Node version with fnm or move the bundle, run `install` again.
On Linux, use a systemd user service under the account that runs pi. After building, run from the workspace root:

```sh
install -Dm644 packages/broker/dist/broker.mjs "$HOME/.local/lib/cellpi/broker.mjs"
node -p 'process.execPath'
```

Create `~/.config/systemd/user/cellpi-broker.service` below. Replace `/usr/bin/node` with the absolute Node 24 path printed above. Use a stable path rather than one that only exists inside your shell.

```ini
[Unit]
Description=CellPi Pi broker

[Service]
ExecStart=/usr/bin/node %h/.local/lib/cellpi/broker.mjs run
Restart=on-failure
RestartSec=5s

[Install]
WantedBy=default.target
```

```sh
loginctl enable-linger "$USER"
systemctl --user daemon-reload
systemctl --user enable --now cellpi-broker.service
systemctl --user status cellpi-broker.service
journalctl --user -u cellpi-broker.service -n 30
node "$HOME/.local/lib/cellpi/broker.mjs" status
```

If enabling linger is denied, ask the host administrator to enable it for your account. Linger lets the user service start at boot and stay up after logout. After copying a newer bundle, use `systemctl --user restart cellpi-broker.service`.
