#!/usr/bin/env bash
set -euo pipefail

validator="$(dirname "$0")/android-version.sh"
check_code() {
  local actual
  actual=$(bash "$validator" "$1")
  [[ "$actual" == "$2" ]] || { echo "$1: expected $2, got $actual" >&2; exit 1; }
}

check_code 0.0.1 1
check_code 1.0.99 10099
check_code 1.1.0 10100
check_code 210000.0.0 2100000000
for version in 1.0.100 1.100.0 01.0.0 1.00.0 1.0.00 0.0.0 210000.0.1 99999999999999999999.0.0; do
  if bash "$validator" "$version" >/dev/null 2>&1; then
    echo "Unexpectedly accepted $version" >&2
    exit 1
  fi
done
echo 'Android version boundaries passed.'
