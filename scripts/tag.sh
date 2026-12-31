#!/bin/bash

set -euo pipefail

echo "Starting tagging operation..."

cd "$PROJECT_ROOT"
# Inherited, as in a git hook, these make git act on another repository (why only these: scripts/java/clean.sh).
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

# shellcheck source=SCRIPTDIR/lib/release_tag.sh
. "$DEVKIT/scripts/lib/release_tag.sh"
# shellcheck source=SCRIPTDIR/lib/inert.sh
. "$DEVKIT/scripts/lib/inert.sh"

# devkit's floor is git 2.36; 10# keeps a leading zero from reading as octal.
GIT_VERSION=$(git version) || GIT_VERSION=
if [[ ! "$GIT_VERSION" =~ ^git\ version\ ([0-9]+)\.([0-9]+) ]] ||
    ((10#${BASH_REMATCH[1]} < 2 || (10#${BASH_REMATCH[1]} == 2 && 10#${BASH_REMATCH[2]} < 36))); then
    echo "make tag needs git 2.36 or later; this is ${GIT_VERSION:-an unreadable git version}." >&2
    exit 1
fi

# Fetching origin brings the tags on its branches for the suggestion.
git fetch origin

# Release from the default branch's tip, as the remote reports it now.
REMOTE_HEAD=$(git ls-remote --symref origin HEAD)
REMOTE_TIP=$(awk '$2 == "HEAD" {print $1}' <<<"$REMOTE_HEAD")
REMOTE_BRANCH=$(awk '$1 == "ref:" && $3 == "HEAD" {sub("^refs/heads/", "", $2); print $2}' <<<"$REMOTE_HEAD")
if [[ -z "$REMOTE_TIP" ]]; then
    echo "Cannot read origin's default branch tip (git ls-remote --symref origin HEAD)." >&2
    exit 1
fi
if [[ "$(git rev-parse HEAD)" != "$REMOTE_TIP" ]]; then
    echo "HEAD is not the tip of origin's default branch${REMOTE_BRANCH:+ $(printf '%s' "$REMOTE_BRANCH" | inert_lines)}: check out and pull it." >&2
    exit 1
fi
# The same overrides as strictly_clean (scripts/gate.sh); its other screens are left out, see the contract.
STATUS=$(git --no-replace-objects -c core.useReplaceRefs=false --no-optional-locks -c core.fsmonitor=false -c core.untrackedCache=false -c core.quotePath=true status --porcelain --untracked-files=all --ignore-submodules=none 2>&1) || {
    printf '%s\n' "$STATUS" | inert_lines >&2
    echo "Cannot read the working tree's status (git status failed)." >&2
    exit 1
}
if [[ -n "$STATUS" ]]; then
    printf '%s\n' "$STATUS" | inert_lines >&2
    echo "The working tree is not clean (untracked files included), or git status cannot read all of it (above): commit or stash, or fix what git names." >&2
    exit 1
fi

LATEST_TAG=$(latest_release_tag)

# An rc gets its number incremented, a final its patch; no tag, no suggestion.
SUGGESTION=
if [[ "$LATEST_TAG" =~ $TAG_RE ]]; then
    if [[ -n "${BASH_REMATCH[5]}" ]]; then
        SUGGESTION="${BASH_REMATCH[1]}${BASH_REMATCH[2]}.${BASH_REMATCH[3]}.${BASH_REMATCH[4]}${BASH_REMATCH[6]}$((BASH_REMATCH[7] + 1))"
    else
        SUGGESTION="${BASH_REMATCH[1]}${BASH_REMATCH[2]}.${BASH_REMATCH[3]}.$((BASH_REMATCH[4] + 1))"
    fi
fi

# REVISION (set by a release script) skips the prompt.
VERSION=${REVISION:-}
if [[ -z "$VERSION" ]]; then
    # End of input (Ctrl-D, or no terminal) is no answer, not the suggestion.
    read -r -p "Enter the new tag${SUGGESTION:+ [${SUGGESTION}]}: " VERSION || [[ -n "$VERSION" ]] || {
        echo "No answer; nothing tagged." >&2
        exit 1
    }
    VERSION=${VERSION:-$SUGGESTION}
fi

if [[ ! "$VERSION" =~ $TAG_RE ]]; then
    echo "Refusing tag '${VERSION}'${REVISION:+ (from REVISION)}: a release tag is ${TAG_SHAPE}." >&2
    exit 1
fi

echo "Creating and pushing tag ${VERSION}..."

# Deletes the local tag; prints the clause for the message saying how that went.
drop_local_tag() {
    if git tag -d "$VERSION" >/dev/null; then
        echo "the local tag ${VERSION} is deleted again"
    else
        echo "deleting the local tag failed (git tag -d ${VERSION})"
    fi
}

git tag -a -s "${VERSION}" -m "Release ${VERSION}" "$REMOTE_TIP"
# A signer that exits 0 without signing leaves a tag with no signature block; push only one that has
# one (present, not verified). Read first, then match: grep -q's early exit would SIGPIPE cat-file,
# which pipefail reads as unsigned. No replace ref may show another object than the one pushed.
TAG_OBJECT=$(git --no-replace-objects -c core.useReplaceRefs=false cat-file tag "refs/tags/${VERSION}") || TAG_OBJECT=
if ! grep -qxE -e '-----BEGIN (PGP SIGNATURE|PGP MESSAGE|SSH SIGNATURE|SIGNED MESSAGE)-----' <<<"$TAG_OBJECT"; then
    echo "Tag ${VERSION} carries no signature; $(drop_local_tag), nothing pushed." >&2
    exit 1
fi
# The full ref: a branch of the same name must not make the push ambiguous.
# --no-follow-tags: push.followTags=true would send other local annotated tags too.
git push --no-follow-tags origin "refs/tags/${VERSION}" || {
    echo "Push failed; $(drop_local_tag). Origin may hold the tag anyway: check git ls-remote origin refs/tags/${VERSION} before retrying." >&2
    exit 1
}

echo "Tagging operation completed."
