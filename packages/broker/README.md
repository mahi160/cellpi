# CellPi broker

From the workspace root, build the standalone broker with `vp run @fluorine/broker#build`.
From `packages/broker`, use:

- `node dist/broker.mjs run` to start it in the foreground.
- `node dist/broker.mjs install` to start it as a macOS LaunchAgent.
- `node dist/broker.mjs status` to check the socket, port, and pairing file.
- `node dist/broker.mjs uninstall` to stop and remove the LaunchAgent.

The LaunchAgent uses the Node executable that ran `install` (`process.execPath`).
If you upgrade the active Node version with fnm or move the bundle, run `install` again.
The broker writes its logs to `~/.local/state/fluorine/broker.log`.

## Headless Linux (systemd)

Use the non-root account that runs Pi for every step below, including when connecting over SSH. Install Node 24 and Pi, clone this repo, then run these commands from the workspace root:

```sh
vp install
vp run @fluorine/broker#build
install -Dm644 packages/broker/dist/broker.mjs "$HOME/.local/lib/fluorine/broker.mjs"
node -p 'process.execPath'
```

Create `~/.config/systemd/user/fluorine-broker.service` below. Replace `/usr/bin/node` with the absolute Node 24 path printed above. Use a stable path rather than one that disappears when you exit your SSH shell.

```ini
[Unit]
Description=Fluorine Pi broker

[Service]
ExecStart=/usr/bin/node %h/.local/lib/fluorine/broker.mjs run
Restart=on-failure
RestartSec=5s

[Install]
WantedBy=default.target
```

```sh
loginctl enable-linger "$USER"
systemctl --user daemon-reload
systemctl --user enable --now fluorine-broker.service
systemctl --user status fluorine-broker.service
journalctl --user -u fluorine-broker.service -n 30
node "$HOME/.local/lib/fluorine/broker.mjs" status
```

If enabling linger is denied, ask the host administrator to enable it for your account. Linger lets the user service start at boot and stay up after logout. After copying a newer bundle, use `systemctl --user restart fluorine-broker.service`.

From the workspace root, launch Pi with `pi -e "$PWD/packages/extension/src/index.ts"`. Use the same account and home as the service so Pi connects to `~/.local/state/fluorine/broker.sock`. Once Pi is open, run `/cellpi status` to confirm it is connected, then run `/cellpi pair` and scan the QR in Android. If only resize guidance is shown, enlarge the terminal. Treat the pairing QR like a password; running the command again rotates this broker's key.

For Tailscale, the Linux host and phone need network access to one another on TCP `47821`. If the `tailscale` CLI is on the service's `PATH`, the broker includes the MagicDNS name when available. The broker also includes the host's non-loopback IPv4 addresses, including its Tailscale IPv4 address when exposed as an interface. Linux does not advertise over Bonjour. Keep network policy or firewall rules scoped to networks you trust; do not forward the port publicly.
