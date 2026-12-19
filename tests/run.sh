#!/bin/bash
# Tests for the scripts that can run without a container: ai-apt, devbox-setup, the environment/keys/firewall helpers, shot, xshot.
# They run as an ordinary user; DEVBOX_TEST=1 redirects paths and stubs the package tools (never honoured for root).
set -uo pipefail
cd "$(dirname "$(readlink -f "$0")")/.." || exit 1
ROOT="$PWD"
if [ "$(id -u)" = 0 ]; then
  chmod -R a+rX "$ROOT"
  exec setpriv --reuid=65534 --regid=65534 --clear-groups env HOME=/tmp bash "$ROOT/tests/run.sh" "$@"
fi

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export DEVBOX_TEST=1 DEVBOX_STATE="$T/state" DEVBOX_LIB="$T/lib" DEVBOX_OPT="$T/opt" DEVBOX_CONF="$T/tools.conf" DEVBOX_USER_RECIPES="$T/my"
mkdir -p "$DEVBOX_STATE" "$T/lib" "$T/bin" "$T/my" "$T/opt"
cp "$ROOT/lib/lib.sh" "$T/lib/"; cp -R "$ROOT/recipes" "$T/lib/recipes"

# stub package tools: a tiny "archive" of known names, a log of what was asked
export STUB_LOG="$T/apt.log" STUB_INSTALLED="$T/installed" STUB_KNOWN="hello htop libc6:i386 tmux"
: >"$STUB_LOG"; : >"$STUB_INSTALLED"
cat >"$T/bin/apt-get" <<'S'
#!/bin/bash
echo "apt-get $*" >>"$STUB_LOG"
if [ "$1" = install ]; then shift; for a in "$@"; do case "$a" in -*) ;; *) echo "$a" >>"$STUB_INSTALLED" ;; esac; done; fi
exit 0
S
cat >"$T/bin/apt-cache" <<'S'
#!/bin/bash
n="${*: -1}"; for k in $STUB_KNOWN; do [ "$k" = "$n" ] && exit 0; done; exit 100
S
cat >"$T/bin/dpkg-query" <<'S'
#!/bin/bash
n="${*: -1}"; grep -qxF "$n" "$STUB_INSTALLED" && printf 'ii ' ; exit 0
S
chmod +x "$T/bin/"*
export DEVBOX_APT_GET="$T/bin/apt-get" DEVBOX_APT_CACHE="$T/bin/apt-cache" DEVBOX_DPKG_QUERY="$T/bin/dpkg-query"

pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $1" >&2; }
expect() { # description command... : must succeed
  local d="$1"; shift
  if "$@" >"$T/out" 2>&1; then ok; else bad "$d"; sed 's/^/    /' "$T/out" >&2; fi
}
refuse() { # description command... : must fail
  local d="$1"; shift
  if "$@" >"$T/out" 2>&1; then bad "$d (it was accepted)"; else ok; fi
}
has() { grep -q -- "$1" "$T/out" || { bad "output lacks '$1' ($2)"; sed 's/^/    /' "$T/out" >&2; return 1; }; ok; }
AIAPT="$ROOT/bin/ai-apt"; SETUP="$ROOT/bin/devbox-setup"

# ------------------------------------------------------------------------------------------------ ai-apt
expect "install a known package" bash "$AIAPT" install hello htop
grep -qx "hello" "$DEVBOX_STATE/apt-installed" && grep -qx htop "$DEVBOX_STATE/apt-installed" && ok || bad "install is recorded"
grep -q 'apt-get install -y --no-install-recommends hello htop' "$STUB_LOG" && ok || bad "install uses --no-install-recommends and no extra flags"
for evil in "-o" "--allow-unauthenticated" "-oDpkg::Pre-Invoke::=sh" "../x" "a/b" "http://x.example/p.deb" "Hello" "hello=1.0" "hello*" "x" "sudo" "docker.io" "openssh-server" "systemd-sysv" "libpam-modules" "hello;id" 'hello$(id)' "hello world"; do
  refuse "reject '$evil'" bash "$AIAPT" install "$evil"
done
refuse "reject several with one bad" bash "$AIAPT" install hello --reinstall
refuse "unknown package" bash "$AIAPT" install no-such-package
refuse "no names" bash "$AIAPT" install
refuse "more than 30 names" bash "$AIAPT" install $(seq -f 'pkg%g' 1 31)
expect "multiarch name" bash "$AIAPT" install libc6:i386
refuse "remove something it did not install" bash "$AIAPT" remove tmux
expect "remove something it installed" bash "$AIAPT" remove htop
grep -qx htop "$DEVBOX_STATE/apt-installed" && bad "removed names leave the record" || ok
expect "list" bash "$AIAPT" list; has hello "list shows hello"
refuse "unknown subcommand" bash "$AIAPT" dist-upgrade
refuse "no subcommand" bash "$AIAPT"
: >"$STUB_LOG"; : >"$STUB_INSTALLED"; echo hello >"$STUB_INSTALLED"
expect "restore installs only what is missing" bash "$AIAPT" restore
grep -q 'install -y --no-install-recommends libc6:i386' "$STUB_LOG" && ! grep -q 'install .* hello' "$STUB_LOG" && ok || bad "restore reinstalls only libc6:i386 ($(cat "$STUB_LOG"))"
# paths are only redirected in test mode and never for root
grep -q 'id -u)" != 0' "$ROOT/lib/lib.sh" && ok || bad "test-mode guard present"

# ------------------------------------------------------------------------------------------------ devbox-setup
cat >"$T/lib/recipes/echoer.sh" <<'R'
#!/bin/bash
# desc: test recipe
. "$DBX_LIB/lib.sh"
echo "ran echoer version=$(dbx_opt version none) flag=$(dbx_opt flag 0)" >>"$STUB_LOG"
dbx_env_reset echoer
dbx_env_prepend echoer "$DBX_OPT/echoer/bin"
dbx_env_set echoer GREETING hello
dbx_env_set echoer UNSAFE 'a"b'
R
cat >"$T/lib/recipes/failer.sh" <<'R'
#!/bin/bash
# desc: always fails
exit 3
R
cat >"$T/my/mine.sh" <<'R'
#!/bin/bash
# desc: my own
echo "ran mine" >>"$STUB_LOG"
R
cat >"$DEVBOX_CONF" <<'C'
# comment
echoer version=1.2 flag=1   # trailing comment
mine
C
export DEVBOX_ENV_OUT="$T/environment"
: >"$STUB_LOG"
expect "setup runs the listed recipes" bash "$SETUP"
grep -q 'ran echoer version=1.2 flag=1' "$STUB_LOG" && grep -q 'ran mine' "$STUB_LOG" && ok || bad "recipes got their options ($(cat "$STUB_LOG"))"
grep -q '^PATH="'"$DEVBOX_OPT"'/echoer/bin:/usr/local/sbin' "$T/environment" && ok || bad "PATH has the tool directory first ($(cat "$T/environment" 2>&1))"
grep -qx 'GREETING="hello"' "$T/environment" && ok || bad "variables are exported"
grep -q UNSAFE "$T/environment" && bad "unsafe values are dropped" || ok
expect "run one recipe by name" bash "$SETUP" mine
printf 'echoer\nfailer\n' >"$DEVBOX_CONF"
refuse "a failing recipe makes setup fail" bash "$SETUP"
grep -q "FAILED: failer" "$T/out" && ok || bad "failure is reported"
grep -q "ok: echoer" "$T/out" && ok || bad "the others still run after a failure"
printf 'nonexistent\n' >"$DEVBOX_CONF";            refuse "unknown recipe" bash "$SETUP"
printf 'echoer bad option\n' >"$DEVBOX_CONF";      refuse "option without =" bash "$SETUP"
printf 'echoer a=$(id)\n' >"$DEVBOX_CONF";         refuse "option with shell characters" bash "$SETUP"
printf '../etc/passwd\n' >"$DEVBOX_CONF";          refuse "path in recipe name" bash "$SETUP"
printf 'echoer\n' >"$DEVBOX_CONF"
expect "--check on a good file" bash "$SETUP" --check
expect "--list" bash "$SETUP" --list; has "echoer" "list shows recipes"; has "my own" "list shows my recipes"
refuse "bad name on the command line" bash "$SETUP" '../x'

# shipped recipes and the example config agree
for f in "$ROOT"/recipes/*.sh; do
  grep -q '^# desc: ' "$f" && ok || bad "$(basename "$f") has a '# desc:' line"
  [ -x "$f" ] && ok || bad "$(basename "$f") is executable"
done
DEVBOX_CONF="$ROOT/tools.example.conf" expect "tools.example.conf is valid" bash "$SETUP" --check
for want in java go rust python c tex texstudio windows gui; do
  grep -Eq "^$want( |$)" "$ROOT/tools.example.conf" && ok || bad "tools.example.conf includes $want"
done

# ------------------------------------------------------------------------------------------------ apt components
# shellcheck source=/dev/null
. "$T/lib/lib.sh"
printf 'Types: deb\nURIs: http://deb.debian.org/debian\nSuites: trixie\nComponents: main\n' >"$T/debian.sources"
printf 'deb http://deb.debian.org/debian trixie main\n' >"$T/sources.list"
DEVBOX_APT_SOURCES="$T/debian.sources $T/sources.list" dbx_apt_component contrib 2>/dev/null
grep -qx 'Components: main contrib' "$T/debian.sources" && ok || bad "deb822 gets contrib"
grep -qx 'deb http://deb.debian.org/debian trixie main contrib' "$T/sources.list" && ok || bad "one-line sources get contrib"
DEVBOX_APT_SOURCES="$T/debian.sources $T/sources.list" dbx_apt_component contrib 2>/dev/null
grep -qx 'Components: main contrib' "$T/debian.sources" && ok || bad "contrib is added only once"
refuse "unknown component" bash -c '. "$1"; dbx_apt_component bogus' _ "$T/lib/lib.sh"
grep -q 'dbx_apt_component contrib' "$ROOT/recipes/windows.sh" && ok || bad "windows recipe enables contrib (winetricks)"

# ------------------------------------------------------------------------------------------------ keys and firewall
# shellcheck source=/dev/null
. "$T/lib/lib.sh"
printf '# a comment\nssh-ed25519 AAAAC3 ray@host\n\nnot a key\n' >"$T/keys.pub"
n="$(dbx_install_keys ai "$T/auth" "$T/keys.pub" 'ecdsa-sha2-nistp256 AAAAE2 other' 2>/dev/null)"
[ "$n" = 2 ] && ok || bad "two valid keys counted (got $n)"
grep -q 'not a key' "$T/auth/ai" && bad "junk lines are not copied" || ok
[ "$(stat -c %a "$T/auth/ai")" = 644 ] && ok || bad "key file mode"
n="$(dbx_install_keys dev "$T/auth" /nonexistent '' 2>/dev/null)"; [ "$n" = 0 ] && ok || bad "no keys is zero"

export DEVBOX_FIREWALL_DRYRUN=1 AI_ALLOW_CIDRS="192.168.0.231/32, bad cidr!, 2001:db8::/32" AI_ALLOW_DNS=0
dbx_fw_apply 2000 >"$T/fw" 2>&1
grep -q 'conntrack' "$T/fw" && ok || bad "established connections pass"
est=$(grep -n 'ESTABLISHED' "$T/fw" | head -1 | cut -d: -f1); rej=$(grep -n 'REJECT' "$T/fw" | head -1 | cut -d: -f1); allow=$(grep -n -- '-d 192.168.0.231/32 -j RETURN' "$T/fw" | head -1 | cut -d: -f1)
[ -n "$est" ] && [ -n "$allow" ] && [ -n "$rej" ] && [ "$est" -lt "$allow" ] && [ "$allow" -lt "$rej" ] && ok || bad "order: established, allowed, then rejects ($est $allow $rej)"
grep -q -- '-d 192.168.0.0/16 -j REJECT' "$T/fw" && grep -q -- '-d 10.0.0.0/8 -j REJECT' "$T/fw" && grep -q -- '-d 172.16.0.0/12 -j REJECT' "$T/fw" && ok || bad "private IPv4 ranges rejected"
grep -q -- 'ip6tables -A DEVBOX_AI -d fc00::/7 -j REJECT' "$T/fw" && ok || bad "IPv6 unique-local rejected"
grep -q -- 'ip6tables -A DEVBOX_AI -d 2001:db8::/32 -j RETURN' "$T/fw" && ok || bad "IPv6 allow entry goes to ip6tables"
grep -q -- 'iptables -A DEVBOX_AI -d 2001:db8' "$T/fw" && bad "IPv6 allow entry must not reach iptables" || ok
grep -q 'entry ignored' "$T/fw" && ! grep -q -- '-d bad\|-d cidr' "$T/fw" && ok || bad "malformed allow entry is ignored"
grep -q -- '--uid-owner 2000' "$T/fw" && ok || bad "rules are for the ai uid"
unset AI_ALLOW_CIDRS
# the default case (no AI_ALLOW_CIDRS at all) under the strict options the entrypoint uses must still produce the REJECT rules
bash -c 'set -euo pipefail; . "$1"; DEVBOX_FIREWALL_DRYRUN=1 dbx_fw_apply 2000' _ "$T/lib/lib.sh" >"$T/fw2" 2>&1 \
  && grep -q -- '-d 192.168.0.0/16 -j REJECT' "$T/fw2" && grep -q -- 'ip6tables -A DEVBOX_AI -d fc00::/7 -j REJECT' "$T/fw2" && ok || { bad "firewall without AI_ALLOW_CIDRS"; sed 's/^/    /' "$T/fw2" >&2; }
unset DEVBOX_FIREWALL_DRYRUN AI_ALLOW_DNS

# ------------------------------------------------------------------------------------------------ sshd_config
# Only these keywords may appear inside a Match block (a stray one makes sshd refuse to start).
awk '/^Match /{m=1;next} m&&NF&&$1!~/^#/{print $1}' "$ROOT/config/sshd_config" | sort -u >"$T/matchkw"
bad_kw="$(grep -v -x -E 'AllowTcpForwarding|AllowStreamLocalForwarding|GatewayPorts|PermitTunnel|X11Forwarding|AllowAgentForwarding|ForceCommand|ChrootDirectory|PermitOpen|AuthorizedKeysFile|PasswordAuthentication|PubkeyAuthentication|MaxSessions' "$T/matchkw" || true)"
[ -z "$bad_kw" ] && ok || bad "keywords not allowed in a Match block: $bad_kw"
if command -v sshd >/dev/null; then
  mkdir -p "$T/ssh"; ssh-keygen -q -t ed25519 -N '' -f "$T/ssh/k" && sed "s#/etc/ssh/hostkeys/ssh_host_ed25519_key#$T/ssh/k#;/ssh_host_rsa_key/d;s#^UsePAM yes#UsePAM no#" "$ROOT/config/sshd_config" >"$T/ssh/sshd_config"
  expect "sshd accepts config/sshd_config" env PATH="$PATH:/usr/sbin" sshd -t -f "$T/ssh/sshd_config"
fi

# ------------------------------------------------------------------------------------------------ shot / xshot
cat >"$T/bin/chromium" <<'S'
#!/bin/bash
for a in "$@"; do case "$a" in --screenshot=*) echo PNG >"${a#--screenshot=}" ;; --print-to-pdf=*) echo PDF >"${a#--print-to-pdf=}" ;; --dump-dom) echo "<html>dom</html>" ;; esac; done
echo "$*" >>"$STUB_LOG"
S
chmod +x "$T/bin/chromium"
export DEVBOX_CHROMIUM="$T/bin/chromium" SHOT_DIR="$T/shots"
SHOT="$ROOT/bin/shot"
expect "shot takes a picture" bash "$SHOT" https://example.com/a?b=1; f="$(tail -1 "$T/out")"; [ -s "$f" ] && ok || bad "shot wrote $f"
case "$f" in "$T/shots/example.com-"*.png) ok ;; *) bad "default file name: $f" ;; esac
expect "shot -o" bash "$SHOT" https://example.com -o "$T/x/y.png"; [ -s "$T/x/y.png" ] && ok || bad "-o path used"
expect "shot --pdf" bash "$SHOT" https://example.com --pdf -o "$T/p.pdf"; grep -q PDF "$T/p.pdf" && ok || bad "pdf"
expect "shot --dom" bash "$SHOT" https://example.com --dom -o "$T/d.html"; grep -q dom "$T/d.html" && ok || bad "dom"
expect "shot --mobile" bash "$SHOT" https://example.com --mobile -o "$T/m.png"; grep -q 'window-size=390,844' "$STUB_LOG" && ok || bad "mobile size"
for u in "file:///etc/passwd" "javascript:alert(1)" "chrome://settings" "ftp://x.example" "http://a b" "https://x.example/'; id" 'https://x.example/"' "example.com" "" "http://[::1]:1/ x"; do
  refuse "shot rejects '$u'" bash "$SHOT" "$u"
done
refuse "shot rejects two URLs" bash "$SHOT" https://a.example https://b.example
refuse "shot rejects odd sizes" bash "$SHOT" https://a.example -w 12
refuse "shot rejects unknown options" bash "$SHOT" --no-sandbox https://a.example
# every key a recipe writes with dbx_env_set must survive dbx_compose_env, which silently skips anything but UPPER_CASE
badkeys="$(grep -hoE 'dbx_env_set +[A-Za-z0-9_-]+ +[A-Za-z0-9_]+' "$ROOT"/recipes/*.sh "$ROOT"/examples/recipes.d/*.sh | awk '$3 !~ /^[A-Z_][A-Z0-9_]*$/ {print $3}')"
[ -z "$badkeys" ] && ok || bad "recipes use env keys that would be skipped: $badkeys"
XSHOT="$ROOT/bin/xshot"
refuse "xshot needs a command" bash "$XSHOT"
refuse "xshot rejects a bad size" bash "$XSHOT" -s 12x -- true
if ! command -v Xvfb >/dev/null; then refuse "xshot without Xvfb explains itself" bash "$XSHOT" -- true; has "gui" "mentions the gui recipe"; fi

echo "passed $pass, failed $fail"
[ "$fail" = 0 ]
