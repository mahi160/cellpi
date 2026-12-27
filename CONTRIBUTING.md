# Contributing

## Layout

| Path                                 | What                                                     |
| ------------------------------------ | -------------------------------------------------------- |
| `packages/protocol`                  | Wire types, validators, encryption, shared test fixtures |
| `packages/extension`                 | The pi extension, published to npm as `pi-cellpi`        |
| `packages/broker`                    | The broker, built into the extension's `dist/`           |
| `apps/mobile`                        | The Android app (Flutter)                                |
| `docs/design.md`, `docs/protocol.md` | How it works. Change these first, then the code          |

## Set up and check

You need [Vite+](https://viteplus.dev) (`vp`) and, for the app, Flutter.

```sh
vp install
vp check && vp test
cd apps/mobile && flutter pub get && flutter analyze && flutter test
```

`bash scripts/verify.sh` (Flutter 3.50.1) checks version numbering, installs from both lockfiles, runs `vp check`, `vp test`, `flutter analyze` and `flutter test`, then pairs the app's connector with a throwaway broker on loopback. It never signs or publishes. CI also runs:

```sh
bash scripts/test-install.sh   # installs the packed extension into an empty home; needs pi and tmux
cd apps/mobile && flutter build apk --debug --target-platform android-arm64   # not on release tags
```

## Manual smoke checklist

The tests check what CellPi asks Android, tmux and the shell for, not what they then do. Before a release, on a real phone and computer, with a scratch folder as the project:

- [ ] Start pi from the phone in a new folder: the trust prompt appears once, and `pwd` in that session is the folder.
- [ ] Repeat with a shell startup file that ends in `cd /`: pi does not start and the pane says why. Remove the line afterwards.
- [ ] Reboot the phone and unlock it, without opening CellPi: the connection notification returns and a question raises an alert.
- [ ] Install a newer build over the old one, without opening it: the same.
- [ ] Tap Disconnect, then reboot: the service stays stopped.
- [ ] Log out and in on the computer with the broker service installed: the phone reconnects.

## Run your own build

```sh
vp run @cellpi/broker#build
pi install "$PWD/packages/extension"
pkill -f 'broker.mjs run'        # any open pi starts the new build
cd apps/mobile && flutter run
```

A debug build of the app is signed differently from a release, so uninstall one before installing the other.

## Releasing

`scripts/release.sh X.Y.Z` tags the pushed `main`. CI builds and signs `cellpi.apk`, creates the GitHub release, and publishes `pi-cellpi` to npm.

Once, before the first npm release:

1. Keep an offline copy of the Android upload keystore and its passwords. Without them no installed app can ever be updated.
2. Publish a first version by hand from `main`, because npm lets you add a trusted publisher only to an existing package. Use a number below your next release:

   ```sh
   bash scripts/npm-pack.sh 0.0.1 /tmp/pkg
   cd /tmp && npm login && npm publish ./pkg/pi-cellpi-0.0.1.tgz --access public
   ```

3. On npmjs.com, add a trusted publisher to `pi-cellpi`: GitHub Actions, user `mahi160`, repository `cellpi`, workflow `release.yml`, no environment, and allow `npm publish`.
4. In the repository settings, add the Actions variable `NPM_PUBLISH` = `true`.
5. Release within two days, or npm expires the unused trusted publisher.

Tokens are not needed: CI signs in to npm through GitHub. Re-running a release skips a version npm already has.
