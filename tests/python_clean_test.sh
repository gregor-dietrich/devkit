#!/usr/bin/env bash
# Tests for scripts/python/clean.sh: a temp project holding every cache and
# build output it removes, next to what it must leave alone (a .venv or
# node_modules at any depth, the .devkit link's target, a nested checkout,
# sources, a dist or *.egg-info that git tracks files in or does not ignore, or
# that a checkout is nested in), with an ONLY that names no module, which clean
# ignores, and git's variables naming another repository; then a project outside
# a git work tree. Prints PASS/FAIL per path.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT
# shellcheck disable=SC2046 # one argument per variable name
unset $(git rev-parse --local-env-vars) GIT_TEMPLATE_DIR
export HOME=$work/home GIT_CEILING_DIRECTORIES=$work GIT_CONFIG_NOSYSTEM=1 GIT_ATTR_NOSYSTEM=1 XDG_CONFIG_HOME=$work/xdg-config
export GIT_CONFIG_GLOBAL=$work/gitconfig # never the caller's, nor XDG's
git config --file "$work/gitconfig" maintenance.auto false # no automatic gc or maintenance (zombies under a PID 1 that does not reap)
git config --file "$work/gitconfig" gc.auto 0
fails=0

gone=(
  src/pkg/__pycache__ packages/core/tests/__pycache__ .pytest_cache packages/core/.pytest_cache
  .ruff_cache src/pkg.egg-info src/x.egg-info ./-x.egg-info dist packages/core/dist .coverage packages/core/.coverage.host.1234
)
tracked=(web/dist src/demo.egg-info src/:x.egg-info) # git reads :x... as x...
unignored=("tools/my dist/dist" tools/new.egg-info)
escaped=$'tools/e\033c.egg-info'
nested=(site/dist lib/y.egg-info) # two clones two levels down, and a worktree's .git file
kept=(
  src/pkg/__init__.py .venv/lib/__pycache__ .venv/dist node_modules/x/__pycache__
  web/node_modules/x/dist pkg/.venv/x/__pycache__
  wt/.git wt/__pycache__ wt/.coverage clone/.git/HEAD clone/src/__pycache__ ../devkit/__pycache__
  "${tracked[@]}" "${unignored[@]}" "$escaped"
  site/dist/f site/dist/a/clone/.git/HEAD site/dist/b/clone/.git/HEAD lib/y.egg-info/wt/.git
)
fill() { # fill DIR PATH...: each PATH below DIR, a file or a directory holding f
  local path dir=$1
  shift
  for path; do
    case $path in
      *.coverage* | *.py | */.git | */HEAD | */f) mkdir -p "$(dirname "$dir/$path")" && touch "$dir/$path" ;;
      *) mkdir -p "$dir/$path" && touch "$dir/$path/f" ;;
    esac
  done
}
run() { # run DIR [VAR=value...]: clean.sh on DIR, its output in $out; ends the test when it fails
  out=$(env "${@:2}" DEVKIT="$root" PROJECT_ROOT="$1" ONLY=nosuchmodule "$root/scripts/python/clean.sh" 2>&1) || {
    echo "FAIL clean.sh exited non-zero:"
    printf '%s\n' "$out"
    exit 1
  }
}
ok() { # ok LABEL COMMAND...: report whether COMMAND succeeds
  local label=$1
  shift
  if "$@"; then echo "PASS $label"; else echo "FAIL $label, output: $out" && fails=$((fails + 1)); fi
}
missing() { [[ ! -e $1 ]]; }
says() { [[ $'\n'$out$'\n' == *$'\n'"Kept $1: $2. make clean removes it only when "*$'\n'* ]]; }
says_one_of() { says "$1" "it holds a git checkout ($2)" || says "$1" "it holds a git checkout ($3)"; } # find's order is the directory's

proj=$work/proj
fill "$proj" "${gone[@]}" "${kept[@]}"
ln -s "$work/devkit" "$proj/.devkit"
git init -q "$proj"
printf '%s\n' dist/ '*.egg-info/' '!/tools/**' >"$proj/.gitignore"
git -C "$proj" --literal-pathspecs add -f "${tracked[@]}"
git init -q "$work/other"
run "$proj" GIT_DIR="$work/other/.git" GIT_WORK_TREE="$work/other" GIT_INDEX_FILE="$work/none"
for path in "${gone[@]}"; do ok "removes $path" missing "$proj/$path"; done
for path in "${kept[@]}" .devkit; do ok "keeps $path" test -e "$proj/$path"; done
for path in "${tracked[@]}"; do ok "says why it keeps $path" says "$path" "git tracks files in it"; done
for path in "${unignored[@]}"; do ok "says why it keeps $path" says "$path" "git does not ignore it"; done
ok "says why it keeps ${nested[0]}, naming one checkout" says_one_of "${nested[0]}" site/dist/{a,b}/clone/.git
ok "says why it keeps ${nested[1]}" says "${nested[1]}" "it holds a git checkout (lib/y.egg-info/wt/.git)"
ok "replaces a control character in the name it says" says "tools/e?c.egg-info" "git does not ignore it"
ok "names nothing else" test "$(grep -c ^Kept <<<"$out")" = 8

plain=$work/plain
fill "$plain" dist .ruff_cache
run "$plain"
ok "outside a work tree, removes .ruff_cache" missing "$plain/.ruff_cache"
ok "outside a work tree, keeps dist" test -e "$plain/dist/f"
ok "outside a work tree, says why it keeps dist" says dist "git finds no work tree there, or refuses it (dubious ownership)"

[[ $fails == 0 ]]
