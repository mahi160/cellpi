# CellPi

Watch and nudge your [pi](https://github.com/earendil-works/pi) sessions from an Android phone.

- See every running session on all your computers, and which ones need you.
- Get a notification when a run finishes, or when pi asks a question, and answer from it.
- Read a session, type or dictate a prompt, attach a photo, stop a run, switch model or thinking level, start a new session or close one.
- Start pi in any folder on your computer, without touching the computer.

<p>
  <img src="docs/screenshots/inbox.png" width="260" alt="Sessions inbox with two computers, a pending question with Yes and No buttons, and working sessions">
  <img src="docs/screenshots/chat.png" width="260" alt="A session showing the prompt, pi's reply with a code block, tool calls and the message box">
  <img src="docs/screenshots/pair.png" width="260" alt="First-run pairing screen with the setup commands, camera area for the QR code and a paste button">
</p>

There is no server and no account. The phone talks directly to your computer, over your home network or [Tailscale](https://tailscale.com), and everything after the connection starts is encrypted with a key that only the two of them hold.

## What you need

|          |                                                                                       |
| -------- | ------------------------------------------------------------------------------------- |
| Computer | macOS or Linux, with pi and Node.js 22.19 or newer. `tmux` to start pi from the phone |
| Phone    | Android 8 or newer, 64-bit ARM                                                        |
| Network  | The phone must reach the computer on TCP port 47821: same Wi-Fi, or Tailscale on both |

## Install

**1. On the computer**

```sh
pi install npm:pi-cellpi
```

Restart any pi that is already running.

**2. On the phone**, download [`cellpi.apk`](https://github.com/mahi160/cellpi/releases/latest/download/cellpi.apk) and open it. Android asks you to allow installs from your browser the first time.

**3. Pair.** In pi, run:

```
/cellpi pair
```

In the app, tap **Scan QR code** and point the camera at it. If the phone cannot scan the screen (you are using pi over SSH from that phone), run `/cellpi pair text` and use **Paste code**, which needs no camera.

The code works once, for 10 minutes, so the phone must be able to reach the computer then. Anyone who uses it first can run things on your computer. Each phone gets its own key: `/cellpi devices` lists them and `/cellpi revoke <name>` removes one. **Remove** in the app does not revoke anything on the computer, and re-pairing can leave the old entry there (the new one gets a number added, such as `Pixel-8-2`), so revoke entries you no longer use.

Allow notifications and the battery exemption when Android asks, or alerts arrive late or not at all.

## Using it

- **Alerts** come for runs longer than 3 seconds and for questions. On macOS they are held back while you are using the computer (mouse or keyboard in the last 2 minutes).
- **Questions** can be answered from the app or the terminal; the first answer wins. Some custom dialogs can only be seen, not answered.
- **Start pi from the phone** with **+**. It runs in a `tmux` session named after the folder. The first time for each folder, the app asks whether you trust it, because pi then loads that project's own settings and extensions.
- A session lasts as long as its pi process. To keep it through an SSH disconnect, run pi inside `tmux`.

## Keeping it running

The extension starts a small background process, the broker, when pi starts, and it stays up after you close the terminal. To have it running after a reboot, before you have opened pi:

```
/cellpi service install
```

This adds a launchd agent on macOS or a systemd user service on Linux. On Linux also run `loginctl enable-linger`.

## Settings

| Setting                                                     | How                                                                                                                                                                                               |
| ----------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Another port (for example a second account on one computer) | `~/.config/cellpi/config.json`: `{"port": 47822}`, then restart the broker and pair again                                                                                                         |
| Permissions of `~/.config/cellpi`                           | The directory must be mode `0700`, and `pairing.json` and `host-id` in it `0600`: `chmod 700 ~/.config/cellpi`. If you make it yourself, for example for `config.json`, set this or pairing fails |
| Keep one pi out of CellPi                                   | Start it with `CELLPI_DISABLE=1`                                                                                                                                                                  |

## Update

The app offers new releases itself. On the computer:

```sh
pi update npm:pi-cellpi
```

Then restart pi. The new broker replaces the old one.

## Uninstall

1. In pi, run `/cellpi service uninstall`, then quit every pi (an open one would start the broker again).
2. `pi remove npm:pi-cellpi`
3. `rm -rf ~/.config/cellpi ~/.local/state/cellpi`
4. Uninstall the app.

## Troubleshooting

Start with `/cellpi status` in pi. It says whether pi reaches the broker, and why not. The log is `~/.local/state/cellpi/broker.log`.

| Problem                                  | Check                                                                                                |
| ---------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| The app keeps searching                  | Phone and computer on the same network or both on Tailscale? Firewall open on TCP 47821?             |
| Alerts are late or missing               | Notifications allowed, battery optimisation off for CellPi, and on macOS you were away for 2 minutes |
| No **+** button                          | `tmux` installed on the computer? Restart the broker after installing it                             |
| "pi did not connect" after **+**         | Open the named `tmux` session to see what pi printed                                                 |
| Paired again but one computer is missing | Each computer is paired on its own: **Hosts → Add Host**                                             |
| "Run /cellpi pair again"                 | The code expired or was used, or the phone was revoked. Make a new one and use **Re-pair**           |
| "Update pi-cellpi"                       | `pi update npm:pi-cellpi` on that computer, then restart pi                                          |

## Privacy

CellPi has no server and collects nothing. Dictation uses your phone's speech service, which may send the audio to its maker; CellPi gets only the text. Your sessions travel only between your phone and your computer. The app asks GitHub whether there is a new release, and downloads it from there when you choose to. QR scanning uses Google's ML Kit, which, according to Google, may send Google diagnostic and usage metrics; pasting the code avoids the scanner.

## More

- [Security model and reporting a problem](SECURITY.md)
- [Contributing](CONTRIBUTING.md)
- [How it works](docs/design.md) and the [protocol](docs/protocol.md)
- [MIT licence](LICENSE) and [third-party notices](THIRD_PARTY_NOTICES.md)
