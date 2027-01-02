#!/bin/bash
# Warn, never fail, when a branch checkout lands on a stale base: a stale base
# carries stale build and gate configuration (the devkit pin included), not
# just stale code. scripts/hooks.sh renders this file into the post-checkout
# hook as a self-contained copy and runs it with the hook's name prepended to
# git's arguments. Two independent warnings, both offline (a hook must not
# touch the network):
#
#   1. HEAD does not contain the last-known tip of the base, origin/HEAD's
#      target (origin/main when origin/HEAD is not set), and the commits it
#      lacks may bring something new (no_new_content below).
#   2. That knowledge is itself old: no sign of a fetch in the last 60
#      minutes, so a clean check 1 proves little.
#
# Check 2 takes every file a fetch or clone leaves behind and calls the
# knowledge fresh if any is recent. FETCH_HEAD is per worktree while the
# remote refs are shared, so a fetch from any worktree counts: this
# worktree's FETCH_HEAD, the common one, and each sibling's. A fresh clone
# writes no FETCH_HEAD but does write origin/HEAD's reflog, and a fetch that
# moves the base writes the base's; both count, and can prove a fetch recent
# but never old. It errs towards silence: any fetch, of any remote or ref,
# counts, and under the reftable ref backend (no reflog files) a fresh clone
# reads as never fetched until its first fetch.
#
# Silent on a file checkout (third argument 0), on a detached HEAD (bisect,
# rebase, looking at an old commit) and without a base ref. It must never
# exit non-zero nor change anything: post-checkout's status becomes the
# checkout's, and a stale base is sometimes deliberate. bash 3.2 (macOS).

# inert: stdin without its ASCII control characters and without each byte
# 0x80-0x9F and the UTF-8 character it is part of (an 8-bit terminal takes such
# a byte for a C1 control; outside valid UTF-8, non-ASCII bytes next to it may
# go too), whatever the locale. devkitw filters the same bytes. Duplicated in
# scripts/hooks/pin-notice.sh; scripts/gate.sh and scripts/hooks/pre-push.sh
# hold a variant that replaces with ?, and scripts/lib/inert.sh one that also
# keeps line ends.
# Here it only tests a name: git admits every byte from 0x80 up in a ref name,
# and the notice prints no name the filter would change. It names such a base
# origin/HEAD, advising refs/remotes/origin/HEAD, which resolves to the tip it
# checked, and such a branch "the checked-out branch"; the git commands, the
# comparison and the reflog path keep the raw names.
inert() {
    local cb=$'[\200-\277]' lb=$'[\300-\377]' c1=$'[\200-\237]'
    LC_ALL=C tr -d '\000-\037\177' | LC_ALL=C sed -e "s/$lb*$cb*$c1$cb*//g"
}

hook="${1:-unknown}"
shift || true
[[ "${3:-}" == "1" ]] || exit 0
git symbolic-ref --quiet HEAD > /dev/null 2>&1 || exit 0

# The full name, stripped by hand: --short shortens it to remotes/origin/main
# beside a local tag or branch origin/main.
base="$(git symbolic-ref --quiet refs/remotes/origin/HEAD 2> /dev/null)" || base=""
base="${base#refs/remotes/}"
from_head=0
[[ -z "$base" ]] || from_head=1
base="${base:-origin/main}"
stale_minutes=60

tip="$(git rev-parse --verify --quiet "refs/remotes/$base^{commit}" 2> /dev/null)" || exit 0
[[ -n "$tip" ]] || exit 0
name_base="$base"
name_short="${base#origin/}"
# The advice names the full ref: a short name can be shadowed by a tag, even one
# the 'git fetch origin' this notice advises brings in.
shown="refs/remotes/$base"
# The fallback origin/main is never altered.
if [[ "$from_head" -eq 1 && "$(printf '%s' "$base" | inert)" != "$base" ]]; then
    name_base="origin/HEAD"
    shown="refs/remotes/origin/HEAD"
    name_short="default branch"
fi

# no_new_content: the tip has the tree of its only merge base with HEAD, and every
# commit HEAD lacks has the tree of one of its parents, as the merge commit of a
# stacked branch's base can have. Merging the tip would then change nothing in
# HEAD. Every commit, not only the tip: a change the base took back may still be
# in HEAD. Several merge bases or none, or a command that fails, is a no.
# rev-list, unlike log, reads no log.* setting and no mailmap. %T names a tree
# without reading it, which a treeless clone would have to fetch. The t before an
# id keeps awk from comparing two ids as numbers.
no_new_content() {
    local fork commits
    fork="$(git merge-base --all "$tip" HEAD 2> /dev/null)" &&
        commits="$(git rev-list --boundary --no-commit-header --format='%m %H %T %P' "HEAD..$tip" 2> /dev/null)" &&
        awk -v tip="$tip" -v fork="$fork" '
            { tree[$2] = "t" $3 }
            $1 == ">" { missing[$2] = $0 }
            END {
                for (commit in missing) {
                    same = 0
                    for (i = split(missing[commit], field, " "); i > 3; i--)
                        if (tree[field[i]] == tree[commit]) same = 1
                    if (!same) exit 1
                }
                exit tree[tip] != tree[fork]
            }' <<< "$commits" 2> /dev/null
}

if ! git merge-base --is-ancestor "$tip" HEAD 2> /dev/null && ! no_new_content; then
    # stripped by hand as base is: --short gives heads/<b> beside a tag <b>
    branch="$(git symbolic-ref --quiet HEAD 2> /dev/null)"
    branch="${branch#refs/heads/}"
    name_branch="${branch:-HEAD}"
    [[ "$(printf '%s' "$branch" | inert)" == "$branch" ]] || name_branch="the checked-out branch"
    echo ""
    echo "WARNING: $name_branch does not contain $name_base (${tip:0:12}), so it is based"
    echo "         on an older $name_short than this clone has already fetched, with"
    echo "         stale build and gate configuration, not just stale code."
    # The default branch itself is brought up to date, never rebased.
    if [[ "$branch" == "${base#origin/}" ]]; then
        echo "         Bring it up to date: git pull --ff-only (or git merge"
        echo "         --ff-only $shown). Noticed by the $hook hook."
    else
        echo "         If that is not deliberate, rebase it: git rebase $shown."
        echo "         Noticed by the $hook hook."
    fi
fi

# A candidate is fresh when it exists and `find -mmin +N` does not select it;
# `find` rather than `stat`, whose flags differ between GNU and BSD.
common="$(git rev-parse --git-common-dir 2> /dev/null)"
fresh=0
seen=0
# An inherited BASHOPTS or SHELLOPTS must not change what the glob below
# matches: failglob would end the part on no match, noglob keep it literal.
shopt -s nullglob
shopt -u failglob
set +f
for evidence in \
    "$(git rev-parse --git-path FETCH_HEAD 2> /dev/null)" \
    "$common/FETCH_HEAD" \
    "$common"/worktrees/*/FETCH_HEAD \
    "$common/logs/refs/remotes/$base" \
    "$common/logs/refs/remotes/origin/HEAD"; do
    [[ -f "$evidence" ]] || continue
    seen=1
    # a find that fails leaves the evidence not fresh
    if stale=$(find "$evidence" -prune -mmin +"$stale_minutes" 2> /dev/null) && [[ -z "$stale" ]]; then
        fresh=1
    fi
done
shopt -u nullglob

if [[ "$fresh" -eq 0 ]]; then
    if [[ "$seen" -eq 0 ]]; then
        age="has never been fetched here (no FETCH_HEAD or origin reflog)"
    else
        age="was last fetched more than $stale_minutes minutes ago"
    fi
    echo ""
    echo "WARNING: $name_base $age,"
    echo "         so this clone's idea of its newest $name_short may itself be stale."
    echo "         Run 'git fetch origin' and re-check. Noticed by the $hook hook."
fi
exit 0
