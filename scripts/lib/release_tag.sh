#!/bin/bash

# Sourced by tag.sh and untag.sh: what a release tag looks like, and the latest one.
# A release tag is X.Y.Z, optionally prefixed v and followed by rcN or -rcN, without leading zeros.
# devkitw (which cannot source anything) and the README's bump snippet (v-prefixed tags only) hold their own copies: keep them in step.
# TAG_RE groups: 1 prefix, 2-4 version components, 5 the rc part, 6 its spelling, 7 its number.

num='(0|[1-9][0-9]*)'
TAG_RE="^(v?)${num}\\.${num}\\.${num}((-?rc)${num})?\$"
# shellcheck disable=SC2034 # read by tag.sh and untag.sh, which source this
TAG_SHAPE="X.Y.Z, optionally prefixed v and followed by rcN or -rcN (no leading zeros)"
unset num

# latest_release_tag: the highest release-shaped tag, an rc sorting before its final; none, nothing.
latest_release_tag() {
    local tag tags
    # No process substitution: bash before 5.1 cannot parse one under POSIX mode (POSIXLY_CORRECT, SHELLOPTS=posix)
    tags=$(git -c versionsort.suffix=-rc -c versionsort.suffix=rc for-each-ref \
        --sort=-version:refname --format='%(refname:lstrip=2)' refs/tags) || tags=
    while IFS= read -r tag; do
        if [[ $tag =~ $TAG_RE ]]; then
            echo "$tag"
            return
        fi
    done <<<"$tags"
}
