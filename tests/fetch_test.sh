#!/usr/bin/env bash
# Tests for fetch_sealed_file in scripts/lib/fetch.sh (fetch_sealed's cases are
# pinned_maven_test.sh's): a stub curl copies a fixture file or fails per URL. No
# network. Prints PASS/FAIL per case.
set -euo pipefail

uncache() { chmod -R u+w "$@" 2>/dev/null || :; rm -rf "$@"; } # the places are read-only, directories too
root=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=SCRIPTDIR/../scripts/lib/fetch.sh
. "$root/scripts/lib/fetch.sh"
work=$(mktemp -d)
trap 'uncache "$work"' EXIT
printf '#!/bin/sh\necho fake tool\n' >"$work/asset"
good=$(sha256_of "$work/asset") bad=$(printf '3%.0s' {1..64})
place=$work/tools/osv
a=https://a.example/tool b=https://b.example/tool

mkdir "$work/bin"
# shellcheck disable=SC2016 # the body expands when the stub runs
printf '#!/bin/sh\n[ "$1" != --help ] || exit 0\necho "$*" >>"$LOG"\nfor url; do :; done\nfor p in $FAKE_CURL_FAIL; do [ "$url" = "$p" ] && exit 22; done\nwhile [ $# -gt 0 ]; do [ "$1" = -o ] && cp "$FAKE_ASSET" "$2"; shift; done\n' >"$work/bin/curl"
chmod +x "$work/bin/curl"
export PATH=$work/bin:$PATH LOG=$work/log FAKE_ASSET=$work/asset FAKE_CURL_FAIL=

fetch() { # fetch URLS HASH [NAME]: sets rc, err
  : >"$LOG"
  rc=0
  fetch_sealed_file tool "$1" "$2" "$place" "${3-osv-scanner}" 2>"$work/err" >"$work/out" || rc=$?
  err=$(<"$work/err")
}
fails=0
t() { # t NAME COMMAND...: report whether COMMAND succeeds
  local name=$1
  shift
  if "$@"; then echo "PASS $name"; else
    echo "FAIL $name (rc=$rc, err: $err, log: $(<"$LOG"))"
    fails=$((fails + 1))
  fi
}
untouched() { ! compgen -G "$work/tools/*" >/dev/null && ! compgen -G "$work/tools/.tmp.*" >/dev/null; }
prints_nothing() { local s; s=$("$@") && [[ -z $s ]]; } # the command must succeed and print nothing
one_error() { [[ $rc == 1 && $err == *"ERROR: tool: "*"$1"* && $(grep -c '^ERROR' <<<"$err") == 1 ]]; }

case_good() {
  fetch "$a" "$good"
  [[ $rc == 0 && -z $err && ! -s $work/out && -x $place/osv-scanner ]] && cmp -s "$place/osv-scanner" "$work/asset" &&
    [[ $(compgen -G "$place/*" | wc -l) == 1 && ! -e $place/.download ]] && prints_nothing find "$place" ! -type l -perm -u+w &&
    ! compgen -G "$work/tools/.tmp.*" >/dev/null
}
case_mismatch() {
  fetch "$a $b" "$bad"
  one_error "sha256 mismatch for $a" && [[ $err == *"nothing was placed"* && $(wc -l <"$LOG") == 1 ]] && untouched
}
case_download_fails() {
  FAKE_CURL_FAIL=$a fetch "$a" "$good"
  one_error "cannot download $a" && untouched
}
case_second_url() {
  FAKE_CURL_FAIL=$a fetch "$a $b" "$good"
  [[ $rc == 0 && $err == *"tool: cannot download $a; trying $b"* && $err != *ERROR* && $(tail -1 "$LOG") == *" $b" ]] &&
    cmp -s "$place/osv-scanner" "$work/asset" && [[ -x $place/osv-scanner ]]
}
case_existing() { # an existing directory wins, as in fetch_sealed, and no stage is left
  mkdir -p "$place" && echo old >"$place/marker"
  fetch "$a" "$good"
  [[ $rc == 0 && -z $err && $(<"$place/marker") == old && ! -e $place/osv-scanner ]] &&
    ! compgen -G "$work/tools/.tmp.*" >/dev/null
}
case_bad_name() {
  local n
  for n in ../x a/b .. . "" .hidden/x; do
    fetch "$a" "$good" "$n"
    one_error "not a plain file name" && [[ ! -s $LOG ]] && untouched || return 1
  done
}

for c in good mismatch download_fails second_url existing bad_name; do
  uncache "$work/tools"
  t "$c" "case_$c"
done
((fails == 0))
