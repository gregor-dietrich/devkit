#!/bin/bash

# Sourced by scripts that install a pinned release tarball or file into the tools cache.

# Relative to this file, not $DEVKIT: maven_checksums.sh and the tests run it without DEVKIT.
# shellcheck source=SCRIPTDIR/sha256.sh
. "$(dirname "${BASH_SOURCE[0]}")/sha256.sh"
# shellcheck source=SCRIPTDIR/sealed_dir.sh
. "$(dirname "${BASH_SOURCE[0]}")/sealed_dir.sh"

# fetch_sealed LABEL URLS SHA256 DIR [MEMBER...]: download the first of URLS (one or more https URLs
# separated by spaces) that serves into a stage beside DIR, which is absolute and must not exist yet;
# unpack only MEMBER... from it, and only when its sha256 is SHA256 (a mismatch is final: no further
# URL is tried); seal the stage and move it to DIR (sealed_place). A URL that fails while another
# follows gets, after curl's own message, one devkit line on stderr (no ERROR), and the call goes on
# to the next URL. Prints nothing else on success; else one devkit line "ERROR: LABEL: ..." on
# stderr, after whatever the failing tool printed itself, and returns 1. A download over 100 MiB
# (`cap` below), or over a lower file-size limit the caller set, fails like any failed download. A
# subshell, so its traps stay its own.
fetch_sealed() {
  _fetch_sealed tar "$@"
}

# fetch_sealed_file LABEL URLS SHA256 DIR NAME: as fetch_sealed, for a release published as a bare
# file: the download is placed as DIR/NAME, executable, only when its sha256 is SHA256, and DIR is
# sealed. The file is never under NAME, nor executable, before its hash matched. NAME is a plain
# file name.
fetch_sealed_file() {
  _fetch_sealed file "$@"
}

# _fetch_sealed KIND LABEL URLS SHA256 DIR ARG...: what fetch_sealed (KIND tar, ARG... the members)
# and fetch_sealed_file (KIND file, ARG the name) share.
_fetch_sealed() {
  (
    kind=$1 label=$2 pin=$4 place=$5
    read -ra urls <<<"$3"
    shift 5
    fail() {
      echo "ERROR: $label: $*" >&2
      exit 1
    }
    # No `set -e` here: the caller's `||` would switch it off anyway.
    if [[ $kind == file ]]; then
      [[ $# == 1 && $1 =~ ^[A-Za-z0-9_][A-Za-z0-9._-]*$ ]] || fail "not a plain file name: ${1-}"
      asset=.download
    else
      asset=asset.tar.gz
    fi
    mkdir -p "${place%/*}" || fail "cannot create ${place%/*}"
    tmp=$(mktemp -d "${place%/*}/.tmp.XXXXXX") || fail "cannot create a stage beside $place"
    trap 'sealed_remove "$tmp"' EXIT
    trap 'exit 1' HUP INT TERM
    # The size cap, in MiB, holds twice: --max-filesize refuses a source that states its size before
    # any byte, and a file-size limit on curl alone (the inner subshell) stops one that states none
    # at the same byte: curl before 8.4 ignores --max-filesize for it, curl 8.4 and later stop it
    # themselves. curl exits 63 where --max-filesize trips, and 23 with its own message where the
    # limit does (curl before 8.4, or a caller's lower limit). The subshell leaves POSIX mode, where
    # `ulimit -f` counts 512-byte blocks, and ignores SIGXFSZ, so curl gets EFBIG and exits 23
    # instead of being killed; the ignored signal survives the exec. A soft limit below the cap is
    # kept; an unreadable one is replaced by the cap; a failing `ulimit` fails that URL. The limit
    # applies to every regular file curl writes, so where curl's stderr is a regular file already
    # past the cap its own message is lost; devkit's lines, written outside the inner subshell, are
    # not. tar and sealed_place run outside it, uncapped. The hash still decides what is kept.
    # An over-cap source costs up to 100 MiB of traffic per URL attempt (one attempt per earlier
    # URL, four on the last with --retry-all-errors), while the disk holds at most one 100 MiB file.
    cap=100
    # --retry: a fresh CI job downloads every tool, so a transient failure is retried rather than
    # failing the job: with curl 7.71 or later every failure (--retry-all-errors: a dropped
    # connection too, and with -f a 404, which only delays the error), before it a timeout, a
    # refused connect or what that curl counts as a transient HTTP error. Only the last URL is
    # retried: an earlier URL's retry is the next URL. No retry is decided once 300 s have passed
    # since the first attempt (--retry-max-time); curl's pause before a retry and the retried
    # attempt's own --max-time 300 come on top. Each one rewrites the file whose sha256 is checked
    # below.
    retry=--retry-connrefused
    [[ $(curl --help all 2> /dev/null) != *--retry-all-errors* ]] || retry=--retry-all-errors
    last=$((${#urls[@]} - 1))
    for i in "${!urls[@]}"; do
      url=${urls[i]}
      rm -f "$tmp/$asset"
      (
        set +o posix
        trap '' XFSZ
        limit=$(ulimit -S -f)
        if [[ ! $limit =~ ^[0-9]+$ ]] || ((limit >= cap * 1024)); then
          ulimit -S -f $((cap * 1024)) || exit 1
        fi
        exec curl -fsSL --globoff --proto '=https' --tlsv1.2 --connect-timeout 10 --max-time 300 \
          --max-filesize "${cap}M" --retry $((i == last ? 3 : 0)) "$retry" --retry-max-time 300 \
          -o "$tmp/$asset" "$url"
      ) && break
      ((i < last)) || fail "cannot download $url"
      echo "$label: cannot download $url; trying ${urls[i + 1]}" >&2
    done
    got=$(sha256_of "$tmp/$asset") || fail "cannot hash the download of $url"
    if [[ $kind == file ]]; then
      [[ $got == "$pin" ]] ||
        fail "sha256 mismatch for $url: got $got, devkit pins $pin; nothing was placed"
      chmod 755 "$tmp/$asset" || fail "cannot make the download of $url executable"
      mv "$tmp/$asset" "$tmp/$1" || fail "cannot place the download of $url"
    else
      [[ $got == "$pin" ]] ||
        fail "sha256 mismatch for $url: got $got, devkit pins $pin; nothing was unpacked"
      tar -xzf "$tmp/$asset" -C "$tmp" "$@" || fail "cannot unpack $url"
      rm "$tmp/$asset" || fail "cannot remove the download of $url"
    fi
    # Read-only, directories too, like the devkit checkout.
    sealed_place "$tmp" "$place" || fail "cannot move the downloaded ${*:-archive} into $place"
  )
}
