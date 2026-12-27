# Security

## What a paired phone can do

Treat the pairing like an SSH key to your user account. A paired phone can:

- send prompts and extension commands to pi, which run with your permissions;
- answer pi's questions, including confirmations;
- list folder names under your home, and start pi in any folder;
- trust a new folder, so that pi loads that project's settings and extensions.

So the lock on the phone matters as much as the key. Quick answers from a notification do nothing while the phone is locked.

## How the connection is protected

- The QR or text code is valid for 10 minutes and pairs one phone. That phone then gets its own random 32-byte key for that computer. Messages are sealed with NaCl `secretbox` under keys made for each connection, and numbered to reject replays.
- Each connection also does an X25519 key exchange, so someone who records your traffic and later gets a key cannot read what they recorded. Someone holding a key can still impersonate either side from then on.
- The broker refuses browsers, limits what a connection can do before it proves the key, and listens on every network interface.
- **Do not forward the port** from your router to the internet. Use Tailscale or another VPN from outside.
- The computer keeps the phones' keys in `~/.config/cellpi/pairing.json`, readable only by you. Other programs running as you can read it and can talk to the broker.

Removing a computer in the app only makes the phone forget it; the computer still accepts that phone's key until you revoke it. Re-pairing enrols the phone again and can leave the old entry behind. `/cellpi devices` lists the entries: they are named after the phone model, with a number added for repeats (`Pixel-8`, `Pixel-8-2`), so use the added and last-seen dates to tell them apart, and `/cellpi revoke <name>` only the one you mean.

Lost a phone? Run `/cellpi devices`, then `/cellpi revoke <name>`. It cannot undo what was already done with the phone: whoever used it could have copied keys or added a phone, so check the list. Shared a code by mistake? Run `/cellpi pair` again to replace it, and check the list for a phone you do not know.

## Reporting a problem

Use GitHub's [private vulnerability reporting](https://github.com/mahi160/cellpi/security/advisories/new). Please do not open a public issue for a security problem.

Only the latest release is supported.
