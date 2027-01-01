#!/bin/bash
# Usage, in the project root: frontend_licenses.sh DIR
# Check the licenses of the npm packages of the frontend in DIR: a pinned osv-scanner reads DIR/pnpm-lock.yaml, else
# DIR/package-lock.json, and asks deps.dev for each package's license, and frontend_licenses.py judge judges its report
# against [frontend.licenses] of devkit.toml. With neither lockfile nothing is checked, which is said, and accepted
# entries fail. Runs no Maven and never sees NVD_API_KEY.
# Exit 0: nothing fails; 1: the project has to act (a package or an entry that fails, a [frontend.licenses] that the
# table check refuses, DIR no directory this user can enter); 2: the check was not made (a download, the scanner, an id
# in allowed that SPDX does not know, or the judgement failed). Any other status of a step is 2, never a pass.
#
# The scanner is the pinned one of scripts/lib/get_osv_scanner.sh, sourced once the traps are set, so that its
# failure is 2. What deps.dev says has no pin and is trusted as far as TLS goes; it gets the names and versions of the
# packages. The scanner reads a copy of the lockfile, named bare, in a private directory (it splits the value of -L at a
# colon and a comma, which DIR may hold), with an empty config of devkit's own, so that an osv-scanner.toml in the
# project has no say: accepting is devkit.toml's [[frontend.licenses.accepted]].
set -eEuo pipefail

result=
tmp=
trap 'exit 2' ERR
# A step that dies without its own status (an unset variable exits 1) leaves $result empty: that is 2, never a finding.
trap '[[ -z $tmp ]] || rm -rf -- "$tmp"; [[ -n $result ]] || exit 2' EXIT

die() { # die STATUS MESSAGE
  echo "ERROR: make audit (frontend licenses): $2" >&2
  result=$1
  exit "$1"
}

(($# == 1)) || die 2 "usage: frontend_licenses.sh DIR"
[[ -d $1 && -x $1 ]] ||
  die 1 "FRONTEND_DIR names no directory this user can enter. To fix: set it in the Makefile to the frontend's directory, or let the user enter that."
# Nothing here needs the key, and no step may pass it on.
unset NVD_API_KEY
judge=$DEVKIT/scripts/java/frontend_licenses.py
# An invalid [frontend.licenses] (1, which the judge has said) is refused before anything is downloaded.
valid=0
allowed=$(python3 -I "$judge" allowlist) || valid=$?
((valid == 0)) || {
  result=$((valid == 1 ? 1 : 2))
  exit "$result"
}

lock=pnpm-lock.yaml
# A symlink to nothing is there: the copy below fails on it.
[[ -e $1/$lock || -L $1/$lock ]] || lock=package-lock.json
if [[ ! -e $1/$lock && ! -L $1/$lock ]]; then
  none=0
  python3 -I "$judge" no-lockfile "$1" || none=$?
  result=$((none <= 1 ? none : 2))
  exit "$result"
fi

# shellcheck source=SCRIPTDIR/../lib/get_osv_scanner.sh
. "$DEVKIT/scripts/lib/get_osv_scanner.sh"

tmp=$(mktemp -d) # private (0700): the lockfile's copy, the config and the report
cp -- "$1/$lock" "$tmp/$lock"
: >"$tmp/empty.toml"
# Any status of the scanner goes to the judge, which accepts 0 and 1 (its results) only.
scan=0
(cd "$tmp" && python3 -I "$judge" scan "$scanner" scan source --licenses="$allowed" \
  --x-disable-plugins vulnmatch/osvdev --format json --all-packages --config empty.toml --output-file report.json -L "$lock") || scan=$?
judged=0
python3 -I "$judge" judge "$1/$lock" "$scan" "$tmp/report.json" || judged=$?
case $judged in 0 | 1) result=$judged ;; *) result=2 ;; esac
exit "$result"
