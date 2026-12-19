#!/bin/bash
set -euo pipefail
# shellcheck source=/dev/null
. "${DBX_LIB:-/usr/local/lib/devbox}/lib.sh"
# desc: LaTeX.  scheme=full (texlive-full, about 5 GB) | basic (XeLaTeX, Chinese, common packages)
case "$(dbx_opt scheme full)" in
  full) dbx_apt_need texlive-full latexmk biber chktex fonts-noto-cjk ;;
  basic) dbx_apt_need texlive-latex-recommended texlive-latex-extra texlive-xetex texlive-lang-chinese texlive-fonts-recommended \
           texlive-science texlive-bibtex-extra latexmk biber chktex fonts-noto-cjk ;;
  *) dbx_die "tex: scheme must be full or basic" ;;
esac
