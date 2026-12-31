#!/bin/bash

set -euo pipefail

cd "$PROJECT_ROOT"
# shellcheck source=SCRIPTDIR/../lib/select_modules.sh
. "$DEVKIT/scripts/lib/select_modules.sh"
# shellcheck source=SCRIPTDIR/../lib/get_maven.sh
. "$DEVKIT/scripts/lib/get_maven.sh"
# shellcheck source=SCRIPTDIR/../lib/clean_output.sh
. "$DEVKIT/scripts/lib/clean_output.sh"

REVISION=${REVISION:-1.0.0-SNAPSHOT}

echo "Starting clean${ONLY:+ for $ONLY}..."

"${MVN_CMD}" -q clean ${ONLY:+-pl "$ONLY"} -Drevision="${REVISION}"

# Inherited, as in a git hook, these make git answer for another tree. Not all of git's variables: a safe.directory may
# come through GIT_CONFIG_COUNT.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

# What mvn clean leaves behind: Quarkus file logs and the Vaadin frontend build output.
leftovers=()
for module in $SELECTED; do
    leftovers+=("$module/logs")
done
if [[ $FRONTEND_SELECTED == true ]]; then
    leftovers+=("$FRONTEND_DIR/node_modules" "$FRONTEND_DIR/src/main/frontend/generated")
fi
for dir in "${leftovers[@]}"; do
    [[ -e $dir || -L $dir ]] || continue
    clean_output "$dir"
done

echo "Clean completed."
