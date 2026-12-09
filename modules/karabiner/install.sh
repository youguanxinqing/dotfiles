#!/usr/bin/env bash

set -euo pipefail

# Karabiner-Elements 的 cask 是个 .pkg：装的时候 Homebrew 会要一次管理员密码，
# 装完它的后台服务立刻起来，发现 ~/.config/karabiner 不存在就写一份默认配置。
# 引擎的 tree 链接见到一个已有的普通目录只会 "Skipped unmanaged path"，于是新机器
# 装完快捷键全是空的。所以在 brew 之前先把链建好，指向和 [link config] 完全相同的
# 源路径 —— 链接阶段读到它会当成 "Already linked" 记进状态，归属不乱。
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)"
SOURCE="$ROOT/configs/karabiner"
TARGET="$HOME/.config/karabiner"
# 变量只为测试留的口子：测试机上不该真装一个键盘驱动。
APP="${DOTFILES_KARABINER_APP:-/Applications/Karabiner-Elements.app}"

find_brew() {
  local candidate
  for candidate in "${HOMEBREW_PREFIX:-/opt/homebrew}/bin/brew" /usr/local/bin/brew; do
    if [[ -x "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  command -v brew 2>/dev/null
}

case "${1:-}" in
  check)
    [[ -d "$APP" ]] || exit 1
    ;;
  install)
    if [[ ! -e "$TARGET" && ! -L "$TARGET" ]]; then
      mkdir -p "$(dirname "$TARGET")"
      ln -s "$SOURCE" "$TARGET"
      echo "Linked before installing Karabiner: $TARGET"
    fi
    if [[ -d "$APP" ]]; then
      echo "Karabiner-Elements is already installed: $APP"
      exit 0
    fi
    brew="$(find_brew || true)"
    [[ -n "$brew" ]] || { echo "Homebrew is required to install Karabiner-Elements." >&2; exit 1; }
    "$brew" install --cask karabiner-elements
    [[ -d "$APP" ]] || { echo "Karabiner-Elements was not found after installing it." >&2; exit 1; }
    ;;
  clean)
    # 不卸载。它带着系统扩展和驱动，卸不卸是人的决定；配置链由 [link config] 收回。
    echo "Leaving Karabiner-Elements installed: $APP"
    ;;
  *)
    echo "Usage: $0 check|install|clean" >&2
    exit 2
    ;;
esac
