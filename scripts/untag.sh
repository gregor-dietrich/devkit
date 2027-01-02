#!/bin/bash

set -euo pipefail

echo "Starting untagging operation..."

cd "$PROJECT_ROOT"
# Inherited, as in a git hook, these make git act on another repository (why only these: scripts/java/clean.sh).
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

git fetch origin

# shellcheck source=SCRIPTDIR/lib/release_tag.sh
. "$DEVKIT/scripts/lib/release_tag.sh"
LATEST_TAG=$(latest_release_tag)

# End of input (Ctrl-D, or no terminal) is no answer, not the default.
read -r -p "Enter the tag to delete${LATEST_TAG:+ [${LATEST_TAG}]}: " VERSION || [[ -n "$VERSION" ]] || {
    echo "No answer; nothing deleted." >&2
    exit 1
}
VERSION=${VERSION:-$LATEST_TAG}
if [[ -z "$VERSION" ]]; then
    echo "No tag given; nothing deleted." >&2
    exit 1
fi

if [[ ! "$VERSION" =~ $TAG_RE ]]; then
    echo "Refusing tag '${VERSION}': a release tag is ${TAG_SHAPE}; nothing deleted." >&2
    exit 1
fi

# Probe origin before anything is deleted: a failing probe deletes nothing at all.
REMOTE_TAGS=$(git ls-remote --tags origin "refs/tags/${VERSION}") || {
    echo "Cannot read origin's tags (git ls-remote failed); nothing deleted." >&2
    exit 1
}
# ls-remote patterns tail-match (x/refs/tags/1.0.0 for 1.0.0): compare the ref names whole.
REMOTE_NAMES=$(cut -f2 <<<"$REMOTE_TAGS")

echo "Deleting tag ${VERSION}..."

# Origin first: when the push fails, the local tag is kept.
if grep -Fxq -e "refs/tags/${VERSION}" <<<"$REMOTE_NAMES"; then
    # --no-follow-tags: push.followTags=true would send other local annotated tags along.
    # --no-recurse-submodules: under push.recurseSubmodules=only git pushes nothing here, and exits 0.
    git push --no-follow-tags --no-recurse-submodules origin ":refs/tags/${VERSION}" || {
        echo "Push failed; the local tag ${VERSION} is kept. Run make untag again once origin takes the push." >&2
        exit 1
    }
    echo "Tag ${VERSION} deleted from remote."
else
    echo "Tag ${VERSION} not found on remote."
fi

if git show-ref --verify --quiet "refs/tags/${VERSION}"; then
    git tag -d "$VERSION" || {
        echo "Deleting the local tag ${VERSION} failed: run git tag -d ${VERSION} before any other push, which could send it to origin." >&2
        exit 1
    }
    echo "Tag ${VERSION} deleted locally."
else
    echo "Tag ${VERSION} not found locally."
fi

echo "Untagging operation completed."
