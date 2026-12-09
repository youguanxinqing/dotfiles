#!/usr/bin/env bash
#
# 装好的鼠须管不在输入法列表里，配置也没部署：要在系统设置里手动加、再点「重新部署」。
# 这里用鼠须管自带的命令行做掉这两件事。
# 已经部署过（build/ 在）的不重新部署。

set -euo pipefail

SQUIRREL="/Library/Input Methods/Squirrel.app/Contents/MacOS/Squirrel"
[[ -x "$SQUIRREL" ]] || exit 0

# 注册和启用都是幂等的（再跑会回 "already ..."）。鼠须管的 .pkg 自己就会启用，
# 所以"这次是不是新启用"判断不了是不是新机器；用 build/ 在不在判断：没部署过
# 才是第一次，这时切过去。之后每次跑 install.sh 都不动当前输入法。
"$SQUIRREL" --register-input-source >/dev/null 2>&1 || true
"$SQUIRREL" --enable-input-source >/dev/null 2>&1 || true

if [[ ! -d "$HOME/Library/Rime/build" ]]; then
  # --build 在当前目录直接编译方案，不需要鼠须管在运行；--reload 只是通知一个
  # 正在运行的鼠须管，刚装完它还没被选中过、没在跑，通知了也没人收。
  echo "Deploying the Rime config…"
  (cd "$HOME/Library/Rime" && "$SQUIRREL" --build >/dev/null 2>&1) || echo "Rime deploy failed; deploy again from the Squirrel menu." >&2
  # 刚装的输入法，系统常常要等用户在菜单里选过一次（或注销重登）才肯切，
  # 失败不算错，说清楚就行。
  if ! "$SQUIRREL" --select-input-source im.rime.inputmethod.Squirrel.Hans >/dev/null 2>&1; then
    echo "Pick Squirrel from the input menu once (or log out and back in) to start using it."
  fi
fi
