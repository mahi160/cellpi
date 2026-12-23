#!/usr/bin/env bash
# The one verification sequence for local runs and CI; it never signs or publishes.
set -euo pipefail
cd "$(dirname "$0")/.."

bash scripts/test-android-version.sh
vp install --frozen-lockfile
vp run ready

cd apps/mobile
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
