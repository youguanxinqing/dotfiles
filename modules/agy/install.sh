#!/usr/bin/env bash
#
# Linux 上的 agy。官方只有 https://antigravity.google/cli/install.sh：读平台
# manifest 拿到包地址和 SHA-512，校验后把二进制放进 ~/.local/bin/agy，最后跑
# `agy install`。最后这步会往 shell profile 追加 PATH、清理 profile 里的 alias
# （`agy install --help`：--skip-path / --skip-aliases），而 Debian 上
# ~/.config/fish 就是本仓库。所以这里照官方脚本做前几步（同一个 manifest、
# 同一个 SHA-512 校验），跳过 `agy install`：~/.local/bin 已由 fish 配置放上 PATH。
#
# 装好的 agy 自带后台自更新（官方文档：15 分钟去抖），agent-update 不碰它。
# macOS 走 module.ini 里的 Homebrew cask；NixOS 走 nix/home.nix（llm-agents.nix）。

set -euo pipefail

MANIFEST_BASE="https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests"
TARGET="$HOME/.local/bin/agy"
# 只有这个脚本装的 agy 才记一笔；clean 只删记过的，用户自己装的那份不动。
# 不记内容指纹：agy 会自更新，二进制内容本来就会变。
OWNED="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/agy-installed"

case "${1:-}" in
  check) [ -x "$TARGET" ] || command -v agy >/dev/null 2>&1; exit ;;
  install) ;;
  clean)
    if [ -f "$OWNED" ] && [ -f "$TARGET" ] && [ ! -L "$TARGET" ]; then
      rm -f "$TARGET"
      echo "Removed $TARGET"
    elif [ -e "$TARGET" ]; then
      echo "Leaving $TARGET in place: this module did not install it."
    fi
    rm -f "$OWNED"
    exit 0
    ;;
  *) echo "Usage: $0 check|install|clean" >&2; exit 2 ;;
esac

if [ -x "$TARGET" ] || command -v agy >/dev/null 2>&1; then
  echo "Already installed: agy"
  exit 0
fi
[ "$(uname -s)" = Linux ] || { echo "agy: this script is for Linux; macOS uses the Homebrew cask." >&2; exit 1; }

case "$(uname -m)" in
  x86_64|amd64) arch=amd64 ;;
  arm64|aarch64) arch=arm64 ;;
  *) echo "agy: unsupported architecture $(uname -m)" >&2; exit 1 ;;
esac
platform="linux_$arch"
if [ -f /lib/libc.musl-x86_64.so.1 ] || [ -f /lib/libc.musl-aarch64.so.1 ] || ldd /bin/ls 2>&1 | grep -q musl; then
  platform="${platform}_musl"
fi

json_key() { sed -n 's/.*"'"$1"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
curl -fsSL --max-time 30 "$MANIFEST_BASE/$platform.json" -o "$tmp/manifest.json"
url="$(json_key url < "$tmp/manifest.json")"
sha512="$(json_key sha512 < "$tmp/manifest.json")"
version="$(json_key version < "$tmp/manifest.json")"
case "$url" in
  https://storage.googleapis.com/antigravity-public/*.tar.gz) ;;
  *) echo "agy: unexpected package URL in manifest: $url" >&2; exit 1 ;;
esac
[[ "$sha512" =~ ^[0-9a-f]{128}$ ]] || { echo "agy: manifest has no valid sha512" >&2; exit 1; }

curl -fsSL --max-time 300 "$url" -o "$tmp/agy.tar.gz"
actual="$(sha512sum "$tmp/agy.tar.gz" | cut -d' ' -f1)"
[ "$actual" = "$sha512" ] || { echo "agy: checksum mismatch; refusing to install." >&2; exit 1; }

tar -xzf "$tmp/agy.tar.gz" -C "$tmp" antigravity
mkdir -p "$(dirname "$TARGET")"
install -m 755 "$tmp/antigravity" "$TARGET.tmp.$$"
mv -f "$TARGET.tmp.$$" "$TARGET"
mkdir -p "$(dirname "$OWNED")"
printf '%s\n' "$TARGET" > "$OWNED"
echo "Installed agy $version to $TARGET (checksum verified)"
