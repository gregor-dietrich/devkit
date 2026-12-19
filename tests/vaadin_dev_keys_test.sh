#!/usr/bin/env bash
# Tests for tests/vaadin_dev_keys.py's failures, which need neither javap nor the network: per case, a copy
# of java/vaadin/pom.xml and of java/checksums/checksums.sha256 with a minimal edit, and a temp local
# repository. Prints PASS/FAIL per case.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
check=$root/tests/vaadin_dev_keys.py
work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT
fails=0 repo=$work/repo
flow=$(grep -o 'com/vaadin/flow-server/[^ ]*/flow-server-[^/ ]*\.jar' "$root/java/checksums/checksums.sha256")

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
  out=$(python3 -I -B "$check" "$@" 2>&1) || rc=$?
  if [[ $rc == "$want" && $out == *"$text"* && $out != *Traceback* ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label (exit $rc): $out"
    fails=$((fails + 1))
  fi
}

reset
edit 's|<\(/\{0,1\}\)systemProperties>|<\1noSystemProperties>|'
expect "a POM without systemProperties fails naming them" 1 "sets no systemProperties"

reset
edit 's|<artifactId>quarkus-maven-plugin<|<artifactId>quarkus-maven-plugin-renamed<|'
expect "a POM without quarkus-maven-plugin fails naming the count" 1 "0 quarkus-maven-plugin declarations"

reset
edit '/<systemProperties>/,/<\/systemProperties>/{/<vaadin\.node\.version>/d;/<vaadin\.require\.home\.node>/d;/<vaadin\.pnpm\.enable>/d;/<vaadin\.react\.enable>/d;}'
expect "a POM whose keys are all vaadin.build.* fails instead of passing" 1 "sets no key outside vaadin.build."

reset
expect "an extra key not under vaadin. fails naming it" 1 "the key devmode.usageStatistics.enabled is not under vaadin." \
  "$work/pom.xml" "$work/sums" "$repo" devmode.usageStatistics.enabled

reset
edit 's|vaadin\.require\.home\.node>|require.home.node>|g'
expect "a key not under vaadin. fails naming it" 1 "sets the system property require.home.node, which is not under vaadin."

reset
grep -v 'com/vaadin/flow-server/' "$work/sums" >"$work/sums.new" && mv "$work/sums.new" "$work/sums"
expect "no flow-server line in the checksums fails with exactly one" 1 "exactly one flow-server jar, found: none"

reset
printf '%064d  com/vaadin/flow-server/0.0.1/flow-server-0.0.1.jar\n' 0 >>"$work/sums"
expect "two flow-server jars fail with exactly one" 1 "exactly one flow-server jar"

reset
expect "an empty repository fails naming the missing jar" 1 "$repo/$flow is missing from the local repository"

reset
mkdir -p "$repo/${flow%/*}"
echo not-the-jar >"$repo/$flow"
expect "a jar whose bytes differ from the listed hash fails naming SHA-256" 1 "SHA-256"

reset
expect "wrong arity exits 2" 2 "Usage:" "$work/pom.xml" "$work/sums"

[[ $fails == 0 ]]
