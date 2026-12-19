#!/bin/bash
set -euo pipefail
# shellcheck source=/dev/null
. "${DBX_LIB:-/usr/local/lib/devbox}/lib.sh"
# desc: C/C++ toolchain: gcc, clang + clangd/clang-format/clang-tidy, gdb, lldb, valgrind, cmake, ninja, meson, ccache, bear
dbx_apt_need build-essential gdb lldb valgrind cmake ninja-build meson clang clangd clang-format clang-tidy \
  pkg-config autoconf automake libtool ccache bear make
