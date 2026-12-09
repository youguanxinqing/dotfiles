#!/usr/bin/env bash

set -euo pipefail

# shellcheck source=scripts/tests/testlib.sh
source "${DOTFILES_TEST_ROOT:-$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)}/scripts/tests/testlib.sh"
new_test_root

KARABINER="$ROOT/modules/karabiner/install.sh"
TEST_HOME="$TEST_ROOT/home"
export DOTFILES_KARABINER_APP="$TEST_ROOT/Karabiner-Elements.app"
mkdir -p "$TEST_HOME" "$DOTFILES_KARABINER_APP"

# app 在、链不在：install 不去 brew，但要先把链建好，指向 [link config] 的同一源路径。
HOME="$TEST_HOME" "$KARABINER" check
HOME="$TEST_HOME" "$KARABINER" install
assert_link "$TEST_HOME/.config/karabiner" "$ROOT/configs/karabiner"
HOME="$TEST_HOME" "$KARABINER" install
assert_link "$TEST_HOME/.config/karabiner" "$ROOT/configs/karabiner"

# 已有的配置目录不碰：交给链接阶段去报 unmanaged。
rm "$TEST_HOME/.config/karabiner"
mkdir -p "$TEST_HOME/.config/karabiner"
HOME="$TEST_HOME" "$KARABINER" install
[[ -d "$TEST_HOME/.config/karabiner" && ! -L "$TEST_HOME/.config/karabiner" ]] || die "install replaced an existing config dir"

# clean 不卸载 app。
HOME="$TEST_HOME" "$KARABINER" clean
[ -d "$DOTFILES_KARABINER_APP" ] || die "clean removed the app"

rm -rf "$DOTFILES_KARABINER_APP"
! HOME="$TEST_HOME" "$KARABINER" check || die "check passed without Karabiner installed"

# 仓库里的配置必须是 Karabiner 读得了的 JSON。
python3 -m json.tool "$ROOT/configs/karabiner/karabiner.json" >/dev/null
