#!/usr/bin/env bash
# Tests for scripts/lint_python.sh with the real ruff and pyright, from the tools cache (downloaded
# from github.com and the npm registry where missing): each case runs the script of a scratch copy
# of the tree's git-listed files, untracked ones that are not ignored included. But for the clean
# tree's, a copy's only Python is one clean file beside what the case plants, so no verdict depends
# on the tree's own. The download case is offline: a stub curl serves bytes whose hash is wrong into
# a cache of its own. Prints PASS/FAIL per case.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
# The download case's cache holds nothing sealed unless the case fails.
trap 'chmod -R u+w "$work" 2>/dev/null || :; rm -rf -- "${work:?}"' EXIT
# shellcheck disable=SC2046 # one argument per variable name
unset $(git rev-parse --local-env-vars)
fails=0

mkdir "$work/bin"
# shellcheck source=SCRIPTDIR/../scripts/lib/tree.sh
. "$root/scripts/lib/tree.sh"
listed "$root" "$work/tree"
cp -R "$work/tree" "$work/small"
find "$work/small" -name '*.py' -exec rm {} +
printf 'x = 1\n' >"$work/small/scripts/clean.py"

# copy NAME [TREE]: a fresh copy of TREE (default: the one-file tree), its path in $copy
copy() {
  copy=$work/$1
  cp -R "$work/${2-small}" "$copy"
}

# lint [VAR=VALUE...]: the script of $copy; sets out and rc
lint() {
  rc=0
  out=$(env "$@" "$copy/scripts/lint_python.sh" 2>&1) || rc=$?
}

verdict() { # verdict LABEL COMMAND...: PASS when COMMAND succeeds
  local label=$1
  shift
  if "$@"; then
    echo "PASS $label"
  else
    echo "FAIL $label: exit $rc"
    printf '%s\n' "$out"
    fails=$((fails + 1))
  fi
}

# refused TEXT...: the run failed, ending in its ERROR line, and printed every TEXT
refused() {
  local text
  ((rc != 0)) && [[ ${out##*$'\n'} == "ERROR: lint-python: "* ]] || return 1
  for text; do [[ $out == *"$text"* ]] || return 1; done
}

# passed N: the run passed on N files, saying only that
passed() {
  ((rc == 0)) && [[ $out =~ ^"lint-python: ruff "[^\ ]+" passed on $1 Python files, pyright "[^\ ]+" on $1"$ ]]
}

copy unused
printf 'import os\n' >"$copy/scripts/unused.py"
lint
verdict "an unused import fails, naming the file" refused unused-import scripts/unused.py:1

copy encoding
printf 'with open("x") as f:\n    f.read()\n' >"$copy/tests/encoding.py"
lint
verdict "open() without encoding fails, naming the file" refused unspecified-encoding tests/encoding.py:1

copy unformatted
printf 'x  =  1\n' >"$copy/scripts/unformatted.py"
lint
verdict "an unformatted file fails, naming the file" refused "would be reformatted" scripts/unformatted.py:1

printf 'import os\n' >"$copy/scripts/unused.py"
lint
verdict "ruff format runs although ruff check failed" refused unused-import scripts/unused.py:1 scripts/unformatted.py:1

copy mistyped
printf 'x: int = "a"  # type: ignore\n' >"$copy/scripts/mistyped.py"
lint
verdict "a type error fails, naming the file, whatever a type: ignore says" \
  refused reportAssignmentType scripts/mistyped.py:1
printf 'import os\n' >"$copy/scripts/unused.py"
lint
verdict "ruff failing does not keep pyright from running" \
  refused unused-import scripts/unused.py:1 reportAssignmentType "ruff and pyright failed"

copy unread
printf 'x = 1\n' >"$copy/.gitea/unread.py"
lint
verdict "a Python file that ruff checks and pyright leaves out fails" \
  refused "Found 1 source file" "checked fewer files than ruff's 2"

copy unknown
sed -i.orig 's/"reportUnusedExpression"/"reportUnusedExpresion"/' "$copy/pyrightconfig.json"
lint
verdict "a setting pyright does not know fails" refused 'unrecognized setting "reportUnusedExpresion"'

mkdir "$work/site"
touch "$work/site/planted_elsewhere.py"
copy elsewhere
printf 'import planted_elsewhere\n\nprint(planted_elsewhere)\n' >"$copy/scripts/imports.py"
lint PYTHONPATH="$work/site"
verdict "PYTHONPATH does not resolve an import for pyright" refused reportMissingImports scripts/imports.py:1
printf 'import yaml\n\nprint(yaml)\n' >"$copy/scripts/imports.py"
lint
verdict "a pyright warning, such as an import of a package it only has stubs for, fails" \
  refused "warning: " reportMissingModuleSource scripts/imports.py:1

copy fixtures
printf 'import os\nx  =  1\ny: int = "a"\n' >"$copy/tests/fixtures/planted.py"
lint
verdict "a finding under tests/fixtures passes" passed 1

rm "$copy/scripts/clean.py"
lint
verdict "a tree with no Python file to check fails" refused "no Python file"

copy variable
printf 'import os\n' >"$copy/scripts/unused.py"
lint RUFF_OUTPUT_FILE="$work/diverted"
verdict "RUFF_OUTPUT_FILE does not take the findings away" refused unused-import scripts/unused.py:1

# shellcheck disable=SC2016 # the stub expands its own arguments
printf '#!/bin/sh\n%s\n' '[ "$1" != --help ] || exit 0' \
  'while [ $# -gt 0 ]; do [ "$1" != -o ] || echo wrong >"$2"; shift; done' >"$work/bin/curl"
chmod +x "$work/bin/curl"
lint PATH="$work/bin:$PATH" XDG_CACHE_HOME="$work/cache"
verdict "a download with a wrong hash is refused" refused "sha256 mismatch"
verdict "nothing of it is placed" test -z "$(ls -A "$work/cache/devkit/tools")"

# Counted without either tool's configuration, so that an exclusion grown too wide fails.
copy clean tree
n=$(find "$copy" -name '*.py' -not -path "$copy/tests/fixtures/*" -not -path "$copy/jscpd/controls/*" | grep -c .)
lint
verdict "the clean tree passes, each of its Python files checked" passed "$n"

((fails == 0))
