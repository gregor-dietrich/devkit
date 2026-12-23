#!/bin/bash

# devkit's own `make lint-python`, part of its `make lint-repo`: `ruff check`,
# `ruff format --check` and pyright on the tree this script is in, with its ruff.toml and
# pyrightconfig.json. A failure of one does not keep the next from running; the exit status is 1 if
# any failed or left something unchecked.
#
# ruff is downloaded once per platform into the tools cache, and its release tarball is checked
# against the sha256 pinned below before anything unpacks it (scripts/lib/fetch.sh). The Linux
# builds are the musl ones, which are static, so one serves every libc. pyright is the Node
# closure in tests/pyright (scripts/lib/node_closure.sh), which needs node and npm on PATH.
#
# Bumping ruff: set `version`; fetch that release's ruff-<target>.tar.gz.sha256 for each of the
# four targets; cross-check each hash against the release API's per-asset `digest`
# (api.github.com/repos/astral-sh/ruff/releases/tags/<version>); update all four arms in one
# commit. Bumping pyright: its closure's package.json and lockfile (README, "Gating devkit
# itself").
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=SCRIPTDIR/lib/fetch.sh
. "$root/scripts/lib/fetch.sh"

die() {
  echo "ERROR: lint-python: $*" >&2
  exit 1
}

version=0.17.8
case "$(uname -s)/$(uname -m)" in
  Linux/x86_64) platform=linux_x64 target=x86_64-unknown-linux-musl sha256=fdd7fac9ac7658db5c045c6683438e08e3f524f9bad68ed7e898b96e3915b96e ;;
  Linux/aarch64 | Linux/arm64) platform=linux_arm64 target=aarch64-unknown-linux-musl sha256=4c2f3c40d424e66fb888fad9b4fdae1f08459f45ddd09bb5b517cbdeac41e2aa ;;
  Darwin/x86_64) platform=darwin_x64 target=x86_64-apple-darwin sha256=5e195932481573e33ff329a081bf115d0f6aa551d81375810e6a23dcdedf6fb4 ;;
  Darwin/arm64) platform=darwin_arm64 target=aarch64-apple-darwin sha256=4a03725c823daa642e533db3a50b8d76b11149626ec39b0bcc1ad4b356704f5b ;;
  *) die "devkit pins no ruff build for $(uname -s)/$(uname -m)" ;;
esac

tools=${XDG_CACHE_HOME:-$HOME/.cache}/devkit/tools
case $tools in /*) ;; *) die "tools cache $tools is not an absolute path" ;; esac
dir=$tools/ruff-$version-$platform
ruff=$dir/ruff-$target/ruff
if [[ ! -e $ruff ]]; then
  [[ ! -e $dir && ! -L $dir ]] || die "$dir has no ruff; remove it (chmod -R u+w '$dir'; rm -rf '$dir') and retry"
  url=https://github.com/astral-sh/ruff/releases/download/$version/ruff-$target.tar.gz
  echo "lint-python: downloading ruff $version ($platform)"
  fetch_sealed lint-python "$url" "$sha256" "$dir" "ruff-$target/ruff" || exit 1
fi

# RUFF_OUTPUT_FILE and its like would change what the gate prints or how it ends.
# shellcheck disable=SC2086 # variable names, one word each
unset ${!RUFF_@}
# ruff resolves the relative patterns of a --config file against the working directory.
cd "$root"
flags=(--no-cache --config "$root/ruff.toml")

files=$("$ruff" check "${flags[@]}" --show-files) || die "ruff cannot list the files to check; fix what it says above"
# ruff.toml is listed too.
n=$(grep -c '\.py$' <<<"$files") || :
((n)) || die "ruff would check no Python file under $root; see why with: cd '$root' && '$ruff' check --show-files"

ruff_failed='' pyright_failed=''
"$ruff" check "${flags[@]}" --quiet || ruff_failed=1
"$ruff" format "${flags[@]}" --check --quiet || ruff_failed=1

DEVKIT=$root # not the release's, which make GATES=release exports
# shellcheck source=SCRIPTDIR/lib/node_closure.sh
. "$DEVKIT/scripts/lib/node_closure.sh"
node_closure "$DEVKIT/tests/pyright" pyright lint-python
# --stats says how many files were found, which nothing else in the text output does. --pythonpath
# names no interpreter, so neither the machine's packages nor PYTHONPATH resolve an import.
rc=0
out=$("$NODE_TOOL" --project "$root/pyrightconfig.json" --pythonpath /dev/null --warnings --stats 2>&1) || rc=$?
m=$(sed -nE 's/^Found ([1-9][0-9]*) source files?$/\1/p' <<<"$out")
# pyright passes a setting it does not know, saying only "Config ...", and leaves out what its
# exclude names or a dot directory holds. It may check more than ruff, which skips what git ignores.
if ((rc != 0 || m < n)) || [[ $'\n'$out == *$'\nConfig '* ]]; then
  sed '/^Analysis stats$/,$d' <<<"$out" >&2
  pyright_failed=1
fi

[[ -z $ruff_failed ]] || die "ruff${pyright_failed:+ and pyright} failed (above). Fix by hand what this leaves:" \
  "cd '$root' && '$ruff' check --fix --exit-zero && '$ruff' format"
[[ -z $pyright_failed ]] || die "pyright failed, ignored a setting or checked fewer files than ruff's $n (above)"
echo "lint-python: ruff $version passed on $n Python files, $(grep -m 1 '^pyright ' <<<"$out") on $m"
