#!/bin/bash

# Sourced by the two clean.sh. The caller has unset the variables that lead git to another repository.

# shellcheck source=SCRIPTDIR/inert.sh
. "$DEVKIT/scripts/lib/inert.sh"

# kept_because DIR: why DIR may hold more than build output; nothing when git ignores it and it holds neither a file git
# tracks nor a checkout (a .git: a directory, or the file of a worktree or submodule). git is asked in DIR's parent, as
# that may be a checkout of its own, without a slash after the name, which git refuses on a symbolic link, and with ./
# before it, so that git reads neither an option nor a pathspec's magic in it.
kept_because() {
    local parent=${1%/*} name=./${1##*/} tracked nested
    if ! tracked=$(git -C "$parent" ls-files -- "$name" 2>/dev/null); then
        echo "git finds no work tree there, or refuses it (dubious ownership)"
    elif [[ -n $tracked ]]; then
        echo "git tracks files in it"
    elif ! git -C "$parent" check-ignore -q "$name"; then
        echo "git does not ignore it"
    elif ! nested=$(find "$1" -name .git -prune -print); then
        echo "it cannot be searched for a git checkout" # find's own line says why
    else
        nested=${nested%%$'\n'*}
        [[ -z $nested ]] || echo "it holds a git checkout (${nested#./})"
    fi
}

# clean_output DIR: remove DIR, a path with a slash, or say in one line why it stays.
clean_output() {
    local reason
    reason=$(kept_because "$1")
    if [[ -z $reason ]]; then
        rm -rf -- "$1"
    else
        echo "Kept ${1#./}: $reason. make clean removes it only when git ignores the directory, not just the files in it, and it holds neither a file git tracks nor a checkout." | inert_lines
    fi
}
