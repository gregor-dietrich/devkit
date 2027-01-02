#!/bin/bash

set -euo pipefail

echo "Starting branch operation..."

cd "$PROJECT_ROOT"
# Inherited, as in a git hook, these make git act on another repository (why only these: scripts/java/clean.sh).
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

# shellcheck source=SCRIPTDIR/lib/resolve_rev.sh
. "$DEVKIT/scripts/lib/resolve_rev.sh"
# shellcheck source=SCRIPTDIR/lib/inert.sh
. "$DEVKIT/scripts/lib/inert.sh"

read -r -p "Enter the target branch to create/reset: " TARGET_BRANCH

if [[ -z "$TARGET_BRANCH" ]]; then
    echo "No target branch entered. Exiting." >&2
    exit 1
fi

read -r -p "Enter the source branch to create/reset ${TARGET_BRANCH} from/to [origin/main]: " SOURCE_BRANCH
SOURCE_SHOWN=${SOURCE_BRANCH:-origin/main}
SOURCE_BRANCH=${SOURCE_BRANCH:-refs/remotes/origin/main}

git fetch

# A source naming a ref is used by its full ref, so a local tag or branch of its short name cannot
# win or make git refuse; anything else (HEAD~1, a SHA, a detached HEAD) by its commit, resolved
# where you stand BEFORE the target is checked out (HEAD~1 is the parent of the commit you are on,
# not of the target's tip). A source naming more than one ref, or no commit, is refused before any
# branch changes.
SOURCE_REV=$(resolve_rev "$SOURCE_BRANCH") || {
    echo "Refusing the source ${SOURCE_SHOWN}; no branch changed." >&2
    exit 1
}

if git show-ref --verify --quiet "refs/heads/${TARGET_BRANCH}" || git show-ref --verify --quiet "refs/remotes/origin/${TARGET_BRANCH}"; then
    # The same overrides as strictly_clean (scripts/gate.sh); its other screens are left out, see the contract.
    STATUS=$(git --no-replace-objects -c core.useReplaceRefs=false --no-optional-locks -c core.fsmonitor=false -c core.untrackedCache=false -c core.quotePath=true status --porcelain --untracked-files=no --ignore-submodules=none 2>&1) || {
        printf '%s\n' "$STATUS" | inert_lines >&2
        echo "Cannot read the working tree's status (git status failed)." >&2
        exit 1
    }
    if [[ -n "$STATUS" ]]; then
        printf '%s\n' "$STATUS" | inert_lines >&2
        echo "Uncommitted changes would be lost by the reset to ${SOURCE_SHOWN}, or git status could not read the tree (above): commit or stash the changes, or fix what git names, first." >&2
        exit 1
    fi
    # Only on origin: create it from there by its full ref, since a local tag of
    # its name would win over origin's branch and leave HEAD detached.
    if git show-ref --verify --quiet "refs/heads/${TARGET_BRANCH}"; then
        git checkout "${TARGET_BRANCH}"
    else
        git checkout -b "${TARGET_BRANCH}" --track "refs/remotes/origin/${TARGET_BRANCH}"
    fi
    # --keep refuses where an untracked file is in the way, which --hard would overwrite
    git reset --keep "$SOURCE_REV"
else
    git checkout -b "${TARGET_BRANCH}" "$SOURCE_REV"
fi

# Both pushes name the full ref, so a tag of the same name cannot make them ambiguous.
# --no-follow-tags: push.followTags=true would send other local annotated tags too.
# ls-remote patterns tail-match (y/feature for feature): compare the ref names whole.
REMOTE_HEADS=$(git ls-remote --heads origin "refs/heads/${TARGET_BRANCH}") || {
    echo "Cannot read origin's branches (git ls-remote failed); nothing pushed." >&2
    exit 1
}
REMOTE_NAMES=$(cut -f2 <<<"$REMOTE_HEADS")
if grep -Fxq -e "refs/heads/${TARGET_BRANCH}" <<<"$REMOTE_NAMES"; then
    git push --no-follow-tags --force-with-lease origin "refs/heads/${TARGET_BRANCH}"
else
    git push --no-follow-tags -u origin "refs/heads/${TARGET_BRANCH}"
fi

echo "Branch ${TARGET_BRANCH} pushed successfully."
echo "Branch operation completed."
