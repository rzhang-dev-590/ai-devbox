#!/bin/bash
set -euo pipefail
# shellcheck source=/dev/null
. "${DBX_LIB:-/usr/local/lib/devbox}/lib.sh"
# desc: Windows development: mingw-w64 (64/32-bit), NSIS, Wine (+32-bit), winetricks, .NET SDK with Windows targeting.  dotnet=8.0|none  wine32=1|0
dbx_apt_component contrib      # winetricks lives in contrib
if [ "$(dbx_arch)" = amd64 ] && [ "$(dbx_opt wine32 1)" = 1 ]; then
  case " $(dpkg --print-foreign-architectures | tr '\n' ' ') " in
    *" i386 "*) ;;
    *) dpkg --add-architecture i386; rm -f /tmp/.devbox-apt-updated ;;
  esac
  extra=(wine32:i386)
else
  extra=()
fi
dbx_apt_need gcc-mingw-w64-x86-64 g++-mingw-w64-x86-64 gcc-mingw-w64-i686 g++-mingw-w64-i686 mingw-w64-tools nsis \
  wine wine64 winetricks cabextract innoextract osslsigncode p7zip-full msitools ca-certificates curl "${extra[@]}"
dbx_env_reset windows
dbx_env_set windows WINEDEBUG -all
dbx_env_set windows WINEDLLOVERRIDES "mscoree,mshtml="
v="$(dbx_opt dotnet 8.0)"
if [ "$v" != none ]; then
  [[ "$v" =~ ^[0-9]{1,2}\.[0-9]$ ]] || dbx_die "windows: dotnet must be a channel such as 8.0, or none"
  if [ ! -x "$DBX_OPT/dotnet/dotnet" ]; then
    tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
    dbx_fetch https://dot.net/v1/dotnet-install.sh "$tmp/install.sh"
    bash "$tmp/install.sh" --channel "$v" --install-dir "$DBX_OPT/dotnet" --no-path
  fi
  dbx_env_prepend windows "$DBX_OPT/dotnet"
  dbx_env_set windows DOTNET_ROOT "$DBX_OPT/dotnet"
  dbx_env_set windows DOTNET_CLI_TELEMETRY_OPTOUT 1
  dbx_env_set windows DOTNET_SYSTEM_GLOBALIZATION_INVARIANT 1
  dbx_env_set windows ENABLEWINDOWSTARGETING true      # lets `dotnet build` produce WinForms/WPF apps on Linux (MSBuild reads env vars as case-insensitive properties; the env file only takes UPPER_CASE keys)
fi
