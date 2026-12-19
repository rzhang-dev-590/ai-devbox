#!/bin/bash
set -euo pipefail
# shellcheck source=/dev/null
. "${DBX_LIB:-/usr/local/lib/devbox}/lib.sh"
# desc: Document tooling: pandoc, LibreOffice (Writer/Calc/Impress), poppler, qpdf, ghostscript
dbx_apt_need pandoc libreoffice-writer libreoffice-calc libreoffice-impress poppler-utils qpdf ghostscript
