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

echo "Starting lint checks${ONLY:+ for $ONLY}..."

# Run Maven from the root using the reactor; ONLY narrows it with -pl.
# DEVKIT_FORCED_LINT (scripts/lib/forced_args.sh): no route sets a name it forces, so none skips
# test-compile, and with it javac -Werror, Error Prone and NullAway on src/test.
# The plugins are named groupId:artifactId, not by prefix: under -q, a trusted-checksum mismatch on
# a plugin found by prefix surfaces only as "No plugin found for prefix" (docs/contract.md, section
# "Plugin checksums").
spotless=com.diffplug.spotless:spotless-maven-plugin checkstyle=org.apache.maven.plugins:maven-checkstyle-plugin
spotbugs=com.github.spotbugs:spotbugs-maven-plugin pmd=org.apache.maven.plugins:maven-pmd-plugin
goals=(compile test-compile)
if [[ -z $ONLY ]]; then
    # The unused-method check reads the classpath file of build-classpath, which only this run may have written
    # (unused_methods.py), and the tool-named annotations check finds the modules by it. The dependency plugin is named
    # with its version too, the one check_frontend_deps.py pins (DEPENDENCY_GET): a project may manage another for its
    # own use. java/parent/pom.xml pins the configuration of the execution unused-methods as a whole, so no -D,
    # .mvn/maven.config or pom property changes the file.
    dependency=$(dependency_plugin "$DEVKIT")
    # shellcheck disable=SC2086 # SELECTED is space-separated module directories
    python3 -I "$DEVKIT/scripts/java/unused_methods.py" --prepare $SELECTED
    goals+=("$dependency:build-classpath@unused-methods")
fi
"${MVN_CMD}" -q "${goals[@]}" "$spotless:check" "$checkstyle:check" "$checkstyle:check@project" "$spotbugs:check" "$pmd:check" "$pmd:cpd-check" ${ONLY:+-pl "$ONLY"} -Drevision="${REVISION}" "${DEVKIT_FORCED_LINT[@]}"

# Skip when the selection leaves the frontend out: the gate is about its committed manifest.
if [[ $FRONTEND_SELECTED == true ]]; then
    python3 -I "$DEVKIT/scripts/java/check_frontend_deps.py" "$FRONTEND_DIR"
fi

# Needs no classpath file, so unlike the unused-method check it runs under ONLY too, on the selected modules alone.
# shellcheck disable=SC2086 # one argument per module directory
python3 -I "$DEVKIT/scripts/java/tool_named_annotations.py" ${ONLY:+--only} "$JAVA_BIN" $SELECTED

if [[ -z $ONLY ]]; then
    # shellcheck disable=SC2086 # one argument per module directory
    python3 -I "$DEVKIT/scripts/java/unused_methods.py" "$JAVA_BIN" $SELECTED
else
    echo "Skipping the unused-method check: it needs every module and does not run under ONLY."
fi

echo "Lint checks completed."
