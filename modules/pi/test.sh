#!/usr/bin/env bash

set -euo pipefail

# shellcheck source=scripts/tests/testlib.sh
source "${DOTFILES_TEST_ROOT:-$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)}/scripts/tests/testlib.sh"
new_test_root

# 公开仓库：models.json 只能描述模型，密钥必须留在 auth.json。
if grep -Fq '"apiKey"' "$ROOT/modules/pi/models.json"; then
  die "Pi models.json carries an apiKey; keep credentials in ~/.pi/agent/auth.json."
fi

TEST_BIN="$TEST_ROOT/bin"
TEST_LOG="$TEST_ROOT/pi.log"
mkdir -p "$TEST_BIN"
# 已声明一个，另一个只出现在安装路径里（不能算声明），第三个完全没有。
printf '%s\n' \
  '#!/usr/bin/env bash' \
  'case "$1" in' \
  '  list) printf "User packages:\n  npm:pi-open-tui\n    /x/node_modules/pi-knowledge\n" ;;' \
  '  install|remove) echo "$1 $2" >> "$PI_TEST_LOG" ;;' \
  '  *) exit 1 ;;' \
  'esac' > "$TEST_BIN/pi"
chmod +x "$TEST_BIN/pi"
: > "$TEST_LOG"

run() { PATH="$TEST_BIN:$TEST_SYSTEM_PATH" PI_TEST_LOG="$TEST_LOG" "$ROOT/modules/pi/install.sh" "$1"; }

if run check; then
  die "Pi package check passed with undeclared packages."
fi
run install >/dev/null
grep -Fqx 'install npm:pi-knowledge' "$TEST_LOG"
grep -Fqx 'install npm:nowledge-mem-pi' "$TEST_LOG"
if grep -Fq 'npm:pi-open-tui' "$TEST_LOG"; then
  die "Pi reinstalled a package that was already declared."
fi

: > "$TEST_LOG"
run clean >/dev/null
[ "$(cat "$TEST_LOG")" = 'remove npm:pi-open-tui' ] || die "Pi clean touched undeclared packages."

# 扩展是仓库里的文件，不是 npm 包：新机器和装派时只跑一次 install.sh，就要能直接敲
# /clear。home/ 覆盖链接负责这一步，这里断言链接真的落地了。
CLEAR_SOURCE="$ROOT/modules/pi/home/.pi/agent/extensions/clear.ts"
LINK_HOME="$TEST_ROOT/link-home"
mkdir -p "$LINK_HOME"
HOME="$LINK_HOME" DOTFILES_STATE_FILE="$TEST_ROOT/link-state.tsv" \
  "$ROOT/install.sh" --links-only pi >/dev/null
assert_link "$LINK_HOME/.pi/agent/extensions/clear.ts" "$CLEAR_SOURCE"

# 文件存在还不够：它必须还注册着 /clear 这个名字，重命名不能悄悄发生。
grep -Fq 'registerCommand("clear"' "$CLEAR_SOURCE" ||
  die "The Pi clear extension no longer registers /clear."

# models.json 是种子：缺失时 post-links 放一份，已有的（本机代理写过的）绝不覆盖。
HOME="$LINK_HOME" bash "$ROOT/modules/pi/post-links.sh" >/dev/null
cmp -s "$LINK_HOME/.pi/agent/models.json" "$ROOT/modules/pi/models.json" ||
  die "Pi post-links did not seed models.json."
[ ! -L "$LINK_HOME/.pi/agent/models.json" ] || die "Pi models.json must be a file, not a link."
echo '{"local":true}' > "$LINK_HOME/.pi/agent/models.json"
HOME="$LINK_HOME" bash "$ROOT/modules/pi/post-links.sh" >/dev/null
[ "$(cat "$LINK_HOME/.pi/agent/models.json")" = '{"local":true}' ] ||
  die "Pi post-links overwrote an existing models.json."

# pi 本体：官方安装器的布局算已装；没有就不算（哪怕 PATH 上某个 node 里有 npm 装的）。
CLI_HOME="$TEST_ROOT/cli-home"
mkdir -p "$CLI_HOME"
cli() { HOME="$CLI_HOME" PATH="$TEST_SYSTEM_PATH" bash "$ROOT/modules/pi/install-cli.sh" "$1"; }
if [ ! -e /etc/NIXOS ]; then
  if cli check; then die "Pi CLI check passed without a managed install."; fi
fi
mkdir -p "$CLI_HOME/.pi/agent/bin" "$CLI_HOME/.pi/agent/install" "$CLI_HOME/.local/bin"
printf '{"kind":"pi-managed-install"}\n' > "$CLI_HOME/.pi/agent/install/managed-install.json"
printf '1.10.0\n' > "$CLI_HOME/.pi/agent/install/current-version"
printf '#!/bin/sh\n' > "$CLI_HOME/.pi/agent/bin/pi"
chmod +x "$CLI_HOME/.pi/agent/bin/pi"
ln -s "$CLI_HOME/.pi/agent/bin/pi" "$CLI_HOME/.local/bin/pi"
cli check || die "Pi CLI check missed the managed install."
cli install | grep -Fq 'Already installed: pi 1.10.0' || die "Pi CLI install reran over a managed install."

# 装好了但入口丢了 / 指向别处：check 不能算过，install 把入口接回来。
rm "$CLI_HOME/.local/bin/pi"
if cli check; then die "Pi CLI check passed without ~/.local/bin/pi."; fi
cli install >/dev/null
[ "$(readlink "$CLI_HOME/.local/bin/pi")" = "$CLI_HOME/.pi/agent/bin/pi" ] || die "Pi CLI install did not restore the entry link."
ln -sfn /usr/bin/true "$CLI_HOME/.local/bin/pi"
if cli check; then die "Pi CLI check accepted an entry pointing elsewhere."; fi
cli install >/dev/null
[ "$(readlink "$CLI_HOME/.local/bin/pi")" = "$CLI_HOME/.pi/agent/bin/pi" ] || die "Pi CLI install did not repoint the entry link."
# 入口位置被一个普通文件占着：不覆盖，报错。
rm "$CLI_HOME/.local/bin/pi"; printf '#!/bin/sh\n' > "$CLI_HOME/.local/bin/pi"
if cli install >/dev/null 2>&1; then die "Pi CLI install replaced a regular file at ~/.local/bin/pi."; fi
rm "$CLI_HOME/.local/bin/pi"; ln -s "$CLI_HOME/.pi/agent/bin/pi" "$CLI_HOME/.local/bin/pi"

# clean 只拆安装器自己的东西，~/.pi/agent 里的会话、设置、扩展都不碰。
printf '{}\n' > "$CLI_HOME/.pi/agent/settings.json"
cli clean >/dev/null
[ ! -e "$CLI_HOME/.pi/agent/install" ] && [ ! -e "$CLI_HOME/.pi/agent/bin/pi" ] && [ ! -L "$CLI_HOME/.local/bin/pi" ] ||
  die "Pi CLI clean left the managed install behind."
[ -f "$CLI_HOME/.pi/agent/settings.json" ] || die "Pi CLI clean removed user state."
