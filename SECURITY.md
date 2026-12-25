# Security

## What a paired phone can do

Treat the pairing like an SSH key to your user account. A paired phone can:

- send prompts and extension commands to pi, which run with your permissions;
- answer pi's questions, including confirmations;
- list folder names under your home, and start pi in any folder;
- trust a new folder, so that pi loads that project's settings and extensions.

So the lock on the phone matters as much as the key. Quick answers from a notification do nothing while the phone is locked.

## How the connection is protected

- Each computer has its own random 32-byte key, shared once through the QR or text code. Messages are sealed with NaCl `secretbox` under per-connection keys derived from it, and numbered to reject replays.
- There is no forward secrecy: someone who records your traffic and later gets the key can read it.
- The broker refuses browsers, limits what a connection can do before it proves the key, and listens on every network interface.
- **Do not forward the port** from your router to the internet. Use Tailscale or another VPN from outside.
- The computer keeps the key in `~/.config/cellpi/pairing.json`, readable only by you. Other programs running as you can read it and can talk to the broker.

Lost a phone, or shared a code by mistake? Run `/cellpi pair` again: the old key stops working at once.

## Reporting a problem

Use GitHub's [private vulnerability reporting](https://github.com/mahi160/cellpi/security/advisories/new). Please do not open a public issue for a security problem.

Only the latest release is supported.
