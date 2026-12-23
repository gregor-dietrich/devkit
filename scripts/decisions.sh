#!/bin/bash

set -euo pipefail

# Check docs/decisions.md's entry format, when the project keeps one (docs/contract.md).

# Inherited, as in a git hook, these make git answer for another repository (why only these: scripts/java/clean.sh).
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
cd "$PROJECT_ROOT"
# shellcheck source=SCRIPTDIR/lib/python.sh
. "$DEVKIT/scripts/lib/python.sh"
python3_floor
exec python3 -I "$DEVKIT/scripts/check_decisions.py"
