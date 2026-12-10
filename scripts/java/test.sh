#!/bin/bash

set -euo pipefail

cd "$PROJECT_ROOT"
# shellcheck source=SCRIPTDIR/../lib/select_modules.sh
. "$DEVKIT/scripts/lib/select_modules.sh"
# shellcheck source=SCRIPTDIR/../lib/get_maven.sh
. "$DEVKIT/scripts/lib/get_maven.sh"

REVISION=${REVISION:-1.0.0-SNAPSHOT}

echo "Starting tests${ONLY:+ for $ONLY}..."

# Run Maven from the root using the reactor; ONLY narrows it with -pl.
# -DskipTests=false -Dmaven.test.skip=false -Dmaven.test.skip.exec=false: the command line beats
# MAVEN_ARGS and .mvn/maven.config (scripts/lib/mvn_checked.sh) and, in Maven, a pom property, so none
# of them skips the tests.
"${MVN_CMD}" -q verify ${ONLY:+-pl "$ONLY"} -Dquarkus.log.console.enabled=false -Dquarkus.log.file.enabled=false -Drevision="${REVISION}" -DskipTests=false -Dmaven.test.skip=false -Dmaven.test.skip.exec=false

echo "Tests completed."
