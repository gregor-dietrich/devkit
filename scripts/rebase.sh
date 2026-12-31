#!/bin/bash

set -euo pipefail

echo "Starting rebase operation..."

cd "$PROJECT_ROOT"
# Inherited, as in a git hook, these make git act on another repository (why only these: scripts/java/clean.sh).
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

# shellcheck source=SCRIPTDIR/lib/resolve_rev.sh
. "$DEVKIT/scripts/lib/resolve_rev.sh"
# shellcheck source=SCRIPTDIR/lib/inert.sh
. "$DEVKIT/scripts/lib/inert.sh"

git fetch

read -r -p "Enter the branch/commit to rebase against [origin/main]: " REBASE_TARGET
REBASE_SHOWN=${REBASE_TARGET:-origin/main}
REBASE_TARGET=${REBASE_TARGET:-refs/remotes/origin/main}

# The full ref when the target names one; more than one, or no commit, is refused before the rebase.
REBASE_REV=$(resolve_rev "$REBASE_TARGET") || {
    echo "Refusing the target ${REBASE_SHOWN}; no branch changed." >&2
    exit 1
}

echo "Rebasing against: ${REBASE_SHOWN}"
git rebase "$REBASE_REV"

echo "Rebase completed; review it, then push with git push --force-with-lease --force-if-includes."
