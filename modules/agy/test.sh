#!/usr/bin/env bash

set -euo pipefail

# shellcheck source=scripts/tests/testlib.sh
source "${DOTFILES_TEST_ROOT:-$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)}/scripts/tests/testlib.sh"
new_test_root

# Linux 安装脚本在任何机器上都用假命令跑：假 uname 冒充 Linux，假 curl 从本地
# 夹具返回 manifest 和包，不碰网络。
FAKE="$TEST_ROOT/fake"
SERVE="$TEST_ROOT/serve"
AGY_HOME="$TEST_ROOT/agy-home"
mkdir -p "$FAKE" "$SERVE/pkg" "$AGY_HOME"

printf '#!/bin/sh\necho agy-binary\n' > "$SERVE/pkg/antigravity"
chmod +x "$SERVE/pkg/antigravity"
tar -czf "$SERVE/cli.tar.gz" -C "$SERVE/pkg" antigravity
# 真实 Linux 用 coreutils 的 sha512sum；macOS 没有，用 shasum 代替。
printf '#!/bin/sh\nif [ -x /usr/bin/sha512sum ]; then exec /usr/bin/sha512sum "$@"; fi\nexec shasum -a 512 "$@"\n' > "$FAKE/sha512sum"
chmod +x "$FAKE/sha512sum"
good_sha="$("$FAKE/sha512sum" "$SERVE/cli.tar.gz" | cut -d' ' -f1)"

printf '#!/bin/sh\ncase "$1" in -s) echo Linux ;; -m) echo x86_64 ;; *) echo Linux ;; esac\n' > "$FAKE/uname"
printf '#!/bin/sh\necho "linux-vdso.so.1"\n' > "$FAKE/ldd"
cat > "$FAKE/curl" <<EOF
#!/bin/sh
out=""; url=""
while [ \$# -gt 0 ]; do
  case "\$1" in -o) out="\$2"; shift ;; -*) ;; *) url="\$1" ;; esac
  shift
done
echo "\$url" >> "$TEST_ROOT/urls.log"
case "\$url" in
  */manifests/linux_amd64.json)
    printf '{\n  "version": "9.9.9",\n  "url": "%s",\n  "sha512": "%s"\n}\n' "\$AGY_URL" "\$AGY_SHA" > "\$out" ;;
  https://storage.googleapis.com/antigravity-public/*) cp "$SERVE/cli.tar.gz" "\$out" ;;
  *) exit 22 ;;
esac
EOF
chmod +x "$FAKE/uname" "$FAKE/ldd" "$FAKE/curl"

GOOD_URL="https://storage.googleapis.com/antigravity-public/antigravity-cli/9.9.9-1/linux-x64/cli_linux_x64.tar.gz"
run() {
  # 不用 TEST_SYSTEM_PATH：它可能含 /opt/homebrew/bin，而那里有本机真正的 agy。
  HOME="$AGY_HOME" PATH="$FAKE:/usr/bin:/bin" AGY_URL="${AGY_URL:-$GOOD_URL}" \
    AGY_SHA="${AGY_SHA:-$good_sha}" "$TEST_BASH_BIN" "$ROOT/modules/agy/install.sh" "$@"
}

if run check; then die "agy check passed before install."; fi

# 校验不对、或 manifest 指向别的域名：一律不装。
bad_sha="$(printf '%0128d' 0)"
if AGY_SHA="$bad_sha" run install >/dev/null 2>&1; then die "agy installed a payload with a bad checksum."; fi
[ ! -e "$AGY_HOME/.local/bin/agy" ] || die "agy left a binary after a checksum mismatch."
if AGY_URL="https://evil.example/cli.tar.gz" run install >/dev/null 2>&1; then die "agy accepted a package outside antigravity-public."; fi
[ ! -e "$AGY_HOME/.local/bin/agy" ] || die "agy installed from an unexpected URL."

run install >/dev/null
[ "$("$AGY_HOME/.local/bin/agy")" = agy-binary ] || die "agy binary was not installed."
run check || die "agy check failed after install."

# 不跑 `agy install`：它会改 shell profile，而 Debian 上那是本仓库的 config.fish。
if grep -v '^[[:space:]]*#' "$ROOT/modules/agy/install.sh" | grep -Eq '(TARGET|agy)"?[[:space:]]+install([[:space:]]|$)'; then
  die "agy install.sh must not run 'agy install' (it edits shell profiles)."
fi

run clean >/dev/null
[ ! -e "$AGY_HOME/.local/bin/agy" ] || die "agy clean left the binary."

# 用户自己装的 agy：install 不覆盖，clean 也不删。
printf '#!/bin/sh\necho mine\n' > "$AGY_HOME/.local/bin/agy"
chmod +x "$AGY_HOME/.local/bin/agy"
run install | grep -Fq 'Already installed' || die "agy install replaced a user-installed agy."
run clean >/dev/null
[ "$("$AGY_HOME/.local/bin/agy")" = mine ] || die "agy clean removed an agy this module did not install."
