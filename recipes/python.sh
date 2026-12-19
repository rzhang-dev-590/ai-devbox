#!/bin/bash
set -euo pipefail
# shellcheck source=/dev/null
. "${DBX_LIB:-/usr/local/lib/devbox}/lib.sh"
# desc: Python 3 (venv, pip, pipx, tkinter) and uv.  uv=0 to skip uv
dbx_apt_need python3 python3-venv python3-pip python3-dev python3-tk pipx ca-certificates curl
if [ "$(dbx_opt uv 1)" = 1 ]; then
  case "$(dbx_arch)" in amd64) t=x86_64-unknown-linux-gnu ;; arm64) t=aarch64-unknown-linux-gnu ;; esac
  if [ ! -x "$DBX_OPT/bin/uv" ]; then
    tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
    base="https://github.com/astral-sh/uv/releases/latest/download/uv-$t.tar.gz"
    dbx_fetch "$base" "$tmp/uv.tgz"
    dbx_fetch "$base.sha256" "$tmp/uv.sha"
    [ "$(sha256sum "$tmp/uv.tgz" | cut -d' ' -f1)" = "$(cut -d' ' -f1 "$tmp/uv.sha")" ] || dbx_die "python: uv checksum mismatch"
    tar -C "$tmp" -xzf "$tmp/uv.tgz"
    install -m 755 "$tmp/uv-$t/uv" "$tmp/uv-$t/uvx" "$DBX_OPT/bin/"
  fi
  dbx_env_reset python
  dbx_env_prepend python "$DBX_OPT/bin"
fi
exit 0
