#!/usr/bin/env bash
# Hermetic tests for scripts/java/frontend_licenses.py: a temp project whose devkit.toml holds the [frontend.licenses]
# under test, and osv-scanner's reports written inline. Each rule has a case that fails and one that passes beside it,
# and each message is matched. No scanner, no network. Prints PASS/FAIL per case.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT
fails=0

# expect LABEL WANT-RC TOML -- ARG... -- WANT-TEXT...: frontend_licenses.py ARG... in a project whose devkit.toml holds
# TOML; the output (both streams) must hold every WANT-TEXT (one starting with ! must not be in it), and no traceback.
expect() {
  local label=$1 want=$2 toml=$3 args=() out rc=0 text ok=true
  shift 4
  while [[ $1 != -- ]]; do args+=("$1") && shift; done
  shift
  printf '[devkit]\nversion = "v0"\n%s\n' "$toml" >"$work/devkit.toml"
  out=$(cd "$work" && python3 -I "$root/scripts/java/frontend_licenses.py" "${args[@]}" 2>&1) || rc=$?
  for text in "$@"; do
    if [[ $text == '!'* ]]; then [[ $out != *"${text:1}"* ]] || ok=false; else [[ $out == *"$text"* ]] || ok=false; fi
  done
  if [[ $rc == "$want" && $ok == true && $out != *Traceback* ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label: exit $rc, want $want and each of [$*] in:"
    printf '%s\n' "$out"
    fails=$((fails + 1))
  fi
}

# report PACKAGE...: $work/report.json as osv-scanner writes it. A PACKAGE is NAME VERSION EXTRA, separated by "|",
# EXTRA being the further members of its entry, such as "licenses":["MIT"].
report() {
  local spec name version extra list=
  for spec; do
    IFS='|' read -r name version extra <<<"$spec"
    list+="${list:+,}{\"package\":{\"name\":\"$name\",\"version\":\"$version\",\"ecosystem\":\"npm\"}${extra:+,$extra}}"
  done
  printf '{"results":[{"packages":[%s]}]}\n' "$list" >"$work/report.json"
}
# ok NAME VERSION LICENSE: an allowed package. bad NAME VERSION LICENSE: one the scanner flags
ok() { printf '%s|%s|"licenses":["%s"]' "$1" "$2" "$3"; }
bad() { printf '%s|%s|"licenses":["%s"],"license_violations":["%s"]' "$1" "$2" "$3" "$3"; }
# acc PACKAGE LICENSE [REASON]: a [[frontend.licenses.accepted]] entry
acc() { printf '[[frontend.licenses.accepted]]\npackage = "%s"\nlicense = "%s"\nreason = "%s"\n' "$1" "$2" "${3-why not}"; }
allow() { printf '[frontend.licenses]\nallowed = [%s]' "$1"; }

# judged LABEL WANT-RC TOML RC -- WANT-TEXT...: judge over $work/report.json with the scanner's status RC
judged() {
  local label=$1 want=$2 toml=$3 rc=$4
  shift 5
  expect "$label" "$want" "$toml" -- judge ui/pnpm-lock.yaml "$rc" "$work/report.json" -- "$@"
}

# allowlist
list=0BSD,Apache-2.0,BlueOak-1.0.0,BSD-2-Clause,BSD-3-Clause,CC-BY-4.0,CC0-1.0,ISC,MIT,MIT-0,MPL-2.0,Zlib
is() { # LABEL TOML WANT: allowlist exits 0 and prints exactly WANT
  local out rc=0
  printf '%s\n' "$2" >"$work/devkit.toml"
  out=$(cd "$work" && python3 -I "$root/scripts/java/frontend_licenses.py" allowlist 2>&1) || rc=$?
  if [[ $rc == 0 && $out == "$3" ]]; then echo "PASS $1"; else echo "FAIL $1: exit $rc, got $out, want $3" && fails=$((fails + 1)); fi
}
is "allowlist prints the twelve default ids without a table" "" "$list"
is "allowlist ignores [frontend.min-pins]" '[frontend.min-pins]' "$list"
is "allowed adds an id" "$(allow '"Python-2.0"')" "$list,Python-2.0"
is "a default id in allowed is not doubled" "$(allow '"MIT", "Python-2.0"')" "$list,Python-2.0"
is "allowlist validates accepted and passes a good one" "$(acc a UNKNOWN)" "$list"
: >"$work/devkit.toml"
if (cd "$work" && python3 -I - "$root" <<'PY'); then
import re, subprocess, sys
from pathlib import Path

root = Path(sys.argv[1])
bullet = re.search(r"Allowed are (.*?)and the SPDX ids", (root / "docs/contract.md").read_text(), re.S)
documented = set(re.findall(r"`([^`]+)`", bullet[1]))
command = [sys.executable, "-I", str(root / "scripts/java/frontend_licenses.py"), "allowlist"]
printed = set(subprocess.run(command, capture_output=True, text=True, check=True).stdout.strip().split(","))
if documented != printed:
    sys.exit(f"only in the contract: {documented - printed}, only in allowlist: {printed - documented}")
PY
  echo "PASS the contract's bullet names exactly the ids allowlist prints"
else
  echo "FAIL the contract's bullet names exactly the ids allowlist prints" && fails=$((fails + 1))
fi
for bad in '""' '"-MIT"' '"MIT OR ISC"' '"a,b"' '"MIT\n"' 1 '"UNKNOWN"' '"unknown"' '"non-standard"' '"Non-Standard"'; do
  expect "allowed rejects $bad" 1 "$(allow "$bad")" -- allowlist -- "[frontend.licenses] allowed in devkit.toml holds " "which is no SPDX license id."
done
expect "allowed rejects a repeat" 1 "$(allow '"EPL-2.0", "EPL-2.0"')" -- allowlist -- "lists EPL-2.0 twice; remove one."
expect "allowed rejects a string" 1 $'[frontend.licenses]\nallowed = "MIT"' -- allowlist -- "allowed in devkit.toml must be an array of SPDX ids."
expect "an unknown key of the table fails" 1 $'[frontend.licenses]\ndenied = []' -- allowlist -- \
  "ERROR: [frontend.licenses] in devkit.toml sets unknown key(s) denied; it reads only allowed and accepted."
expect "an unknown key of [frontend] fails" 1 $'[frontend]\nother = 1' -- allowlist -- \
  "[frontend] in devkit.toml sets unknown key(s) other; it reads only min-pins and licenses."
expect "licenses that is not a table fails" 1 $'[frontend]\nlicenses = 1' -- allowlist -- "[frontend.licenses] in devkit.toml must be a table."
expect "invalid TOML fails" 1 '[frontend' -- allowlist -- "cannot read devkit.toml"
expect "accepted must be an array of tables" 1 $'[frontend.licenses]\naccepted = ["a"]' -- allowlist -- \
  "[[frontend.licenses.accepted]] in devkit.toml must be an array of tables, each with package, license and reason, e.g."
expect "an unknown entry key fails" 1 "$(acc a UNKNOWN)"$'\nversion = "1"' -- allowlist -- \
  "entry 1 sets unknown key(s) version; it reads only package, license and reason."
expect "a missing entry key fails" 1 $'[[frontend.licenses.accepted]]\npackage = "a"' -- allowlist -- \
  "entry 1 sets no license, reason; it needs package, license and reason."
expect "a blank package fails" 1 "$(acc ' ' UNKNOWN)" -- allowlist -- "entry 1: package must be a non-blank string, not ' '."
expect "a blank license fails" 1 "$(acc a '')" -- allowlist -- "entry 1: license must be a non-blank string, not ''."
expect "a blank reason fails" 1 "$(acc a UNKNOWN ' ')" -- allowlist -- "entry 1: reason must be a non-blank string, not ' '."
expect "a value that is no string fails" 1 $'[[frontend.licenses.accepted]]\npackage = "a"\nlicense = "x"\nreason = 1' -- \
  allowlist -- "entry 1: reason must be a non-blank string, not 1."
expect "a doubled package and license fails" 1 "$(acc a UNKNOWN)"$'\n'"$(acc a UNKNOWN again)" -- allowlist -- \
  "accepts a under UNKNOWN twice; remove one."
expect "one package under two licenses is no double" 0 "$(acc a UNKNOWN)"$'\n'"$(acc a non-standard)" -- allowlist -- "$list"
expect "judge validates the table too" 1 "$(allow '1')" -- judge l 0 none -- "which is no SPDX license id."
expect "an unknown command prints the usage" 2 "" -- nope -- "usage: frontend_licenses.py {allowlist|judge LOCKFILE RC REPORT|scan COMMAND...|no-lockfile DIR}"

# scan
for rc in 0 1 127; do
  expect "scan hands on the status $rc" "$rc" "" -- scan sh -c "echo scanned; exit $rc" -- "scanned" "!ERROR"
done
expect "scan gives a command a signal kills the status a shell gives it" 137 "" -- scan sh -c 'kill -9 $$' -- "!ERROR"
expect "scan of a command that does not exist exits 2" 2 "" -- scan "$work/nothing" -- "ERROR: cannot run osv-scanner: "
expect "scan without a command prints the usage" 2 "" -- scan -- "usage: frontend_licenses.py"
printf '[devkit]\nversion = "v0"\n' >"$work/devkit.toml"
rc=0
out=$(cd "$work" && python3 -I -B -c 'import sys; sys.path.insert(0, sys.argv.pop(1)); import frontend_licenses; frontend_licenses.TIMEOUT = 1; frontend_licenses.main()' \
  "$root/scripts/java" scan sleep 20 2>&1) || rc=$?
if [[ $rc == 2 && $out == "ERROR: osv-scanner did not finish within 1 seconds; it was killed." ]]; then
  echo "PASS scan exits 2 for a command past the limit"
else
  echo "FAIL scan exits 2 for a command past the limit: exit $rc: $out" && fails=$((fails + 1))
fi

# no-lockfile
expect "no-lockfile says that nothing is checked" 0 "" -- no-lockfile $'u\ti' -- \
  'Frontend licenses: u\ti has no pnpm-lock.yaml or package-lock.json, so the licenses of its npm packages are not checked.'
expect "no-lockfile fails on an accepted entry" 1 "$(acc a UNKNOWN)" -- no-lockfile ui -- \
  "ERROR: [[frontend.licenses.accepted]] in devkit.toml accepts 1 package license, but ui has no pnpm-lock.yaml or package-lock.json. To fix: commit the lockfile, or remove the entries." "!not checked"
expect "no-lockfile counts the accepted entries" 1 "$(acc a UNKNOWN)"$'\n'"$(acc b UNKNOWN)" -- no-lockfile ui -- "accepts 2 package licenses, but ui"

# passing
report "$(ok a 1.0 MIT)"
judged "one allowed package passes" 0 "" 0 -- \
  "Frontend licenses: 1 package of ui/pnpm-lock.yaml, none outside the allowed licenses." "!accepted"
report "$(ok a 1.0 MIT)" "$(ok b 1.0 ISC)" "$(ok b 1.0 ISC)"
judged "a package listed twice counts once" 0 "" 0 -- "2 packages of ui/pnpm-lock.yaml, none outside the allowed licenses."

# offenders
TOFIX='To fix: replace the package, or accept it with a [[frontend.licenses.accepted]] entry in devkit.toml (package, license and a reason); an SPDX license can be allowed for every package in [frontend.licenses] allowed; rerun later for a version just published (.devkit/docs/contract.md, "make audit").'
STALE='remove the stale entries from devkit.toml (.devkit/docs/contract.md, "make audit").'
report "$(ok a 1.0 MIT)" "$(bad b 2.0 GPL-3.0-only)"
judged "a disallowed SPDX license fails" 1 "" 1 -- "ERROR: b 2.0: license GPL-3.0-only, not allowed in devkit.toml" "$TOFIX" "!ERROR: a "
report "$(bad apexcharts 5.14.0 non-standard)"
judged "non-standard fails" 1 "" 1 -- "ERROR: apexcharts 5.14.0: license non-standard (no SPDX id), not allowed in devkit.toml" "$TOFIX"
report "$(bad @acme/forms 2.1.0 UNKNOWN)"
UNKNOWN_LINE="ERROR: @acme/forms 2.1.0: license UNKNOWN (api.deps.dev has none for this version), not allowed in devkit.toml"
judged "UNKNOWN fails" 1 "" 1 -- "$UNKNOWN_LINE"
for license in UNKNOWN non-standard; do
  report "$(ok a 1.0 "$license")"
  judged "$license fails though the scanner did not flag it" 1 "" 0 -- "ERROR: a 1.0: license $license ("
done
report '@acme/forms|2.1.0'
judged "missing licenses fails as UNKNOWN" 1 "" 0 -- "$UNKNOWN_LINE"
report '@acme/forms|2.1.0|"licenses":[]'
judged "empty licenses fails as UNKNOWN" 1 "" 0 -- "$UNKNOWN_LINE"
report 'a|1.0|"licenses":[""]'
judged "a blank license fails as UNKNOWN" 1 "" 0 -- "ERROR: a 1.0: license UNKNOWN ("
report 'a|1.0|"licenses":["  "]'
judged "a license of blanks fails as UNKNOWN" 1 "" 0 -- "ERROR: a 1.0: license UNKNOWN ("
report 'a|1.0|"licenses":["Zlib","EPL-2.0"],"license_violations":["EPL-2.0"]'
judged "several licenses are printed sorted and joined" 1 "" 1 -- "ERROR: a 1.0: license EPL-2.0, Zlib, not allowed"
judged "several licenses are accepted as printed" 0 "$(acc a 'EPL-2.0, Zlib')" 1 -- "  a 1.0: license EPL-2.0, Zlib" "beyond the 1 accepted."
report 'a|1.0|"licenses":["MIT","UNKNOWN"]'
judged "UNKNOWN among several licenses fails unflagged" 1 "" 0 -- "ERROR: a 1.0: license MIT, UNKNOWN, not allowed"
report "$(bad z 1.0 GPL-3.0-only)" "$(bad b 2.0 EPL-2.0)" "$(bad b 1.0 EPL-2.0)" "$(bad b 1.0 EPL-2.0)"
judged "offenders are reported once each" 1 "" 1 -- "ERROR: b 1.0: license EPL-2.0, not allowed in devkit.toml
ERROR: b 2.0: license EPL-2.0, not allowed in devkit.toml
ERROR: z 1.0: license GPL-3.0-only, not allowed in devkit.toml
To fix:"

# OR and AND: the scanner's verdict counts
for expression in 'MIT OR GPL-3.0-only' 'MIT AND ISC'; do
  report "$(ok a 1.0 "$expression")"
  judged "$expression without a violation passes" 0 "" 0 -- "none outside the allowed licenses."
done
for expression in 'EPL-2.0 OR GPL-3.0-only' 'MIT AND GPL-3.0-only'; do
  report "$(bad a 1.0 "$expression")"
  judged "$expression with a violation fails" 1 "" 1 -- "ERROR: a 1.0: license $expression, not allowed"
done

# accepted
TOFIX_BOTH="${TOFIX% (*}; $STALE"
report "$(ok a 1.0 MIT)" "$(bad b 2.0 non-standard)"
judged "an accepted package passes with its reason" 0 "$(acc b non-standard 'read the text')" 1 -- \
  "Accepted frontend licenses (devkit.toml):" "  b 2.0: license non-standard: read the text" \
  "2 packages of ui/pnpm-lock.yaml, none outside the allowed licenses beyond the 1 accepted."
judged "accepted under another license still fails, and the entry is stale" 1 "$(acc b UNKNOWN)" 1 -- \
  "ERROR: b 2.0: license non-standard" "ERROR: stale [[frontend.licenses.accepted]] entry" "b under UNKNOWN" "$TOFIX_BOTH"
judged "the package name is compared exactly" 1 "$(acc B non-standard)" 1 -- "ERROR: b 2.0:" "matches: B under non-standard"
report '@acme/forms|2.1.0'
judged "a missing license is accepted as UNKNOWN" 0 "$(acc @acme/forms UNKNOWN)" 0 -- "beyond the 1 accepted."
report "$(bad b 1.0 EPL-2.0)" "$(bad b 2.0 EPL-2.0)" "$(bad c 1.0 UNKNOWN)"
judged "one entry covers every version, and the packages are counted" 0 "$(acc b EPL-2.0)"$'\n'"$(acc c UNKNOWN)" 1 -- \
  "  b 1.0: license EPL-2.0" "  b 2.0: license EPL-2.0" "3 packages of ui/pnpm-lock.yaml, none outside the allowed licenses beyond the 3 accepted."
report "$(bad b 1.0 EPL-2.0)" "$(bad b 2.0 GPL-3.0-only)"
judged "another version under a license no entry names fails" 1 "$(acc b EPL-2.0)" 1 -- \
  "ERROR: b 2.0: license GPL-3.0-only" "!ERROR: b 1.0" "!stale"
report "$(ok a 1.0 MIT)"
judged "an entry matching no offender is stale" 1 "$(acc a MIT)" 0 -- \
  "ERROR: stale [[frontend.licenses.accepted]] entry, no package outside the allowed licenses matches: a under MIT
To fix: $STALE" "!replace the package" "!Frontend licenses:"

# not judged
unjudged() { judged "$1" 2 "" "$2" -- "$3" "The frontend license check was not made."; }
report "$(ok a 1.0 MIT)"
for rc in 127 128 2; do unjudged "the scanner's status $rc is not judged" "$rc" "osv-scanner failed (exit $rc;"; done
unjudged "status 128 is said to be a lockfile with no package" 128 "0 and 1 are its results, 128 a lockfile with no package);"
unjudged "status 127 alone names no cause" 127 "(exit 127; 0 and 1 are its results);"
judged "status 127 with allowed ids names the unknown one" 2 "$(allow '"Foo-1.0"')" 127 -- \
  "0 and 1 are its results, 127 also an id in [frontend.licenses] allowed that SPDX does not know);"
unjudged "status 1 without a violation is not judged" 1 "exited 1, but its report holds no violation"
report "$(bad a 1.0 GPL-3.0-only)"
unjudged "status 0 with a violation is not judged" 0 "exited 0, but its report holds violations"
report
unjudged "a report without a package is not judged" 0 "lists no package"
echo '{"results":[]}' >"$work/report.json"
unjudged "a report without a result is not judged" 0 "lists no package"
echo '{}' >"$work/report.json"
unjudged "a report without results is not judged" 0 "has no list of results"
echo '{"results":' >"$work/report.json"
unjudged "a truncated report is not judged" 0 "cannot read osv-scanner's report"
rm "$work/report.json"
unjudged "a missing report is not judged" 0 "cannot read osv-scanner's report"
echo '{"results":[{"packages":[{"licenses":["MIT"]}]}]}' >"$work/report.json"
unjudged "a package without a name is not judged" 0 "without a name or version"
for extra in '"licenses":"MIT"' '"licenses":null' '"licenses":[1]'; do
  report "a|1.0|$extra"
  unjudged "$extra is not judged" 0 "malformed licenses"
done
for extra in '"license_violations":"x"' '"license_violations":null' '"license_violations":[1]'; do
  report "a|1.0|\"licenses\":[\"MIT\"],$extra"
  unjudged "$extra is not judged" 0 "malformed license_violations"
done

# report values are printed through printable()
report "$(bad 'a\u001b[31m' '1\n0' 'x\u0007')"
judged "control characters are escaped" 1 "" 1 -- 'ERROR: a\x1b[31m 1\n0: license x\x07, not allowed' "!"$'\x1b' "!"$'\x07'
report "$(bad 'a\u001b' 1 UNKNOWN)"
judged "control characters are escaped in an accepted line" 0 $'[[frontend.licenses.accepted]]\npackage = "a\\u001b"\nlicense = "UNKNOWN"\nreason = "r\\u0007"' 1 -- \
  '  a\x1b 1: license UNKNOWN: r\x07' "!"$'\x1b' "!"$'\x07'

[[ $fails == 0 ]]
