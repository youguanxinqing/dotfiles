#!/usr/bin/env bash

set -euo pipefail

# shellcheck source=scripts/tests/testlib.sh
source "${DOTFILES_TEST_ROOT:-$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)}/scripts/tests/testlib.sh"
new_test_root

# 假 curl 返回一个模仿官方安装器的脚本：装二进制、在 PATH 上的 ~/.local/bin 建链接；
# AMP_TEST_EDIT_PROFILE=1 时再学它往 config.fish 追加一行。
FAKE="$TEST_ROOT/fake"
AMP_TEST_HOME="$TEST_ROOT/amp-home"
mkdir -p "$FAKE" "$AMP_TEST_HOME/.config/fish"
printf '# repo config\n' > "$AMP_TEST_HOME/.config/fish/config.fish"
cat > "$TEST_ROOT/installer.sh" <<'EOF'
mkdir -p "$HOME/.amp/bin"
printf '#!/bin/sh\necho amp-cli\n' > "$HOME/.amp/bin/amp"
chmod +x "$HOME/.amp/bin/amp"
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ln -sf "$HOME/.amp/bin/amp" "$HOME/.local/bin/amp" ;;
  *) echo "~/.local/bin was not on PATH" >&2; exit 3 ;;
esac
[ "${AMP_TEST_EDIT_PROFILE:-0}" = 1 ] && printf '\n# Amp CLI\nfish_add_path "$HOME/.local/bin"\n' >> "$HOME/.config/fish/config.fish"
exit 0
EOF
printf '#!/bin/sh\nout=""\nwhile [ $# -gt 0 ]; do [ "$1" = -o ] && { out="$2"; shift; }; shift; done\ncp "%s" "$out"\n' \
  "$TEST_ROOT/installer.sh" > "$FAKE/curl"
chmod +x "$FAKE/curl"

run() { HOME="$AMP_TEST_HOME" PATH="$FAKE:/usr/bin:/bin" "$TEST_BASH_BIN" "$ROOT/modules/amp/install.sh" "$@"; }

if [ ! -e /etc/NIXOS ]; then
  if run check; then die "amp check passed before install."; fi
fi
run install >/dev/null
[ "$("$AMP_TEST_HOME/.local/bin/amp")" = amp-cli ] || die "amp entry was not linked."
run check || die "amp check failed after install."
run install | grep -Fq 'Already installed' || die "amp install reran over an install."

# 安装器改了 config.fish（本仓库）就算失败，不能悄悄放过。
run clean
[ ! -e "$AMP_TEST_HOME/.local/bin/amp" ] && [ ! -e "$AMP_TEST_HOME/.amp/bin/amp" ] || die "amp clean left files."
if AMP_TEST_EDIT_PROFILE=1 run install >/dev/null 2>&1; then
  die "amp install accepted an installer that edited config.fish."
fi

# Homebrew core 的 amp 是 amp.rs 编辑器；模块不能声明成 brew 的 amp。
if grep -Eq '^installer[[:space:]]*=[[:space:]]*brew' "$ROOT/modules/amp/module.ini"; then
  die "amp must not come from Homebrew core: that formula is the amp.rs editor."
fi
