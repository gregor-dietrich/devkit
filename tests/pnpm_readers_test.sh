#!/usr/bin/env bash
# Tests for tests/pnpm_readers.py, which compares the readers of scripts/java/check_frontend_deps.py with the
# YAML parser pnpm bundles, @zkochan/js-yaml, from devkit's tests/pnpm-yaml/ closure, which
# scripts/lib/node_closure.sh installs once into the caller's cache (node, npm and, the first time, the npm
# registry). The tree's reader must pass at the fixed seeds, and at the count the copies run at, as the control:
# a copy of it with one part undone, run on those very files, fails with findings, so that a change to a reader that
# lets pnpm see another name or version fails the test. Each undone part replaces text that must occur exactly once.
# Prints PASS/FAIL per case.
set -euo pipefail

uncache() { chmod -R u+w "$@" 2>/dev/null || :; rm -rf "$@"; } # the caches are read-only, directories too
root=$(cd "$(dirname "$0")/.." && pwd)
# Physical, as the other tests: two steps, so set -e catches a failed mktemp.
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
trap 'uncache "$work"' EXIT
export DEVKIT=$root
# shellcheck source=SCRIPTDIR/../scripts/lib/node_closure.sh
. "$root/scripts/lib/node_closure.sh"
node_closure "$root/tests/pnpm-yaml" js-yaml "pnpm reader tests" >/dev/null
parser=${NODE_TOOL%/.bin/*}/@zkochan/js-yaml
reader=$root/scripts/java/check_frontend_deps.py
tool=$root/tests/pnpm_readers.py
fails=0

# start NAME ARGS...: run the tool with ARGS in the background, its output and status in $work/NAME.{out,rc}.
start() {
  local name=$1
  shift
  (
    rc=0
    python3 "$tool" "$@" >"$work/$name.out" 2>&1 || rc=$?
    echo "$rc" >"$work/$name.rc"
  ) &
}

# expect NAME LABEL WANT-STATUS TEXT...: the run NAME ended with WANT-STATUS and said every TEXT, and no traceback.
# Only the case raises may hold a reader that crashed: an undone part that breaks the reader shows nothing.
expect() {
  local name=$1 label=$2 want=$3 rc out text ok=true
  shift 3
  rc=$(<"$work/$name.rc")
  out=$(<"$work/$name.out")
  for text in "$@"; do [[ $out == *"$text"* ]] || ok=false; done
  [[ $name == raises || $out != *"the reader raised"* ]] || ok=false
  if [[ $rc == "$want" && $ok == true && $out != *Traceback* ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label: exit $rc, want $want and each of [$*] in:"
    printf '%s\n' "$out"
    fails=$((fails + 1))
  fi
}

# revert NAME OLD NEW [OLD NEW]...: $work/NAME/check_frontend_deps.py is the tree's reader with each OLD, which must
# occur exactly once, replaced by its NEW. A refactor of the reader that moves OLD fails the case instead of making
# it pass.
revert() {
  mkdir -p "$work/$1"
  python3 -I - "$reader" "$work/$1/check_frontend_deps.py" "${@:2}" <<'EOF' || {
import sys

source, target, *pairs = sys.argv[1:]
text = open(source, encoding="utf-8").read()
for old, new in zip(pairs[::2], pairs[1::2], strict=True):
    if text.count(old) != 1:
        sys.exit(f"{old!r} occurs {text.count(old)} times in {source}, not once: update the case")
    text = text.replace(old, new)
open(target, "w", encoding="utf-8").write(text)
EOF
    echo "FAIL undoing the part $1"
    fails=$((fails + 1))
  }
}

# The fixed seeds, with the count the tree's reader is run at, and the smaller one the undone parts are, at seed 1:
# the files of a part's case are those of the control.
seeds=(1 2)
full=20000
small=10000

for seed in "${seeds[@]}"; do
  start "tree$seed" "$reader" "$parser" --seed "$seed" --count "$full"
done
start control "$reader" "$parser" --seed 1 --count "$small"

# One undone part per case. A merge key and a flow value below dependencies: are undone together, as neither shows
# alone: the map a merge key needs is a flow value, and a flow value under a package's own name makes the reader
# record text that is no version, which fails the check for a pinned name anyway.
declare -A part_label=(
  [hash]='the "#" that opens a comment inside a flow collection'
  [reset]="the reset of the fields state at a section key"
  [range]="the rule that an exact prerelease or build version is no range"
  [ascii]="the refusal of an override key outside ASCII, whose spaces pnpm trims"
  [cr]="the refusal of a lone carriage return, which ends a line for pnpm"
  [merge]="the refusals of a merge key and a flow value below dependencies:"
  [setting]="the refusal of the setting pnpmfile"
  [field]="the refusal of dependencies: below a packages: entry"
  [patch]="the patch_hash clause of strip_peers"
  [depth]="the parenthesis depth check of strip_peers"
  [leading]="the refusal of a leading --- without a second document"
  [lockversion]="the count of lockfileVersion lines"
  [importers]="the importers: check"
  [config]="the config document's names in the first return value"
  [union]="the first return value"
  [ranges]="the shape a range must have"
)
revert hash $'char == "#" and text[i - 1] in " ,:[]{}\'\\""' 'char == "#" and text[i - 1] in " "'
revert reset 'doc.section, doc.closed, doc.entry, doc.fields, doc.prev = key, False, False, False, 0' \
  'doc.section, doc.closed, doc.entry, doc.prev = key, False, False, 0'
revert range '(?:[-+][0-9A-Za-z.+-]+)?$)' '$)'
revert ascii $'\n                    or not name.isascii()  # pnpm trims more than spaces' ''
revert cr 'if "\r" in text:' 'if False:'
revert merge 'doc.name in ("", "<<")' 'doc.name in ("",)' ' or parsed.value[:1] in ("[", "{"):' ':'
revert setting 'cacheDir storeDir configDependencies pnpmfile"' 'cacheDir storeDir configDependencies"'
revert field '"bundledDependencies".split()' '"bundledDependencies dependencies".split()'
revert patch ' or "(patch_hash=" in suffix else base' ' else base'
revert depth 'if depth < 0 or (' 'if ('
revert leading 'if reader.leading and len(docs) < 2:' 'if False:'
revert lockversion 'if doc.versions != 1:' 'if False:'
revert importers ' or "importers" not in docs[-1].seen:' ':'
revert config 'for doc in docs:' 'for doc in docs[-1:]:'
revert union 'return found, docs[-1].found' 'return {}, docs[-1].found'
revert ranges '[\^~<>=v ]*[0-9][^:/@]*"' '.*"'
for part in "${!part_label[@]}"; do
  start "$part" "$work/$part/check_frontend_deps.py" "$parser" --seed 1 --count "$small"
done

# wrap NAME FUNCTION BASES EXCEPTION: a copy of the tree's reader whose FUNCTION raises EXCEPTION from its call after
# the first BASES, which the tool reads before the generated files.
wrap() {
  mkdir "$work/$1"
  {
    cat "$reader"
    printf '\n_calls = iter(range(%s))\n_%s = %s\n\n\n' "$3" "$2" "$2"
    printf 'def %s(path):\n    if next(_calls, None) is None:\n        raise %s("refused")\n' "$2" "$4"
    printf '    return _%s(path)\n' "$2"
  } >"$work/$1/check_frontend_deps.py"
}
wrap refuses read_lines 3 ValueError
wrap refuses-workspace read_workspace_overrides 1 ValueError
wrap raises read_workspace_overrides 1 RuntimeError
mkdir "$work/noload"
echo 'def (' >"$work/noload/check_frontend_deps.py"
for name in refuses refuses-workspace raises; do
  start "$name" "$work/$name/check_frontend_deps.py" "$parser" --count 1000
done
start noload "$work/noload/check_frontend_deps.py" "$parser" --count 10
mkdir "$work/empty"
echo '{}' >"$work/empty/package.json"
start noparser "$reader" "$work/nonexistent" --count 10
start badparser "$reader" "$work/empty" --count 10
start noreader "$work/nonexistent.py" "$parser" --count 10
start nocount "$reader" "$parser" --count 0
wait

for seed in "${seeds[@]}"; do
  expect "tree$seed" "the tree's reader agrees with pnpm's parser at seed $seed" 0 "pnpm readers agree" "seed $seed"
done
expect control "the tree's reader agrees at the count the undone parts run at" 0 "pnpm readers agree" "seed 1"
for part in "${!part_label[@]}"; do
  expect "$part" "without ${part_label[$part]}, seed 1 fails" 1 "findings; to reproduce:"
done
expect refuses "a reader that refuses all but the bases fails the floor" 1 \
  "files were accepted by both sides, fewer than"
expect refuses-workspace "a reader whose workspace function refuses all but its base fails the workspace floor" 1 \
  "only" "workspace files were accepted by both sides, fewer than"
expect raises "a reader that raises RuntimeError is a finding" 1 \
  "findings; to reproduce:" "the reader raised RuntimeError("
expect noload "a reader file that does not load fails" 2 "does not load"
expect noparser "a parser directory that does not exist fails" 2 "is not the directory of an installed @zkochan/js-yaml"
expect badparser "a parser directory that does not load fails with node's message" 2 \
  "exited 1" "Cannot find module"
expect noreader "a reader that is not a file fails" 2 "is not a file"
expect nocount "a count of 0 fails" 2 "--count must be positive"

((fails == 0)) || exit 1
