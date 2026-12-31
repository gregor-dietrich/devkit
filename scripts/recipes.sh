#!/bin/bash

set -euo pipefail

# Check that the project replaces no recipe of a devkit target (docs/contract.md, "Repository gates"):
# make only warns when a later rule does, so a project's own `test` recipe would pass every gate.
# make reads the Makefile for the goals of make gate and pre-push, for a rule that depends on them, and
# -o takes each as done, its prerequisites too, so no goal's recipe runs. Not -q or a MAKECMDGOALS=
# override: make 4.4 hands both on to a $(shell $(MAKE) ...) in the Makefile, which can break it.
cd "$PROJECT_ROOT"

# An outer make's flags must not steer the read, and LC_ALL=C keeps the warnings untranslated.
unset MAKEFLAGS MFLAGS GNUMAKEFLAGS MAKELEVEL MAKEFILES
export LC_ALL=C
ignored='^(.*):[0-9]+: warning: ignoring old (recipe|commands) for target '

# Fail closed on a make whose wording this does not know.
probe=$(printf 'x:\n\t@:\nx:\n\t@:\n' | make -o x -f - x 2>&1) || :
grep -Eq "$ignored" <<<"$probe" || {
  printf '%s\n' "$probe" "ERROR: make's warning for a replaced recipe is not recognised, so none can be found" >&2
  exit 1
}

output=$(make -o lint-repo -o test lint-repo test 2>&1) || {
  printf '%s\n' "$output" "ERROR: make cannot read the project's Makefile, so replaced recipes cannot be checked" >&2
  exit 1
}

# devkits FILE: FILE, as make names it, is one of devkit's make files, however the include spells it and
# wherever .devkit leads; a project's own make/common.mk is not.
devkits() { [[ $1 -ef $DEVKIT/make/${1##*/} || $1 -ef .devkit/make/${1##*/} ]]; }

# make prints the pair in a row: the rule that replaces, then the one replaced.
replaced='' previous=''
while IFS= read -r line; do
  if [[ $line =~ $ignored ]] && devkits "${BASH_REMATCH[1]}"; then replaced+=$previous$'\n'$line$'\n'; fi
  previous=$line
done <<<"$output"
[[ -z $replaced ]] || {
  printf '%s' "$replaced" >&2
  echo "ERROR: a recipe of devkit's is replaced; rename the project's target, or make it a prerequisite of devkit's (docs/contract.md, \"Make\")" >&2
  exit 1
}
