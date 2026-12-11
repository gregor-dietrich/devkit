#!/bin/bash

set -euo pipefail

cd "$PROJECT_ROOT"
# shellcheck source=SCRIPTDIR/../lib/select_modules.sh
. "$DEVKIT/scripts/lib/select_modules.sh"
# shellcheck source=SCRIPTDIR/../lib/get_maven.sh
. "$DEVKIT/scripts/lib/get_maven.sh"
# shellcheck source=SCRIPTDIR/../lib/forced_args.sh
. "$DEVKIT/scripts/lib/forced_args.sh"

REVISION=${REVISION:-1.0.0-SNAPSHOT}

echo "Starting tests${ONLY:+ for $ONLY}..."

# Run Maven from the root using the reactor; ONLY narrows it with -pl.
# DEVKIT_FORCED_TEST (scripts/lib/forced_args.sh): no route sets a name it forces.
# -Dmaven.test.failure.ignore=false makes a red test fail the build from any route.
"${MVN_CMD}" -q verify ${ONLY:+-pl "$ONLY"} -Dquarkus.log.console.enabled=false -Dquarkus.log.file.enabled=false -Drevision="${REVISION}" "${DEVKIT_FORCED_TEST[@]}" -Dmaven.test.failure.ignore=false

echo "Tests completed."
