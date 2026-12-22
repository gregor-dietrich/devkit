#!/bin/bash

set -euo pipefail

cd "$PROJECT_ROOT"
# shellcheck source=SCRIPTDIR/../lib/select_modules.sh
. "$DEVKIT/scripts/lib/select_modules.sh"
# shellcheck source=SCRIPTDIR/../lib/get_maven.sh
. "$DEVKIT/scripts/lib/get_maven.sh"

REVISION=${REVISION:-1.0.0-SNAPSHOT}

echo "Starting clean${ONLY:+ for $ONLY}..."

"${MVN_CMD}" -q clean ${ONLY:+-pl "$ONLY"} -Drevision="${REVISION}"

# Inherited, as in a git hook, these make git answer for another tree. Not all of git's variables: a safe.directory may
# come through GIT_CONFIG_COUNT.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

# kept_because DIR: why DIR may hold more than build output; nothing when git ignores it and tracks nothing in it. Asked
# in DIR's parent, as a module may be a checkout of its own, and without a slash after the name, which git refuses on a
# symbolic link.
kept_because() {
    local parent=${1%/*} name=${1##*/} tracked
    if ! tracked=$(git -C "$parent" ls-files -- "$name" 2>/dev/null); then
        echo "git finds no work tree there, or refuses it (dubious ownership)"
    elif [[ -n $tracked ]]; then
        echo "git tracks files in it"
    elif ! git -C "$parent" check-ignore -q "$name"; then
        echo "git does not ignore it"
    fi
}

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
    reason=$(kept_because "$dir")
    if [[ -z $reason ]]; then
        rm -rf "$dir"
    else
        echo "Kept ${dir#./}: $reason. make clean removes it only when git ignores the directory, not just the files in it, and tracks nothing in it."
    fi
done

echo "Clean completed."
