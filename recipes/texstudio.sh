#!/bin/bash
set -euo pipefail
# shellcheck source=/dev/null
. "${DBX_LIB:-/usr/local/lib/devbox}/lib.sh"
# desc: TeXstudio (a GUI: use the :desktop image) with English and German spelling dictionaries
dbx_apt_need texstudio hunspell-en-us hunspell-de-de
