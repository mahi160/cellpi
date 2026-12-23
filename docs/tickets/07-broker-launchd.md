# 07 — broker: bundle and LaunchAgent install

- **Status:** done
- **Size:** S
- **Depends on:** 03

## Goal

The broker is one bundled file that launchd keeps running.

## Read first

- `vp pack --help`, https://viteplus.dev (pack guide)
- `docs/design.md`: "Constants"
- `man launchd.plist` (`KeepAlive`, `RunAtLoad`, `StandardOutPath`)

## Do

1. Configure `vp pack` for `packages/broker` to emit `dist/broker.mjs`, a single ESM file with all dependencies bundled (including `@cellpi/protocol`).
2. Add a `bin` entry `cellpi-broker` → `dist/broker.mjs` with a `#!/usr/bin/env node` banner.
3. Subcommands in `src/main.ts` (`process.argv[2]`):
   - none / `run`: start the servers (current behaviour).
   - `install`: write `~/Library/LaunchAgents/dev.cellpi.broker.plist` with `ProgramArguments` = `[process.execPath, <absolute path of dist/broker.mjs>, "run"]`, `RunAtLoad` and `KeepAlive` true, logs to `~/.local/state/cellpi/broker.log` (stdout and stderr). Then run `launchctl bootout gui/<uid>/dev.cellpi.broker` (ignore failure) and `launchctl bootstrap gui/<uid> <plist>`. Print what it did.
   - `uninstall`: bootout and delete the plist.
   - `status`: print whether the socket exists, the port is listening, and a pairing file exists.
4. Note in the README (create `packages/broker/README.md`): `process.execPath` is fnm's current Node, so after a Node upgrade, run `install` again.

## Done when

- [x] `vp run @cellpi/broker#build` produces `dist/broker.mjs`; `node dist/broker.mjs status` runs.
- [x] Manual: installation created the listener, and launchd restarted it after a user-approved `SIGTERM` (see Notes).

## Notes

A copy of `broker.mjs` ran `status` from a temporary directory without access to the workspace's `node_modules`. `node dist/broker.mjs install` installed `dev.cellpi.broker`. `lsof -iTCP:47821 -sTCP:LISTEN` showed `node` PID `30290` on `*:47821`; after `SIGTERM`, it showed replacement PID `30932` listening on the same port. The LaunchAgent was left running.
