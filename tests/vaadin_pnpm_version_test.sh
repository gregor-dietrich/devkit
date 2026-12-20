#!/usr/bin/env bash
# Tests for tests/vaadin_pnpm_version.py's own failures, which need neither javap nor the network: it reads
# PACKAGE before the jar, so the POM, checksums and repository are never reached. The jar cases are
# tests/vaadin_node_version_test.sh's. Prints PASS/FAIL per case.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
check=$root/tests/vaadin_pnpm_version.py
work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT
fails=0 package=$work/package.json

# expect LABEL WANT-STATUS WANT-TEXT [ARG...]: run the check on the case's package.json (or ARG...)
expect() {
  local out rc=0 label=$1 want=$2 text=$3
  shift 3
  (($#)) || set -- "$root/java/vaadin/pom.xml" "$root/java/checksums/checksums.sha256" "$work/repo" "$package"
  out=$(python3 -I -X pycache_prefix="$work/pycache" "$check" "$@" 2>&1) || rc=$?
  if [[ $rc == "$want" && $out == *"$text"* && $out != *Traceback* ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label (exit $rc): $out"
    fails=$((fails + 1))
  fi
}

rm -f -- "$package"
expect "a missing package.json fails naming it" 1 "cannot read $package"

echo 'not json' >"$package"
expect "a package.json that is not JSON fails naming it" 1 "cannot read $package as JSON"

echo '{"devkit": {}}' >"$package"
expect "a package.json without devkit.vaadinPnpm fails naming the key" 1 "has no devkit.vaadinPnpm string"

echo '{"devkit": {"vaadinPnpm": 11}}' >"$package"
expect "a devkit.vaadinPnpm that is not a string fails naming the key" 1 "has no devkit.vaadinPnpm string"

echo '[]' >"$package"
expect "a package.json that is not an object fails naming the key" 1 "has no devkit.vaadinPnpm string"

expect "wrong arity exits 2" 2 "Usage:" "$root/java/vaadin/pom.xml" "$package"

[[ $fails == 0 ]]
