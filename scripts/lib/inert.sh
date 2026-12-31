#!/bin/bash

# Sourced by tag.sh, branch.sh, release.sh and rebase.sh (rebase.sh for lib/resolve_rev.sh): filter
# the git output they repeat on stderr. Also by java/kill.sh and clean_output.sh, for directory names.

# inert_lines: stdin with each ASCII control character except the line end replaced by ?, and each
# byte 0x80-0x9F with the UTF-8 character it is part of (outside valid UTF-8, non-ASCII bytes next
# to it may go too), line ends kept. git prints a name it cannot read (a directory in a warning)
# as it is, and an 8-bit terminal takes a C1 byte for a control; [:cntrl:] passes it in C and UTF-8
# locales alike. tr and sed rather than a pattern, because bash 3.2's extglob misses matches past
# offset 0. inert_lines is scripts/gate.sh's inert (duplicated in scripts/hooks/pre-push.sh) with
# line ends kept; scripts/hooks/pin-notice.sh and scripts/hooks/stale-base-notice.sh hold drop
# forms. Runs under LC_ALL=C, so the caller's locale changes nothing.
inert_lines() {
    local cb=$'[\200-\277]' lb=$'[\300-\377]' c1=$'[\200-\237]'
    LC_ALL=C tr '\000-\011\013-\037\177' '?' | LC_ALL=C sed -e "s/$lb*$cb*$c1$cb*/?/g"
}
