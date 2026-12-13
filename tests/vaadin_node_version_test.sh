#!/usr/bin/env bash
# Tests for tests/vaadin_node_version.py's failures, which need neither javap nor the network:
# per case, a copy of java/vaadin/pom.xml and of java/checksums/checksums.sha256 with a minimal
# edit, and a temp local repository. Prints PASS/FAIL per case.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
check=$root/tests/vaadin_node_version.py
work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT
fails=0 repo=$work/repo
flow=$(grep -o 'com/vaadin/flow-build-tools/[^ ]*-shaded\.jar' "$root/java/checksums/checksums.sha256")

edit() { # edit SED: the case's POM run through SED (no sed -i: BSD sed reads its argument differently)
  sed "$1" "$work/pom.xml" >"$work/pom.new" && mv "$work/pom.new" "$work/pom.xml"
}
# reset: the real POM and checksums, and an empty repository
reset() {
  cp "$root/java/vaadin/pom.xml" "$work/pom.xml"
  cp "$root/java/checksums/checksums.sha256" "$work/sums"
  rm -rf -- "${repo:?}"
  mkdir -p "$repo"
}
# expect LABEL WANT-STATUS WANT-TEXT [ARG...]: run the check on the case's files (or ARG...)
expect() {
  local out rc=0 label=$1 want=$2 text=$3
  shift 3
  (($#)) || set -- "$work/pom.xml" "$work/sums" "$repo"
  out=$(python3 -I "$check" "$@" 2>&1) || rc=$?
  if [[ $rc == "$want" && $out == *"$text"* && $out != *Traceback* ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label (exit $rc): $out"
    fails=$((fails + 1))
  fi
}

reset
edit 's|<vaadin.version>[^<]*<|<vaadin.version>0.0.0<|'
expect "a Vaadin version the checksums do not cover fails naming make maven-checksums" 1 "run make maven-checksums"

reset
printf '%064d  com/vaadin/flow-build-tools/0.0.1/flow-build-tools-0.0.1-shaded.jar\n' 0 >>"$work/sums"
expect "two flow-build-tools shaded jars fail with exactly one" 1 "exactly one"

reset
edit 's|<vaadin.node.version>[^<]*</vaadin.node.version>||'
expect "a POM without vaadin.node.version fails naming the property" 1 "sets no vaadin.node.version property"

reset
mkdir -p "$repo/${flow%/*}"
echo not-the-jar >"$repo/$flow"
expect "a jar whose bytes differ from the listed hash fails naming SHA-256" 1 "SHA-256"

reset
expect "an empty repository fails naming the missing jar" 1 "$repo/$flow is missing from the local repository"

reset
printf 'garbage\n' >>"$work/sums"
expect "a malformed checksums line fails naming its line number" 1 "line $(($(wc -l <"$work/sums"))) is not"

reset
expect "wrong arity exits 2" 2 "Usage:" "$work/pom.xml" "$work/sums"

[[ $fails == 0 ]]
