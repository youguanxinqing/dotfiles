#!/usr/bin/env bash
#
# 装好的鼠须管不在输入法列表里，配置也没部署：要在系统设置里手动加、再点「重新部署」。
# 这里用鼠须管自带的命令行做掉这两件事。已经部署过（build/ 在）的什么也不做。

set -euo pipefail

SQUIRREL="/Library/Input Methods/Squirrel.app/Contents/MacOS/Squirrel"
[[ -x "$SQUIRREL" ]] || exit 0

# 注册和启用都是幂等的（再跑会回 "already ..."）。鼠须管的 .pkg 自己就会启用，
# 所以"这次是不是新启用"判断不了是不是新机器；用 build/ 在不在判断：没部署过
# 才是第一次，这时切过去。之后每次跑 install.sh 都不动当前输入法。
"$SQUIRREL" --register-input-source >/dev/null 2>&1 || true
"$SQUIRREL" --enable-input-source >/dev/null 2>&1 || true

if [[ ! -d "$HOME/Library/Rime/build" ]]; then
  # 刚装完的鼠须管，系统不会因为用户在菜单里选中它就把进程拉起来：选了、打字，
  # 照样是英文，连日志都没有。先手动起一次，再让它做完整部署 —— --reload 只通知
  # 正在运行的鼠须管，--build 只编译方案、不生成 squirrel.yaml。
  echo "Starting Squirrel and deploying the Rime config…"
  open -g "/Library/Input Methods/Squirrel.app" || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    procs="$(ps -ax -o comm=)"
    grep -q '/Input Methods/Squirrel.app/Contents/MacOS/Squirrel$' <<<"$procs" && break
    sleep 1
  done
  "$SQUIRREL" --reload || true
  if ! "$SQUIRREL" --select-input-source im.rime.inputmethod.Squirrel.Hans >/dev/null 2>&1; then
    echo "Pick Squirrel from the input menu once to start using it."
  fi
fi
