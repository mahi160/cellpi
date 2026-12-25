# pi-cellpi

The computer side of [CellPi](https://github.com/mahi160/cellpi): watch and nudge your [pi](https://github.com/earendil-works/pi) sessions from an Android phone. No server, no account.

```sh
pi install npm:pi-cellpi
```

Restart pi, run `/cellpi pair`, and scan the code with the [Android app](https://github.com/mahi160/cellpi/releases/latest/download/cellpi.apk). macOS and Linux, Node.js 22.19 or newer.

| Command                                  | Does                                                                    |
| ---------------------------------------- | ----------------------------------------------------------------------- |
| `/cellpi pair`                           | Shows a one-time QR code to pair a phone (`pair text` shows it as text) |
| `/cellpi devices` \| `revoke <name>`     | Lists paired phones, or removes one                                     |
| `/cellpi status`                         | Says whether pi reaches the broker, and why not                         |
| `/cellpi service install` \| `uninstall` | Starts the broker at boot, or removes that                              |

A paired phone can run things as you: read the [security notes](https://github.com/mahi160/cellpi/blob/main/SECURITY.md). Everything else is in the [main README](https://github.com/mahi160/cellpi#readme).
