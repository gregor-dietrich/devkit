#!/bin/bash

set -euo pipefail

# Acts on the whole project and ignores ONLY.
cd "$PROJECT_ROOT"
# shellcheck source=SCRIPTDIR/../lib/clean_output.sh
. "$DEVKIT/scripts/lib/clean_output.sh"

# Inherited, as in a git hook, these make git answer for another repository (why only these: scripts/java/clean.sh).
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

echo "Removing Python caches and build output..."
# Never enters the root's .git or .devkit, a .venv or node_modules at any depth, or another
# checkout: a directory holding a .git (a worktree's .git file, a nested clone's .git
# directory) is pruned, but one inside a directory removed here goes with it. Tools alone write the
# caches; a dist or *.egg-info may hold files of the project's own, so git is asked first, and one
# that stays is not entered.
find . -mindepth 1 \
    \( -path ./.git -o -path ./.devkit -o -name .venv -o -name node_modules \
    -o \( -type d -exec test -e '{}/.git' \; \) \) -prune \
    -o \( -type d \( -name __pycache__ -o -name .pytest_cache -o -name .ruff_cache \) \
    -o -type f \( -name .coverage -o -name '.coverage.*' \) \) -prune -exec rm -rf -- {} + \
    -o -type d \( -name '*.egg-info' -o -name dist \) -prune -print0 |
    while IFS= read -r -d '' dir; do clean_output "$dir"; done

echo "Clean completed."
