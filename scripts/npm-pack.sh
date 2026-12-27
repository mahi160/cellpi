#!/usr/bin/env bash
# Pack pi-cellpi as version X.Y.Z into a folder: scripts/npm-pack.sh 0.2.0 /tmp/pkg
set -euo pipefail

usage="usage: scripts/npm-pack.sh X.Y.Z DIR"
version="${1:?$usage}"
dir="${2:?$usage}"
root="$(cd "$(dirname "$0")/.." && pwd)"
bash "$root/scripts/android-version.sh" "$version" >/dev/null
mkdir -p "$dir"
dir="$(cd "$dir" && pwd)"

manifest="$root/packages/extension/package.json"
saved="$(mktemp)"
cp "$manifest" "$saved"
# The version belongs only in the tarball; the checkout is left as it was.
trap 'cp "$saved" "$manifest"; rm -f "$saved"' EXIT

node -e 'const fs=require("fs"),[f,v]=process.argv.slice(1),p=JSON.parse(fs.readFileSync(f));p.version=v;fs.writeFileSync(f,JSON.stringify(p,null,2)+"\n")' "$manifest" "$version"
cd "$root"
vp pm pack --filter pi-cellpi --pack-destination "$dir"
