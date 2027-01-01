#!/bin/bash

# devkit's own `make release`, which no consumer target runs (docs/releasing.md): on origin's main, tag the release
# HEAD's java/parent/pom.xml declares, once confirmed, signed with devkit's release key, check the tag with HEAD's
# devkitw and push it.
# docs/releasing.md lists what it needs, the release key's private key file included.
#   DEVKIT_RELEASE_KEY     that file's path, ~/.ssh/id_devkit when unset
#   DEVKIT_RELEASE_COMMIT  when set, the release commit on main to tag instead of main's tip
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
# Inherited, as in a git hook, these make git act on another repository (why only these: scripts/java/clean.sh).
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
# Before anything switches branches: what is sourced here is compared with main's copy below.
# shellcheck source=SCRIPTDIR/lib/inert.sh
. scripts/lib/inert.sh

fail() {
    echo "$1" >&2
    exit 1
}

# abandon WHY AFTER: delete the local tag, say how that went (AFTER follows a deletion that worked), and fail.
abandon() {
    ! git tag -d "$tag" >/dev/null || fail "$1; deleted local $tag$2"
    fail "$1, and deleting local $tag failed: run git tag -d $tag before any other push"
}

# Fail unless the working tree is clean.
clean_tree() {
    # The same overrides as strictly_clean (scripts/gate.sh); its other screens are left out (docs/releasing.md).
    st=$(git --no-replace-objects -c core.useReplaceRefs=false --no-optional-locks -c core.fsmonitor=false -c core.untrackedCache=false -c core.quotePath=true status --porcelain --untracked-files=all --ignore-submodules=none 2>&1) || {
        printf '%s\n' "$st" | inert_lines >&2
        fail "cannot read the working tree's status (git status failed)"
    }
    [[ -z $st ]] || {
        printf '%s\n' "$st" | inert_lines >&2
        fail "working tree is not clean, or git status cannot read all of it (above)"
    }
}

release() {
    # The audit and the push gate judge this tree: under GATES=release their make would fetch and link the pinned release.
    unset GATES
    ran=$(git hash-object --no-filters scripts/release.sh scripts/lib/inert.sh)
    tmp=$(mktemp -d)
    # The devkitw check's cache in it can be read-only.
    trap 'chmod -R u+w "${tmp:?}" 2>/dev/null || :; rm -rf -- "${tmp:?}"' EXIT
    trap 'exit 1' HUP INT TERM

    git switch -q main
    git pull -q --ff-only origin refs/heads/main
    # What is checked, tagged and pushed is this commit, wherever HEAD points by then.
    commit=$(git rev-parse HEAD)
    [[ $commit == "$(git rev-parse FETCH_HEAD)" ]] || fail "main differs from origin's main"
    # An older clone would release with an outdated script; it is on main's tip now, so the next run has main's.
    on_main=$(git --no-replace-objects rev-parse "$commit:scripts/release.sh" "$commit:scripts/lib/inert.sh" 2>/dev/null) || on_main=
    [[ $ran == "$on_main" ]] ||
        fail "scripts/release.sh or scripts/lib/inert.sh was not main's copy: run the same command again (after undoing any edit to them)"

    if [[ -n ${DEVKIT_RELEASE_COMMIT+x} ]]; then
        { named=$(git --no-replace-objects rev-parse --verify "$DEVKIT_RELEASE_COMMIT^0") &&
            git --no-replace-objects merge-base --is-ancestor "$named" "$commit" &&
            git switch -q --detach "$named"; } ||
            fail "DEVKIT_RELEASE_COMMIT ($DEVKIT_RELEASE_COMMIT) is not on origin's main, or cannot be checked out"
        commit=$named
    fi
    # Right after a patch release main's tip is a merge commit, and holds all of main.
    ! git --no-replace-objects rev-parse --verify --quiet "$commit^2" >/dev/null ||
        fail "HEAD is a merge commit: set DEVKIT_RELEASE_COMMIT to the release commit"
    if [[ -n ${DEVKIT_RELEASE_COMMIT+x} ]]; then
        # Read first, then match: grep -q's early exit would SIGPIPE git, which pipefail reads as no match.
        { changed=$(git --no-replace-objects diff-tree -r --name-only -G'^  <version>' "$commit^" "$commit") &&
            grep -qxF java/parent/pom.xml <<<"$changed"; } ||
            fail "DEVKIT_RELEASE_COMMIT ($DEVKIT_RELEASE_COMMIT) does not change the version in java/parent/pom.xml: it is not the release commit"
    fi

    clean_tree

    # The key, the version and the devkitw come from the commit, which a hidden working-tree edit is not in.
    key=$(git --no-replace-objects -c core.useReplaceRefs=false show "$commit:devkitw" |
        sed -n "s/^signers='devkit-release namespaces=\"git\" \(.*\)'$/\1/p")
    [[ -n $key ]] || fail "devkitw carries no one-line allowed-signers value"
    file=${DEVKIT_RELEASE_KEY:-$HOME/.ssh/id_devkit}
    [[ $(ssh-keygen -y -f "$file" | cut -d' ' -f1,2) == "$key" ]] || fail "$file is not the release key devkitw trusts"
    version=$(git --no-replace-objects -c core.useReplaceRefs=false show "$commit:java/parent/pom.xml" |
        python3 -I -c 'import sys, xml.etree.ElementTree as ET; v = ET.parse(sys.stdin.buffer).getroot().findtext("{http://maven.apache.org/POM/4.0.0}version"); print((v or "").strip() or sys.exit("java/parent/pom.xml declares no <version>"))')
    tag=v$version
    ! git rev-parse --verify --quiet "refs/tags/$tag" >/dev/null ||
        fail "tag $tag already exists in this clone: land the release commit first if java/parent/pom.xml ($version) still names the last release, or delete the tag (git tag -d $tag) if a failed run left it"

    # A minor's upgrade steps are in the file named after the release before it; a tagged file cannot be corrected.
    if [[ $version =~ ^([0-9]+\.[0-9]+)\.0$ ]]; then
        notes=docs/upgrade/from-v${BASH_REMATCH[1]}.x.md
        held=$(git --no-replace-objects ls-tree --name-only "$commit" -- "$notes")
        [[ -z $held ]] ||
            fail "$notes already exists, but $tag is only being released: its steps belong in the file named after the release before it"
    fi

    # Cleared, an outer make's -n or -i cannot skip the audit.
    env -u MAKEFLAGS -u MFLAGS -u GNUMAKEFLAGS -u MAKELEVEL -u MAKEFILES make --no-print-directory audit ||
        fail "make audit failed (above); nothing tagged"

    # A pushed tag is never moved or reused. End of input (Ctrl-D, or no terminal) is no answer.
    echo "Ready to sign and push $tag, of this commit:" >&2
    git --no-replace-objects -c log.showSignature=false show -s --format='  %H %s' "$commit" | inert_lines >&2
    read -r -p "Sign and push it? [y/N] " answer || answer=
    [[ $answer == y ]] || fail "not confirmed; nothing tagged"
    # The audit read the working tree and the push's gate reads it, so it has to be this commit's still.
    [[ $(git rev-parse HEAD) == "$commit" ]] || fail "HEAD moved since the checks; nothing tagged"
    clean_tree

    git -c gpg.format=ssh -c user.signingKey="$file" tag -a -s "$tag" -m "devkit $tag" "$commit"
    # A signer that exits 0 without signing leaves a tag with no signature block (present, not verified, here).
    { obj=$(git --no-replace-objects -c core.useReplaceRefs=false cat-file tag "refs/tags/$tag") &&
        grep -qxF -e '-----BEGIN SSH SIGNATURE-----' <<<"$obj"; } ||
        abandon "tag $tag carries no signature" ", nothing pushed"
    # As a project pinning the new tag would, with an empty cache.
    (git --no-replace-objects -c core.useReplaceRefs=false show "$commit:devkitw" >"$tmp/devkitw" &&
        printf '[devkit]\nurl = "file://%s"\nversion = "%s"\ncommit = "%s"\n' "$(git rev-parse --show-toplevel)" \
            "$tag" "$commit" >"$tmp/devkit.toml" &&
        cd "$tmp" && XDG_CACHE_HOME="$tmp/cache" sh ./devkitw path >/dev/null) ||
        abandon "devkitw check of $tag failed (above)" ", nothing pushed"
    # The full ref: a branch of the same name must not make the push ambiguous.
    # --no-follow-tags: push.followTags=true would send other local annotated tags too.
    git push --no-follow-tags origin "refs/tags/$tag" ||
        abandon "tag push failed" " (check git ls-remote origin refs/tags/$tag before retrying)"
    echo "Pushed tag $tag. Next, from main: make pin-release, in a pull request of its own."
}

# One line, parsed whole before it runs: the branch switches can replace this file, and nothing more is read from it.
release; exit
