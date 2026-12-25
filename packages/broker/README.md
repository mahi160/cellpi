# CellPi broker

One process per user account. It holds the pairing key, keeps the list of pi sessions and talks to the phone. It ships inside the `pi-cellpi` package, and the extension starts it when none is running, so users never run it by hand. See the [root README](../../README.md) for installing and pairing.

## Working on it

```sh
vp run @cellpi/broker#build     # writes ../extension/dist/broker.mjs
pi install "$PWD/packages/extension"
pkill -f 'broker.mjs run'       # any open pi starts the new build
```

`node packages/extension/dist/broker.mjs <command>`:

| Command                | Does                                                |
| ---------------------- | --------------------------------------------------- |
| `run`                  | Runs in the foreground (the default)                |
| `status`               | Checks the socket, port and pairing file            |
| `install`, `uninstall` | Adds or removes the launchd or systemd user service |

Logs go to `~/.local/state/cellpi/broker.log`.
