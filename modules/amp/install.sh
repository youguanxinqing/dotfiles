#!/usr/bin/env bash
#
# Amp 官方安装器 https://ampcode.com/install.sh：下载 static.ampcode.com 上的原生
# 二进制（不需要 Node），按同源的 sha256 校验，放进 ~/.amp/bin/amp，再在 PATH 上
# 已有的 ~/.local/bin 里建链接。只有 ~/.local/bin 不在 PATH 上时，它才会往
# shell profile 追加一行——fish 下就是 ~/.config/fish/config.fish，也就是本仓库。
# 所以运行时把 ~/.local/bin 放到 PATH 最前，并在前后比对 config.fish，被改了就报错。

set -euo pipefail

AMP_HOME="${AMP_HOME:-$HOME/.amp}"
BINARY="$AMP_HOME/bin/amp"
ENTRY="$HOME/.local/bin/amp"
INSTALLER_URL="https://ampcode.com/install.sh"
FISH_CONFIG="$HOME/.config/fish/config.fish"

entry_ok() { [ -L "$ENTRY" ] && [ "$(readlink "$ENTRY")" = "$BINARY" ]; }
installed() { [ -x "$BINARY" ] && entry_ok; }

nix_provides_amp() {
  local bin
  [ -e /etc/NIXOS ] && return 0
  bin="$(command -v amp 2>/dev/null)" || return 1
  case "$(readlink -f "$bin" 2>/dev/null || echo "$bin")" in
    /nix/store/*) return 0 ;;
  esac
  return 1
}

fingerprint() { [ -f "$1" ] && cksum < "$1" || echo absent; }

case "${1:-}" in
  check) installed || nix_provides_amp ;;
  install)
    if nix_provides_amp; then
      echo "amp comes from Nix on this machine; nothing to install." >&2
      exit 0
    fi
    if installed; then echo "Already installed: amp"; exit 0; fi
    if [ -e "$ENTRY" ] && [ ! -L "$ENTRY" ]; then
      echo "$ENTRY exists and is not a link; move it aside, then rerun." >&2
      exit 1
    fi
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    curl -fsSL --max-time 60 "$INSTALLER_URL" -o "$tmp/install.sh"
    mkdir -p "$HOME/.local/bin"
    before="$(fingerprint "$FISH_CONFIG")"
    PATH="$HOME/.local/bin:$PATH" bash "$tmp/install.sh" < /dev/null
    if [ "$(fingerprint "$FISH_CONFIG")" != "$before" ]; then
      echo "The Amp installer modified $FISH_CONFIG; revert that change (it belongs in local.d)." >&2
      exit 1
    fi
    installed || { echo "Amp installer finished without $ENTRY -> $BINARY." >&2; exit 1; }
    ;;
  clean)
    if entry_ok; then rm -f "$ENTRY"; fi
    rm -f "$BINARY"
    ;;
  *) echo "Usage: $0 check|install|clean" >&2; exit 2 ;;
esac
