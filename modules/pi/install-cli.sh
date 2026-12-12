#!/usr/bin/env bash
#
# pi 本体走官方安装器（https://pi.dev/install.sh），不走 `npm install -g`：
# - 安装器按 lockfile `npm ci`，传递依赖是钉死的；npm 全局装不钉（pi 自己启动时
#   也这样提示）。
# - 装在 ~/.pi/agent/install/releases/<version>，入口是 ~/.local/bin/pi →
#   ~/.pi/agent/bin/pi。跟 fnm 当前选的 node 版本无关：以前装进某个 node 的全局
#   目录，fnm 默认版本一换，pi 就从 PATH 上消失了。
# - 之后用 `pi update` 升级，fish 的 pi 函数经 agent-update 调它。
# 运行时仍要 PATH 上有 Node.js 22.19+（fnm 那份即可），node 模块排在 pi 前面。
#
# NixOS 不走这里：nix/home.nix 从 llm-agents.nix 装 pi，链进 ~/.local/bin，
# 升级跟 nixos-update 走。这里遇到 Nix 的 pi 视为已满足，绝不在 NixOS 上装第二份。

set -euo pipefail

AGENT_DIR="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"
INSTALL_ROOT="$AGENT_DIR/install"
LAUNCHER="$AGENT_DIR/bin/pi"
ENTRY="$HOME/.local/bin/pi"
INSTALLER_URL="https://pi.dev/install.sh"

managed_installed() {
  [ -f "$INSTALL_ROOT/managed-install.json" ] && [ -f "$INSTALL_ROOT/current-version" ] && [ -x "$LAUNCHER" ]
}

# 入口必须真指向这份安装，不然「装好了」只是 ~/.pi 里有文件，敲 pi 还是找不到。
entry_ok() {
  [ -L "$ENTRY" ] && [ "$(readlink "$ENTRY")" = "$LAUNCHER" ]
}

nix_provides_pi() {
  local bin
  [ -e /etc/NIXOS ] && return 0
  bin="$(command -v pi 2>/dev/null)" || return 1
  case "$(readlink -f "$bin" 2>/dev/null || echo "$bin")" in
    /nix/store/*) return 0 ;;
  esac
  return 1
}

# 安装器在有终端时会弹菜单、装完还问要不要直接启动 pi。脱离控制终端后它走默认
# 动作（新装 / 把 npm 装的旧版迁过来）且不再提问，install.sh 才能无人值守。
run_detached() {
  if command -v perl >/dev/null 2>&1; then
    perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV or die "exec: $!\n"' "$@" < /dev/null
  else
    "$@" < /dev/null
  fi
}

case "${1:-}" in
  check)
    { managed_installed && entry_ok; } || nix_provides_pi
    ;;
  install)
    if nix_provides_pi; then
      echo "pi comes from Nix on this machine; nothing to install." >&2
      exit 0
    fi
    if managed_installed; then
      if ! entry_ok; then
        if [ -e "$ENTRY" ] && [ ! -L "$ENTRY" ]; then
          echo "$ENTRY is not pi's launcher link; move it aside, then rerun." >&2
          exit 1
        fi
        mkdir -p "$(dirname "$ENTRY")"
        ln -sfn "$LAUNCHER" "$ENTRY"
        echo "Relinked $ENTRY -> $LAUNCHER"
      fi
      echo "Already installed: pi $(cat "$INSTALL_ROOT/current-version")"
      exit 0
    fi
    command -v node >/dev/null 2>&1 || { echo "Node.js is required to install pi (node module)." >&2; exit 1; }
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    curl -fsSL --max-time 60 "$INSTALLER_URL" -o "$tmp/install.sh"
    mkdir -p "$HOME/.local/bin"
    # ~/.local/bin 放最前，安装器才会把入口链接放这里，而不是 Homebrew 的 bin，
    # 也就不会去改 shell 配置（~/.config/fish 就是这个仓库）。
    PATH="$HOME/.local/bin:$PATH" run_detached sh "$tmp/install.sh" | cat
    managed_installed || { echo "pi installer finished without a managed install." >&2; exit 1; }
    ;;
  clean)
    managed_installed || exit 0
    if [ -L "$ENTRY" ] && [ "$(readlink "$ENTRY")" = "$LAUNCHER" ]; then
      rm -f "$ENTRY"
    fi
    rm -f "$LAUNCHER"
    rm -rf "$INSTALL_ROOT"
    echo "Removed managed pi from $INSTALL_ROOT"
    ;;
  *)
    echo "Usage: $0 check|install|clean" >&2
    exit 2
    ;;
esac
