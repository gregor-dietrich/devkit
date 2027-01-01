#!/usr/bin/env bash
# Hermetic tests for devkitw: a temp HOME and cache, a local bare repo with
# signed annotated tags whose commits carry the devkitw under test, and a temp
# project pinned to them over file://. The tags are signed with a test key, so
# the project runs a copy of devkitw that trusts it; the shipped one does not.
# Prints PASS/FAIL per case. Needs git 2.34 or later (SSH signing) and
# ssh-keygen (OpenSSH 8.1 or later).
set -euo pipefail

wrapper=$(cd "$(dirname "$0")/.." && pwd)/devkitw
work=$(mktemp -d)
prints_nothing() { local s; s=$("$@") && [[ -z $s ]]; } # the command must succeed and print nothing
prints_something() { local s; s=$("$@") && [[ -n $s ]]; } # the command must succeed and print something
uncache() { chmod -R u+w "$@" 2>/dev/null || :; rm -rf "$@"; } # sealed trees
trap 'uncache "$work"' EXIT
# shellcheck disable=SC2046 # word splitting is intended
unset $(git rev-parse --local-env-vars) GIT_SSH_COMMAND GIT_SSH SSH_AUTH_SOCK http_proxy all_proxy ALL_PROXY GIT_TEMPLATE_DIR
export HOME=$work/home XDG_CACHE_HOME=$work/cache GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL=$work/gitconfig # never the caller's, nor XDG's
git config --file "$work/gitconfig" maintenance.auto false # no automatic gc or maintenance (zombies under a PID 1 that does not reap)
git config --file "$work/gitconfig" gc.auto 0
export GIT_ATTR_NOSYSTEM=1 XDG_CONFIG_HOME=$work/xdg-config
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
mkdir -p "$HOME" "$work/proj" "$work/empty"
proj=$work/proj cache=$XDG_CACHE_HOME/devkit
nowhere=file://$work/missing.git bare=$work/devkit.git

# shellcheck source=SCRIPTDIR/swap_signers.sh
. "${wrapper%/*}/tests/swap_signers.sh"

# A test key signs the served tags; another key signs one the wrapper refuses.
ssh-keygen -q -t ed25519 -N '' -C '' -f "$work/key"
ssh-keygen -q -t ed25519 -N '' -C '' -f "$work/otherkey"
git config --global gpg.format ssh
git config --global user.signingKey "$work/key"

# The served devkit: v0.0.1 and v0.0.1-rc1 -> c1, v0.0.2 -> c2, all signed, all
# carrying devkitw and on main; v0.0.3 -> c3 on a side branch only. c2 has more
# tags the wrapper must refuse: v0.0.4 lightweight, v0.0.5 unsigned, v0.0.6
# signed by the other key, v0.0.7 a signed tag of v0.0.2's tag, and v0.0.9
# v0.0.2's own tag object under another name. v0.0.8 at c2 is signed, but its
# message mimics headers and a signature: the wrapper must still take it.
# v0.0.10 is a signed tag of a blob.
# $notag serves no v0.0.2 and $nomain no main (each only a ref ending in the
# name), and $sidemain's main is the side branch.
# big is for the case that limits a file's size: 200 KiB that pack to almost nothing.
git init -q -b main "$work/src"
cp "$wrapper" "$work/src/devkitw"
head -c 204800 /dev/zero | tr '\0' x >"$work/src/big"
git -C "$work/src" add devkitw big
git -C "$work/src" commit -q -m one
git -C "$work/src" tag -a -s v0.0.1 -m v0.0.1
git -C "$work/src" tag -a -s v0.0.1-rc1 -m v0.0.1-rc1
c1=$(git -C "$work/src" rev-parse HEAD)
git -C "$work/src" commit -q --allow-empty -m two
git -C "$work/src" tag -a -s v0.0.2 -m v0.0.2
c2=$(git -C "$work/src" rev-parse HEAD)
git -C "$work/src" tag v0.0.4
git -C "$work/src" -c tag.gpgSign=false tag -a v0.0.5 -m v0.0.5
git -C "$work/src" -c user.signingKey="$work/otherkey" tag -a -s v0.0.6 -m v0.0.6
git -C "$work/src" -c advice.nestedTag=false tag -a -s v0.0.7 -m v0.0.7 v0.0.2
printf '%s\n' v0.0.8 '' "tag v9.9.9" "object $c1" '-----BEGIN SSH SIGNATURE-----' \
  >"$work/mimic"
git -C "$work/src" tag -a -s --cleanup=verbatim -F "$work/mimic" v0.0.8
git -C "$work/src" tag -a -s v0.0.10 -m v0.0.10 "$(git -C "$work/src" hash-object -w --stdin <<<blob)"
git -C "$work/src" update-ref refs/tags/v0.0.9 "$(git -C "$work/src" rev-parse v0.0.2)"
git -C "$work/src" switch -q -c side
git -C "$work/src" commit -q --allow-empty -m three
git -C "$work/src" tag -a -s v0.0.3 -m v0.0.3
c3=$(git -C "$work/src" rev-parse HEAD)
git -C "$work/src" switch -q main
git clone -q --bare "$work/src" "$bare"
notag=$work/notag.git sidemain=$work/sidemain.git nomain=$work/nomain.git
git clone -q --bare "$work/src" "$notag"
git -C "$notag" tag -d v0.0.2 >/dev/null
git -C "$notag" update-ref refs/heads/x/refs/tags/v0.0.2 "$c2"
git clone -q --bare "$work/src" "$nomain"
git -C "$nomain" update-ref -d refs/heads/main
git -C "$nomain" update-ref refs/heads/x/refs/heads/main "$c2"
git clone -q --bare "$work/src" "$sidemain"
git -C "$sidemain" update-ref refs/heads/main "$c3"
swap_signers "$wrapper" "$proj/devkitw" "$work/key.pub"
chmod +x "$proj/devkitw"

fake() { # fake DIR NAME BODY: an sh script $work/DIR/NAME; see run_with
  mkdir -p "$work/$1"
  printf '#!/bin/sh\n%s\n' "$3" >"$work/$1/$2"
  chmod +x "$work/$1/$2"
}
# Each fake runs with its own dir first on PATH; ${PATH#*:} drops it again.
# shellcheck disable=SC2016 # the bodies expand $0, $1, $@ when they run
{
  fake nogit git ': >"${0%/*}/called"; exit 97'
  # A concurrent run wins the race to the cache dir, or to the link.
  fake racy mv 'PATH=${PATH#*:}; cp -R "$1" "$2"; exec mv "$@"'
  fake older mv 'PATH=${PATH#*:}; cp -R "$1" "$2"; chmod -R u+w "$2"; exec mv "$@"'
  fake nomv mv 'echo "mv: noise" >&2; exit 1'
  fake relink mv 'PATH=${PATH#*:}; t=$(readlink "$2"); rm -f "$3"; ln -sn "$t" "$3"; exec mv "$@"'
  # mv stand-ins for the link's swap, each recording its arguments and the link
  # it finds. gnumv: takes -fT, as GNU and busybox do. bsdmv: takes -fh alone.
  # plainmv: takes neither. helpmv: as uutils' would if -fT failed, -h is --help.
  # Without -f a real one may ask at a terminal.
  swapmv() {
    fake "$1" mv 'echo "$1 $(readlink "$3")" >>"${0%/*}/args"
[ "$1" = "'"$2"'" ] || { echo "mv: illegal option"; echo "mv: illegal option" >&2; exit 64; }
PATH=${PATH#*:}; rm -f "$3"; l=$(readlink "$2"); rm -f "$2"; exec ln -s "$l" "$3"'
  }
  swapmv gnumv -fT
  swapmv bsdmv -fh
  swapmv plainmv none
  fake noln ln 'echo "ln: no" >&2; exit 1'
  fake nolnswap ln '[ "$1" != -sfn ] || { echo "ln: no" >&2; exit 1; }; PATH=${PATH#*:}; exec ln "$@"'
  cp "$work/nomv/mv" "$work/nolnswap/mv"
  fake helpmv mv 'echo "$1 $(readlink "$3")" >>"${0%/*}/args"; echo "Usage: mv"; [ "$1" = -fh ]'
  fake norm rm 'case " $* " in *" .devkit."*) echo "rm: no" >&2; exit 1 ;; esac; PATH=${PATH#*:}; exec rm "$@"'
  fake killmv mv 'kill -TERM "$PPID"; exit 1'
  fake noisy git 'PATH=${PATH#*:}; case " $* " in *" init "*) echo leak ;; esac
exec git "$@"'
  # Each fails at one step that writes the cache: mutemktemp and nocheckout in silence, nomark by a directory where
  # the marker goes, the others with a message (nomkdir's on two lines, with an ESC and a DEL).
  fake nomkdir mkdir 'printf "mkdir: \033no\177\n  space\n" >&2; exit 1'
  fake nomktemp mktemp 'echo "mktemp: no space" >&2; exit 1'
  fake mutemktemp mktemp 'exit 5'
  fake noinit git 'PATH=${PATH#*:}; case " $* " in *" init "*) echo "git: no space" >&2; exit 1 ;; esac
exec git "$@"'
  fake nocheckout git 'PATH=${PATH#*:}; case " $* " in *" checkout "*) exit 7 ;; esac
exec git "$@"'
  fake nomark git 'PATH=${PATH#*:}; git "$@" || exit
case " $* " in *" checkout "*) while [ "$1" != -C ]; do shift; done; mkdir "$2/.devkit-commit" ;; esac'
  fake norepo rm 'case $* in *"/.git") echo "rm: no space" >&2; exit 1 ;; esac; PATH=${PATH#*:}; exec rm "$@"'
  fake noseal chmod '[ "$2" != a-w ] || { echo "chmod: no" >&2; exit 1; }; PATH=${PATH#*:}; exec chmod "$@"'
  # longcheckout: fails with 3007 bytes, 1000 times U+20AC and an end, so that a cut to 2000 falls into a character.
  fake longcheckout git 'PATH=${PATH#*:}; case " $* " in *" checkout "*) i=0
while [ $i -lt 1000 ]; do printf "\342\202\254"; i=$((i+1)); done >&2; echo "the end" >&2; exit 1 ;; esac
exec git "$@"'
  # warnmktemp: works, but warns, as every program does under an LD_PRELOAD that names no library.
  fake warnmktemp mktemp 'echo "ld.so: cannot be preloaded" >&2; PATH=${PATH#*:}; exec mktemp "$@"'
  fake hooks post-checkout 'echo leak; touch "${0%/*}/ran"'
  fake ssh ssh 'echo "$*" >"${0%/*}/args"; exit 255'
  fake myssh myssh 'echo "$*" >"${0%/*}/args"; exit 255'
  fake sshrefused ssh 'echo "ssh: connect to host example.invalid port 22: Connection refused" >&2
exit 255'
  # failfetch NAME BODY: a git whose fetch from $bare runs BODY, then exits 128;
  # the rest is real git.
  failfetch() {
    fake "$1" git 'PATH=${PATH#*:}; case " $* " in *" fetch "*"file://'"$bare"'"*)
'"$2"'
exit 128 ;; esac
exec git "$@"'
  }
  failfetch escfetch "printf '\\033[31mfatal: early EOF\\033[0m\\nfatal: stub transient\\n' >&2"
  # A literal \n, \0033[2J and \c, then CR, DEL, NUL, the UTF-8 encoded C1
  # U+009B, U+0080 and U+009F, and U+00A0 and an e-acute, which stay.
  failfetch hostile "printf 'a\\\\nb \\\\0033[2J \\\\ctail\\r\\177\\000\\302\\233x\\302\\200y\\302\\237z\\302\\240\\303\\251 end\\n' >&2"
  # A bare 0x9B, the UTF-8 encoded U+009B, and a 0x9B that ends a valid U+209B:
  # an 8-bit terminal takes each for CSI. U+20AC, U+4E01 and U+1F600 go whole,
  # though only one byte of each is in 0x80-0x9F, and so does an invalid lead
  # 0xF8 before a 0x9B; the e-acutes around a U+009B stay.
  failfetch c1fetch "printf 'remote: a\\2332Jb \\302\\233c \\033[31md\\n\\342\\202\\2332J \\342\\202\\254e \\344\\270\\201f \\303\\251\\302\\233\\303\\251 \\360\\237\\230\\200g \\370\\233h\\n' >&2"
  failfetch longfetch "i=0; while [ \$i -lt 500 ]; do printf 'abcdefghi '; i=\$((i+1)); done >&2
printf 'ENDWORD\\n' >&2"
  fake silentfetch git 'PATH=${PATH#*:}; case " $* " in *" fetch "*) exit 3 ;; esac
exec git "$@"'
  fake askpass askpass 'touch "${0%/*}/called"'
  fake noisykeygen ssh-keygen 'echo "Could not verify signature."; echo noise
echo noise >&2; exit 255'
  fake oldkeygen ssh-keygen 'echo "unknown option -- Y" >&2; exit 1'
  fake nopasswd ssh-keygen 'echo "No user exists for uid 12345" >&2; exit 255'
  # timeout(1) stand-ins, each recording its arguments. stalled: GNU-like, and
  # stops a fetch from $bare after git wrote a line.
  fake stalled timeout 'echo "$*" >>"${0%/*}/args"
case " $* " in *" fetch "*"file://'"$bare"'"*) echo "remote: partial" >&2; exit 124 ;; esac
[ "$1" != --foreground ] || shift
shift; exec "$@"'
  # plaintimeout: busybox-like, refusing an option on both streams.
  fake plaintimeout timeout 'case $1 in -*) echo "timeout: unrecognized option"; echo "timeout: usage" >&2; exit 1 ;; esac
echo "$*" >>"${0%/*}/args"; shift; exec "$@"'
  # termed: busybox-like, and every fetch dies of SIGTERM, as a stopped one does.
  fake termed timeout 'case $1 in -*) exit 1 ;; esac
case " $* " in *" fetch "*) kill -TERM $$ ;; esac
shift; exec "$@"'
  # notimeout: one that fails every call, on both streams.
  fake notimeout timeout 'echo "$*" >>"${0%/*}/args"; echo "timeout: not found"; echo "timeout: not found" >&2; exit 127'
  # no124: no working timeout, and a git whose fetch exits 124 on its own.
  fake no124 git 'PATH=${PATH#*:}; case " $* " in *" fetch "*) exit 124 ;; esac
exec git "$@"'
  cp "$work/notimeout/timeout" "$work/no124/"
  # leftover: GNU-like. The url's stopped fetch leaves a process that writes to
  # its stderr once the mirror's fetch runs, which waits for it; every
  # ls-remote is stopped. Each wait gives up after 10 seconds.
  fake leftover timeout '[ "$1" != --foreground ] || shift
shift; d=${0%/*}
await() { n=0; until [ -e "$d/$1" ] || [ $n = 200 ]; do sleep 0.05; n=$((n+1)); done; }
case " $* " in
*" fetch "*stalls.git*) (await mirror; i=0
  while [ $i -lt 40 ]; do printf "URL-TEXT " >&2; i=$((i+1)); done; : >"$d/written") &
  exit 124 ;;
*" ls-remote "*) exit 124 ;;
*" fetch "*) : >"$d/mirror"; await written; echo "mirror says no" >&2; exit 128 ;;
esac
exec "$@"'
  # gitfirst: only a git, so every timeout comes later on PATH than git does.
  fake gitfirst git 'PATH=${PATH#*:}; exec git "$@"'
  fake latetimeout timeout 'echo "$*" >>"${0%/*}/args"; [ "$1" != --foreground ] || shift
shift; exec "$@"'
  # noexec: a timeout that cannot be run, which busybox sh finds all the same.
  mkdir -p "$work/noexec"
  : >"$work/noexec/timeout"
}
# A PATH of only what the wrapper runs before it fetches: no ssh-keygen.
mkdir -p "$work/nokeygen"
for tool in sed grep head cat readlink ln; do
  ln -sf "$(command -v "$tool")" "$work/nokeygen/$tool"
done
cp "$work/nogit/git" "$work/nokeygen/git"

pin() { # pin URL MIRROR VERSION COMMIT (an empty MIRROR is omitted)
  local mirror=${2:+"mirror= \"$2\""}
  cat >"$proj/devkit.toml" <<EOF
[other]
version = "v9.9.9"

# devkit pin
[devkit]
url   =   "$1"
$mirror
# commit = "0000000000000000000000000000000000000000"
version="$3"
commit = "$4"  # the commit the tag resolves to

[frontend.min-pins]
mirror = "file://$bare"
EOF
}

cwd=$proj
run() { # sets rc, out, err
  rc=0
  out=$(cd "$cwd" && "${runner:-$proj/devkitw}" "$@" 2>"$work/err") || rc=$?
  err=$(<"$work/err")
}
run_on() { # run_on PATH ARGS...: run with PATH alone
  local path=$PATH
  # shellcheck disable=SC2123 # the point: a PATH of our own
  PATH=$1
  shift
  run "$@"
  PATH=$path
}
run_with() { # run_with DIR ARGS...: run with DIR first on PATH
  local path=$PATH
  PATH=$1:$PATH
  shift
  run "$@"
  PATH=$path
}
fails=0
t() { # t NAME COMMAND...: report whether COMMAND succeeds
  local name=$1
  shift
  if "$@"; then
    echo "PASS $name"
  else
    echo "FAIL $name (rc=$rc, stdout: $out, stderr: $err)"
    fails=$((fails + 1))
  fi
}
linked() { [ "$(readlink "$proj/.devkit")" = "$cache/$1" ]; }
ok_at() { [ "$rc" = 0 ] && [ "$out" = "$cache/$1" ] && linked "$1"; }
one_line_error() { # non-zero, one stderr line, prefixed
  [[ $rc != 0 && $err == "devkitw: "* && $err != *$'\n'* ]]
}
no_temp_left() { ! compgen -G "$cache/.tmp.*" >/dev/null; }
read_only() { prints_nothing find "$cache/$1" ! -type l -perm -u+w; } # files and dirs; root-safe

case_miss() {
  pin "file://$bare" "" v0.0.1 "$c1"
  run path
  ok_at "$c1" && [ -z "$err" ] && cmp -s "$out/devkitw" "$wrapper" &&
    [ "$(<"$out/.devkit-commit")" = "$c1 v0.0.1" ] && [ ! -e "$out/.git" ] &&
    no_temp_left && read_only "$c1"
}
case_hit_offline() {
  pin "$nowhere" "$nowhere" v0.0.1 "$c1"
  run_on "$work/nokeygen" # no git, and no ssh-keygen to check for
  ok_at "$c1" && [ ! -e "$work/nokeygen/called" ]
}
case_wrong_commit() {
  pin "file://$bare" "" v0.0.1 "$c2"
  run path
  one_line_error && [[ $rc == 1 && $err == *"tag v0.0.1 is $c1, not the pinned $c2" ]] &&
    [ ! -e "$cache/$c2" ] && no_temp_left
}
case_off_main() { # the tag resolves to the pin, but the commit is not on main
  pin "file://$bare" "" v0.0.3 "$c3"
  run path
  one_line_error && [[ $err == *"not on devkit's main"* ]] &&
    [ ! -e "$cache/$c3" ] && no_temp_left || return 1
  pin "file://$bare" "file://$sidemain" v0.0.3 "$c3" # where c3 is on main
  run path
  one_line_error && [[ $err == *"not on devkit's main"* ]] &&
    [ ! -e "$cache/$c3" ] && no_temp_left
}
refused() { # refused VERSION COMMIT TEXT: the pinned tag fails, caching nothing
  pin "file://$bare" "" "$1" "$2"
  run path
  one_line_error && [[ $err == *"$3"* ]] && [ ! -e "$cache/$2" ] && no_temp_left
}
case_lightweight() { refused v0.0.4 "$c2" "is not an annotated tag"; }
case_unsigned() { refused v0.0.5 "$c2" "not signed by devkit's release key"; }
case_other_key() { refused v0.0.6 "$c2" "not signed by devkit's release key"; }
case_renamed() { # v0.0.2's tag object, served as v0.0.9
  refused v0.0.9 "$c2" "a tag of another name, commit or tag"
}
case_tag_of_tag() { refused v0.0.7 "$c2" "a tag of another name, commit or tag"; }
case_shipped_key() { # the shipped wrapper trusts the release key, not the test key
  local runner=$wrapper
  refused v0.0.2 "$c2" "not signed by devkit's release key"
}
case_keygen_fails() { # its output stays out of the message
  pin "file://$bare" "" v0.0.2 "$c2"
  run_with "$work/noisykeygen" path
  one_line_error && [[ $err == *"not signed by devkit's release key"* &&
    $err != *noise* ]] && [ ! -e "$cache/$c2" ] && no_temp_left
}
case_no_keygen() { # the wrapper checks before it fetches
  pin "file://$bare" "" v0.0.2 "$c2"
  run_on "$work/nokeygen" path
  one_line_error && [[ $err == *"needs ssh-keygen"* ]] &&
    [ ! -e "$work/nokeygen/called" ] && [ ! -e "$cache/$c2" ] && no_temp_left
}
case_old_keygen() { # one without -Y is named as such, not as a bad tag
  pin "file://$bare" "" v0.0.2 "$c2"
  run_with "$work/oldkeygen" path
  one_line_error && [[ $err == *"needs OpenSSH 8.1 or later"* &&
    $err != *"not signed"* ]] && [ ! -e "$cache/$c2" ] && no_temp_left
}
case_mimic() { # message lines like headers or a signature do not confuse it
  pin "file://$bare" "" v0.0.8 "$c2"
  run path
  ok_at "$c2" && [ -z "$err" ] && uncache "${cache:?}/$c2"
}
case_keygen_faults() { # a fault is named as such, not as a bad tag
  pin "file://$bare" "" v0.0.2 "$c2"
  run_with "$work/nopasswd" path
  one_line_error && [[ $err == *"No user exists for uid 12345"* &&
    $err != *"not signed"* ]] && [ ! -e "$cache/$c2" ] && no_temp_left
}
case_mirror() {
  uncache "${cache:?}/$c1"
  pin "$nowhere" "file://$bare" v0.0.1 "$c1"
  run path
  ok_at "$c1" && [ -z "$err" ] && [ -f "$cache/$c1/.devkit-commit" ]
}
case_url_lacks_tag() { # reachable, so the mirror is not asked
  uncache "${cache:?}/$c2"
  pin "file://$notag" "file://$bare" v0.0.2 "$c2"
  run path
  one_line_error && [[ $err == *"file://$notag serves no tag v0.0.2, or no main: "*"refs/tags/v0.0.2"* ]] &&
    [ ! -e "$cache/$c2" ] && no_temp_left
}
case_unreachable() {
  uncache "${cache:?}/$c1"
  pin "$nowhere" "$nowhere" v0.0.1 "$c1"
  run path
  one_line_error && [[ $err == *"$nowhere: "*"; $nowhere: "* ]] &&
    [ ! -e "$cache/$c1" ] && no_temp_left
}
case_trailing_mirror() { # pin() puts a reachable mirror in a later table
  uncache "${cache:?}/$c1"
  pin "$nowhere" "" v0.0.1 "$c1"
  run path
  one_line_error && [ ! -e "$cache/$c1" ] && no_temp_left
}
case_mirror_refused() { # git's reason for the mirror is in the line
  uncache "${cache:?}/$c2"
  local m=ssh://example.invalid/devkit.git
  pin "$nowhere" "$m" v0.0.2 "$c2"
  run_with "$work/sshrefused" path
  one_line_error && [[ $err == "devkitw: cannot fetch tag"* &&
    $err == *"$nowhere: "*"; $m: ssh: connect to host"* ]] &&
    [ ! -e "$cache/$c2" ] && no_temp_left
}
case_fetch_fails() { # reachable url, failed fetch: not "serves no tag", no mirror
  uncache "${cache:?}/$c2"
  pin "file://$bare" "file://$sidemain" v0.0.2 "$c2" # the mirror would serve it
  run_with "$work/escfetch" path
  one_line_error && [[ $err == *"fetch from file://$bare failed: [31mfatal: early EOF"* &&
    $err == *"stub transient" && $err != *"serves no tag"* &&
    $err != *$'\033'* ]] && [ ! -e "$cache/$c2" ] && no_temp_left
}
case_silent_fetch() { # git writes nothing: the exit status stands in
  uncache "${cache:?}/$c2"
  pin "$nowhere" "$nowhere" v0.0.2 "$c2"
  run_with "$work/silentfetch" path
  one_line_error && [[ $err == *"$nowhere: git fetch exited 3; $nowhere: git fetch exited 3" ]] &&
    [ ! -e "$cache/$c2" ] && no_temp_left
}
case_no_main() { # the tag is served, main is not: the missing ref, not a failure
  uncache "${cache:?}/$c2"
  pin "file://$nomain" "file://$bare" v0.0.2 "$c2"
  run path
  one_line_error && [[ $err == *"file://$nomain serves no tag v0.0.2, or no main: "* ]] &&
    [ ! -e "$cache/$c2" ] && no_temp_left
}
case_hostile_text() { # backslash escapes and control bytes stay inert, on one line
  local -x LC_ALL=C.UTF-8 # the wrapper's own filter must not depend on it
  uncache "${cache:?}/$c2"
  pin "file://$bare" "" v0.0.2 "$c2"
  run_with "$work/hostile" path
  one_line_error && [[ $err == *'a\nb \0033[2J \ctail x y z'$'\302\240\303\251'' end' &&
    $err != *$'\033'* && $err != *$'\r'* && $err != *$'\177'* ]] &&
    [ "$(tr -d '\000' <"$work/err" | wc -c)" = "$(wc -c <"$work/err")" ] && # no NUL
    [ ! -e "$cache/$c2" ] && no_temp_left
}
case_long_text() { # only the end of a long message is kept
  uncache "${cache:?}/$c2"
  pin "file://$bare" "" v0.0.2 "$c2"
  run_with "$work/longfetch" path
  local m=${err#*failed: } # 2000 bytes, less the trimmed ends
  one_line_error && [[ ${#m} -le 2000 && ${#m} -ge 1990 && $m == *ENDWORD ]] &&
    [ ! -e "$cache/$c2" ] && no_temp_left
}
case_tag_of_blob() { # fetched fine, but not a tag of a commit: not the url's fault
  uncache "${cache:?}/$c2"
  pin "$nowhere" "file://$bare" v0.0.10 "$c2"
  run path
  one_line_error && [[ $err == *"tag v0.0.10 from file://$bare is not a tag of a commit" &&
    $err != *"cannot fetch"* && $err != *"$nowhere"* ]] &&
    [ ! -e "$cache/$c2" ] && no_temp_left
}
case_mirror_wrong_commit() { # the pin binds the mirror's tag as it binds url's
  uncache "${cache:?}/$c1" "${cache:?}/$c2"
  pin "$nowhere" "file://$bare" v0.0.1 "$c2" # annotated and signed, of c1
  run path
  one_line_error && [[ $rc == 1 && $err == *"tag v0.0.1 is $c1, not the pinned $c2" ]] &&
    [ ! -e "$cache/$c2" ] && no_temp_left || return 1
  pin "$nowhere" "file://$bare" v0.0.4 "$c1" # lightweight, on c2
  run path
  one_line_error && [[ $rc == 1 && $err == *"tag v0.0.4 is $c2, not the pinned $c1" ]] &&
    [ ! -e "$cache/$c1" ] && no_temp_left
}
case_c1_bytes() { # each byte 0x80-0x9F goes, with the character it is in
  local -x LC_ALL=C.UTF-8 # the wrapper's own filter must not depend on it
  uncache "${cache:?}/$c2"
  pin "file://$bare" "" v0.0.2 "$c2"
  run_with "$work/c1fetch" path
  one_line_error &&
    [[ $err == "devkitw: fetch from file://$bare failed: remote: a 2Jb c [31md 2J e f "$'\303\251 \303\251'" g h" ]] &&
    [ ! -e "$cache/$c2" ] && no_temp_left
}
case_repoint() {
  pin "file://$bare" "" v0.0.2 "$c2"
  run path
  ok_at "$c2"
}
case_not_a_link() { # and leaves the directory alone
  rm "$proj/.devkit"
  mkdir "$proj/.devkit"
  touch "$proj/.devkit/mine"
  run path
  one_line_error && [ -f "$proj/.devkit/mine" ]
  local ok=$?
  rm -rf "$proj/.devkit"
  return "$ok"
}
case_no_toml() {
  cwd=$work/empty
  run path
  cwd=$proj
  one_line_error
}
case_bad_commit() { # rejected before any git call
  local ok=0
  pin "file://$bare" "" v0.0.2 "$(tr a-f A-F <<<"$c2")"
  run_with "$work/nogit" path
  one_line_error || ok=1
  pin "file://$bare" "" v0.0.2 "${c2:1}"
  run_with "$work/nogit" path
  one_line_error && [ ! -e "$work/nogit/called" ] || ok=1
  pin "file://$bare" "" v0.0.2 "$c2" # the cases after it pin v0.0.2, pass or fail
  return "$ok"
}
case_remote_chars() { # url or mirror outside printable ASCII: refused before any git call, the value not shown
  local c ok=0
  for c in $'\033[31m' $'\177' $'\t' $'\233' $'\302\233' $'\303\237'; do
    pin "file://$bare$c" "" v0.0.2 "$c2"
    run_with "$work/nogit" path
    if ! one_line_error || [[ $err != "devkitw: devkit.toml: url and mirror may hold printable ASCII characters only" ]]; then
      printf 'accepted in url: %q\n' "$c"
      ok=1
    fi
    pin "file://$bare" "file://$bare$c" v0.0.2 "$c2"
    LC_ALL=C.UTF-8 run_with "$work/nogit" path # where a byte that is no character ends sed's match
    if ! one_line_error || [[ $err != "devkitw: devkit.toml: url and mirror may hold printable ASCII characters only" ]]; then
      printf 'accepted in mirror: %q\n' "$c"
      ok=1
    fi
  done
  [ ! -e "$work/nogit/called" ] || ok=1
  rm -f "$work/nogit/called"
  pin "file://$bare" "" v0.0.2 "$c2" # the cases after it pin v0.0.2, pass or fail
  return "$ok"
}
case_version_form() { # rejected before any git call; TAG_RE decides alike
  local v ok=0 TAG_RE TAG_SHAPE
  # shellcheck source=SCRIPTDIR/../scripts/lib/release_tag.sh
  . "${wrapper%/*}/scripts/lib/release_tag.sh"
  for v in 'v*' 'v0.0.2:refs/heads/x' v0.0 v0.0.2.1 v00.0.2 v0.0.2b v0.0.2-rc \
    v0.0.2-rc01 V0.0.2 ' v0.0.2' 'v0.0.2 ' v0x0x2 refs/tags/v0.0.2 -v0.0.2; do
    pin "file://$bare" "" "$v" "$c2"
    run_with "$work/nogit" path
    if ! one_line_error || [[ $err != *"version must be a release tag"* || $v =~ $TAG_RE ]]; then
      echo "accepted: $v"
      ok=1
    fi
  done
  for v in 0.0.2 v10.20.30 v0.0.2-rc1 v0.0.2rc0 0.0.2-rc10; do # c2 is cached as v0.0.2
    pin "file://$bare" "" "$v" "$c2"
    run_with "$work/nogit" path
    if ! one_line_error || [[ $err != *"version $v does not match"* || ! $v =~ $TAG_RE ]]; then
      echo "refused: $v"
      ok=1
    fi
  done
  [ ! -e "$work/nogit/called" ] || ok=1
  rm -f "$work/nogit/called"
  pin "file://$bare" "" v0.0.2 "$c2" # the cases after it pin v0.0.2, pass or fail
  return "$ok"
}
case_unknown_arg() {
  run frobnicate
  [ "$rc" = 2 ] && [[ $err == "devkitw: "* ]]
}
case_hook_env() { # a pre-commit hook exports the caller's repository
  uncache "${cache:?}/$c2"
  export GIT_DIR=$work/caller.git GIT_INDEX_FILE=$work/caller-index
  run path
  unset GIT_DIR GIT_INDEX_FILE
  ok_at "$c2" && [ ! -e "$work/caller.git" ] && [ ! -e "$work/caller-index" ]
}
case_race() { # another run moved its copy into place just before our mv
  uncache "${cache:?}/$c2"
  run_with "$work/racy" path
  ok_at "$c2" && no_temp_left && ! compgen -G "$cache/$c2/.tmp.*" >/dev/null
}
case_race_older() { # an older devkitw's writable copy won: ours is discarded
  uncache "${cache:?}/$c2"
  run_with "$work/older" path
  ok_at "$c2" && no_temp_left && ! compgen -G "$cache/$c2/.tmp.*" >/dev/null &&
    prints_something find "$cache/$c2" ! -type l -perm -u+w # something writable, and find succeeded
}
case_move_fails() {
  uncache "${cache:?}/$c2"
  run_with "$work/nomv" path
  one_line_error && [[ $err == *"$cache/$c2"* && $err != *noise* ]] &&
    [ ! -e "$cache/$c2" ] && no_temp_left
}
case_cache_fails() { # each step that writes the cache: one line naming it and the step's own reason, nothing left
  local step want ok=0
  uncache "${cache:?}/$c2"
  for step in "nomkdir mkdir: no space" "nomktemp mktemp: no space" "mutemktemp exited 5" "noinit git: no space" \
    "nocheckout exited 7" "nomark *$cache/.tmp.*/.devkit-commit*" "norepo rm: no space" "noseal chmod: no"; do
    want=${step#* }
    run_with "$work/${step%% *}" path
    # shellcheck disable=SC2053 # $want is a pattern
    { one_line_error && [[ -z $out && $err == "devkitw: cannot write the cache $cache: "$want ]] &&
      [ ! -e "$cache/$c2" ] && no_temp_left; } || { echo "$step: $err" && ok=1; }
  done
  return "$ok"
}
case_cache_long() { # only the end of a long reason is kept, from a whole character on
  local end
  end=$(printf '\342\202\254%.0s' {1..664})"the end" # 1999 bytes
  uncache "${cache:?}/$c2"
  run_with "$work/longcheckout" path
  [ "$err" = "devkitw: cannot write the cache $cache: $end" ] && [ "$rc" != 0 ]
}
case_cache_partial() { # the real git, and one file it cannot write (on a disk that stays full, its index fails too)
  local runner=$work/limited
  uncache "${cache:?}/$c2"
  # With SIGXFSZ ignored, the write fails instead of killing git.
  printf '#!/usr/bin/env bash\ntrap "" XFSZ; ulimit -S -f 100; exec ./devkitw "$@"\n' >"$runner"
  chmod +x "$runner"
  run path
  one_line_error && [[ -z $out && $err == "devkitw: cannot write the cache $cache: "*big* ]] &&
    [ ! -e "$cache/$c2" ] && no_temp_left
}
case_cache_warning() { # a warning from a mktemp that works is not taken for the directory's name
  uncache "${cache:?}/$c2"
  run_with "$work/warnmktemp" path
  ok_at "$c2" && [ -z "$err" ] && no_temp_left
}
cannot_write() { # cannot_write DIR: a run whose cache is in DIR says so, with a reason
  XDG_CACHE_HOME=$1 run path
  one_line_error && [[ -z $out && $err == "devkitw: cannot write the cache $1/devkit: "?* ]]
}
case_cache_no_dir() {
  touch "$work/plainfile"
  cannot_write "$work/plainfile"
}
case_cache_unwritable() { # first where the cache goes, then the cache itself
  mkdir "$work/readonly"
  chmod a-w "$work/readonly"
  cannot_write "$work/readonly" || return 1
  chmod u+w "$work/readonly"
  mkdir "$work/readonly/devkit"
  chmod a-w "$work/readonly/devkit"
  cannot_write "$work/readonly"
}
case_incomplete() {
  uncache "${cache:?}/$c2"
  mkdir "$cache/$c2"
  run path
  one_line_error && rmdir "$cache/$c2"
}
no_link_left() { ! compgen -G "$proj/.devkit.*" >/dev/null; }
swapped_with() { # swapped_with DIR ARGS...: the mv calls DIR's stand-in recorded
  local dir=$work/$1 want
  shift
  want=$(for a; do echo "$a $work/stale"; done) # the old link is there at each call
  rm -f "$dir/args"
  over_stale "$dir" && [ "$(cat "$dir/args" 2>/dev/null)" = "$want" ]
}
over_stale() { # over_stale DIR: the swap, DIR first on PATH, over a link to a directory
  mkdir -p "$work/stale"
  ln -sfn "$work/stale" "$proj/.devkit"
  run_with "$1" path
  ok_at "$c2" && [ -z "$err" ] && no_link_left && prints_nothing ls -A "$work/stale"
  local ok=$?
  rm -rf "$work/stale"
  return "$ok"
}
case_swap_gnu() { swapped_with gnumv -fT; }
case_swap_bsd() { swapped_with bsdmv -fT -fh; }
case_swap_plain() { swapped_with plainmv -fT -fh; }
case_swap_help() { swapped_with helpmv -fT -fh; }
case_swap_fails() { # neither mv nor ln swaps the link, or ln makes none: one line each, not ln's own
  ln -sfn "$work/stale" "$proj/.devkit"
  local ok=0
  run_with "$work/nolnswap" path
  one_line_error && [[ $err == "devkitw: cannot replace the .devkit link in $proj" ]] && no_link_left || ok=1
  run_with "$work/noln" path
  one_line_error && [[ $err == "devkitw: cannot create the .devkit link in $proj" ]] && no_link_left || ok=1
  return "$ok"
}
case_swap_host() { over_stale "$work/empty"; } # no stand-in there
case_swap_planted() { # a directory of the project's at a name made from our pid
  rm "$proj/.devkit"
  local runner=$work/planted ok
  # $$ is the inner shell's pid, which exec keeps
  printf '#!/bin/sh\nmkdir ".devkit.$$"; exec ./devkitw path\n' >"$runner"
  chmod +x "$runner"
  run
  ok_at "$c2" && [ -z "$err" ] && rmdir "$proj"/.devkit.* && no_link_left
  ok=$?
  rm -rf "$proj/.devkit" "$proj"/.devkit.*
  return "$ok"
}
case_swap_leftover() { # an rm that fails changes neither the exit status nor the output
  ln -sfn "$work/stale" "$proj/.devkit"
  run_with "$work/norm" path
  ok_at "$c2" && [ -z "$err" ] && ! no_link_left
  local ok=$?
  rm -rf "$proj"/.devkit.*
  return "$ok"
}
case_swap_unwritable() { # in one line
  ln -sfn "$work/stale" "$proj/.devkit"
  chmod a-w "$proj"
  run path
  chmod u+w "$proj"
  one_line_error && [[ $err == *"cannot create the .devkit link in "* ]] && [ -z "$out" ]
}
case_swap_interrupted() { # a signal between the link and its rename
  ln -sfn "$work/stale" "$proj/.devkit"
  run_with "$work/killmv" path
  [ "$rc" != 0 ] && [ -z "$out" ] && [ "$(readlink "$proj/.devkit")" = "$work/stale" ] && no_link_left
}
case_relink_race() { # another run relinks .devkit just before our mv
  ln -sfn "$work/stale" "$proj/.devkit"
  run_with "$work/relink" path
  ok_at "$c2" && [ ! -L "$cache/$c2/$c2" ] && [ ! -L "$cache/$c2/link" ] && no_link_left
}
case_git_quiet() { # a global post-checkout hook, and git writing to stdout
  uncache "${cache:?}/$c2"
  git config --global core.hooksPath "$work/hooks"
  run_with "$work/noisy" path
  git config --global --unset core.hooksPath
  ok_at "$c2" && [ ! -e "$work/hooks/ran" ]
}
case_no_maintenance() { # git's default, on in the global config: no maintenance child starts
  uncache "${cache:?}/$c2"
  rm -f "$work/maintenance-on" "$work/trace2"
  git config --file "$work/maintenance-on" maintenance.auto true
  pin "file://$bare" "" v0.0.2 "$c2"
  # Its own global config, so $work/gitconfig keeps maintenance off for the
  # rest. trace2 logs each child git starts, so also one that would detach.
  GIT_CONFIG_GLOBAL=$work/maintenance-on GIT_TRACE2_EVENT=$work/trace2 run path
  ok_at "$c2" && grep -q '"name":"fetch"' "$work/trace2" &&
    ! grep -q '"maintenance","run"' "$work/trace2"
}
case_ssh_batch() {
  uncache "${cache:?}/$c2"
  pin "ssh://example.invalid/devkit.git" "file://$bare" v0.0.2 "$c2"
  run_with "$work/ssh" path
  ok_at "$c2" && [ -z "$err" ] && grep -q 'BatchMode=yes' "$work/ssh/args" &&
    grep -qw 'ServerAliveInterval=10' "$work/ssh/args" &&
    grep -qw 'ServerAliveCountMax=2' "$work/ssh/args"
}
case_ssh_own() { # the user's ssh command runs as git picks it, without the default
  uncache "${cache:?}/$c2"
  local how ok=0 m=$work/myssh/myssh
  pin "ssh://example.invalid/devkit.git" "" v0.0.2 "$c2"
  for how in GIT_SSH_COMMAND GIT_SSH core.sshCommand empty; do
    rm -f "$work/myssh/args" "$work/ssh/args"
    case $how in
      *.*) # an empty variable does not hide the configured command
        git config --global "$how" "$m"
        GIT_SSH_COMMAND='' GIT_SSH='' run_with "$work/ssh" path
        git config --global --unset "$how"
        ;;
      empty) GIT_SSH_COMMAND='' GIT_SSH=$m run_with "$work/ssh" path ;;
      *) declare -x "$how=$m" && run_with "$work/ssh" path && unset "$how" ;;
    esac
    if ! one_line_error || [ -e "$work/ssh/args" ] ||
      [[ $(cat "$work/myssh/args" 2>&1) != example.invalid* ]]; then
      echo "not used: $how"
      ok=1
    fi
  done
  return "$ok"
}
case_ssh_not_own() { # empty settings, and the project's own .git/config, are none
  uncache "${cache:?}/$c2"
  rm -f "$work/myssh/args" "$work/ssh/args"
  pin "ssh://example.invalid/devkit.git" "" v0.0.2 "$c2"
  git init -q "$proj"
  git -C "$proj" config core.sshCommand "$work/myssh/myssh"
  local own ok=0
  for own in '' "$work/myssh/myssh"; do # git would not reach GIT_SSH past an empty setting
    rm -f "$work/ssh/args"
    git config --global core.sshCommand ''
    GIT_SSH_COMMAND='' GIT_SSH=$own run_with "$work/ssh" path
    git config --global --unset core.sshCommand
    one_line_error && grep -q 'BatchMode=yes' "$work/ssh/args" || ok=1
  done
  rm -f "$work/ssh/args" # and with nothing else set
  run_with "$work/ssh" path
  rm -rf "$proj/.git"
  grep -q 'BatchMode=yes' "$work/ssh/args" && [ ! -e "$work/myssh/args" ] && return "$ok"
}
case_askpass() { # a url that answers 401, and an askpass from every source
  uncache "${cache:?}/$c2"
  coproc python3 -I -c 'import http.server as h, sys
class H(h.BaseHTTPRequestHandler):
    def do_GET(self):
        open(sys.argv[1], "w").close()
        self.send_response(401)
        self.end_headers()
    def log_message(self, *a): pass
s = h.HTTPServer(("127.0.0.1", 0), H)
print(s.server_port, flush=True)
s.serve_forever()' "$work/hit"
  # bash unsets COPROC once it reaps a dead server; set -u would then abort
  local pid=$COPROC_PID fd=${COPROC[0]} port
  read -r port <&"$fd" || return 1
  pin "http://127.0.0.1:$port/devkit.git" "" v0.0.2 "$c2"
  git config --global core.askPass "$work/askpass/askpass"
  GIT_ASKPASS=$work/askpass/askpass SSH_ASKPASS=$work/askpass/askpass run path
  git config --global --unset core.askPass
  kill "$pid"
  one_line_error && [ -e "$work/hit" ] && [ ! -e "$work/askpass/called" ] &&
    no_temp_left
}
probes=$'--foreground 300 git --version\n300 git --version' # what a miss tries
case_fetch_timeout() { # the stop leads the reason, before what git wrote; no mirror
  uncache "${cache:?}/$c2"
  rm -f "$work/stalled/args"
  pin "file://$bare" "file://$sidemain" v0.0.2 "$c2" # the mirror would serve it
  run_with "$work/stalled" path
  one_line_error &&
    [[ $err == "devkitw: fetch from file://$bare failed: timed out after 300 seconds: remote: partial" ]] &&
    grep -q '^--foreground 300 git .* fetch ' "$work/stalled/args" &&
    grep -q '^--foreground 300 git .* ls-remote ' "$work/stalled/args" &&
    [ ! -e "$cache/$c2" ] && no_temp_left
}
case_timeout_plain() { # every git runs under it; the option's usage error stays unseen
  uncache "${cache:?}/$c2"
  rm -f "$work/plaintimeout/args"
  pin "file://$bare" "" v0.0.2 "$c2"
  run_with "$work/plaintimeout" path
  local sub
  ok_at "$c2" && [ -z "$err" ] && ! grep -qv '^300 ' "$work/plaintimeout/args" &&
    for sub in init fetch cat-file rev-parse merge-base checkout; do
      grep -q "^300 git .* $sub " "$work/plaintimeout/args" || return 1
    done
}
case_no_timeout() { # both probes fail, unseen: git runs without it
  uncache "${cache:?}/$c2"
  rm -f "$work/notimeout/args"
  pin "file://$bare" "" v0.0.2 "$c2"
  run_with "$work/notimeout" path
  ok_at "$c2" && [ -z "$err" ] &&
    [[ $(cat "$work/notimeout/args" 2>/dev/null) == "$probes" ]]
}
case_fetch_termed() { # 143 is any SIGTERM: the line does not claim a timeout
  uncache "${cache:?}/$c2"
  pin "file://$bare" "" v0.0.2 "$c2"
  run_with "$work/termed" path
  one_line_error && [[ $err == "devkitw: fetch from file://$bare failed: "* &&
    $err != *"timed out"* ]] && [ ! -e "$cache/$c2" ] && no_temp_left
}
case_own_124() { # a timeout(1) beside git is probed; without one, a 124 is git's own
  uncache "${cache:?}/$c2"
  rm -f "$work/no124/args"
  pin "file://$bare" "" v0.0.2 "$c2"
  run_with "$work/no124" path
  one_line_error &&
    [[ $err == "devkitw: fetch from file://$bare failed: git fetch exited 124" ]] &&
    [[ $(cat "$work/no124/args" 2>/dev/null) == "$probes" ]] &&
    [ ! -e "$cache/$c2" ] && no_temp_left
}
case_leftover() { # the url's leftover writes while the mirror's fetch runs
  uncache "${cache:?}/$c2"
  rm -f "$work/leftover/mirror" "$work/leftover/written"
  local u=file://$work/stalls.git
  pin "$u" "$nowhere" v0.0.2 "$c2"
  run_with "$work/leftover" path
  one_line_error &&
    [[ $err == *"$u: timed out after 300 seconds; $nowhere: mirror says no" ]] &&
    [ ! -e "$cache/$c2" ] && no_temp_left
}
case_late_timeout() { # a timeout(1) after git's directory on PATH is never run
  uncache "${cache:?}/$c2"
  rm -f "$work/latetimeout/args"
  pin "file://$bare" "" v0.0.2 "$c2"
  run_with "$work/gitfirst:$work/latetimeout" path
  ok_at "$c2" && [ -z "$err" ] && [ ! -e "$work/latetimeout/args" ]
}
case_noexec_timeout() { # nor behind one before git that cannot be run
  uncache "${cache:?}/$c2"
  rm -f "$work/latetimeout/args"
  pin "file://$bare" "" v0.0.2 "$c2"
  run_with "$work/noexec:$work/gitfirst:$work/latetimeout" path
  ok_at "$c2" && [ -z "$err" ] && [ ! -e "$work/latetimeout/args" ]
}
case_version_mismatch() { # c1 is cached as v0.0.1; v0.0.1-rc1 tags it too
  pin "file://$bare" "" v0.0.1 "$c1"
  run path
  pin "file://$bare" "" v0.0.1-rc1 "$c1"
  run_with "$work/nogit" path
  one_line_error && [[ $err == *"does not match"*"remove $cache/$c1"* ]] &&
    [ ! -e "$work/nogit/called" ] || return 1
  local cmd=${err#*\(}
  sh -c "${cmd%%)*}"
  run path
  ok_at "$c1" && [ "$(<"$cache/$c1/.devkit-commit")" = "$c1 v0.0.1-rc1" ]
}

t "1 miss fetches, prints the path, marks, links, makes read-only" case_miss
t "2 hit needs no remote and no git" case_hit_offline
t "3 wrong commit fails and caches nothing" case_wrong_commit
t "3b a commit off main fails, the mirror's main notwithstanding" \
  case_off_main
t "3c a lightweight tag fails" case_lightweight
t "3d an unsigned annotated tag fails" case_unsigned
t "3e a tag signed by another key fails" case_other_key
t "3f a signed tag served under another name fails" case_renamed
t "3g a signed tag of a tag fails" case_tag_of_tag
t "3h the shipped wrapper refuses a tag the test key signed" case_shipped_key
t "3i a failing ssh-keygen fails in one line, its output suppressed" \
  case_keygen_fails
t "3j no ssh-keygen fails in one line, before any fetch" case_no_keygen
t "3k an ssh-keygen without -Y is named, not taken for a bad tag" \
  case_old_keygen
t "3l a signed tag whose message mimics headers and a signature passes" \
  case_mimic
t "3m an ssh-keygen that faults is named, not taken for a bad tag" \
  case_keygen_faults
t "4 unreachable url falls back to the mirror" case_mirror
t "4a a reachable url without the tag fails; no mirror fallback" \
  case_url_lacks_tag
t "4b both remotes unreachable fails and caches nothing" case_unreachable
t "4c a mirror outside [devkit] is ignored" case_trailing_mirror
t "4d a refused mirror connection prints git's reason, naming both remotes" \
  case_mirror_refused
t "4e a failed fetch from a reachable url is not 'serves no tag'" \
  case_fetch_fails
t "4f a silent failed fetch names git's exit status" case_silent_fetch
t "4g a url with the tag but no main serves no main" case_no_main
t "4h backslashes and control bytes in git's message stay inert" \
  case_hostile_text
t "4i a long message keeps only its end" case_long_text
t "4j a tag of a blob is not blamed on the fetch" case_tag_of_blob
t "4k a mirror's tag of another commit fails and caches nothing" \
  case_mirror_wrong_commit
t "4l a byte 0x80-0x9F in git's message goes, bare or inside a character" \
  case_c1_bytes
t "5 new pin repoints the link" case_repoint
t "6 .devkit that is a directory fails" case_not_a_link
t "7a missing devkit.toml fails" case_no_toml
t "7b malformed commit fails" case_bad_commit
t "7b2 a url or mirror outside printable ASCII fails, its value not shown" \
  case_remote_chars
t "7c a version that is no release tag's form fails; each form passes" \
  case_version_form
t "9 unknown argument exits 2" case_unknown_arg
t "10 a git hook's GIT_DIR/GIT_INDEX_FILE are left alone" case_hook_env
t "11 a concurrent run's copy wins; ours is discarded" case_race
t "11b an older devkitw's writable copy wins; ours is discarded" \
  case_race_older
t "11c a failed move fails in one line and leaves no temp dir" \
  case_move_fails
t "11d a step that cannot write the cache fails in one line with its reason, leaving nothing" \
  case_cache_fails
t "11d2 a file git cannot write fails in one line; the partial checkout is not cached" \
  case_cache_partial
t "11d3 a warning of mktemp's does not fail the run" case_cache_warning
t "11d4 a long reason is cut to its last 2000 bytes" case_cache_long
t "11e a cache root below a file fails in one line" case_cache_no_dir
if [ "$(id -u)" = 0 ]; then
  echo "SKIP 11e2 a cache root that cannot be created or written: root writes there"
else
  t "11e2 a cache root that cannot be created or written fails in one line" \
    case_cache_unwritable
fi
t "12 a cache dir without its marker fails" case_incomplete
t "13 a concurrent relink leaves one link and nothing in the cache" \
  case_relink_race
t "13b the link is renamed over the old one, which mv still finds" case_swap_gnu
t "13c a BSD mv renames it with -h" case_swap_bsd
t "13d an mv with neither option leaves the swap to ln" case_swap_plain
t "13e a swap with this host's tools puts nothing in the old target" \
  case_swap_host
t "13f an interrupted swap keeps the old link and leaves no temporary one" \
  case_swap_interrupted
t "13g an mv that takes -h for help leaves the swap to ln" case_swap_help
t "13g2 a link that cannot be replaced or created fails in one line" \
  case_swap_fails
t "13h a directory planted at .devkit.<pid> is not taken for the link" \
  case_swap_planted
t "13i a temporary directory that cannot be removed does not fail the run" \
  case_swap_leftover
if [ "$(id -u)" = 0 ]; then
  echo "SKIP 13j a project directory that cannot be written: root writes there"
else
  t "13j a project directory that cannot be written fails in one line" \
    case_swap_unwritable
fi
t "14 neither git hooks nor git's stdout reach the path" case_git_quiet
t "14b a fetch starts no git maintenance, whatever the global config says" \
  case_no_maintenance
t "15 ssh runs in batch mode" case_ssh_batch
t "15a the user's GIT_SSH_COMMAND, GIT_SSH or core.sshCommand is used as is" \
  case_ssh_own
t "15b a rejected credential fails without asking an askpass" case_askpass
t "15c a fetch that timeout(1) stops fails in one line, naming the bound" \
  case_fetch_timeout
t "15d a timeout(1) without --foreground runs plain, around every git" \
  case_timeout_plain
t "15e without a working timeout(1) the fetch runs unbounded" case_no_timeout
t "15f a fetch that dies of SIGTERM is not called a timeout" case_fetch_termed
t "15g a 124 of git's own is not called a timeout" case_own_124
t "15h a stopped fetch's leftover stays out of the mirror's message" \
  case_leftover
t "15i a timeout(1) later on PATH than git is not run" case_late_timeout
t "15j nor one behind a timeout before git that cannot be run" \
  case_noexec_timeout
t "15k an empty core.sshCommand, or the project's own, keeps the default" \
  case_ssh_not_own
t "16 a cached commit under another version fails until refetched" \
  case_version_mismatch

[ "$fails" = 0 ] || {
  echo "$fails case(s) failed"
  exit 1
}
