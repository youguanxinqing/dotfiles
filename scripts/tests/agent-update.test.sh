#!/usr/bin/env bash

set -euo pipefail

# shellcheck source=scripts/tests/testlib.sh
source "${DOTFILES_TEST_ROOT:-$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)}/scripts/tests/testlib.sh"
new_test_root

# Fake installs: a Homebrew cask linked into bin, a cask behind a generated
# wrapper script (agy's shape), a global npm package, and a /nix/store-style
# install agent-update must leave alone. Fake curl/brew/npm never reach the network.
BREW_PREFIX="$TEST_ROOT/brew"
NODE_PREFIX="$TEST_ROOT/node"
FAKE_BIN="$TEST_ROOT/fakebin"
STATE="$TEST_ROOT/state"
LOG="$TEST_ROOT/calls.log"
mkdir -p "$BREW_PREFIX/bin" "$BREW_PREFIX/Caskroom/linked-cask/1.0" \
  "$BREW_PREFIX/Caskroom/wrapped-cask/2.0,77" \
  "$NODE_PREFIX/bin" "$NODE_PREFIX/lib/node_modules/@scope/npm-agent/dist" \
  "$TEST_ROOT/store/bin" "$FAKE_BIN"

printf '#!/bin/sh\n' > "$BREW_PREFIX/Caskroom/linked-cask/1.0/linked"
chmod +x "$BREW_PREFIX/Caskroom/linked-cask/1.0/linked"
ln -s ../Caskroom/linked-cask/1.0/linked "$BREW_PREFIX/bin/linked"
printf '#!/bin/bash\nexport X=1\nexec "%s/Caskroom/wrapped-cask/2.0,77/run" "$@"\n' \
  "$BREW_PREFIX" > "$BREW_PREFIX/bin/wrapped"
chmod +x "$BREW_PREFIX/bin/wrapped"
printf '#!/bin/sh\necho "brew $*" >> "%s"\n' "$LOG" > "$BREW_PREFIX/bin/brew"
chmod +x "$BREW_PREFIX/bin/brew"

printf '{\n  "name": "@scope/npm-agent",\n  "version": "1.8.0"\n}\n' \
  > "$NODE_PREFIX/lib/node_modules/@scope/npm-agent/package.json"
printf '#!/bin/sh\n' > "$NODE_PREFIX/lib/node_modules/@scope/npm-agent/dist/cli.js"
chmod +x "$NODE_PREFIX/lib/node_modules/@scope/npm-agent/dist/cli.js"
ln -s ../lib/node_modules/@scope/npm-agent/dist/cli.js "$NODE_PREFIX/bin/npmagent"
printf '#!/bin/sh\necho "npm $*" >> "%s"\n' "$LOG" > "$NODE_PREFIX/bin/npm"
chmod +x "$NODE_PREFIX/bin/npm"

# pi.dev's managed layout: ~/.local/bin/pimanaged -> <agent>/bin/pimanaged.
PI_AGENT="$TEST_ROOT/pi-home/.pi/agent"
mkdir -p "$PI_AGENT/bin" "$PI_AGENT/install" "$TEST_ROOT/localbin"
printf '#!/bin/sh\necho "pi $*" >> "%s"\n' "$LOG" > "$PI_AGENT/bin/pimanaged"
chmod +x "$PI_AGENT/bin/pimanaged"
printf '{\n  "kind": "pi-managed-install",\n  "schemaVersion": 1\n}\n' > "$PI_AGENT/install/managed-install.json"
printf '1.8.0\n' > "$PI_AGENT/install/current-version"
ln -s "$PI_AGENT/bin/pimanaged" "$TEST_ROOT/localbin/pimanaged"

# Claude Code's native installer: ~/.local/bin/<cmd> -> <data>/claude/versions/<version>.
mkdir -p "$TEST_ROOT/claude-data/claude/versions"
printf '#!/bin/sh\necho "claude $*" >> "%s"\n' "$LOG" > "$TEST_ROOT/claude-data/claude/versions/2.1.334"
chmod +x "$TEST_ROOT/claude-data/claude/versions/2.1.334"
ln -s "$TEST_ROOT/claude-data/claude/versions/2.1.334" "$TEST_ROOT/localbin/nativeclaude"

printf '#!/bin/sh\n' > "$TEST_ROOT/store/bin/storeagent"
chmod +x "$TEST_ROOT/store/bin/storeagent"
# On NixOS a node package resolves into /nix/store/<hash>/lib/node_modules/...;
# only a real /nix/store path can exercise that, so it is checked where one exists.

# The fake registry answers with $LATEST_<kind> and logs each request.
cat > "$FAKE_BIN/curl" <<EOF
#!/bin/sh
for url; do :; done
echo "curl \$url" >> "$LOG"
case "\$url" in
  *formulae.brew.sh*linked-cask*) printf '{"token":"linked-cask","version":"%s","depends_on":{"version":"9"}}' "\$LATEST_LINKED" ;;
  *formulae.brew.sh*wrapped-cask*) printf '{"version":"%s"}' "\$LATEST_WRAPPED" ;;
  *pi.dev/api/installer/releases/latest) printf '{\n\t"schemaVersion": 1,\n\t"version": "%s",\n\t"packages": [{"version": "0.0.1"}]\n}' "\$LATEST_PI" ;;
  *downloads.claude.ai/claude-code-releases/latest) printf '%s\n' "\$LATEST_CLAUDE" ;;
  *downloads.claude.ai/claude-code-releases/stable) printf '%s\n' "\$LATEST_CLAUDE_STABLE" ;;
  *registry.npmjs.org/@scope/npm-agent/latest) printf '{"name":"@scope/npm-agent","version":"%s"}' "\$LATEST_NPM" ;;
  *) exit 22 ;;
esac
EOF
chmod +x "$FAKE_BIN/curl"

run_update() {
  PATH="$TEST_ROOT/localbin:$BREW_PREFIX/bin:$NODE_PREFIX/bin:$TEST_ROOT/store/bin:$FAKE_BIN:$TEST_SYSTEM_PATH" \
    XDG_STATE_HOME="$TEST_ROOT/xdg" LATEST_LINKED="${LATEST_LINKED:-1.0}" LATEST_PI="${LATEST_PI:-1.8.0}" \
    LATEST_WRAPPED="${LATEST_WRAPPED:-2.0,77}" LATEST_NPM="${LATEST_NPM:-1.8.0}" \
    LATEST_CLAUDE="${LATEST_CLAUDE:-2.1.334}" LATEST_CLAUDE_STABLE="${LATEST_CLAUDE_STABLE:-2.1.334}" \
    CLAUDE_CONFIG_DIR="${CLAUDE_CONFIG_DIR:-$TEST_ROOT/claude-config}" \
    "$ROOT/bin/agent-update" "$@" < /dev/null
}

wait_for_cache() {
  local i=0
  while [ ! -s "$TEST_ROOT/xdg/agent-update/$1" ] || [ "$(sed -n 2p "$TEST_ROOT/xdg/agent-update/$1")" != "$2" ]; do
    i=$((i + 1))
    [ "$i" -lt 100 ] || die "No background refresh recorded $2 for $1."
    sleep 0.05
  done
}

# First launch: no cache, so it returns at once and refreshes in the background.
LATEST_LINKED=1.1 run_update linked
wait_for_cache linked 1.1
LATEST_WRAPPED=2.1,80 run_update wrapped
wait_for_cache wrapped 2.1,80
LATEST_NPM=1.10.0 run_update npmagent
wait_for_cache npmagent 1.10.0
grep -Fq 'curl https://registry.npmjs.org/@scope/npm-agent/latest' "$LOG" || die "npm scope was not detected."
LATEST_PI=1.10.0 run_update pimanaged
wait_for_cache pimanaged 1.10.0
LATEST_CLAUDE=2.1.346 run_update nativeclaude
wait_for_cache nativeclaude 2.1.346
grep -q '^brew\|^npm' "$LOG" && die "A launch without a cached verdict must not upgrade."

# Not a terminal: a cached newer version still must not block a script.
run_update linked
grep -q '^brew' "$LOG" && die "A non-interactive launch upgraded."

# Interactive launch with a cached newer version upgrades through the owning manager.
AGENT_UPDATE_INTERACTIVE=1 run_update linked 2>/dev/null
grep -Fqx 'brew upgrade --cask linked-cask' "$LOG" || die "Cask upgrade did not run."
AGENT_UPDATE_INTERACTIVE=1 run_update wrapped 2>/dev/null
grep -Fqx 'brew upgrade --cask wrapped-cask' "$LOG" || die "Wrapper-script cask was not detected."
AGENT_UPDATE_INTERACTIVE=1 run_update npmagent 2>/dev/null
grep -Fqx 'npm install --global @scope/npm-agent@latest' "$LOG" || die "npm upgrade did not run."
AGENT_UPDATE_INTERACTIVE=1 run_update pimanaged 2>/dev/null
grep -Fqx 'pi update' "$LOG" || die "A managed pi must upgrade through pi update, not npm."
AGENT_UPDATE_INTERACTIVE=1 run_update nativeclaude 2>/dev/null
grep -Fqx 'claude update' "$LOG" || die "A native Claude install must upgrade through claude update."

# The native install follows the channel `claude update` uses: stable when settings say so.
mkdir -p "$TEST_ROOT/claude-stable"
printf '{\n  "autoUpdatesChannel": "stable"\n}\n' > "$TEST_ROOT/claude-stable/settings.json"
CLAUDE_CONFIG_DIR="$TEST_ROOT/claude-stable" LATEST_CLAUDE=2.1.346 LATEST_CLAUDE_STABLE=2.1.332 \
  run_update nativeclaude --refresh
[ "$(sed -n 2p "$TEST_ROOT/xdg/agent-update/nativeclaude")" = 2.1.332 ] \
  || die "A native Claude on the stable channel was compared against latest."

# A no-op upgrade (the fake brew changes nothing) is not retried every launch.
: > "$LOG"
AGENT_UPDATE_INTERACTIVE=1 run_update linked 2>/dev/null
grep -q '^brew' "$LOG" && die "A failed or no-op upgrade was retried before the next refresh."

# 1.10.0 is newer than 1.8.0, and a local build ahead of the registry is not outdated.
printf 'npm %s @scope/npm-agent\n1.7.9\n' "$NODE_PREFIX" > "$TEST_ROOT/xdg/agent-update/npmagent"
AGENT_UPDATE_INTERACTIVE=1 run_update npmagent 2>/dev/null
grep -q '^npm' "$LOG" && die "An older registry version triggered an upgrade."

# A cache written for a different install (another fnm node) is ignored.
printf 'npm /elsewhere @scope/npm-agent\n9.9.9\n' > "$TEST_ROOT/xdg/agent-update/npmagent"
AGENT_UPDATE_INTERACTIVE=1 run_update npmagent 2>/dev/null
grep -q '^npm' "$LOG" && die "A cache for another install triggered an upgrade."
# Its background refresh rewrites the cache for this install; wait so no
# refresh outlives the test directory.
wait_for_cache npmagent 1.8.0

# A lock left by a killed upgrade (dead pid) does not block upgrades forever.
: > "$LOG"
printf 'cask %s linked-cask\n9.0\n' "$BREW_PREFIX" > "$TEST_ROOT/xdg/agent-update/linked"
mkdir -p "$TEST_ROOT/xdg/agent-update/.linked.lock"
( exit 0 ) & dead_pid=$!; wait "$dead_pid"
echo "$dead_pid" > "$TEST_ROOT/xdg/agent-update/.linked.lock/pid"
AGENT_UPDATE_INTERACTIVE=1 run_update linked 2>/dev/null
grep -Fqx 'brew upgrade --cask linked-cask' "$LOG" || die "A stale lock blocked the upgrade."
[ ! -d "$TEST_ROOT/xdg/agent-update/.linked.lock" ] || die "The upgrade left its lock behind."

# While another live launch holds the lock, a launch waits for it, then starts.
: > "$LOG"
printf 'cask %s linked-cask\n9.0\n' "$BREW_PREFIX" > "$TEST_ROOT/xdg/agent-update/linked"
mkdir -p "$TEST_ROOT/xdg/agent-update/.linked.lock"
sleep 30 & holder=$!
echo "$holder" > "$TEST_ROOT/xdg/agent-update/.linked.lock/pid"
# The other upgrade finishes the way agent-update does: it records the installed
# version, then releases the lock.
( sleep 2; printf 'cask %s linked-cask\n1.0\n' "$BREW_PREFIX" > "$TEST_ROOT/xdg/agent-update/linked"
  rm -rf "$TEST_ROOT/xdg/agent-update/.linked.lock"; kill "$holder" 2>/dev/null ) &
start=$(date +%s)
AGENT_UPDATE_INTERACTIVE=1 run_update linked 2>/dev/null
elapsed=$(( $(date +%s) - start ))
[ "$elapsed" -ge 1 ] || die "A launch did not wait for the running upgrade."
grep -q '^brew' "$LOG" && die "A launch upgraded while another upgrade held the lock."
wait 2>/dev/null || true

# A version carrying escape sequences from the network is never cached or shown.
: > "$LOG"
rm -f "$TEST_ROOT/xdg/agent-update/linked"
LATEST_LINKED="$(printf '9.9\033]0;pwned\007')" run_update linked
sleep 0.5
[ ! -e "$TEST_ROOT/xdg/agent-update/linked" ] || die "An invalid version string was cached."

# GNU stat (Debian, Arch): `stat -f %m FILE` prints filesystem info to stdout and
# fails. An expired cache must still be refreshed there.
GNU_STAT="$TEST_ROOT/gnustat"
mkdir -p "$GNU_STAT"
printf '%s\n' '#!/bin/sh' 'case "$1" in' \
  '  -f) echo "  File: $3"; echo "    ID: 0 Namelen: 255 Type: apfs"; exit 1 ;;' \
  '  -c) echo 1000 ;;' 'esac' > "$GNU_STAT/stat"
chmod +x "$GNU_STAT/stat"
printf 'cask %s linked-cask\n1.0\n' "$BREW_PREFIX" > "$TEST_ROOT/xdg/agent-update/linked"
: > "$LOG"
PATH="$GNU_STAT:$TEST_ROOT/localbin:$BREW_PREFIX/bin:$NODE_PREFIX/bin:$FAKE_BIN:$TEST_SYSTEM_PATH" \
  XDG_STATE_HOME="$TEST_ROOT/xdg" LATEST_LINKED=1.2 "$ROOT/bin/agent-update" linked < /dev/null
wait_for_cache linked 1.2

# Installs owned by something else (Nix, vendor installers) are left alone.
: > "$LOG"
AGENT_UPDATE_INTERACTIVE=1 run_update storeagent
sleep 0.2
[ ! -s "$LOG" ] || die "agent-update touched an install it does not own: $(cat "$LOG")"
[ ! -e "$TEST_ROOT/xdg/agent-update/storeagent" ] || die "Unowned install got a cache entry."

nix_node_bin="$(ls -d /nix/store/*/lib/node_modules/*/package.json 2>/dev/null | head -n 1 || true)"
if [ -n "$nix_node_bin" ]; then
  ln -s "$nix_node_bin" "$TEST_ROOT/store/bin/nixnode"
  AGENT_UPDATE_INTERACTIVE=1 run_update nixnode
  sleep 0.2
  [ ! -s "$LOG" ] || die "agent-update treated a /nix/store node package as npm: $(cat "$LOG")"
fi

AGENT_UPDATE_DISABLE=1 AGENT_UPDATE_INTERACTIVE=1 run_update linked
[ ! -s "$LOG" ] || die "AGENT_UPDATE_DISABLE=1 did not disable agent-update."
