#!/bin/bash
set -euo pipefail
# shellcheck source=/dev/null
. "${DBX_LIB:-/usr/local/lib/devbox}/lib.sh"
# desc: Go from go.dev, checksum verified, in /opt/devbox.  version=latest|1.24.5
v="$(dbx_opt version latest)"
arch="$(dbx_arch)"
dbx_apt_need ca-certificates curl jq
if [ "$v" = latest ]; then
  v="$(curl -fsSL --retry 3 'https://go.dev/VERSION?m=text' | head -1)"
fi
v="go${v#go}"
[[ "$v" =~ ^go[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || dbx_die "go: bad version '$v' (use latest or a full version such as 1.24.5)"
dest="$DBX_OPT/$v"
if [ ! -x "$dest/bin/go" ]; then
  file="$v.linux-$arch.tar.gz"
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
  sum="$(curl -fsSL --retry 3 'https://go.dev/dl/?mode=json&include=all' | jq -r --arg f "$file" '.[].files[] | select(.filename==$f) | .sha256' | head -1)"
  [ -n "$sum" ] || dbx_die "go: $file is not listed on go.dev"
  dbx_fetch "https://go.dev/dl/$file" "$tmp/go.tgz"
  echo "$sum  $tmp/go.tgz" | sha256sum -c - >/dev/null || dbx_die "go: checksum mismatch"
  mkdir -p "$tmp/x" && tar -C "$tmp/x" -xzf "$tmp/go.tgz"
  rm -rf "$dest" && mv "$tmp/x/go" "$dest"
fi
ln -sfn "$dest" "$DBX_OPT/go"
dbx_env_reset go
dbx_env_prepend go "$DBX_OPT/go/bin"
dbx_env_set go GOTOOLCHAIN local
dbx_log "go: $("$DBX_OPT/go/bin/go" version)"
