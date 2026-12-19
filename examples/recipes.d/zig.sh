#!/bin/bash
# desc: Example of your own recipe: Zig from ziglang.org into /opt/devbox.  version=0.14.1
# Copy to ./recipes/zig.sh, add `zig version=0.14.1` to tools.conf, run: sudo devbox-setup zig
set -euo pipefail
# shellcheck source=/dev/null
. "${DBX_LIB:-/usr/local/lib/devbox}/lib.sh"
v="$(dbx_opt version 0.14.1)"
[[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || dbx_die "zig: version like 0.14.1"
case "$(dbx_arch)" in amd64) a=x86_64 ;; arm64) a=aarch64 ;; esac
dest="$DBX_OPT/zig-$v"
if [ ! -x "$dest/zig" ]; then
  dbx_apt_need curl xz-utils ca-certificates
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
  dbx_fetch "https://ziglang.org/download/$v/zig-$a-linux-$v.tar.xz" "$tmp/zig.txz"
  tar -C "$tmp" -xJf "$tmp/zig.txz"
  mv "$tmp/zig-$a-linux-$v" "$dest"
fi
dbx_env_reset zig
dbx_env_prepend zig "$dest"
