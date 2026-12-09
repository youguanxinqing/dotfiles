#!/usr/bin/env bash
#
# The Homebrew formula is the open-source tailscaled. Unlike the GUI app it does
# not start itself and never touches DNS, so on its own a fresh Mac still cannot
# resolve any *.ts.net host. This hook does the two root steps and leaves the
# sign-in (`sudo tailscale up`, which opens a browser) to the user.
#
# Both root steps leave existing state alone: a running daemon is not restarted
# and a resolver file someone else wrote is not replaced.

set -euo pipefail

command -v tailscale >/dev/null 2>&1 || exit 0

RESOLVER=/etc/resolver/ts.net
# 100.100.100.100 is Tailscale's MagicDNS address. /etc/resolver matches by
# suffix, so one ts.net file covers the tailnet without naming it in this repo.
RESOLVER_LINE="nameserver 100.100.100.100"

need_sudo() {
  sudo -n true 2>/dev/null && return 0
  [[ -t 0 ]] || return 1
  echo "Tailscale setup needs administrator access; enter your password for sudo."
  sudo -v
}

daemon_running() {
  # ps, not pgrep: launchd starts it by absolute path. Read ps into a variable
  # first: under pipefail, `ps | grep -q` fails whenever grep exits on the first
  # match and ps takes SIGPIPE, so a running daemon looked absent.
  local procs
  procs="$(ps -ax -o comm=)"
  grep -q '/tailscaled$' <<<"$procs"
}

if ! daemon_running; then
  brew_bin="$(command -v brew || true)"
  if [[ -z "$brew_bin" ]]; then
    echo "brew not found; start tailscaled with: sudo brew services start tailscale" >&2
  elif need_sudo; then
    sudo "$brew_bin" services start tailscale
  else
    echo "tailscaled is not running; start it with: sudo brew services start tailscale" >&2
  fi
fi

if [[ ! -e "$RESOLVER" ]]; then
  if need_sudo; then
    sudo mkdir -p /etc/resolver
    printf '%s\n' "$RESOLVER_LINE" | sudo tee "$RESOLVER" >/dev/null
    echo "Pointed *.ts.net at MagicDNS: $RESOLVER"
  else
    echo "*.ts.net will not resolve until $RESOLVER contains: $RESOLVER_LINE" >&2
  fi
elif ! grep -qx "$RESOLVER_LINE" "$RESOLVER"; then
  echo "Leaving $RESOLVER as it is; *.ts.net needs: $RESOLVER_LINE" >&2
fi

# Give a just-started daemon a moment before judging the login state.
for _ in 1 2 3 4 5; do
  tailscale status >/dev/null 2>&1 && exit 0
  daemon_running || break
  sleep 1
done
echo "Tailscale is not connected yet: run \`sudo tailscale up\` and sign in to the tailnet."
