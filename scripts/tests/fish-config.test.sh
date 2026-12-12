#!/usr/bin/env bash

set -euo pipefail

# shellcheck source=scripts/tests/testlib.sh
source "${DOTFILES_TEST_ROOT:-$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)}/scripts/tests/testlib.sh"

# The repository owns one static user PATH entry, and fzf's embedded Fish
# integration owns the default Ctrl-R/Ctrl-T widgets.
PATH_CONFIG="$ROOT/configs/fish/conf.d/10-paths.fish"
FZF_BINDINGS="$ROOT/configs/fish/functions/fish_user_key_bindings.fish"
FZF_HISTORY_WIDGET="$ROOT/configs/fish/functions/fzf-history-widget.fish"
grep -Fq 'fish_add_path --global --move --path "$HOME/.local/bin"' "$PATH_CONFIG"
grep -Fq 'set -qU fish_user_paths' "$PATH_CONFIG"
if grep -Eq '\.fzf/bin|go/bin|\.cargo/bin|\.local/share/fnm|flutter/bin' "$PATH_CONFIG"; then
  echo "Unexpected tool-specific directory in the static Fish PATH" >&2
  exit 1
fi
grep -Fq 'type -q fzf; or return' "$FZF_BINDINGS"
grep -Fq 'fzf --fish | source' "$FZF_BINDINGS"

command -v fish >/dev/null 2>&1 || exit 0
new_test_root

FISH_BIN="$(command -v fish)"
TEST_BIN="$TEST_ROOT/bin"
TEST_REPO="$TEST_ROOT/repo"
TEST_HOME="$TEST_ROOT/home"
mkdir -p "$TEST_BIN" "$TEST_REPO/child" "$TEST_HOME/.codex"

for fish_file in "$ROOT"/configs/fish/config.fish \
  "$ROOT"/configs/fish/conf.d/*.fish "$ROOT"/configs/fish/functions/*.fish; do
  "$FISH_BIN" --no-config -n "$fish_file"
done

# The NixOS updater must switch only after both the lock-file update and test
# activation succeed. Use fake commands so the test never touches the host.
NIXOS_UPDATE_FUNCTION="$ROOT/configs/fish/functions/nixos-update.fish"
NIXOS_UPDATE_FLAKE="$TEST_ROOT/nixos"
NIXOS_UPDATE_LOG="$TEST_ROOT/nixos-update.log"
mkdir -p "$NIXOS_UPDATE_FLAKE"
touch "$NIXOS_UPDATE_FLAKE/flake.nix"
printf '%s\n' \
  '#!/usr/bin/env bash' \
  'printf '\''nix %s\n'\'' "$*" >> "$NIXOS_UPDATE_LOG"' \
  > "$TEST_BIN/nix"
printf '%s\n' \
  '#!/usr/bin/env bash' \
  'printf '\''sudo %s\n'\'' "$*" >> "$NIXOS_UPDATE_LOG"' \
  'if [[ "${NIXOS_UPDATE_FAIL_TEST:-}" == 1 && "${1:-}" == nixos-rebuild && "${2:-}" == test ]]; then exit 42; fi' \
  > "$TEST_BIN/sudo"
chmod +x "$TEST_BIN/nix" "$TEST_BIN/sudo"

PATH="$TEST_BIN:$TEST_SYSTEM_PATH" NIXOS_UPDATE_FUNCTION="$NIXOS_UPDATE_FUNCTION" \
  NIXOS_UPDATE_LOG="$NIXOS_UPDATE_LOG" \
  NIXOS_FLAKE_DIR="$NIXOS_UPDATE_FLAKE" NIXOS_CONFIGURATION=test-host \
  "$FISH_BIN" --no-config -c 'source "$NIXOS_UPDATE_FUNCTION"; nixos-update'
grep -Fqx "nix flake update --flake $NIXOS_UPDATE_FLAKE" "$NIXOS_UPDATE_LOG"
# 没有 flake.lock（或没有 llm-agents）时不多跑一次 update。
if grep -Fq 'llm-agents' "$NIXOS_UPDATE_LOG"; then die "nixos-update updated harnesses without a lock entry."; fi
grep -Fqx "sudo nixos-rebuild test --flake $NIXOS_UPDATE_FLAKE#test-host" "$NIXOS_UPDATE_LOG"
grep -Fqx "sudo nixos-rebuild switch --flake $NIXOS_UPDATE_FLAKE#test-host" "$NIXOS_UPDATE_LOG"

: > "$NIXOS_UPDATE_LOG"
if PATH="$TEST_BIN:$TEST_SYSTEM_PATH" NIXOS_UPDATE_FUNCTION="$NIXOS_UPDATE_FUNCTION" \
  NIXOS_UPDATE_LOG="$NIXOS_UPDATE_LOG" \
  NIXOS_UPDATE_FAIL_TEST=1 NIXOS_FLAKE_DIR="$NIXOS_UPDATE_FLAKE" \
  NIXOS_CONFIGURATION=test-host "$FISH_BIN" --no-config -c \
  'source "$NIXOS_UPDATE_FUNCTION"; nixos-update' >/dev/null 2>&1; then
  echo 'nixos-update unexpectedly succeeded after a failed test activation' >&2
  exit 1
fi
grep -Fqx "sudo nixos-rebuild test --flake $NIXOS_UPDATE_FLAKE#test-host" "$NIXOS_UPDATE_LOG"
if grep -Fq 'nixos-rebuild switch' "$NIXOS_UPDATE_LOG"; then
  echo 'nixos-update switched after a failed test activation' >&2
  exit 1
fi

# 机器的 flake 把本仓库当输入：嵌套的 dotfiles/llm-agents 不会被 `nix flake update`
# 带着升级（实测会停在本仓库 flake.lock 锁的版本），nixos-update 要显式更新它。
if command -v jq >/dev/null 2>&1; then
  printf '%s\n' '{"nodes":{"root":{"inputs":{"dotfiles":"dotfiles","nixpkgs":"nixpkgs","x":["dotfiles","nixpkgs"]}},' \
    '"dotfiles":{"inputs":{"llm-agents":"llm-agents","nixpkgs":"nixpkgs"}},"nixpkgs":{},"llm-agents":{}},"root":"root","version":7}' \
    > "$NIXOS_UPDATE_FLAKE/flake.lock"
  : > "$NIXOS_UPDATE_LOG"
  JQ_DIR="$(dirname "$(command -v jq)")"
  PATH="$TEST_BIN:$JQ_DIR:$TEST_SYSTEM_PATH" NIXOS_UPDATE_FUNCTION="$NIXOS_UPDATE_FUNCTION" \
    NIXOS_UPDATE_LOG="$NIXOS_UPDATE_LOG" \
    NIXOS_FLAKE_DIR="$NIXOS_UPDATE_FLAKE" NIXOS_CONFIGURATION=test-host \
    "$FISH_BIN" --no-config -c 'source "$NIXOS_UPDATE_FUNCTION"; nixos-update' >/dev/null
  grep -Fqx "nix flake update dotfiles/llm-agents --flake $NIXOS_UPDATE_FLAKE" "$NIXOS_UPDATE_LOG" ||
    die "nixos-update must update the nested llm-agents input: $(cat "$NIXOS_UPDATE_LOG")"
  rm -f "$NIXOS_UPDATE_FLAKE/flake.lock"
fi

# Verify the integration is sourced and installs both requested bindings. The
# fake fzf emits the same bind surface without needing a terminal UI in tests.
printf '%s\n' \
  '#!/usr/bin/env bash' \
  '[[ "${1:-}" == --fish ]] || exit 2' \
  'printf '\''%s\n'\'' '\''function fzf-history-widget; end'\'' '\''function fzf-file-widget; end'\'' '\''bind \cr fzf-history-widget'\'' '\''bind \ct fzf-file-widget'\''' \
  > "$TEST_BIN/fzf"
chmod +x "$TEST_BIN/fzf"
bindings="$(PATH="$TEST_BIN:$TEST_SYSTEM_PATH" FZF_BINDINGS="$FZF_BINDINGS" \
  "$FISH_BIN" --no-config -c \
  'source "$FZF_BINDINGS"; fish_user_key_bindings; bind \cr; bind \ct; printf "FZF_CTRL_R_OPTS=%s\n" "$FZF_CTRL_R_OPTS"')"
assert_contains "$bindings" 'fzf-history-widget'
assert_contains "$bindings" 'fzf-file-widget'
assert_contains "$bindings" 'FZF_CTRL_R_OPTS=--with-nth=1..'

# The classic fzf Fish widget used stable, one-based sequence numbers and
# stripped them before inserting the selected command. Preserve multiline
# history entries while producing that display format.
printf 'first\0second\nline\0' | FZF_HISTORY_WIDGET="$FZF_HISTORY_WIDGET" \
  "$FISH_BIN" --no-config -c '
    source "$FZF_HISTORY_WIDGET"
    set records (__dotfiles_number_fzf_history | string split0)
    test (count $records) -eq 2
    and test "$records[1]" = (printf "1\tfirst")
    and test (string escape -- "$records[2]") = '"'"'2\tsecond\nline'"'"'
  '

# config.fish runs after every conf.d snippet. Reproduce an Omarchy-style
# vendor package that installs its own prompt and fzf bindings, then verify the
# repository restores its UI before machine-local overrides are loaded.
INTERACTIVE_HOME="$TEST_ROOT/interactive-home"
INTERACTIVE_CONFIG_ROOT="$TEST_ROOT/interactive-config"
INTERACTIVE_VENDOR_ROOT="$TEST_ROOT/interactive-vendor"
mkdir -p "$INTERACTIVE_HOME" "$INTERACTIVE_CONFIG_ROOT" \
  "$INTERACTIVE_VENDOR_ROOT/fish/vendor_conf.d"
ln -s "$ROOT/configs/fish" "$INTERACTIVE_CONFIG_ROOT/fish"
printf '%s\n' \
  'function fish_prompt; echo vendor-prompt; end' \
  'function fish_right_prompt; echo vendor-right-prompt; end' \
  'bind \cr vendor-history' \
  'bind --erase \ct 2>/dev/null' \
  > "$INTERACTIVE_VENDOR_ROOT/fish/vendor_conf.d/omarchy-init.fish"

interactive="$(HOME="$INTERACTIVE_HOME" XDG_CONFIG_HOME="$INTERACTIVE_CONFIG_ROOT" \
  XDG_DATA_DIRS="$INTERACTIVE_VENDOR_ROOT" PATH="$TEST_BIN:$TEST_SYSTEM_PATH" TERM=dumb \
  "$FISH_BIN" --interactive --command \
  'fish_prompt; fish_right_prompt; bind \cr; bind \ct; functions fzf-history-widget')"
assert_contains "$interactive" '@'
assert_contains "$interactive" '<<<'
assert_contains "$interactive" 'fzf-history-widget'
assert_contains "$interactive" 'fzf-file-widget'
assert_contains "$interactive" '__dotfiles_number_fzf_history'
if [[ "$interactive" == *vendor-prompt* || "$interactive" == *vendor-history* ]]; then
  echo "Vendor Fish UI was not overridden by the repository config" >&2
  exit 1
fi

# 本机专属配置只从 local.d 进来：每个 *.fish 都加载，排在仓库配置之后能覆盖它。
LOCAL_HOME="$TEST_ROOT/local-home"
mkdir -p "$LOCAL_HOME/.config/fish/local.d"
printf 'set -gx DOTFILES_LOCAL_A a\nset -gx BUN_INSTALL overridden\n' > "$LOCAL_HOME/.config/fish/local.d/a.fish"
printf 'set -gx DOTFILES_LOCAL_B b\n' > "$LOCAL_HOME/.config/fish/local.d/b.fish"
local_out="$(HOME="$LOCAL_HOME" PATH="$TEST_SYSTEM_PATH" CONFIG="$ROOT/configs/fish/config.fish" \
  "$FISH_BIN" --no-config -c 'source "$CONFIG"; echo "$DOTFILES_LOCAL_A $DOTFILES_LOCAL_B $BUN_INSTALL"; set -q local_config; and echo leaked; true')"
[[ "$local_out" == 'a b overridden' ]] || die "local.d drop-ins must all load after the repository config: $local_out"

# 安装器（OrbStack 之类）会往 ~/.config/fish/config.fish 追加 source 行，而在 macOS /
# Debian 上那就是本仓库的文件，NixOS 还会把它编进 Home Manager 配置。这类行属于 local.d。
# PATH 统一在 conf.d/10-paths.fish；Amp / pi 等安装器追加的 fish_add_path 也算。
if grep -Eq '^[[:space:]]*source[[:space:]]+(~|\$HOME)/\.' "$ROOT/configs/fish/config.fish" ||
  grep -Eq '^[[:space:]]*fish_add_path' "$ROOT/configs/fish/config.fish" ||
  grep -Fq 'KUBECONFIG' "$ROOT/configs/fish/config.fish"; then
  die "configs/fish/config.fish carries machine-local setup; move it to ~/.config/fish/local.d/."
fi

# Non-interactive Fish shells must not create an fnm multishell PATH.
printf '%s\n' '#!/usr/bin/env bash' 'printf called > "$FNM_TEST_LOG"' > "$TEST_BIN/fnm"
chmod +x "$TEST_BIN/fnm"
PATH="$TEST_BIN:$TEST_SYSTEM_PATH" FNM_TEST_LOG="$TEST_ROOT/fnm.log" \
  TOOLCHAINS="$ROOT/configs/fish/conf.d/20-toolchains.fish" \
  "$FISH_BIN" --no-config -c 'source "$TOOLCHAINS"'
[[ ! -e "$TEST_ROOT/fnm.log" ]]

# Codex must preserve saved project trust instead of overriding it on every launch.
git -C "$TEST_REPO" init -q
REPO_ROOT="$(git -C "$TEST_REPO" rev-parse --show-toplevel)"
printf '#!/usr/bin/env bash\nprintf '\''%%s\\n'\'' "$@" > "$CODEX_TEST_LOG"\n' > "$TEST_BIN/codex"
chmod +x "$TEST_BIN/codex"
printf 'model = "test"\n' > "$TEST_HOME/.codex/dotfiles.config.toml"

PATH="$TEST_BIN:$TEST_SYSTEM_PATH" HOME="$TEST_HOME" CODEX_TEST_LOG="$TEST_ROOT/codex.log" \
  CODEX_FUNCTION="$ROOT/configs/fish/functions/codex.fish" CODEX_REPO="$TEST_REPO" \
  "$FISH_BIN" --no-config -c 'source "$CODEX_FUNCTION"; cd "$CODEX_REPO/child"; codex launch'
[[ "$(cat "$TEST_ROOT/codex.log")" == $'--profile\ndotfiles\n-c\napprovals_reviewer="auto_review"\n-c\nsandbox_mode="danger-full-access"\n-c\napproval_policy="never"\nlaunch' ]] || die "Codex must not override project trust in ordinary repositories."

# A saved trusted repository (including paths with dots) must stay trusted.
printf '[projects."%s"]\ntrust_level = "trusted"\n' "$REPO_ROOT" > "$TEST_HOME/.codex/config.toml"
PATH="$TEST_BIN:$TEST_SYSTEM_PATH" HOME="$TEST_HOME" CODEX_TEST_LOG="$TEST_ROOT/codex.log" \
  CODEX_FUNCTION="$ROOT/configs/fish/functions/codex.fish" CODEX_REPO="$TEST_REPO" \
  "$FISH_BIN" --no-config -c 'source "$CODEX_FUNCTION"; cd "$CODEX_REPO/child"; codex launch'
[[ "$(cat "$TEST_ROOT/codex.log")" == $'--profile\ndotfiles\n-c\napprovals_reviewer="auto_review"\n-c\nsandbox_mode="danger-full-access"\n-c\napproval_policy="never"\nlaunch' ]] || die "Codex must preserve persisted project trust."

mkdir "$TEST_REPO/.codex"
PATH="$TEST_BIN:$TEST_SYSTEM_PATH" HOME="$TEST_HOME" CODEX_TEST_LOG="$TEST_ROOT/codex.log" \
  CODEX_FUNCTION="$ROOT/configs/fish/functions/codex.fish" CODEX_REPO="$TEST_REPO" \
  "$FISH_BIN" --no-config -c 'source "$CODEX_FUNCTION"; cd "$CODEX_REPO/child"; codex launch'
[[ "$(cat "$TEST_ROOT/codex.log")" == $'--profile\ndotfiles\n-c\napprovals_reviewer="auto_review"\n-c\nsandbox_mode="danger-full-access"\n-c\napproval_policy="never"\nlaunch' ]] || die "Default Codex launch must pin the approvals reviewer."

# 显式 --sandbox / -a 让位给用户，不再叠 Full Access 的对应那一项。
PATH="$TEST_BIN:$TEST_SYSTEM_PATH" HOME="$TEST_HOME" CODEX_TEST_LOG="$TEST_ROOT/codex.log" \
  CODEX_FUNCTION="$ROOT/configs/fish/functions/codex.fish" CODEX_REPO="$TEST_REPO" \
  "$FISH_BIN" --no-config -c 'source "$CODEX_FUNCTION"; cd "$CODEX_REPO/child"; codex --sandbox read-only -a on-request launch'
[[ "$(cat "$TEST_ROOT/codex.log")" == $'--profile\ndotfiles\n-c\napprovals_reviewer="auto_review"\n--sandbox\nread-only\n-a\non-request\nlaunch' ]] || die "Explicit Codex sandbox/approval flags must win over the Full Access default."

# claude / pi / agy 启动前先跑 agent-update，再带原参数启动本体。
for agent in claude pi agy; do
  printf '#!/usr/bin/env bash\nprintf '\''%%s\\n'\'' "$(basename "$0")" "$@" >> "$AGENT_TEST_LOG"\n' > "$TEST_BIN/$agent"
  chmod +x "$TEST_BIN/$agent"
done
cp "$TEST_BIN/claude" "$TEST_BIN/agent-update"
for agent in claude pi agy; do
  : > "$TEST_ROOT/agent.log"
  PATH="$TEST_BIN:$TEST_SYSTEM_PATH" AGENT_TEST_LOG="$TEST_ROOT/agent.log" \
    AGENT_FUNCTION="$ROOT/configs/fish/functions/$agent.fish" AGENT="$agent" \
    "$FISH_BIN" --no-config -c 'source "$AGENT_FUNCTION"; $AGENT one "two words"'
  log="$(cat "$TEST_ROOT/agent.log")"
  [[ "$log" == "agent-update"$'\n'"$agent"$'\n'"$agent"$'\n'* ]] || die "$agent must run agent-update before starting: $log"
  [[ "$log" == *$'\none\ntwo words' ]] || die "$agent must pass its arguments through: $log"
done
grep -Fq -- '--permission-mode auto --model "opus[1m]" --effort medium $argv' \
  "$ROOT/configs/fish/functions/claude.fish" || die "claude must keep its default flags."

# 用户显式选择的 profile 不得与默认 profile 叠加。
PATH="$TEST_BIN:$TEST_SYSTEM_PATH" HOME="$TEST_HOME" CODEX_TEST_LOG="$TEST_ROOT/codex.log" \
  CODEX_FUNCTION="$ROOT/configs/fish/functions/codex.fish" CODEX_REPO="$TEST_REPO" \
  "$FISH_BIN" --no-config -c 'source "$CODEX_FUNCTION"; cd "$CODEX_REPO/child"; codex --profile work launch'
[[ "$(cat "$TEST_ROOT/codex.log")" == $'--profile\nwork\nlaunch' ]] || die "An explicit Codex profile must not get the default profile args."

# 管理子命令不接受 --profile，包装函数不能让它们变成错误调用。
PATH="$TEST_BIN:$TEST_SYSTEM_PATH" HOME="$TEST_HOME" CODEX_TEST_LOG="$TEST_ROOT/codex.log" \
  CODEX_FUNCTION="$ROOT/configs/fish/functions/codex.fish" CODEX_REPO="$TEST_REPO" \
  "$FISH_BIN" --no-config -c 'source "$CODEX_FUNCTION"; cd "$CODEX_REPO/child"; codex --strict-config doctor'
[[ "$(cat "$TEST_ROOT/codex.log")" == $'--strict-config\ndoctor' ]] || die "Codex management commands must not get profile args."

# 带默认 profile 的会话结束后把 hook 信任搬回 config.toml，且保留 Codex 的退出码；
# 显式 profile 不搬。
printf '#!/usr/bin/env bash\necho sync >> "$CODEX_SYNC_LOG"\n' > "$TEST_BIN/codex-hook-trust-sync"
printf '#!/usr/bin/env bash\nexit 7\n' > "$TEST_BIN/codex"
chmod +x "$TEST_BIN/codex-hook-trust-sync" "$TEST_BIN/codex"
rm -f "$TEST_ROOT/sync.log"
status=0
PATH="$TEST_BIN:$TEST_SYSTEM_PATH" HOME="$TEST_HOME" CODEX_SYNC_LOG="$TEST_ROOT/sync.log" \
  CODEX_FUNCTION="$ROOT/configs/fish/functions/codex.fish" CODEX_REPO="$TEST_REPO" \
  "$FISH_BIN" --no-config -c 'source "$CODEX_FUNCTION"; cd "$CODEX_REPO/child"; codex launch' || status=$?
[[ "$status" == 7 ]] || die "The codex function must keep Codex's exit status, got $status."
[[ "$(cat "$TEST_ROOT/sync.log")" == sync ]] || die "The codex function must sync hook trust after a profile session."
PATH="$TEST_BIN:$TEST_SYSTEM_PATH" HOME="$TEST_HOME" CODEX_SYNC_LOG="$TEST_ROOT/sync.log" \
  CODEX_FUNCTION="$ROOT/configs/fish/functions/codex.fish" CODEX_REPO="$TEST_REPO" \
  "$FISH_BIN" --no-config -c 'source "$CODEX_FUNCTION"; cd "$CODEX_REPO/child"; codex --profile work launch' || true
[[ "$(cat "$TEST_ROOT/sync.log")" == sync ]] || die "An explicit Codex profile must not sync hook trust."
