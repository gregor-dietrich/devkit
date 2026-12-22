#!/bin/bash

set -euo pipefail

cd "$PROJECT_ROOT"
# shellcheck source=SCRIPTDIR/../lib/select_modules.sh
. "$DEVKIT/scripts/lib/select_modules.sh"
# shellcheck source=SCRIPTDIR/../lib/get_maven.sh
. "$DEVKIT/scripts/lib/get_maven.sh"
# shellcheck source=SCRIPTDIR/../lib/forced_args.sh
. "$DEVKIT/scripts/lib/forced_args.sh"
# shellcheck source=SCRIPTDIR/../lib/tree.sh
. "$DEVKIT/scripts/lib/tree.sh"

REVISION=${REVISION:-1.0.0-SNAPSHOT}

echo "Starting tests${ONLY:+ for $ONLY}..."

if [[ -z $ONLY ]]; then
    # Before the tests, so that a bad devkit.toml entry or JAVA_VERSION does not wait for them (as in lint.sh).
    dependency=$(dependency_plugin "$DEVKIT")
    # shellcheck disable=SC2086 # SELECTED is space-separated module directories
    python3 -I "$DEVKIT/scripts/java/unused_methods.py" --prepare $SELECTED
fi

# Run Maven from the root using the reactor; ONLY narrows it with -pl.
# DEVKIT_FORCED_TEST (scripts/lib/forced_args.sh): no route sets a name it forces.
# -Dmaven.test.failure.ignore=false makes a red test fail the build from any route.
"${MVN_CMD}" -q verify ${ONLY:+-pl "$ONLY"} -Drevision="${REVISION}" "${DEVKIT_FORCED_TEST[@]}" -Dmaven.test.failure.ignore=false

# The checks of lint.sh that verify does not bind, after the tests as verify's own gates are. build-classpath is no
# goal of the run above: after package it names a sibling module by its jar, not by target/classes, and the
# unused-method check would no longer see a dependency on a module it does not read. test-compile, as in lint.sh: it
# lets a module's tests depend on a sibling's test-jar, which the reactor resolves only from that phase on.
if [[ -z $ONLY ]]; then
    "${MVN_CMD}" -q test-compile "$dependency:build-classpath@unused-methods" -Drevision="${REVISION}" "${DEVKIT_FORCED_LINT[@]}"
fi
# shellcheck source=SCRIPTDIR/../lib/class_checks.sh
. "$DEVKIT/scripts/lib/class_checks.sh"

echo "Tests completed."
