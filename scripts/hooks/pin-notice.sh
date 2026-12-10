#!/bin/bash
# Say, never fail, when a checkout, merge or rewrite moved the devkit pin away
# from what .devkit links to. scripts/hooks.sh renders this file into the
# post-checkout, post-merge and post-rewrite hooks as a self-contained copy
# and runs it with the hook's name prepended to git's arguments.
#
# It runs on a mere checkout, so it executes nothing the work tree supplies:
# devkit.toml is read as data, with the sed program devkitw's reader runs but
# under LC_ALL=C (devkitw runs it in the caller's locale), so a byte invalid
# there cannot blank a value; and only when it is a regular file, not a
# symlink. `make check` (devkitw) does the relinking.
# It must never exit non-zero: post-checkout's status becomes the checkout's.

hook="${1:-unknown}"
shift || true
# post-checkout's third argument is 0 for a file checkout (`git checkout --
# path`), which this skips.
[[ "$hook" != "post-checkout" || "${3:-1}" != "0" ]] || exit 0

root="$(git rev-parse --show-toplevel 2> /dev/null)" || exit 0
cd "$root" || exit 0
[[ -f devkit.toml && ! -L devkit.toml ]] || exit 0

# key NAME: the double-quoted value of NAME in the [devkit] table, else empty.
key() {
  s='[[:space:]]*'
  LC_ALL=C sed -n -e "/^$s\[devkit\]/,/^$s\[/!d" \
    -e "s/^$s$1$s=$s\"\([^\"]*\)\".*/\1/p" devkit.toml | head -n 1
}
# inert: stdin without its ASCII control characters and without each byte
# 0x80-0x9F and the UTF-8 character it is part of (an 8-bit terminal takes such
# a byte for a C1 control; outside valid UTF-8, non-ASCII bytes next to it may
# go too), whatever the locale. scripts/hooks/stale-base-notice.sh holds a copy;
# scripts/gate.sh and scripts/hooks/pre-push.sh hold a variant that replaces
# with ?, scripts/lib/inert.sh one that also keeps line ends, and the README's
# tagging snippet one that drops all but line ends; devkitw filters the same
# bytes.
inert() {
  local cb=$'[\200-\277]' lb=$'[\300-\377]' c1=$'[\200-\237]'
  LC_ALL=C tr -d '\000-\037\177' | LC_ALL=C sed -e "s/$lb*$cb*$c1$cb*//g"
}
commit="$(key commit)"
[[ "$commit" =~ ^[0123456789abcdef]{40}$ ]] || exit 0
version="$(key version | inert)"
linked="$(readlink .devkit 2> /dev/null)" || linked=""
linked="${linked%/}"
linked="${linked##*/}"
[[ "$linked" != "$commit" ]] || exit 0
# The cut counts characters in the caller's locale, bytes in C: either way the
# filter runs after it.
other="$(printf '%s' "${linked:0:12}" | inert)"

printf '%s\n' "NOTE: devkit.toml now pins devkit $version (${commit:0:12}), but .devkit points at ${other:-nothing}; run 'make check' to fetch and relink it before an IDE re-imports the pom."
exit 0
