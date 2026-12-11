#!/usr/bin/env bash
# Tests for tests/gate_properties_current.py: per case, synthetic plugin jars (a crafted
# META-INF/maven/plugin.xml per gate plugin), a checksums file listing them and a snapshot the check
# writes itself, then a minimal edit. Needs neither Maven nor the network. Prints PASS/FAIL per case.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
check=$root/tests/gate_properties_current.py
work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT
fails=0 repo=$work/repo

# mkjars: a repository and a checksums file holding one synthetic jar per plugin the check names. Each
# descriptor has every goal of its plugin, each with the parameters checkA (default "1"), skippedB (not
# editable), plainC (no ${} binding), ownD (${project.basedir}), mixedE (text around its ${}) and, from EXTRA,
# more.
mkjars() {
  python3 -I - "$check" "$repo" "$work/sums" "$work/extra" <<'PY'
import hashlib, importlib.util, sys, zipfile
from pathlib import Path
spec = importlib.util.spec_from_file_location("gpc", sys.argv[1])
gpc = importlib.util.module_from_spec(spec)
sys.path.insert(0, str(Path(sys.argv[1]).parent))
spec.loader.exec_module(gpc)
repo, sums, extra = Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4])
more = extra.read_text() if extra.is_file() else ""
out = []
for artifact, (group, goals) in gpc.PLUGINS.items():
    mojos = "".join(f"""<mojo><goal>{goal}</goal>
<parameters><parameter><name>skippedB</name><editable>false</editable></parameter></parameters>
<configuration>
<checkA implementation="boolean" default-value="1">${{{artifact}.a}}</checkA>
<skippedB implementation="boolean">${{skipped.b}}</skippedB>
<plainC implementation="boolean" default-value="x">literal</plainC>
<ownD implementation="java.io.File">${{project.basedir}}</ownD>
<mixedE implementation="java.lang.String">a${{mixed.e}}</mixedE>
{more}</configuration></mojo>""" for goal in goals)
    rel = f"{group}/{artifact}/1.0/{artifact}-1.0.jar"
    jar = repo / rel
    jar.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(jar, "w") as z:
        z.writestr("META-INF/maven/plugin.xml", f"<plugin><mojos>{mojos}</mojos></plugin>")
    out.append(f"{hashlib.sha256(jar.read_bytes()).hexdigest()}  {rel}\n")
sums.write_text("".join(out))
PY
}
# reset: fresh jars and a snapshot written from them
reset() {
  rm -rf -- "${repo:?}" "$work/extra"
  mkdir -p "$repo"
  mkjars
  python3 -I "$check" --write "$work/sums" "$repo" "$work/snap" >/dev/null
}
# expect LABEL WANT-STATUS WANT-TEXT [ARG...]: run the check on the case's files (or ARG...)
expect() {
  local out rc=0 label=$1 want=$2 text=$3
  shift 3
  (($#)) || set -- "$work/sums" "$repo" "$work/snap"
  out=$(python3 -I "$check" "$@" 2>&1) || rc=$?
  if [[ $rc == "$want" && $out == *"$text"* && $out != *Traceback* ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label (exit $rc): $out"
    fails=$((fails + 1))
  fi
}

reset
expect "an equal snapshot passes" 0 "is what the descriptors"
if [[ $(grep -c . "$work/snap") == 10 && $(grep -c 'maven-pmd-plugin	maven-pmd-plugin.a	checkA	1$' "$work/snap") == 1 ]]; then
  echo "PASS the snapshot holds one deduplicated row per binding, not the skipped, literal, own and mixed ones, with the parameter name"
else
  echo "FAIL the snapshot rows: $(cat "$work/snap")"
  fails=$((fails + 1))
fi

reset
tail -n +2 "$work/snap" >"$work/snap.new" && mv "$work/snap.new" "$work/snap"
expect "a removed row fails naming it" 1 "+ jacoco-maven-plugin | jacoco-maven-plugin.a | checkA | 1"

reset
printf 'maven-pmd-plugin\textra.row\tparam\t\n' >>"$work/snap"
expect "an added row fails naming it" 1 "- maven-pmd-plugin | extra.row | param |"

reset
sed $'s/\t1$/\t2/' "$work/snap" >"$work/snap.new" && mv "$work/snap.new" "$work/snap"
expect "a re-defaulted row fails naming the new default" 1 "+ jacoco-maven-plugin | jacoco-maven-plugin.a | checkA | 1"
expect "a re-defaulted row fails naming the old default" 1 "- jacoco-maven-plugin | jacoco-maven-plugin.a | checkA | 2"

reset
# shellcheck disable=SC2016 # the ${} is descriptor text
printf '<newF implementation="boolean" default-value="true">${new.f}</newF>\n' >"$work/extra"
mkjars
expect "an added property fails naming its row" 1 "+ maven-pmd-plugin | new.f | newF | true"
expect "the failure names the regeneration command" 1 "--write java/checksums/checksums.sha256"

reset
rm -- "$work/snap"
expect "a missing snapshot fails naming it" 1 "$work/snap is missing"

reset
echo tampered >>"$repo/org/jacoco/jacoco-maven-plugin/1.0/jacoco-maven-plugin-1.0.jar"
expect "a jar whose bytes differ from the listed hash fails naming SHA-256" 1 "SHA-256"

reset
printf '%064d  org/jacoco/jacoco-maven-plugin/2.0/jacoco-maven-plugin-2.0.jar\n' 0 >>"$work/sums"
expect "two jars for one plugin fail naming both" 1 "exactly one jacoco-maven-plugin jar, found: org/jacoco/jacoco-maven-plugin/1.0/jacoco-maven-plugin-1.0.jar, org/jacoco/jacoco-maven-plugin/2.0"

reset
grep -v 'maven-enforcer-plugin' "$work/sums" >"$work/sums.new"
expect "a listing without a plugin fails with exactly one" 1 "exactly one maven-enforcer-plugin jar, found: none" "$work/sums.new" "$repo" "$work/snap"

reset
rm -- "$repo/org/jacoco/jacoco-maven-plugin/1.0/jacoco-maven-plugin-1.0.jar"
expect "a missing jar fails naming it" 1 "jacoco-maven-plugin-1.0.jar is missing from the local repository"

# swapdesc ENTRY CONTENT: the jacoco jar rewritten to hold only ENTRY with CONTENT, its listed hash updated
swapdesc() {
  python3 -I - "$repo/org/jacoco/jacoco-maven-plugin/1.0/jacoco-maven-plugin-1.0.jar" "$work/sums" "$1" "$2" <<'PY'
import hashlib, sys, zipfile
from pathlib import Path
jar, sums = Path(sys.argv[1]), Path(sys.argv[2])
with zipfile.ZipFile(jar, "w") as z:
    z.writestr(sys.argv[3], sys.argv[4])
digest = hashlib.sha256(jar.read_bytes()).hexdigest()
sums.write_text("".join(f"{digest}  {l.split('  ', 1)[1]}" if "jacoco" in l else l for l in sums.read_text().splitlines(True)))
PY
}

reset
swapdesc META-INF/maven/plugin.xml "<plugin><mojos><mojo><goal>report</goal></mojo></mojos></plugin>"
expect "a descriptor without a listed goal fails naming it" 1 "has no goal prepare-agent"

reset
swapdesc META-INF/maven/plugin.xml "<plugin><mojos><mojo><goal>prepare-agent</goal></mojo><mojo><goal>report</goal><configuration/></mojo></mojos></plugin>"
expect "a listed goal without a configuration fails naming the goal and the jar" 1 "jacoco-maven-plugin-1.0.jar has no <configuration> for goal prepare-agent"

reset
swapdesc META-INF/other.xml "<plugin/>"
expect "a jar without a readable descriptor fails naming it" 1 "holds no readable META-INF/maven/plugin.xml"

reset
sort -r "$work/snap" >"$work/snap.new" && mv "$work/snap.new" "$work/snap"
expect "reordered rows fail as another order" 1 "its rows are the computed ones in another order or with duplicates"

reset
head -n 1 "$work/snap" >"$work/snap.new" && cat "$work/snap.new" >>"$work/snap"
expect "a duplicated row fails as a duplicate" 1 "its rows are the computed ones in another order or with duplicates"

reset
sed $'s/\tcheckA\t1$/\toldName\t1/' "$work/snap" >"$work/snap.new" && mv "$work/snap.new" "$work/snap"
expect "a renamed parameter fails naming the new name" 1 "+ jacoco-maven-plugin | jacoco-maven-plugin.a | checkA | 1"
expect "a renamed parameter fails naming the old name" 1 "- jacoco-maven-plugin | jacoco-maven-plugin.a | oldName | 1"

reset
cp "$work/snap" "$work/snap.before"
echo tampered >>"$repo/org/jacoco/jacoco-maven-plugin/1.0/jacoco-maven-plugin-1.0.jar"
expect "--write over a jar whose bytes differ from the listed hash fails" 1 "SHA-256" --write "$work/sums" "$repo" "$work/snap"
if cmp -s "$work/snap" "$work/snap.before"; then
  echo "PASS the failed --write left the snapshot as it was"
else
  echo "FAIL the failed --write changed the snapshot"
  fails=$((fails + 1))
fi

reset
# shellcheck disable=SC2016 # the ${} is descriptor text
printf '%s\n' '<escG default-value="a&#9;b&#10;c\d">${esc.g}</escG>' >"$work/extra"
mkjars
python3 -I "$check" --write "$work/sums" "$repo" "$work/snap" >/dev/null
if grep -Fxq -- $'maven-pmd-plugin\tesc.g\tescG\ta\\tb\\nc\\\\d' "$work/snap"; then
  echo "PASS a default with a tab, a line feed and a backslash is written escaped on one row"
else
  echo "FAIL the escaped default: $(grep esc.g "$work/snap")"
  fails=$((fails + 1))
fi

reset
# shellcheck disable=SC2016 # the ${} is descriptor text
printf '%s\n' '<pluginFoo default-value="x">${pluginFoo}</pluginFoo>' '<pv>${plugin.version}</pv>' >"$work/extra"
mkjars
python3 -I "$check" --write "$work/sums" "$repo" "$work/snap" >/dev/null
if grep -Fxq -- $'maven-pmd-plugin\tpluginFoo\tpluginFoo\tx' "$work/snap" && ! grep -Fq 'plugin.version' "$work/snap"; then
  echo "PASS a property that merely starts with an own root is kept, one rooted in it is dropped"
else
  echo "FAIL the own-root rows: $(grep -i plugin "$work/snap" | grep -v '^maven-[a-z]*-plugin.maven' | head -3)"
  fails=$((fails + 1))
fi

reset
printf 'garbage\n' >>"$work/sums"
expect "a malformed checksums line fails naming its line number" 1 "line $(($(wc -l <"$work/sums"))) is not"

reset
expect "wrong arity exits 2" 2 "Usage:" "$work/sums" "$repo"

[[ $fails == 0 ]]
