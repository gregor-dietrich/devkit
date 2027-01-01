#!/bin/bash

# devkit's own `make pin-release`, which no consumer target runs (docs/releasing.md): point devkit.toml's [devkit]
# section at the highest release-shaped vX.Y.Z tag on origin and at the commit it peels to, then run
# `make lint-repo GATES=release`.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
# Inherited, as in a git hook, these make git act on another repository (why only these: scripts/java/clean.sh).
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
# shellcheck source=SCRIPTDIR/lib/release_tag.sh
. scripts/lib/release_tag.sh

# The suffixes sort an rc before its final.
refs=$(git -c versionsort.suffix=-rc -c versionsort.suffix=rc ls-remote --tags --refs --sort=-v:refname origin 'refs/tags/v*')
tag=
# The whole name after refs/tags/: a ref such as refs/tags/x/refs/tags/v9.0.0 is not a tag v9.0.0.
while read -r _ ref; do
    if [[ ${ref#refs/tags/} =~ $TAG_RE ]]; then
        tag=${ref#refs/tags/}
        break
    fi
done <<<"$refs"
[[ -n $tag ]] || {
    echo "no release tag (vX.Y.Z) on origin" >&2
    exit 1
}
# The lookup tail-matches too, so the ref name is compared whole again.
peeled=$(git ls-remote origin "refs/tags/$tag^{}")
commit=$(awk -v r="refs/tags/$tag^{}" '$2 == r { print $1 }' <<<"$peeled")
[[ -n $commit ]] || {
    echo "tag $tag has no peeled commit (a lightweight tag?)" >&2
    exit 1
}
sed -i.bak -e "/^\[devkit\]/,/^\[/s/^version = .*/version = \"$tag\"/" \
    -e "/^\[devkit\]/,/^\[/s/^commit = .*/commit = \"$commit\"/" devkit.toml
rm devkit.toml.bak
{ grep -qxF "version = \"$tag\"" devkit.toml && grep -qxF "commit = \"$commit\"" devkit.toml; } || {
    echo "devkit.toml does not pin $tag at $commit: its [devkit] section needs a line starting with 'version = ' and one with 'commit = '" >&2
    exit 1
}
# Cleared, an outer make's flags can neither pick the scripts this runs (-e) nor let a failure pass (-i).
env -u MAKEFLAGS -u MFLAGS -u GNUMAKEFLAGS -u MAKELEVEL -u MAKEFILES make lint-repo GATES=release
