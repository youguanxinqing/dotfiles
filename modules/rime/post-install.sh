#!/usr/bin/env bash
#
# 装好的鼠须管不在输入法列表里，配置也没部署：要在系统设置里手动加、再点「重新部署」。
# 这里用鼠须管自带的命令行做掉这两件事。
# 已经部署过（build/ 在）的不重新部署 —— 雾凇的词库部署一次要几十秒。

set -euo pipefail

SQUIRREL="/Library/Input Methods/Squirrel.app/Contents/MacOS/Squirrel"
[[ -x "$SQUIRREL" ]] || exit 0

# 启用与否只问鼠须管自己：系统偏好里的 AppleEnabledInputSources 不一定记它。
# 两个命令都是幂等的，已经注册/启用过会回 "already ..."；只有这次新启用的才切过去，
# 否则每跑一次 install.sh 当前输入法就被换一次。
"$SQUIRREL" --register-input-source >/dev/null
enabled="$("$SQUIRREL" --enable-input-source 2>&1 || true)"
if ! grep -q 'already enabled' <<<"$enabled"; then
  "$SQUIRREL" --select-input-source im.rime.inputmethod.Squirrel.Hans || true
  echo "Enabled Squirrel as an input source."
fi

if [[ ! -d "$HOME/Library/Rime/build" ]]; then
  "$SQUIRREL" --reload
  echo "Deploying the Rime config; the first deploy takes a while."
fi
