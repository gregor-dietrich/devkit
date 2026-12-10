#!/bin/bash

set -euo pipefail

cd "$PROJECT_ROOT"
# shellcheck source=SCRIPTDIR/../lib/select_modules.sh
. "$DEVKIT/scripts/lib/select_modules.sh"
# shellcheck source=SCRIPTDIR/../lib/get_maven.sh
. "$DEVKIT/scripts/lib/get_maven.sh"

REVISION=${REVISION:-1.0.0-SNAPSHOT}

echo "Starting lint checks${ONLY:+ for $ONLY}..."

# Run Maven from the root using the reactor; ONLY narrows it with -pl.
# -Dmaven.test.skip=false: the command line beats MAVEN_ARGS and .mvn/maven.config
# (scripts/lib/mvn_checked.sh) and, in Maven, a pom property, so none of them skips test-compile, and
# with it javac -Werror, Error Prone and NullAway on src/test.
# The plugins are named groupId:artifactId, not by prefix: under -q, a trusted-checksum mismatch on
# a plugin found by prefix surfaces only as "No plugin found for prefix" (docs/contract.md, section
# "Plugin checksums").
spotless=com.diffplug.spotless:spotless-maven-plugin checkstyle=org.apache.maven.plugins:maven-checkstyle-plugin
spotbugs=com.github.spotbugs:spotbugs-maven-plugin pmd=org.apache.maven.plugins:maven-pmd-plugin
"${MVN_CMD}" -q compile test-compile "$spotless:check" "$checkstyle:check" "$checkstyle:check@project" "$spotbugs:check" "$pmd:check" "$pmd:cpd-check" ${ONLY:+-pl "$ONLY"} -Drevision="${REVISION}" -Dmaven.test.skip=false

# Skip when the selection leaves the frontend out: the gate is about its committed manifest.
if [[ $FRONTEND_SELECTED == true ]]; then
    python3 -I "$DEVKIT/scripts/java/check_frontend_deps.py" "$FRONTEND_DIR"
fi

echo "Lint checks completed."
