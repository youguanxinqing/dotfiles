#!/usr/bin/env bash
#
# Karabiner 的 .pkg 装完就把 app 和后台服务拉起来了，但驱动扩展要人在系统设置里
# 批准，批准之前快捷键全不生效，而且没有任何报错。所以判断"装好没有"看的是驱动
# 状态，不是进程在不在。批准只能人点，这里只负责把 app 打开、把要点什么说清楚；
# 已经批准的机器什么也不做，重跑 install.sh 不会每次弹窗。

set -euo pipefail

APP=/Applications/Karabiner-Elements.app
[[ -d "$APP" ]] || exit 0

# 先存进变量再 grep：`cmd | grep -q` 在 pipefail 下，grep 一命中就退出，
# 前面的命令吃 SIGPIPE，整条管道算失败。
extensions="$(systemextensionsctl list 2>/dev/null || true)"
if grep -q 'Karabiner-DriverKit-VirtualHIDDevice.*activated enabled' <<<"$extensions"; then
  exit 0
fi

open -a "$APP" || true
cat <<'MSG'
Karabiner-Elements is installed but its driver is not approved yet. To make the keys work:
  1. Allow the driver extension when macOS asks (System Settings → General →
     Login Items & Extensions → Driver Extensions).
  2. Turn on every Karabiner entry under System Settings → Privacy & Security →
     Input Monitoring.
  The Karabiner-Elements window walks through both steps.
MSG
