#!/usr/bin/env bash
# Installs the packed extension into an empty home and checks that pi brings up the broker.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
mkdir -p "$work/pkg" "$work/home/.config/cellpi"

(cd "$repo" && vp pm pack --filter pi-cellpi --pack-destination "$work/pkg")
tar -xzf "$work"/pkg/*.tgz -C "$work/pkg"

# A global pi wins; CI has only the repository's pinned one.
export PATH="$PATH:$repo/packages/extension/node_modules/.bin"
export HOME="$work/home" TMUX_TMPDIR="$work" PI_OFFLINE=1
unset TMUX TMUX_PANE PI_CODING_AGENT_DIR PI_CHILD
cleanup() {
  tmux kill-server 2>/dev/null || true
  # Only the broker started from this run's copy of the package.
  pkill -f "${work##*/}/pkg/package/dist/broker.mjs" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

port=$((20000 + RANDOM % 20000))
echo "{\"port\": $port}" >"$HOME/.config/cellpi/config.json"
log="$HOME/.local/state/cellpi/broker.log"

pi install "$work/pkg/package"
tmux new-session -d -s check -x 200 -y 50 -c "$HOME" pi

for _ in $(seq 60); do
  grep -q 'extension message register' "$log" 2>/dev/null && break
  sleep 0.5
done
if ! grep -q 'extension message register' "$log" 2>/dev/null; then
  echo "pi never registered with a broker" >&2
  tmux capture-pane -p -t check >&2 || true
  cat "$log" >&2 || true
  exit 1
fi
node "$work/pkg/package/dist/broker.mjs" status | tee "$work/status"
grep -q "port $port: listening" "$work/status"
echo "Install works."
