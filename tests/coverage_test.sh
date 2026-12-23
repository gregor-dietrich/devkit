#!/usr/bin/env bash
# Tests for scripts/java/coverage.py, run as scripts/java/coverage.sh runs it
# (python3 -I, from the project root, the report path first, then the JaCoCo CSV
# path of each selected module that wrote one this run; the missing-CSV cases
# call it directly): per case, small CSV fixtures made in a temp dir, a
# monolith (module ".") and a multi-module build, and the whole report
# compared with the expected one; then scripts/java/failed_tests.py over small
# test reports and in-progress markers; then scripts/java/coverage.sh itself,
# through a fake Maven in devkit's tools cache (a seeded XDG_CACHE_HOME, a
# failing curl stub first on PATH, as tests/java_clean_test.sh does) that writes
# the case's reports: a module without a CSV, a test run that did not finish, in
# this run or an earlier one, a module whose report directory is not searchable,
# a find that fails on a CSV, an unreadable directory elsewhere in the tree,
# a find that fails on the test reports (the unreadable-directory cases skip as
# root), and, in what Maven logged, a failure, an error or a timeout that no
# report shows, with or without a prefix, as older surefire versions word it or
# behind a linked target/, one that a report does show, a test's own output with
# more text after the words, a grep that fails, and Maven's own exit status. No
# real Maven, no network. Prints PASS/FAIL per case.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
script=$root/scripts/java/coverage.py
# shellcheck source=SCRIPTDIR/../scripts/lib/tree.sh
. "$root/scripts/lib/tree.sh"
work=$(mktemp -d)
# No -- for chmod: macOS's rejects it; || : keeps set -e from ending the trap before rm.
trap 'chmod -R u+rwx "${work:?}" 2>/dev/null || :; rm -rf -- "${work:?}"' EXIT # cases leave directories unreadable
fails=0
csv=target/site/jacoco/jacoco.csv
header=GROUP,PACKAGE,CLASS,INSTRUCTION_MISSED,INSTRUCTION_COVERED,BRANCH_MISSED,BRANCH_COVERED,LINE_MISSED,LINE_COVERED,COMPLEXITY_MISSED,COMPLEXITY_COVERED,METHOD_MISSED,METHOD_COVERED

# module DIR ROW...: DIR/target/site/jacoco/jacoco.csv, holding the header (or $hdr, if set) and ROWs
module() {
  mkdir -p "$work/$1/${csv%/*}"
  printf '%s\n' "${hdr-$header}" "${@:2}" >"$work/$1/$csv"
}

# expect LABEL WANT-STATUS WANT-TEXT MODULE...: coverage.py over the CSV of each MODULE ("." for a
# monolith), with no report beforehand, must exit WANT-STATUS with WANT-TEXT in its output
expect() {
  local label=$1 status=$2 text=$3 module paths=() rc=0 out
  shift 3
  for module in "$@"; do paths+=("$module/$csv"); done
  rm -f "$work/.coverage.md"
  out=$(cd "$work" && python3 -I "$script" .coverage.md "${paths[@]}" 2>&1) || rc=$?
  if [[ $rc == "$status" && $out == *"$text"* && $out != *Traceback* ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label: exit $rc, want $status and '$text' in:"
    printf '%s\n' "$out"
    fails=$((fails + 1))
  fi
}

# report_is LABEL: the report the last expect wrote is exactly stdin
report_is() {
  local want
  want=$(cat)
  if [[ -f $work/.coverage.md && $(<"$work/.coverage.md") == "$want" ]]; then
    echo "PASS $1"
  else
    echo "FAIL $1: got"
    cat "$work/.coverage.md" 2>/dev/null || echo "(no report)"
    fails=$((fails + 1))
  fi
}

# no_report LABEL: the last expect wrote no report
no_report() {
  if [[ ! -e $work/.coverage.md ]]; then
    echo "PASS $1"
  else
    echo "FAIL $1: a report was written"
    fails=$((fails + 1))
  fi
}

module . 'p,com.a,Foo,4,16,1,3,2,8,1,3,0,2' 'p,com.a,Bar,0,20,0,0,0,10,0,2,0,2' 'p,com.b,Baz,10,10,2,2,5,5,2,2,1,1' \
  'p,com.c,Qux,2,6,1,1,0,3,1,1,0,1' 'p,com.c,Quux,2,2,0,0,1,1,0,1,0,1'
expect "a monolith" 0 "Overall: 77.1% lines, 60.0% branches" .
report_is "a monolith: one table per package and per file, a fully covered class omitted, a class with only a missed line or only a missed branch kept, no module table" <<'REPORT'
# Coverage Report

## By Package (sorted by line coverage)

| Package   | Lines Missed | Lines Covered |    Line % |  Branch % |
| :-------- | -----------: | ------------: | --------: | --------: |
| com.b     |            5 |             5 |     50.0% |     50.0% |
| com.c     |            1 |             4 |     80.0% |     50.0% |
| com.a     |            2 |            18 |     90.0% |     75.0% |
| **Total** |        **8** |        **27** | **77.1%** | **60.0%** |

## By File (sorted by line coverage)

> **Note:** Files with full line _and_ branch coverage have been omitted.

| Package | Class | Lines Missed | Lines Covered | Line % | Branch % |
| :------ | :---- | -----------: | ------------: | -----: | -------: |
| com.b   | Baz   |            5 |             5 |  50.0% |    50.0% |
| com.c   | Quux  |            1 |             1 |  50.0% |   100.0% |
| com.a   | Foo   |            2 |             8 |  80.0% |    75.0% |
| com.c   | Qux   |            0 |             3 | 100.0% |    50.0% |
REPORT

module core 'p,com.core,Util,0,10,0,0,0,10,0,1,0,1' 'p,com.shared,Fmt,2,8,1,3,2,8,1,3,0,2'
module app 'p,com.app,Main,10,10,2,2,5,5,2,2,1,1' 'p,com.shared,Fmt,0,4,0,2,0,4,0,2,0,1'
expect "two modules and one without a CSV" 0 "Warning: CSV file not found: web/$csv" core app web
report_is "two modules: a module table with the weighted total, a package present in both summed" <<'REPORT'
# Coverage Report

## Summary by Module

| Module    |    Line % |  Branch % |
| :-------- | --------: | --------: |
| app       |     64.3% |     66.7% |
| core      |     90.0% |     75.0% |
| **Total** | **79.4%** | **70.0%** |

## By Package (sorted by line coverage)

| Package    | Lines Missed | Lines Covered |    Line % |  Branch % |
| :--------- | -----------: | ------------: | --------: | --------: |
| com.app    |            5 |             5 |     50.0% |     50.0% |
| com.shared |            2 |            12 |     85.7% |     83.3% |
| com.core   |            0 |            10 |    100.0% |    100.0% |
| **Total**  |        **7** |        **27** | **79.4%** | **70.0%** |

## By File (sorted by line coverage)

> **Note:** Files with full line _and_ branch coverage have been omitted.

| Package    | Class | Lines Missed | Lines Covered | Line % | Branch % |
| :--------- | :---- | -----------: | ------------: | -----: | -------: |
| com.app    | Main  |            5 |             5 |  50.0% |    50.0% |
| com.shared | Fmt   |            2 |             8 |  80.0% |    75.0% |
REPORT
expect "two modules: the overall line on stdout is the weighted total" 0 "Overall: 79.4% lines, 70.0% branches" core app

module none 'p,com.n,Nothing,0,0,0,0,0,0,0,0,0,0'
expect "a CSV with no line or branch counts as 100%" 0 "Overall: 100.0% lines, 100.0% branches (no data)" none
module empty
expect "a header-only CSV fails, saying there is no data" 1 "Error: No coverage data found." empty
no_report "a header-only CSV writes no report"
hdr=${header/LINE_COVERED,/} module nocol 'p,com.a,Foo,4,16,1,3,2,1,3,0,2'
expect "a CSV without a column the report uses fails, naming the CSV and the column" 1 \
  "Error: nocol/$csv is missing expected JaCoCo columns: LINE_COVERED" nocol
no_report "a CSV without a column writes no report"
module blank && : >"$work/blank/$csv"
expect "a 0-byte CSV fails, listing every column" 1 \
  "Error: blank/$csv is missing expected JaCoCo columns: PACKAGE, CLASS, LINE_MISSED, LINE_COVERED, BRANCH_MISSED, BRANCH_COVERED" blank
no_report "a 0-byte CSV writes no report"
module badint 'p,com.a,Ok,0,10,0,0,0,10,0,1,0,1' 'p,com.a,Foo,4,16,1,3,x,8,1,3,0,2'
expect "a non-integer counter fails, naming the CSV, the line, the column and the value" 1 \
  "Error: badint/$csv:3 has a non-integer LINE_MISSED: 'x'" badint
no_report "a non-integer counter writes no report"
module short 'p,com.a,Foo,4,16,1,3'
expect "a row shorter than the header fails, naming the CSV, the line and a missing column" 1 \
  "Error: short/$csv:2 has no LINE_MISSED value" short
no_report "a row shorter than the header writes no report"
module blankline '' 'p,com.a,Foo,4,16,1,3,x,8,1,3,0,2'
expect "a blank line before a bad row leaves the row's own line in the message" 1 \
  "Error: blankline/$csv:3 has a non-integer LINE_MISSED: 'x'" blankline
module badbytes $'p,com.\xff,Foo,4,16,1,3,2,8,1,3,0,2'
expect "a CSV that is not UTF-8 fails, naming the CSV" 1 "Error: badbytes/$csv cannot be read as a JaCoCo CSV" badbytes
no_report "a CSV that is not UTF-8 writes no report"
module huge '"p,' && head -c 200000 /dev/zero | tr '\0' a >>"$work/huge/$csv"
expect "a field larger than the csv module's limit fails, naming the CSV" 1 "Error: huge/$csv cannot be read as a JaCoCo CSV" huge
no_report "a field larger than the csv module's limit writes no report"
expect "no CSV at all fails the same way" 1 "Error: No coverage data found." missing
no_report "no CSV at all writes no report"

# failed_tests.py over report paths on stdin: a failure, an error and an unreadable or missing
# report each name their class, once, sorted; a passing report does not.
reports=$work/reports
mkdir -p "$reports"
printf '<testsuite name="a.Ok" failures="0" errors="0"/>' >"$reports/TEST-a.Ok.xml"
printf '<testsuite name="a.Bad" failures="1" errors="0"/>' >"$reports/TEST-a.Bad.xml"
printf '<testsuite name="a.Err" failures="0" errors="2"/>' >"$reports/TEST-a.Err.xml"
printf 'not xml' >"$reports/TEST-a.Junk.xml"
want='a.Bad, a.Err, a.Gone (unreadable report), a.Junk (unreadable report)'
out=$(printf '%s\n' "$reports"/TEST-a.{Ok,Err,Bad,Junk,Gone,Bad}.xml | python3 -I "${script%/*}/failed_tests.py" 2>&1) || out="exit $?: $out"
if [[ $out == "$want" ]]; then
  echo "PASS failed_tests.py names each failing, erroring or unreadable report's class once"
else
  echo "FAIL failed_tests.py names each failing, erroring or unreadable report's class once: got $out"
  fails=$((fails + 1))
fi
want='core/target/failsafe-reports (unfinished run: a test JVM died, hit its timeout or did not start), target/surefire-reports (unfinished run: a test JVM died, hit its timeout or did not start)'
out=$(printf '%s\n' ./target/.surefire-reports-run-in-progress core/target/.failsafe-reports-run-in-progress |
  python3 -I "${script%/*}/failed_tests.py" 2>&1) || out="exit $?: $out"
if [[ $out == "$want" ]]; then
  echo "PASS failed_tests.py names the report directory of each run that left its in-progress marker"
else
  echo "FAIL failed_tests.py names the report directory of each run that left its in-progress marker: got $out"
  fails=$((fails + 1))
fi
out=$(python3 -I "${script%/*}/failed_tests.py" </dev/null 2>&1) || out="exit $?: $out"
if [[ -z $out ]]; then
  echo "PASS failed_tests.py prints nothing for no reports"
else
  echo "FAIL failed_tests.py prints nothing for no reports: got $out"
  fails=$((fails + 1))
fi

rc=0
out=$(cd "$work" && python3 -I "$script" .coverage.md 2>&1) || rc=$?
if [[ $rc == 1 && $out == "Usage: coverage.py"* ]]; then
  echo "PASS a missing CSV argument is a usage error"
else
  echo "FAIL a missing CSV argument is a usage error: exit $rc, got: $out"
  fails=$((fails + 1))
fi

# coverage.sh through a fake Maven: its mvn runs the case's $MVN_SETUP script in the project root
# (the case's reports), and a curl that fails keeps a drift of the cache layout from the pin off
# the network.
export XDG_CACHE_HOME=$work/cache
maven=$(maven_version "$root")
mvn_bin=$XDG_CACHE_HOME/devkit/tools/maven-$maven/apache-maven-$maven/bin
mkdir -p "$work/bin" "$mvn_bin"
# shellcheck disable=SC2016 # $MVN_SETUP is for the fake mvn to expand
printf '#!/bin/bash\n. "$MVN_SETUP"\n' >"$mvn_bin/mvn"
printf '#!/bin/sh\nexit 22\n' >"$work/bin/curl"
chmod +x "$mvn_bin/mvn" "$work/bin/curl"
real_find=$(command -v find)
# find stubs that fail with no output, on the test reports' find (-prune) or on a CSV's, else the real one
mkdir -p "$work/findstub-prune" "$work/findstub-csv"
printf '#!/bin/sh\ncase " $* " in *" -prune "*) exit 2 ;; esac\nexec %q "$@"\n' "$real_find" >"$work/findstub-prune/find"
# shellcheck disable=SC2016 # $1 and $@ are for the stub to expand
printf '#!/bin/sh\ncase "$1" in *jacoco.csv) exit 2 ;; esac\nexec %q "$@"\n' "$real_find" >"$work/findstub-csv/find"
# ... or only on module b's CSV, so module a's report keeps the run going
mkdir -p "$work/findstub-csvb"
# shellcheck disable=SC2016 # $1 and $@ are for the stub to expand
printf '#!/bin/sh\ncase "$1" in b/target/site/jacoco/jacoco.csv) echo "find: stub failure" >&2; exit 2 ;; esac\nexec %q "$@"\n' "$real_find" >"$work/findstub-csvb/find"
chmod +x "$work/findstub-prune/find" "$work/findstub-csv/find" "$work/findstub-csvb/find"
# csvfile DIR: a valid JaCoCo CSV of module DIR; failreport DIR: a failing test report of DIR; marker FILE: the
# in-progress marker surefire leaves when a test JVM died
cat >"$work/lib.sh" <<LIB
csvfile() { mkdir -p "\$1/target/site/jacoco"; printf '%s\\n' '$header' 'p,com.a,Foo,4,16,1,3,2,8,1,3,0,2' >"\$1/target/site/jacoco/jacoco.csv"; }
marker() { mkdir -p "\${1%/*}"; echo x.Slow >"\$1"; }
failreport() { mkdir -p "\$1/target/surefire-reports"; printf '<testsuite name="x.Fail" failures="1" errors="0"/>' >"\$1/target/surefire-reports/TEST-x.Fail.xml"; }
LIB

# seam LABEL MODULES STUBDIR PRESETUP: a fresh project (pom.xml inheriting devkit's parent,
# devkit.toml pinned to its version) with MODULES, PRESETUP (shell, run in it before the build)
# and the case's mvn setup on stdin; coverage.sh's status in seam_rc and its output in seam_out
seam() {
  local proj=$work/$1 modules=$2 stub=$3 presetup=$4 version
  version=$(parent_version "$root")
  mkdir -p "$proj"
  {
    printf '<project xmlns="http://maven.apache.org/POM/4.0.0"><parent><groupId>de.vptr.devkit</groupId>'
    printf '<artifactId>devkit-parent</artifactId><version>%s</version>' "$version"
    printf '<relativePath>.devkit/java/parent/pom.xml</relativePath></parent>'
    printf '<groupId>my.app</groupId><artifactId>my-app</artifactId></project>\n'
  } >"$proj/pom.xml"
  printf '[devkit]\nversion = "v%s"\n' "$version" >"$proj/devkit.toml"
  { echo ". '$work/lib.sh'"; cat; } >"$work/$1.setup"
  (cd "$proj" && eval "$presetup")
  seam_rc=0
  seam_out=$(cd "$proj" && env -u ONLY -u REVISION LC_ALL=C PATH="${stub:+$work/$stub:}$work/bin:$PATH" JAVA_VERSION=25 MVN_SETUP="$work/$1.setup" \
    DEVKIT="$root" PROJECT_ROOT="$proj" MODULES="$modules" "$root/scripts/java/coverage.sh" 2>&1) || seam_rc=$?
}

# seam_expect LABEL WANT-STATUS TEXT...: the last seam exited WANT-STATUS with each TEXT in its output
seam_expect() {
  local label=$1 status=$2 text ok=true
  shift 2
  for text in "$@"; do
    [[ $seam_out == *"$text"* ]] || { ok=false; echo "  missing: $text"; }
  done
  if [[ $seam_rc == "$status" && $ok == true ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label: exit $seam_rc, want $status in:"
    printf '%s\n' "$seam_out"
    fails=$((fails + 1))
  fi
}

seam sound "a b" "" : <<'SETUP'
csvfile a
csvfile b
SETUP
seam_expect "coverage.sh: two modules with a CSV each pass" 0 "Coverage report generated at .coverage.md."
seam nocsv "a b" "" : <<'SETUP'
csvfile a
mkdir -p b/target
SETUP
seam_expect "coverage.sh: a module that wrote no CSV next to one that did only warns" 0 \
  "WARNING: module b wrote no coverage report this run; it is left out." "Coverage report generated at .coverage.md."

seam unfinished "a b" "" : <<'SETUP'
csvfile a
csvfile b
marker a/target/own/.results-run-in-progress
marker b/target/.surefire-reports-run-in-progress
SETUP
seam_expect "coverage.sh: a test run that left its in-progress marker fails the run, naming its report directory, also one deeper in target/" 1 \
  "ERROR: failing tests: a/target/own/results (unfinished run: a test JVM died, hit its timeout or did not start), b/target/surefire-reports (unfinished run: a test JVM died, hit its timeout or did not start)" \
  "Coverage report generated at .coverage.md."
# shellcheck disable=SC2016 # for seam to eval
seam unfinishedold a "" '. "$work/lib.sh"; marker a/target/.surefire-reports-run-in-progress; touch -t 202001010000 a/target/.surefire-reports-run-in-progress' <<'SETUP'
csvfile a
SETUP
seam_expect "coverage.sh: an earlier run's in-progress marker is ignored" 0 "Coverage report generated at .coverage.md."

seam csvfind "a b" findstub-csv : <<'SETUP'
csvfile a
csvfile b
SETUP
seam_expect "coverage.sh: a find that fails on a module's CSV fails the run, naming the module" 1 \
  "ERROR: module a's coverage report a/target/site/jacoco/jacoco.csv cannot be read (find status 2)." \
  "ERROR: module b's coverage report b/target/site/jacoco/jacoco.csv cannot be read (find status 2)."
if [[ $seam_out != *"no module wrote a coverage report"* ]]; then
  echo "PASS coverage.sh: a run where every module's report failed does not also say no module wrote one"
else
  echo "FAIL coverage.sh: a run where every module's report failed also says no module wrote one:"
  printf '%s\n' "$seam_out"
  fails=$((fails + 1))
fi
seam csvfindb "a b" findstub-csvb : <<'SETUP'
csvfile a
csvfile b
SETUP
seam_expect "coverage.sh: a find that fails on one module's CSV fails the run although another module's report was generated" 1 \
  "ERROR: module b's coverage report b/target/site/jacoco/jacoco.csv cannot be read (find status 2)." \
  "Coverage report generated at .coverage.md."
seam findprune "a b" findstub-prune : <<'SETUP'
csvfile a
csvfile b
failreport a
SETUP
seam_expect "coverage.sh: a find that fails with no output on the test reports fails the run, not as no failing tests" 1 \
  "ERROR: find could not search the whole project for test reports (status 2); see its messages above. Failing tests below a directory it could not read are not reported." \
  "Coverage report generated at .coverage.md."

# What Maven logged, where no report shows the failure: surefire's and failsafe's lines, as they print them.
unshown="ERROR: Maven logged failing or too many flaky tests, or a test JVM killed by its timeout;"
seam logfail a "" : <<'SETUP'
csvfile a
printf '[ERROR] There are test failures.\n\nSee /p/target/surefire-reports for the individual test results.\n'
SETUP
seam_expect "coverage.sh: a logged test failure that no report shows fails the run" 1 \
  "[ERROR] There are test failures." "$unshown" "Coverage report generated at .coverage.md."
seam logtimeout a "" : <<'SETUP'
csvfile a
echo '[ERROR] There was a timeout in the fork'
SETUP
seam_expect "coverage.sh: a logged fork timeout that no report or marker shows fails the run" 1 "$unshown"
seam logprefix a "" : <<'SETUP'
csvfile a
printf '2026-01-01 [main] [\033[31;1mERROR\033[0m] There was a timeout in the fork\n'
SETUP
seam_expect "coverage.sh: a logged fork timeout behind a time, a thread and colour fails the run" 1 "$unshown"
for old in '[ERROR] There was a timeout or other error in the fork' \
  'Please refer to /p/target/surefire-reports for the individual test results.'; do
  seam "logold${#old}" a "" : <<SETUP
csvfile a
echo '$old'
SETUP
  seam_expect "coverage.sh: a line as older surefire versions word it fails the run: $old" 1 "$unshown"
done
seam logerrored a "" : <<'SETUP'
csvfile a
printf '[ERROR] \n\nSee /p/target/surefire-reports for the individual test results.\n'
SETUP
seam_expect "coverage.sh: tests that only errored, of which surefire logs no more than where to see them, fail the run" 1 "$unshown"
seam linked "" "" : <<SETUP
csvfile '$work/elsewhere'
failreport '$work/elsewhere'
ln -s '$work/elsewhere/target' target
echo 'See /p/target/surefire-reports for the individual test results.'
SETUP
seam_expect "coverage.sh: a failing report behind a linked target/, which find does not follow, fails the run on Maven's log" 1 \
  "$unshown" "Coverage report generated at .coverage.md."
seam logshown a "" : <<'SETUP'
csvfile a
failreport a
echo 'See /p/target/surefire-reports for the individual test results.'
SETUP
seam_expect "coverage.sh: a logged failure that a report shows names the class" 1 "ERROR: failing tests: x.Fail"
if [[ $seam_out != *"$unshown"* ]]; then
  echo "PASS coverage.sh: a logged failure that a report shows is not also called unshown"
else
  echo "FAIL coverage.sh: a logged failure that a report shows is also called unshown:"
  printf '%s\n' "$seam_out"
  fails=$((fails + 1))
fi
seam logwords a "" : <<'SETUP'
csvfile a
echo '[ERROR] There was a timeout in the fork, says the test'
echo 'See y for the individual test results. Or not.'
SETUP
seam_expect "coverage.sh: a test's own output with more text after the words passes" 0 "[ERROR] There was a timeout in the fork, says the test"
seam mvnstatus a "" : <<'SETUP'
csvfile a
echo 'See /p/target/surefire-reports for the individual test results.'
exit 3
SETUP
seam_expect "coverage.sh: Maven's own exit status is still the run's, through the copy of its output" 3 \
  "WARNING: Maven failed (status 3)" "$unshown"
# a grep that fails as on a log it cannot read (status 2), only on the search of Maven's log
mkdir -p "$work/grepstub"
# shellcheck disable=SC2016 # $1 and $@ are for the stub to expand
printf '#!/bin/sh\ncase "$1" in -qE) exit 2 ;; esac\nexec %q "$@"\n' "$(command -v grep)" >"$work/grepstub/grep"
chmod +x "$work/grepstub/grep"
seam loggrep a grepstub : <<'SETUP'
csvfile a
SETUP
seam_expect "coverage.sh: a search of Maven's log that fails counts as a logged failure" 1 "$unshown"

if [[ $(id -u) != 0 ]]; then
  seam unsearchable "a b" "" : <<'SETUP'
csvfile a
csvfile b
chmod 000 b/target/site/jacoco
SETUP
  seam_expect "coverage.sh: a module whose report directory is not searchable fails the run, naming the module" 1 \
    "ERROR: module b's coverage report cannot be reached: b/target/site/jacoco is not searchable." \
    "Coverage report generated at .coverage.md."
  seam unreadablecsv "a b" "" : <<'SETUP'
csvfile a
csvfile b
chmod 000 b/target/site/jacoco/jacoco.csv
SETUP
  seam_expect "coverage.sh: a report that exists but cannot be read fails the run, naming the module, without a traceback" 1 \
    "ERROR: module b's coverage report b/target/site/jacoco/jacoco.csv cannot be read." \
    "Coverage report generated at .coverage.md."
  [[ $seam_out != *Traceback* ]] || { echo "FAIL coverage.sh: an unreadable report raised a traceback"; fails=$((fails + 1)); }
  seam symlink "a b" "" : <<SETUP
csvfile a
mkdir -p b
csvfile '$work/locked/real'
ln -s '$work/locked/real/target' b/target
chmod 000 '$work/locked'
SETUP
  seam_expect "coverage.sh: a report behind a symbolic link whose target cannot be reached fails the run, naming the module" 1 \
    "ERROR: module b's coverage report cannot be reached: b/target is a symbolic link whose target cannot be reached." \
    "Coverage report generated at .coverage.md."
  seam unreadable "" "" 'mkdir data && chmod 000 data' <<'SETUP'
csvfile .
failreport .
SETUP
  seam_expect "coverage.sh: an unreadable directory elsewhere in the tree fails the run with find's message and still names the failing test class" 1 \
    "./data" "Permission denied" "ERROR: find could not search the whole project for test reports (status 1)" "ERROR: failing tests: x.Fail"
else
  echo "SKIP coverage.sh: the unreadable-directory cases (running as root)"
fi

[[ $fails == 0 ]]
