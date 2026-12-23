#!/usr/bin/env bash
set -euo pipefail

version="${1:-}"
if [[ $# != 1 || ! "$version" =~ ^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]?)\.(0|[1-9][0-9]?)$ ]]; then
  echo 'Expected canonical X.Y.Z with minor and patch between 0 and 99.' >&2
  exit 1
fi

build=$((BASH_REMATCH[1] * 10000 + BASH_REMATCH[2] * 100 + BASH_REMATCH[3]))
if (( build < 1 || build > 2100000000 )); then
  echo 'Android version code must be between 1 and 2100000000.' >&2
  exit 1
fi
printf '%s\n' "$build"
