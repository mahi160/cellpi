#!/usr/bin/env bash
# Tag the pushed main commit; .github/workflows/release.yml builds and publishes it: scripts/release.sh 0.2.0
set -euo pipefail

version="${1:?usage: scripts/release.sh X.Y.Z}"
root="$(cd "$(dirname "$0")/.." && pwd)"
bash "$root/scripts/android-version.sh" "$@" >/dev/null

[[ -z "$(git -C "$root" status --porcelain)" ]] || { echo "Commit your changes first" >&2; exit 1; }
git -C "$root" fetch --quiet origin main
[[ "$(git -C "$root" rev-parse HEAD)" == "$(git -C "$root" rev-parse origin/main)" ]] || { echo "Push main first" >&2; exit 1; }

git -C "$root" tag -a "v$version" -m "v$version"
git -C "$root" push origin "v$version"
echo "Pushed v$version. Follow the build with: gh run watch --repo mahi160/fluorine"
