#!/usr/bin/env bash

set -euo pipefail

# shellcheck source=scripts/tests/testlib.sh
source "${DOTFILES_TEST_ROOT:-$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)}/scripts/tests/testlib.sh"
new_test_root

TEST_HOME="$TEST_ROOT/home"
TEST_STATE="$TEST_ROOT/state/links.tsv"
PROFILE="$ROOT/modules/codex/dotfiles.config.toml"
TARGET="$TEST_HOME/.codex/dotfiles.config.toml"
mkdir -p "$TEST_HOME"

HOME="$TEST_HOME" DOTFILES_STATE_FILE="$TEST_STATE" \
  "$ROOT/install.sh" --links-only codex >/dev/null
assert_regular_file "$TARGET"
cmp -s "$PROFILE" "$TARGET" || die "Deployed Codex profile differs from the repository copy."

grep -Fq 'five-hour-limit' "$PROFILE"
grep -Fq 'weekly-limit' "$PROFILE"
grep -Fq 'estimated-thread-cost' "$PROFILE"
if grep -Eq '/Users/|^\[projects\.|^\[hooks\.state|^\[marketplaces\.' "$PROFILE"; then
  die "Codex profile contains machine-local state."
fi

# Codex 写回 profile 是常态（目录信任、NUX 计数）。仓库那份必须纹丝不动，
# 否则 /Users/... 绝对路径会跟着 commit 进公开仓库。
BEFORE="$(cat "$PROFILE")"
printf '\n[projects."/Users/nobody"]\ntrust_level = "trusted"\n' >> "$TARGET"
HOME="$TEST_HOME" DOTFILES_STATE_FILE="$TEST_STATE" \
  "$ROOT/install.sh" --links-only codex >/dev/null
[ "$BEFORE" = "$(cat "$PROFILE")" ] || die "Codex write-back reached the repository profile."
assert_regular_file "$TARGET"

# The hook trust Codex writes into the profile moves into config.toml, which Codex
# started without the profile (Orca's app-server) reads and install.sh never overwrites.
SYNC="$ROOT/bin/codex-hook-trust-sync"
if python3 -c 'import tomllib' 2>/dev/null; then
  SYNC_HOME="$TEST_ROOT/sync"
  mkdir -p "$SYNC_HOME"
  cat > "$SYNC_HOME/config.toml" <<'TOML'
model = "base"

[hooks.state."plugin@m:hooks/hooks.json:stop:0:0"]
trusted_hash = "sha256:old"
enabled = true

[marketplaces.m]
source = "https://example.com/m.git"
TOML
  cat > "$SYNC_HOME/dotfiles.config.toml" <<'TOML'
model = "profile"

[hooks.state]

[hooks.state."plugin@m:hooks/hooks.json:stop:0:0"]
trusted_hash = "sha256:new"
trusted_content_hash = "sha256:content"

[hooks.state."plugin@m:hooks/hooks.json:session_end:0:0"]
trusted_hash = "sha256:end"
enabled = false

[tui]
status_line_use_colors = true
TOML
  CODEX_HOME="$SYNC_HOME" "$SYNC" 2>/dev/null
  python3 - "$SYNC_HOME" <<'PY' || die "codex-hook-trust-sync did not move the hook state."
import sys, tomllib, pathlib
home = pathlib.Path(sys.argv[1])
config = tomllib.loads((home / "config.toml").read_text())
profile = tomllib.loads((home / "dotfiles.config.toml").read_text())
state = config["hooks"]["state"]
stop = state["plugin@m:hooks/hooks.json:stop:0:0"]
assert stop == {"trusted_hash": "sha256:new", "trusted_content_hash": "sha256:content", "enabled": True}, stop
assert state["plugin@m:hooks/hooks.json:session_end:0:0"] == {"trusted_hash": "sha256:end", "enabled": False}
assert config["model"] == "base" and config["marketplaces"]["m"]["source"].endswith("m.git")
assert "hooks" not in profile, profile
assert profile["model"] == "profile" and profile["tui"]["status_line_use_colors"] is True
PY
  BEFORE_SYNC="$(cat "$SYNC_HOME/config.toml")"
  CODEX_HOME="$SYNC_HOME" "$SYNC" 2>/dev/null
  [ "$BEFORE_SYNC" = "$(cat "$SYNC_HOME/config.toml")" ] || die "A second sync changed config.toml."
fi
