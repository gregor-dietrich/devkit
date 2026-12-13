#!/usr/bin/env bash
# Tests for tests/jboss_sinks_current.py's failures, which need neither javap nor the network: per
# case, a copy of java/checksums/checksums.sha256 with a minimal edit, a temp local repository and the
# committed sink file. Prints PASS/FAIL per case.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
check=$root/tests/jboss_sinks_current.py
sinks=$root/java/config/findsecbugs-crlf-jboss-logging.txt
work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT
fails=0 repo=$work/repo
logging=$(grep -o 'org/jboss/logging/jboss-logging/[^ ]*\.jar' "$root/java/checksums/checksums.sha256")

drop() { # drop REGEX: the case's checksums without the lines REGEX matches
  grep -v -E "$1" "$work/sums" >"$work/sums.new" && mv "$work/sums.new" "$work/sums"
}
# reset: the real checksums and an empty repository
reset() {
  cp "$root/java/checksums/checksums.sha256" "$work/sums"
  rm -rf -- "${repo:?}"
  mkdir -p "$repo"
}
# expect LABEL WANT-STATUS WANT-TEXT [ARG...]: run the check on the case's files (or ARG...)
expect() {
  local out rc=0 label=$1 want=$2 text=$3
  shift 3
  (($#)) || set -- "$work/sums" "$repo" "$sinks"
  out=$(python3 -I "$check" "$@" 2>&1) || rc=$?
  if [[ $rc == "$want" && $out == *"$text"* && $out != *Traceback* ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label (exit $rc): $out"
    fails=$((fails + 1))
  fi
}

reset
expect "a missing sink file fails naming it" 1 "$work/none.txt is missing" "$work/sums" "$repo" "$work/none.txt"

for artifact in jboss-logging quarkus-core; do
  reset
  drop "/$artifact-[^/]*\.jar$"
  expect "a listing without a $artifact jar fails with exactly one" 1 "exactly one $artifact jar, found: none"
done

reset
printf '%064d  org/jboss/logging/jboss-logging/0.0.1/jboss-logging-0.0.1.jar\n' 0 >>"$work/sums"
expect "two jboss-logging jars fail naming both" 1 "jboss-logging-0.0.1.jar, $logging"

reset
printf '%064d  io/quarkus/quarkus-core/0.0.1/quarkus-core-0.0.1.jar\n' 0 >>"$work/sums"
expect "two quarkus-core jars fail with exactly one" 1 "exactly one quarkus-core jar"

reset
mkdir -p "$repo/${logging%/*}"
echo not-the-jar >"$repo/$logging"
expect "a jar whose bytes differ from the listed hash fails naming SHA-256" 1 "SHA-256"

reset
expect "an empty repository fails naming the missing jar" 1 "$repo/$logging is missing from the local repository"

reset
printf 'garbage\n' >>"$work/sums"
expect "a malformed checksums line fails naming its line number" 1 "line $(($(wc -l <"$work/sums"))) is not"

reset
expect "wrong arity exits 2" 2 "Usage:" "$work/sums" "$repo"

[[ $fails == 0 ]]
