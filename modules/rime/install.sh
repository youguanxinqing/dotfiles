#!/usr/bin/env bash
#
# Rime 的配置（雾凇拼音方案、自定义短语、工作词库）是自己的仓库，和 nvim 配置一样
# 不搬进来：clone 到 ~/Library/Rime，鼠须管直接读那里。只装鼠须管不 clone 的话，
# 新机器上是一份没有方案的空 Rime，打不出字来。
#
# 先 clone 再装 app：鼠须管第一次启动发现 ~/Library/Rime 不存在会自己建一个默认目录，
# 之后这里就只能 "Refusing to replace unmanaged path" 了。
#
# HTTPS 拉、SSH 推，理由同 modules/neovim/install.sh。

set -euo pipefail

# 变量只为测试留的口子：test.sh 拿本地仓库当上游、拿假目录当 app，不碰网络和系统目录。
REPO="${DOTFILES_RIME_REPO:-https://github.com/youguanxinqing/rime.git}"
PUSH_REPO="${DOTFILES_RIME_PUSH_REPO:-git@github.com:youguanxinqing/rime.git}"
APP="${DOTFILES_SQUIRREL_APP:-/Library/Input Methods/Squirrel.app}"
TARGET="$HOME/Library/Rime"

# ~/Library/Rime 是指向别处 clone 的软链也算：已有的机器就是这么放的，
# git -C 会跟着链走。
is_our_clone() {
  local origin
  [[ -d "$TARGET/.git" ]] || return 1
  origin="$(git -C "$TARGET" remote get-url origin 2>/dev/null)" || return 1
  [[ "$origin" == "$REPO" || "$origin" == "$PUSH_REPO" ]]
}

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
    is_our_clone || exit 1
    ;;
  install)
    if is_our_clone; then
      echo "Already cloned: $TARGET"
    elif [[ -e "$TARGET" || -L "$TARGET" ]]; then
      # 可能是鼠须管自己生成的默认目录，也可能是手写的配置。不覆盖、不备份 —— 报出来。
      echo "Refusing to replace unmanaged path: $TARGET" >&2
      exit 1
    else
      mkdir -p "$(dirname "$TARGET")"
      git clone "$REPO" "$TARGET"
      git -C "$TARGET" remote set-url --push origin "$PUSH_REPO"
      echo "Cloned Rime config: $TARGET"
    fi
    if [[ -d "$APP" ]]; then
      echo "Squirrel is already installed: $APP"
      exit 0
    fi
    # .pkg 安装，Homebrew 会要一次管理员密码。
    brew="$(find_brew || true)"
    [[ -n "$brew" ]] || { echo "Homebrew is required to install Squirrel." >&2; exit 1; }
    "$brew" install --cask squirrel-app
    [[ -d "$APP" ]] || { echo "Squirrel was not found after installing it." >&2; exit 1; }
    ;;
  clean)
    # 都不删：配置是有自己 remote 的仓库（还有没提交的词库改动和学习记录），
    # 输入法卸不卸是人的决定。
    echo "Leaving Squirrel and the Rime config in place: $TARGET"
    ;;
  *)
    echo "Usage: $0 check|install|clean" >&2
    exit 2
    ;;
esac
