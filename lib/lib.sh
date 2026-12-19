# shellcheck shell=bash disable=SC2034
# Shared helpers. Sourced by the entrypoint, devbox-setup, ai-apt and the recipes. Not executable on its own.
#
# Paths can be redirected for tests, but only when DEVBOX_TEST=1 AND the caller is not root, so nothing a user
# can put in the environment ever redirects what runs as root (sudo also resets the environment).

dbx_test_mode() { [ "${DEVBOX_TEST:-}" = 1 ] && [ "$(id -u)" != 0 ]; }

if dbx_test_mode; then
  DBX_STATE="${DEVBOX_STATE:?}"
  DBX_LIB="${DEVBOX_LIB:?}"
  DBX_CONF="${DEVBOX_CONF:-$DBX_STATE/tools.conf}"
  DBX_USER_RECIPES="${DEVBOX_USER_RECIPES:-$DBX_STATE/recipes.d}"
  DBX_OPT="${DEVBOX_OPT:-$DBX_STATE/opt}"
  DBX_APT_GET="${DEVBOX_APT_GET:-apt-get}"
  DBX_APT_CACHE="${DEVBOX_APT_CACHE:-apt-cache}"
  DBX_DPKG_QUERY="${DEVBOX_DPKG_QUERY:-dpkg-query}"
else
  DBX_STATE=/var/lib/devbox
  DBX_LIB=/usr/local/lib/devbox
  DBX_CONF=/etc/devbox/tools.conf
  DBX_USER_RECIPES=/etc/devbox/recipes.d
  DBX_OPT=/opt/devbox
  DBX_APT_GET=/usr/bin/apt-get
  DBX_APT_CACHE=/usr/bin/apt-cache
  DBX_DPKG_QUERY=/usr/bin/dpkg-query
fi
DBX_DEFAULT_PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

dbx_log() { printf '[devbox] %s\n' "$*" >&2; }
dbx_die() { printf '[devbox] ERROR: %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------------------------- environment fragments
# Recipes drop small files into $DBX_STATE/env.d/<name>.env:   PATH_PREPEND=/dir     or     KEY=value
# compose_env turns them into /etc/environment (read by PAM for every ssh session, interactive or not).

dbx_env_prepend() { # recipe-name dir
  mkdir -p "$DBX_STATE/env.d"
  printf 'PATH_PREPEND=%s\n' "$2" >>"$DBX_STATE/env.d/$1.env"
}
dbx_env_set() { # recipe-name KEY value
  mkdir -p "$DBX_STATE/env.d"
  printf '%s=%s\n' "$2" "$3" >>"$DBX_STATE/env.d/$1.env"
}
dbx_env_reset() { rm -f "$DBX_STATE/env.d/$1.env"; }

dbx_compose_env() { # out-file
  local out="$1" f line key val prepends="" tmp
  tmp="$(mktemp "$out.XXXXXX")"
  declare -A seen=()
  if [ -d "$DBX_STATE/env.d" ]; then
    for f in "$DBX_STATE"/env.d/*.env; do
      [ -e "$f" ] || continue
      while IFS= read -r line || [ -n "$line" ]; do
        case "$line" in ''|'#'*) continue ;; esac
        key="${line%%=*}"
        val="${line#*=}"
        [[ "$key" =~ ^[A-Z_][A-Z0-9_]*$ ]] || { dbx_log "skipping bad key in $f"; continue; }
        [[ "$val" != *[\"\$\`\\]* ]] || { dbx_log "skipping unsafe value for $key in $f"; continue; }
        if [ "$key" = PATH_PREPEND ]; then
          [[ "$val" == /* ]] || continue
          case ":$prepends:" in *":$val:"*) ;; *) prepends="${prepends:+$prepends:}$val" ;; esac
        elif [ "$key" != PATH ]; then
          seen[$key]="$val"
        fi
      done <"$f"
    done
  fi
  printf 'PATH="%s"\n' "${prepends:+$prepends:}$DBX_DEFAULT_PATH" >"$tmp"
  for key in "${!seen[@]}"; do printf '%s="%s"\n' "$key" "${seen[$key]}" >>"$tmp"; done
  chmod 644 "$tmp"
  mv -f "$tmp" "$out"
}

# ---------------------------------------------------------------------------------------------- ssh keys

dbx_install_keys() { # user dest-dir key-file env-value
  local user="$1" dest="$2" file="$3" inline="$4" line n=0 tmp
  mkdir -p "$dest"
  tmp="$(mktemp "$dest/.$user.XXXXXX")"
  { [ -r "$file" ] && cat "$file"; printf '%s\n' "$inline"; } 2>/dev/null | while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    case "$line" in
      ssh-*|ecdsa-*|sk-*) printf '%s\n' "$line" ;;
      '') ;;
      '#'*) ;;
      *) dbx_log "ignoring a line in the $user keys that is not a public key" ;;
    esac
  done >"$tmp"
  n="$(wc -l <"$tmp")"
  chmod 644 "$tmp"
  mv -f "$tmp" "$dest/$user"
  printf '%s' "$n"
}

# ---------------------------------------------------------------------------------------------- firewall for the ai user
# The ai user may reach the internet but not your LAN, other containers, the host or link-local addresses.
# Replies on connections that were opened towards the container (the ssh session itself) always pass.
# Prints the commands when DEVBOX_FIREWALL_DRYRUN=1.

DBX_BLOCK4="0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.0.0.0/24 192.168.0.0/16 198.18.0.0/15 224.0.0.0/3"
DBX_BLOCK6="fc00::/7 fe80::/10 ff00::/8"

# 4 for an IPv4 address/network, 6 for IPv6, nothing (status 1) for anything else
dbx_ip_family() {
  if [[ "$1" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}(/[0-9]{1,2})?$ ]]; then echo 4
  elif [[ "$1" =~ ^[0-9a-fA-F:]*:[0-9a-fA-F:]*(/[0-9]{1,3})?$ ]]; then echo 6
  else return 1; fi
}

dbx_fw_cmds() { # family(4|6) uid  -> prints one command per line
  local fam="$1" uid="$2" bin cidr ns blocks f allow="${AI_ALLOW_CIDRS:-}"
  bin=iptables; blocks="$DBX_BLOCK4"
  [ "$fam" = 6 ] && { bin=ip6tables; blocks="$DBX_BLOCK6"; }
  echo "$bin -N DEVBOX_AI"
  echo "$bin -F DEVBOX_AI"
  echo "$bin -C OUTPUT -m owner --uid-owner $uid -j DEVBOX_AI 2>/dev/null || $bin -A OUTPUT -m owner --uid-owner $uid -j DEVBOX_AI"
  echo "$bin -A DEVBOX_AI -o lo -j RETURN"
  echo "$bin -A DEVBOX_AI -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN"
  if [ "${AI_ALLOW_DNS:-1}" = 1 ] && [ -r /etc/resolv.conf ]; then
    while read -r _ ns _; do
      [ -n "$ns" ] || continue
      [ "$(dbx_ip_family "$ns" || true)" = "$fam" ] || continue
      echo "$bin -A DEVBOX_AI -d $ns -p udp --dport 53 -j RETURN"
      echo "$bin -A DEVBOX_AI -d $ns -p tcp --dport 53 -j RETURN"
    done < <(grep -E '^nameserver[[:space:]]' /etc/resolv.conf)
  fi
  for cidr in ${allow//,/ }; do
    f="$(dbx_ip_family "$cidr" || true)"
    [ -n "$f" ] || { echo "# AI_ALLOW_CIDRS entry ignored (not an address or network): $cidr"; continue; }
    [ "$f" = "$fam" ] || continue
    echo "$bin -A DEVBOX_AI -d $cidr -j RETURN"
  done
  for cidr in $blocks; do echo "$bin -A DEVBOX_AI -d $cidr -j REJECT"; done
}

dbx_fw_apply() { # uid ; fails closed for IPv4, best effort for IPv6
  local uid="$1" fam cmd cmds
  for fam in 4 6; do
    # the rule list is built first: a failure while building it must not leave a half-applied firewall that looks fine
    cmds="$(dbx_fw_cmds "$fam" "$uid")" || { dbx_log "could not build the firewall rules for IPv$fam"; return 1; }
    grep -q -- '-j REJECT' <<<"$cmds" || { dbx_log "firewall rule list for IPv$fam has no REJECT rules"; return 1; }
    while IFS= read -r cmd; do
      case "$cmd" in '#'*) dbx_log "${cmd#\# }"; continue ;; esac
      if [ "${DEVBOX_FIREWALL_DRYRUN:-}" = 1 ]; then echo "$cmd"; continue; fi
      case "$cmd" in *-N\ DEVBOX_AI) eval "$cmd" 2>/dev/null || true; continue ;; esac
      if ! eval "$cmd"; then
        [ "$fam" = 6 ] && { dbx_log "ip6tables unavailable; IPv6 is not filtered for the ai user"; break; }
        return 1
      fi
    done <<<"$cmds"
  done
}

# ---------------------------------------------------------------------------------------------- helpers for recipes

dbx_arch() { # -> amd64 | arm64
  case "$(uname -m)" in x86_64) echo amd64 ;; aarch64|arm64) echo arm64 ;; *) dbx_die "unsupported CPU $(uname -m)" ;; esac
}

# Debian keeps some tools (winetricks, ...) in "contrib" or "non-free"; the base image only has "main". Idempotent.
# DEVBOX_APT_SOURCES overrides the files to edit (tests).
dbx_apt_component() { # contrib | non-free | non-free-firmware
  local comp="$1" f changed=0
  [[ "$comp" =~ ^(contrib|non-free|non-free-firmware)$ ]] || dbx_die "unknown apt component: $comp"
  for f in ${DEVBOX_APT_SOURCES:-/etc/apt/sources.list.d/debian.sources /etc/apt/sources.list}; do
    [ -f "$f" ] || continue
    if grep -q '^Components:' "$f"; then            # deb822
      grep -E '^Components:.*[[:space:]]'"$comp"'([[:space:]]|$)' "$f" >/dev/null && continue
      sed -i -E '/^Components:/ s/$/ '"$comp"'/' "$f"; changed=1
    elif grep -qE '^deb .* main' "$f"; then           # one-line format
      grep -E '^deb .*[[:space:]]'"$comp"'([[:space:]]|$)' "$f" >/dev/null && continue
      sed -i -E '/^deb .* main/ s/ main( |$)/ main '"$comp"'\1/' "$f"; changed=1
    fi
  done
  [ "$changed" = 0 ] || { dbx_log "apt: enabled $comp"; rm -f /tmp/.devbox-apt-updated; }
  return 0
}

dbx_apt_update_once() {
  [ -e /tmp/.devbox-apt-updated ] || { "$DBX_APT_GET" update -qq && : >/tmp/.devbox-apt-updated; }
}

# Installs the packages that are missing; no-op when all are present. Recommends are skipped to keep things small.
# shellcheck disable=SC2016
dbx_apt_need() {
  local p missing=()
  for p in "$@"; do
    local st
    st="$("$DBX_DPKG_QUERY" -W -f='${db:Status-Abbrev}' "$p" 2>/dev/null || true)"
    [[ "$st" == ii* ]] || missing+=("$p")
  done
  [ "${#missing[@]}" -eq 0 ] && return 0
  dbx_apt_update_once
  dbx_log "apt: ${missing[*]}"
  "$DBX_APT_GET" install -y --no-install-recommends "${missing[@]}"
}

dbx_fetch() { # url dest
  curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 20 -o "$2" "$1"
}

# option given in tools.conf as key=value, readable as R_key
dbx_opt() { local v="R_$1"; printf '%s' "${!v:-${2:-}}"; }
