#!/bin/bash
set -euo pipefail
# shellcheck source=/dev/null
. "${DBX_LIB:-/usr/local/lib/devbox}/lib.sh"
# desc: Rust via rustup in /opt/devbox.  targets=x86_64-pc-windows-gnu,wasm32-unknown-unknown  components=clippy,rustfmt,rust-analyzer
dbx_apt_need ca-certificates curl gcc libc6-dev
case "$(dbx_arch)" in amd64) triple=x86_64-unknown-linux-gnu ;; arm64) triple=aarch64-unknown-linux-gnu ;; esac
export RUSTUP_HOME="$DBX_OPT/rustup" CARGO_HOME="$DBX_OPT/cargo"
if [ ! -x "$CARGO_HOME/bin/rustup" ]; then
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
  base="https://static.rust-lang.org/rustup/dist/$triple"
  dbx_fetch "$base/rustup-init" "$tmp/rustup-init"
  dbx_fetch "$base/rustup-init.sha256" "$tmp/sum"
  [ "$(sha256sum "$tmp/rustup-init" | cut -d' ' -f1)" = "$(cut -d' ' -f1 "$tmp/sum")" ] || dbx_die "rust: checksum mismatch"
  chmod +x "$tmp/rustup-init"
  "$tmp/rustup-init" -y --no-modify-path --profile minimal --default-toolchain stable
fi
comp="$(dbx_opt components clippy,rustfmt,rust-analyzer)"
for c in ${comp//,/ }; do "$CARGO_HOME/bin/rustup" component add "$c" || dbx_log "rust: component $c unavailable"; done
for t in $(dbx_opt targets | tr ',' ' '); do [[ "$t" =~ ^[a-z0-9_-]+$ ]] && "$CARGO_HOME/bin/rustup" target add "$t"; done
dbx_env_reset rust
dbx_env_prepend rust "$CARGO_HOME/bin"
dbx_env_set rust RUSTUP_HOME "$RUSTUP_HOME"
dbx_log "rust: $("$CARGO_HOME/bin/rustc" --version)"
