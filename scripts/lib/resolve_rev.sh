#!/bin/bash

# Sourced by branch.sh and rebase.sh, which source lib/inert.sh too: resolve a source or target
# the user typed.
# A short name like origin/main loses to a local tag or branch of that name, so the
# full ref is used wherever git would otherwise pick, or refuse, by its own rules.

# resolve_rev NAME: prints an existing full ref (refs/...) that peels to a commit, or else a bare
# commit id (40 or 64 hex digits): NAME that names no ref (a SHA, HEAD~1, :/msg, a detached HEAD)
# is resolved to its commit where the caller stands, as is an exact full ref that git warns
# about by name (refs/remotes/origin/main beside a tag refs/tags/refs/remotes/origin/main).
# Anything else is refused with status 1, git's own stderr (if any, repeated through inert_lines,
# as it can name a ref with a C1 byte) and then the reason on stderr. A refs/ NAME that is an
# exact ref is taken as it is; any other NAME is probed with core.warnAmbiguousRefs=true whatever
# the repository's config says, and any stderr from the probe refuses it.
resolve_rev() {
    local err ref oid rc=0
    if [[ $1 == refs/* ]] && git show-ref --verify --quiet "$1"; then
        ref=$1
    else
        err=$(git -c core.warnAmbiguousRefs=true rev-parse --verify --symbolic-full-name "$1" 2>&1 >/dev/null) || rc=$?
        [[ -z "$err" ]] || printf '%s\n' "$err" | inert_lines >&2 || :
        if ((rc != 0)); then
            echo "$1 names no commit." >&2
            return 1
        fi
        if [[ -n "$err" ]]; then
            echo "Refusing $1: git warned about it (above). If it names more than one ref, type one in full, e.g. refs/remotes/origin/main." >&2
            return 1
        fi
        ref=$(git -c core.warnAmbiguousRefs=true rev-parse --verify --symbolic-full-name "$1" 2>/dev/null) || ref=
        [[ $ref == refs/* ]] || ref=
    fi
    if [[ -n $ref ]]; then
        # the commit of the exact ref where git warns about its name: git checkout -b dies on it
        # beside a tag refs/tags/<ref>
        oid=$(git show-ref --verify --hash "$ref" 2>/dev/null) &&
            oid=$(git rev-parse --verify --quiet "$oid^{commit}" 2>/dev/null) || oid=
        [[ -z $(git -c core.warnAmbiguousRefs=true rev-parse --verify "$ref^{commit}" 2>&1 >/dev/null) ]] || ref=
    else
        oid=$(git rev-parse --verify --quiet "$1" 2>/dev/null) &&
            oid=$(git rev-parse --verify --quiet "$oid^{commit}" 2>/dev/null) || oid=
    fi
    if ! [[ $oid =~ ^[0-9a-f]{40}([0-9a-f]{24})?$ ]]; then
        echo "$1 names no commit." >&2
        return 1
    fi
    echo "${ref:-$oid}"
}
