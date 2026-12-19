#!/bin/bash
set -euo pipefail
# shellcheck source=/dev/null
. "${DBX_LIB:-/usr/local/lib/devbox}/lib.sh"
# desc: JDK + Maven + Gradle.  version=21 (default: Debian's default JDK)  javafx=1
v="$(dbx_opt version)"
if [ -n "$v" ]; then
  [[ "$v" =~ ^[0-9]{1,2}$ ]] || dbx_die "java: version must be a number such as 21"
  jdk="openjdk-$v-jdk"
else
  jdk=default-jdk
fi
dbx_apt_need "$jdk" maven gradle
[ "$(dbx_opt javafx 0)" = 1 ] && dbx_apt_need openjfx
exit 0
