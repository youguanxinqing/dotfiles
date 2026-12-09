#!/usr/bin/env bash

set -euo pipefail

# shellcheck source=scripts/tests/testlib.sh
source "${DOTFILES_TEST_ROOT:-$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)}/scripts/tests/testlib.sh"
new_test_root

RIME="$ROOT/modules/rime/install.sh"
TEST_HOME="$TEST_ROOT/home"
mkdir -p "$TEST_HOME"
export DOTFILES_SQUIRREL_APP="$TEST_ROOT/Squirrel.app"
mkdir -p "$DOTFILES_SQUIRREL_APP"

# 本地仓库当上游：断言的是 clone/refuse/clean 的行为，不是 GitHub 通不通。
UPSTREAM="$TEST_ROOT/upstream"
mkdir -p "$UPSTREAM"
git -C "$UPSTREAM" init -q -b main
printf 'patch: {}\n' > "$UPSTREAM/default.custom.yaml"
git -C "$UPSTREAM" add default.custom.yaml
# 身份不带 @：check-private.sh 会把任何 a@b 当成邮箱拦下来。
git -C "$UPSTREAM" -c user.email=test -c user.name=test commit -qm init
export DOTFILES_RIME_REPO="$UPSTREAM"
PUSH="$TEST_ROOT/push-upstream"
export DOTFILES_RIME_PUSH_REPO="$PUSH"
CONFIG="$TEST_HOME/Library/Rime"

! HOME="$TEST_HOME" "$RIME" check || die "check passed before the clone existed"
HOME="$TEST_HOME" "$RIME" install
[ -f "$CONFIG/default.custom.yaml" ] || die "install did not clone the config"
[[ "$(git -C "$CONFIG" remote get-url --push origin)" == "$PUSH" ]] || die "push URL not set"
HOME="$TEST_HOME" "$RIME" check
HOME="$TEST_HOME" "$RIME" install

# 已有机器的放法：~/Library/Rime 是指向别处 clone 的软链，也算装好了。
mv "$CONFIG" "$TEST_ROOT/elsewhere"
ln -s "$TEST_ROOT/elsewhere" "$CONFIG"
HOME="$TEST_HOME" "$RIME" check
HOME="$TEST_HOME" "$RIME" install
assert_link "$CONFIG" "$TEST_ROOT/elsewhere"

# 别的 Rime 目录（比如鼠须管自己生成的默认目录）不覆盖，clean 也不删。
rm "$CONFIG"
mkdir -p "$CONFIG"
! HOME="$TEST_HOME" "$RIME" check || die "check passed on an unmanaged Rime dir"
! HOME="$TEST_HOME" "$RIME" install 2>/dev/null || die "install replaced an unmanaged Rime dir"
HOME="$TEST_HOME" "$RIME" clean
[ -d "$CONFIG" ] || die "clean removed the Rime dir"

rm -rf "$DOTFILES_SQUIRREL_APP"
! HOME="$TEST_HOME" "$RIME" check || die "check passed without Squirrel installed"
