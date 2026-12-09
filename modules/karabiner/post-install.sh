#!/usr/bin/env bash
#
# 装完的 Karabiner 不打开一次就什么都不做：驱动要在 app 第一次启动时申请，
# 系统设置里点批准、给「输入监控」权限之后快捷键才生效。这两步只能人点，
# 这里只负责把 app 打开、把要点什么说清楚。已经在跑的机器什么也不做，
# 重跑 install.sh 不会每次弹窗。

set -euo pipefail

APP=/Applications/Karabiner-Elements.app
[[ -d "$APP" ]] || exit 0

# ps 而不是 pgrep：这些服务由 launchd 按绝对路径启动。先存进变量再 grep：
# `ps | grep -q` 在 pipefail 下，grep 一命中就退出，ps 吃 SIGPIPE，整条管道算失败。
procs="$(ps -ax -o comm=)"
if grep -q '/Karabiner-Core-Service$' <<<"$procs" \
  && grep -q '/Karabiner-Console-User-Server$' <<<"$procs"; then
  exit 0
fi

open -a "$APP" || true
cat <<'MSG'
Karabiner-Elements is starting for the first time. To make the keys work:
  1. Allow the driver extension when macOS asks (System Settings → General →
     Login Items & Extensions → Driver Extensions).
  2. Turn on every Karabiner entry under System Settings → Privacy & Security →
     Input Monitoring.
  The Karabiner-Elements window walks through both steps.
MSG
