#!/bin/bash

# Sourced by scripts/java/lint.sh and test.sh after their Maven runs: the checks that are no Maven goal, in one place so
# that make test runs all of lint.sh's (docs/contract.md, "Scripts"; tests/lint_in_test_test.sh compares the two).
# They read what the caller's libraries set (select_modules.sh, get_maven.sh) and, without ONLY, the classpath files its
# build-classpath@unused-methods wrote.

# Skip when the selection leaves the frontend out: the gate is about its committed manifest. In make test it reads the
# files as the tests left them, which can rewrite them (docs/contract.md, "Scripts").
if [[ $FRONTEND_SELECTED == true ]]; then
    python3 -I "$DEVKIT/scripts/java/check_frontend_deps.py" "$FRONTEND_DIR"
fi

# These two need no classpath file, so unlike the unused-method check they run under ONLY too, on the selected modules
# alone.
# shellcheck disable=SC2086 # one argument per module directory
python3 -I "$DEVKIT/scripts/java/tool_named_annotations.py" ${ONLY:+--only} "$JAVA_BIN" $SELECTED
# shellcheck disable=SC2086 # one argument per module directory
python3 -I "$DEVKIT/scripts/java/nullaway_packages.py" ${ONLY:+--only} "$JAVA_BIN" $SELECTED

if [[ -z $ONLY ]]; then
    # shellcheck disable=SC2086 # one argument per module directory
    python3 -I "$DEVKIT/scripts/java/unused_methods.py" "$JAVA_BIN" $SELECTED
else
    echo "Skipping the unused-method check: it needs every module and does not run under ONLY."
fi
