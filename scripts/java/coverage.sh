#!/bin/bash

set -euo pipefail

cd "$PROJECT_ROOT"
# shellcheck source=SCRIPTDIR/../lib/select_modules.sh
. "$DEVKIT/scripts/lib/select_modules.sh"
# shellcheck source=SCRIPTDIR/../lib/get_maven.sh
. "$DEVKIT/scripts/lib/get_maven.sh"
# shellcheck source=SCRIPTDIR/../lib/forced_args.sh
. "$DEVKIT/scripts/lib/forced_args.sh"

OPEN_REPORT=false
while getopts "o" opt; do
    case "$opt" in
        o) OPEN_REPORT=true ;;
        *) exit 2 ;;
    esac
done

REVISION=${REVISION:-1.0.0-SNAPSHOT}
REPORT=".coverage.md"
maven_status=0

# Everything this run wrote is newer than the marker; backdated a second because find -newer is
# strict and mtimes are coarse (python3, as touch -d is not portable).
marker=$(mktemp)
trap 'rm -f "$marker" ${found:+"$found"} ${maven_log:+"$maven_log"}' EXIT
found=$(mktemp)
maven_log=$(mktemp)
python3 -I -c 'import os, sys, time; t = time.time() - 1; os.utime(sys.argv[1], (t, t))' "$marker"
# A run that writes no report leaves none of an earlier run behind.
rm -f "$REPORT"

echo "Running tests (including ITs) with JaCoCo${ONLY:+ for $ONLY}..."

# Run Maven from the root using the reactor; ONLY narrows it with -pl. A failing module stops only its
# dependents, and failing tests do not stop Maven, so their reports are read below, and so is a copy of its
# stdout. A tee that fails fails the run, as Maven would.
# DEVKIT_FORCED_TEST (scripts/lib/forced_args.sh): no route sets a name it forces.
"${MVN_CMD}" -q verify --fail-at-end ${ONLY:+-pl "$ONLY"} -DskipITs=false -Drevision="${REVISION}" -Dmaven.test.failure.ignore=true "${DEVKIT_FORCED_TEST[@]}" | tee "$maven_log" || maven_status=$?

echo "Generating coverage report..."

# Test classes whose report from this run, in any module below the root (MODULES need not list it),
# records a failure or an error, or cannot be read, and the test runs that did not finish: surefire and
# failsafe write a marker beside the report directory as a run starts (target/.surefire-reports-run-in-progress)
# and leave it when a test JVM crashed, hit its timeout or did not start. The tests such a JVM had not
# finished have no report, and Maven, told to ignore test failures, only logs the timeout. The marker is the
# plugins' own bookkeeping (RunInProgressMarker), so a bump may rename it: own_timeout_fails in tests/run.sh
# then fails.
# A find that fails (a directory it cannot read, say) still prints the reports it reached; its
# status fails the run below, as the tests it did not reach may be failing ones. Its output goes to a
# file, which failed_tests.py reads by redirect: an empty string piped in would be one empty line.
find_status=0
find . \( -name node_modules -o -name .git \) -prune -o \( -path '*/target/*-reports/TEST-*.xml' -o -path '*/target/*' -name '.*-run-in-progress' \) -newer "$marker" -print > "$found" || find_status=$?
failing=$(python3 -I "$DEVKIT/scripts/java/failed_tests.py" < "$found")

# Where the search shows no failure, Maven's output still may: a later execution writes over a report, and find sees a
# report only in a real target/*-reports. Surefire and failsafe end a line with the first text for every run with failing
# tests or too many flaky ones ("There are test failures." is missing where tests only threw), and with the second for a
# killed fork. Only the line's end is matched: the logger may put a time, a thread or colour before it, and older
# versions word the rest otherwise ("Please refer to", "or other error"). A bump may change the wording: log_only_fails
# in tests/run.sh then fails. Only grep's status 1 means that no line matched.
logged=false
if [ -z "$failing" ]; then
    grep_status=0
    LC_ALL=C grep -qE '( for the individual test results\.|There was a timeout( or other error)? in the fork)$' "$maven_log" || grep_status=$?
    [ "$grep_status" -eq 1 ] || logged=true
fi

# One JaCoCo CSV per selected module (the project root for a monolith) that this run wrote.
# A report that exists but cannot be reached or read fails the run (the module is left out), as
# [ -e ] is false on EACCES and cannot tell it from a missing one: p is the deepest existing ancestor,
# or the first symbolic link, which fails the run too when its target cannot be reached.
set --
csv_failed=false
for module in $SELECTED; do
    csv="$module/target/site/jacoco/jacoco.csv"
    p=$csv
    until [ -e "$p" ] || [ -L "$p" ] || [ "$p" = . ]; do
        case $p in
            */*) p=${p%/*} ;;
            *) p=. ;;
        esac
    done
    if [ "$p" = "$csv" ]; then
        csv_status=0
        if [ ! -f "$csv" ] || [ ! -r "$csv" ]; then
            echo "ERROR: module $module's coverage report $csv cannot be read." >&2
            csv_failed=true
            continue
        fi
        newer=$(find "$csv" -newer "$marker") || csv_status=$?
        if [ "$csv_status" -ne 0 ]; then
            echo "ERROR: module $module's coverage report $csv cannot be read (find status $csv_status)." >&2
            csv_failed=true
        elif [ -n "$newer" ]; then
            set -- "$@" "$csv"
        else
            echo "WARNING: module $module wrote no coverage report this run; it is left out." >&2
        fi
    elif [ -L "$p" ] && [ ! -e "$p" ]; then
        echo "ERROR: module $module's coverage report cannot be reached: $p is a symbolic link whose target cannot be reached." >&2
        csv_failed=true
    elif [ -d "$p" ] && [ ! -x "$p" ]; then
        echo "ERROR: module $module's coverage report cannot be reached: $p is not searchable." >&2
        csv_failed=true
    else
        echo "WARNING: module $module wrote no coverage report this run; it is left out." >&2
    fi
done

coverage_status=0
if [ $# -eq 0 ]; then
    [ "$csv_failed" = true ] || echo "ERROR: no module wrote a coverage report this run." >&2
    coverage_status=1
else
    [ "$maven_status" -eq 0 ] || echo "WARNING: Maven failed (status $maven_status); the report covers only the modules the build reached." >&2
    python3 -I "$DEVKIT/scripts/java/coverage.py" "$REPORT" "$@" || coverage_status=$?
    if [ "$coverage_status" -eq 0 ]; then
        if [ "$OPEN_REPORT" = true ]; then
            xdg-open "$REPORT" 2>/dev/null || open "$REPORT" 2>/dev/null || echo "Cannot open $REPORT" >&2
        fi
        echo "Coverage report generated at $REPORT."
    fi
fi

[ -z "$failing" ] || echo "ERROR: failing tests: $failing" >&2
[ "$logged" = false ] || echo "ERROR: Maven logged failing or too many flaky tests, or a test JVM killed by its timeout; see its output above. No test report shows a failure: .devkit/docs/contract.md, \"Scripts\", has the causes and how to have failing tests named." >&2
[ "$find_status" -eq 0 ] || echo "ERROR: find could not search the whole project for test reports (status $find_status); see its messages above. Failing tests below a directory it could not read are not reported." >&2

# Maven's status, then an incomplete search, failing tests, an unreadable coverage report, the coverage status.
[ "$maven_status" -eq 0 ] || exit "$maven_status"
[ "$find_status" -eq 0 ] || exit 1
[ -z "$failing" ] || exit 1
[ "$logged" = false ] || exit 1
[ "$csv_failed" = false ] || exit 1
exit "$coverage_status"
