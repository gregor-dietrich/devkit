#!/usr/bin/env bash
# Tests for tests/pmd_rules.py: a synthetic pmd-java jar with one category, a checksums file listing it, a
# parent POM, a ruleset and the list the check writes from them, then one minimal edit per case. Needs
# neither Maven nor the network. Prints PASS/FAIL per case.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
check=$root/tests/pmd_rules.py
work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT
fails=0 repo=$work/repo
jar=$repo/net/sourceforge/pmd/pmd-java/1.0/pmd-java-1.0.jar

# reset: a jar whose category design holds Kept, Excluded, Configured and the deprecated Old, its listing, the POM,
# a ruleset that takes the category less Excluded and Configured and references Configured, and the list
reset() {
  python3 -I - "$jar" "$work/sums" <<'PY'
import hashlib, sys, zipfile
from pathlib import Path
jar, sums = Path(sys.argv[1]), Path(sys.argv[2])
jar.parent.mkdir(parents=True, exist_ok=True)
rules = "".join(f'<rule name="{n}"/>' for n in ("Kept", "Excluded", "Configured")) + '<rule name="Old" deprecated="true"/>'
with zipfile.ZipFile(jar, "w") as z:
    z.writestr("category/java/design.xml", f'<ruleset xmlns="http://pmd.sourceforge.net/ruleset/2.0.0">{rules}</ruleset>')
sums.write_text(f"{hashlib.sha256(jar.read_bytes()).hexdigest()}  net/sourceforge/pmd/pmd-java/1.0/pmd-java-1.0.jar\n")
PY
  printf '<project xmlns="http://maven.apache.org/POM/4.0.0"><properties><pmd.version>1.0</pmd.version></properties></project>\n' \
    >"$work/pom.xml"
  cat >"$work/ruleset.xml" <<'XML'
<ruleset name="r" xmlns="http://pmd.sourceforge.net/ruleset/2.0.0">
  <description>d</description>
  <rule ref="category/java/design.xml">
    <exclude name="Excluded" />
    <exclude name="Configured" />
  </rule>
  <rule ref="category/java/design.xml/Configured"><properties /></rule>
</ruleset>
XML
  python3 -I -B "$check" --write "$work/ruleset.xml" "$work/sums" "$repo" "$work/pom.xml" "$work/list" >/dev/null
}
# expect LABEL WANT-STATUS WANT-TEXT [ARG...]: run the check on the case's files (or ARG...)
expect() {
  local out rc=0 label=$1 want=$2 text=$3
  shift 3
  (($#)) || set -- "$work/ruleset.xml" "$work/sums" "$repo" "$work/pom.xml" "$work/list"
  out=$(python3 -I -B "$check" "$@" 2>&1) || rc=$?
  if [[ $rc == "$want" && $out == *"$text"* && $out != *Traceback* ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label (exit $rc): $out"
    fails=$((fails + 1))
  fi
}
# edit SED: the case's ruleset run through SED
edit() { sed "$1" "$work/ruleset.xml" >"$work/ruleset.new" && mv "$work/ruleset.new" "$work/ruleset.xml"; }

reset
expect "a current list passes" 0 "(2 rules)"
if [[ $(<"$work/list") == $'design/Configured\ndesign/Kept' ]]; then
  echo "PASS the list holds the category's live rules less the excluded ones, and the one referenced on its own"
else
  echo "FAIL the list: $(<"$work/list")"
  fails=$((fails + 1))
fi

reset
echo design/Gone >>"$work/list"
expect "a name that left fails naming it" 1 "  - design/Gone"

reset
printf 'design/Configured\n' >"$work/list"
expect "a name that joined fails naming it" 1 "  + design/Kept"

reset
printf 'design/Kept\ndesign/Configured\n' >"$work/list"
expect "a reordered list fails" 1 "in another order"

reset
rm -- "$work/list"
expect "a missing list fails naming it" 1 "$work/list is missing"

reset
edit 's/"Excluded"/"Old"/'
expect "a deprecated exclude fails naming it" 1 "lacks or deprecates: ['category/java/design.xml/Old']"

reset
edit '/design.xml">/,/<\/rule>/d'
expect "a ruleset without a category reference fails" 1 "references no whole category"

reset
edit 's|<description>d</description>|<exclude-pattern>x</exclude-pattern>|'
expect "an element other than description and rule fails" 1 "cannot interpret"

reset
edit 's|<properties />|<priority>5</priority>|'
expect "a rule of another shape fails" 1 "cannot interpret"

reset
edit 's|design.xml/Configured"|& name="Renamed"|'
expect "a rule reference with another attribute fails" 1 "cannot interpret"

reset
edit 's|<exclude name="Excluded" />|&<priority>5</priority>|'
expect "a category reference holding more than excludes fails" 1 "cannot interpret"

reset
edit 's|design.xml">|security.xml">|'
expect "a category the jar lacks fails naming it" 1 "holds no readable category/java/security.xml"

reset
cp "$work/list" "$work/list.before"
echo tampered >>"$jar"
expect "--write over a jar whose bytes differ from the listed hash fails" 1 "SHA-256" \
  --write "$work/ruleset.xml" "$work/sums" "$repo" "$work/pom.xml" "$work/list"
if cmp -s "$work/list" "$work/list.before"; then
  echo "PASS the failed --write left the list as it was"
else
  echo "FAIL the failed --write changed the list"
  fails=$((fails + 1))
fi

reset
expect "wrong arity exits 2" 2 "Usage:" "$work/ruleset.xml"

[[ $fails == 0 ]]
