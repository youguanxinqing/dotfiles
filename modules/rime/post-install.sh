#!/usr/bin/env bash
#
# 装好的鼠须管不在输入法列表里，配置也没部署：要在系统设置里手动加、再点「重新部署」。
# 这里用鼠须管自带的命令行做掉这两件事。已经启用的机器不再切换当前输入法，
# 已经部署过（build/ 在）的不重新部署 —— 雾凇的词库部署一次要几十秒。

set -euo pipefail

SQUIRREL="/Library/Input Methods/Squirrel.app/Contents/MacOS/Squirrel"
[[ -x "$SQUIRREL" ]] || exit 0

if ! defaults read com.apple.HIToolbox AppleEnabledInputSources 2>/dev/null \
  | grep -q 'im.rime.inputmethod.Squirrel'; then
  "$SQUIRREL" --register-input-source
  "$SQUIRREL" --enable-input-source
  "$SQUIRREL" --select-input-source im.rime.inputmethod.Squirrel.Hans
  echo "Enabled Squirrel as an input source."
fi

if [[ ! -d "$HOME/Library/Rime/build" ]]; then
  "$SQUIRREL" --reload
  echo "Deploying the Rime config; the first deploy takes a while."
fi
