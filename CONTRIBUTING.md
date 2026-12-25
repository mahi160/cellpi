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

`scripts/verify.sh` runs what CI runs. `scripts/test-install.sh` installs the packed extension into an empty home and checks that the broker comes up.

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
2. Publish the first version by hand, because npm lets you add a trusted publisher only to an existing package: `vp pm pack --filter pi-cellpi --pack-destination /tmp/pkg`, then from `/tmp`: `npm login && npm publish ./pkg/*.tgz --access public`.
3. On npmjs.com, add a trusted publisher to `pi-cellpi`: repository `mahi160/cellpi`, workflow `release.yml`.
4. In the repository settings, add the Actions variable `NPM_PUBLISH` = `true`.
