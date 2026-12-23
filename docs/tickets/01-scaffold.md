# 01 — Scaffold the monorepo and the Flutter app

- **Status:** done
- **Size:** S
- **Depends on:** —

## Goal

An empty but working workspace: a Vite+ pnpm monorepo with three TS packages and a Flutter Android app, all checks green.

## Read first

- `docs/design.md`, sections "Pieces" and "Constants"
- `vp create --help`, `vp create --list`, https://viteplus.dev/guide/monorepo, https://viteplus.dev/guide/create

## Do

1. **Human prerequisites** (ask the user if any are missing; don't install system software yourself): `flutter` on PATH, the Android SDK with a platform and build tools, a JDK that `flutter doctor` accepts. `flutter doctor` must show the Android toolchain as OK.
2. Scaffold the monorepo in the repo root with `vp create vite:monorepo --package-manager pnpm --no-agent --no-interactive`. The directory already holds `AGENTS.md` and `docs/`. If `vp create` refuses a non-empty directory, scaffold into a temp dir and copy everything except its `AGENTS.md`/docs over. Keep our `AGENTS.md` and `docs/`.
3. Remove any sample apps or packages the template created.
4. Create three TS packages with the library template, or by hand following the template's package layout:
   - `packages/protocol` — name `@cellpi/protocol`
   - `packages/extension` — name `@cellpi/extension`
   - `packages/broker` — name `@cellpi/broker`
   Each has `src/index.ts` exporting nothing yet, plus one trivial passing test so `vp test` runs.
5. In `packages/extension/package.json`, add the pi package manifest: `"keywords": ["pi-package"]`, `"pi": { "extensions": ["./src/index.ts"] }`, and `peerDependencies` `{ "@earendil-works/pi-coding-agent": "*", "@earendil-works/pi-tui": "*" }`. Add the same two packages as `devDependencies` at the version `pi --version` reports, for types only.
6. Create the Flutter app: `flutter create --org dev.cellpi --project-name cellpi --platforms android apps/mobile`. Set `minSdkVersion` 26.
7. Add `.gitignore` entries for `node_modules/`, `dist/`, Flutter's `build/` and `.dart_tool/`.
8. `git init` if the template didn't. Don't commit.

## Done when

- [x] `vp install`, `vp check` and `vp test` pass at the root.
- [x] `cd apps/mobile && flutter analyze && flutter test` pass.
- [x] `ls packages` shows exactly `broker extension protocol`.

## Notes

Flutter was installed at `~/develop/flutter/bin` but missing from the session's PATH. With that directory on PATH, `flutter doctor` reported the Android toolchain as OK.
