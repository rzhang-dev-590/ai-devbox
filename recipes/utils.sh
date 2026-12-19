#!/bin/bash
set -euo pipefail
# shellcheck source=/dev/null
. "${DBX_LIB:-/usr/local/lib/devbox}/lib.sh"
# desc: Everyday tools: ripgrep, fd, tmux, htop, ncdu, tree, rsync, sqlite3, GitHub CLI, shellcheck
dbx_apt_need ripgrep fd-find tmux htop ncdu tree rsync sqlite3 gh shellcheck
