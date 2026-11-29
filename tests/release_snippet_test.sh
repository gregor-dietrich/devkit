#!/usr/bin/env bash
# Hermetic tests for the release snippet in README.md: the first sh block of
# its "Releasing" section is extracted and run as printed, under bash and,
# when installed, zsh (-f). Per case, a fresh bare origin and a clone of it
# with one commit on main holding a copy of java/parent/pom.xml and a
# devkitw stand-in whose allowed-signers line carries a throwaway SSH key's
# public key (one case uses a copy of the real devkitw instead); the snippet
# signs with that key through DEVKIT_RELEASE_KEY, passing the signing format
# and key itself. git reads no user or system config, ignore or attributes
# file, and not the caller's template directory, and runs no automatic gc or
# maintenance. Prints PASS/FAIL per case.
# Needs git 2.35 or later (2.34.1 signs with SSH, but still creates a tag
# whose signing failed, and its %(contents:subject) keeps the signature
# block), ssh-keygen (OpenSSH 8.1 or later) and python3; zsh is optional, and
# without it the zsh cases are skipped.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# shellcheck disable=SC2046 # one argument per variable name
unset $(git rev-parse --local-env-vars) GIT_CEILING_DIRECTORIES GIT_TEMPLATE_DIR XDG_CONFIG_HOME SSH_AUTH_SOCK
export HOME=$work/home GIT_CONFIG_NOSYSTEM=1 GIT_ATTR_NOSYSTEM=1
export GIT_CONFIG_GLOBAL=$work/gitconfig # never the caller's, nor XDG's
git config --file "$work/gitconfig" maintenance.auto false # no automatic gc or maintenance (zombies under a PID 1 that does not reap)
git config --file "$work/gitconfig" gc.auto 0
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
export LC_ALL=C
mkdir -p "$HOME"
ssh-keygen -q -t ed25519 -N '' -C '' -f "$work/key"
git config --global init.defaultBranch main # no signing config: the snippet passes its own

# The first sh block after the Releasing heading, as printed.
snippet=$(awk '
  /^## Releasing$/ { in_section = 1; next }
  in_section && !in_block && /^```sh$/ { in_block = 1; next }
  in_block && /^```$/ { exit }
  in_block { print }
' "$root/README.md")
if [[ -z $snippet || $snippet != *"tag -a -s"* ]]; then
  echo "FAIL the first sh block after '## Releasing' in README.md is not the tagging snippet" >&2
  exit 1
fi
# The tag the snippet means: v + the version of the pom it reads.
tag=v$(python3 -c 'import sys, xml.etree.ElementTree as ET; print(ET.parse(sys.argv[1]).getroot().findtext("{http://maven.apache.org/POM/4.0.0}version").strip())' "$root/java/parent/pom.xml")

origin=$work/origin.git clone=$work/clone
read -r keytype keyblob _ <"$work/key.pub"
printf 'devkit-release namespaces="git" %s %s\n' "$keytype" "$keyblob" >"$work/signers" # as devkitw's line
fresh() { # a new bare origin and a clone of it, one commit on main
  rm -rf "$origin" "$clone"
  git init -q --bare "$origin"
  git clone -q "$origin" "$clone" 2>/dev/null
  mkdir -p "$clone/java/parent"
  cp "$root/java/parent/pom.xml" "$clone/java/parent/pom.xml"
  printf "signers='%s'\n" "$(<"$work/signers")" >"$clone/devkitw"
  git -C "$clone" add .
  git -C "$clone" commit -q -m one
  git -C "$clone" push -q origin main
}
g() { git -C "$clone" "$@"; }
tags() { git -C "$1" tag -l | sort | tr '\n' ' '; }
shell=() # the shell under test, with its flags; a loop below sets it
run() { # the snippet in the clone; sets rc, out, err and the tags before
  before="$(tags "$origin")|$(tags "$clone")"
  rc=0
  out=$(cd "$clone" && env DEVKIT_RELEASE_KEY="$work/key" "${shell[@]}" -c "$snippet" 2>"$work/err") || rc=$?
  err=$(<"$work/err")
}
untouched() { [[ "$(tags "$origin")|$(tags "$clone")" == "$before" ]]; } # no tag created, locally or on origin
refused() { [[ $rc != 0 && $err == *"$1"* ]] && untouched; }
fails=0
t() { # t NAME COMMAND...: report whether COMMAND succeeds
  local name=$1
  shift
  if "$@"; then
    echo "PASS $name"
  else
    echo "FAIL $name (rc=$rc, stdout: $out, stderr: $err)"
    fails=$((fails + 1))
  fi
}

signed() { # the tag's signature verifies against the throwaway key, split and checked as devkitw does
  g cat-file tag "refs/tags/$tag" >"$work/tagobj" &&
    sed -n '/^-----BEGIN SSH SIGNATURE-----$/,$p' "$work/tagobj" >"$work/sig" &&
    sed '/^-----BEGIN SSH SIGNATURE-----$/,$d' "$work/tagobj" |
    ssh-keygen -Y verify -f "$work/signers" -I devkit-release -n git -s "$work/sig" >/dev/null 2>&1
}
tagged() { # a tag the throwaway key signed, locally and on origin, on origin's tip
  [[ $rc == 0 && "$(tags "$origin")" == "$tag " && "$(tags "$clone")" == "$tag " ]] &&
    [[ $(g cat-file -t "refs/tags/$tag") == tag ]] && signed &&
    [[ $(g tag -l --format='%(contents:subject)' "$tag") == "devkit $tag" ]] &&
    [[ $(g rev-parse "refs/tags/$tag^{commit}") == "$(git -C "$origin" rev-parse main)" ]]
}
case_tags() {
  fresh
  run
  tagged
}
case_other_branch() { # from another branch, main is what gets tagged
  fresh
  g switch -q -c other
  g commit -q --allow-empty -m other
  run
  tagged && [[ $(g symbolic-ref --short HEAD) == main ]]
}
case_shadow_module() { # a module in the clone's root, ignored and so past the clean check, is not imported
  fresh
  echo '*.pyc' >"$clone/.gitignore"
  g add .gitignore
  g commit -q -m ignore
  g push -q origin main
  echo 'raise SystemExit("shadowed")' >"$work/xml.py"
  python3 -c 'import py_compile, sys; py_compile.compile(sys.argv[1], cfile=sys.argv[2])' "$work/xml.py" "$clone/xml.pyc"
  run
  tagged
}
case_dirty() {
  fresh
  echo dirty >>"$clone/devkitw"
  run
  refused "working tree is not clean"
}
case_untracked() {
  fresh
  echo new >"$clone/untracked"
  run
  refused "working tree is not clean"
}
case_staged() {
  fresh
  echo new >"$clone/staged"
  g add staged
  run
  refused "working tree is not clean"
}
case_ignored_elsewhere() { # the tree is judged on main: a file another branch ignores is untracked there
  fresh
  g switch -q -c other
  echo junk >"$clone/.gitignore"
  g add .gitignore
  g commit -q -m ignore
  echo new >"$clone/junk"
  run
  refused "working tree is not clean"
}
case_untracked_hidden() { # the config does not hide untracked files from the gate
  fresh
  g config status.showUntrackedFiles no
  echo new >"$clone/untracked"
  run
  refused "working tree is not clean"
}
case_exists() { # an existing tag is explained, not left to git's fatal
  local obj
  fresh
  g tag "$tag"
  g push -q origin "$tag"
  obj=$(g rev-parse "refs/tags/$tag")
  run
  refused "tag $tag already exists in this clone: land the release commit first if java/parent/pom.xml (${tag#v}) still names the last release, or delete the tag (git tag -d $tag) if a failed run left it" &&
    [[ $err != *"fatal:"* && $(g rev-parse "refs/tags/$tag") == "$obj" &&
      $(git -C "$origin" rev-parse "refs/tags/$tag") == "$obj" ]]
}
case_exists_local() { # a tag a failed run left, which origin lacks, gets the same refusal
  fresh
  g tag "$tag"
  run
  refused "tag $tag already exists in this clone" && [[ $err != *"fatal:"* ]]
}
case_exists_remote() { # a tag only origin holds is not seen: the push is rejected, and the new local tag deleted
  local obj
  fresh
  g tag "$tag"
  g push -q origin "$tag"
  obj=$(g rev-parse "refs/tags/$tag")
  g tag -d "$tag" >/dev/null
  run
  [[ $rc != 0 && $err == *"tag push failed; deleted local $tag"* && -z $(tags "$clone") &&
    $(git -C "$origin" rev-parse "refs/tags/$tag") == "$obj" ]]
}
case_branch_named() { # a branch named like the tag does not make the push ambiguous
  fresh
  g branch "$tag"
  run
  tagged
}
case_push_fails() { # a rejected push leaves no tag behind, locally either
  fresh
  printf '#!/bin/sh\nexit 1\n' >"$origin/hooks/pre-receive"
  chmod +x "$origin/hooks/pre-receive"
  run
  refused "tag push failed; deleted local $tag (check git ls-remote origin refs/tags/$tag before retrying)"
}
case_sign_fails() { # a tag that cannot be signed is not created, and nothing is pushed or deleted
  fresh
  g config gpg.ssh.program false
  run
  [[ $rc != 0 && $err == *"unable to sign the tag"* && $err != *"tag push failed"* ]] && untouched
}
case_delete_fails() { # a deletion that fails is not reported as done
  fresh
  printf '#!/bin/sh\n: >"%s"\nexit 1\n' "$clone/.git/refs/tags/$tag.lock" >"$origin/hooks/pre-receive"
  chmod +x "$origin/hooks/pre-receive"
  run
  [[ $rc != 0 && $err != *"deleted local"* && "$(tags "$clone")" == "$tag " && -z $(tags "$origin") ]]
}
case_no_signers() { # a devkitw without the allowed-signers line
  fresh
  echo other >"$clone/devkitw"
  g commit -q -am no-signers
  g push -q origin main
  run
  refused "devkitw carries no one-line allowed-signers value"
}
case_no_version() { # a pom without a version of its own
  fresh
  sed -i.bak '/<version>/d' "$clone/java/parent/pom.xml" && rm "$clone/java/parent/pom.xml.bak"
  g commit -q -am no-version
  g push -q origin main
  run
  refused "java/parent/pom.xml declares no <version>"
}
case_wrong_key() { # devkitw's real line is not the throwaway key's
  fresh
  cp "$root/devkitw" "$clone/devkitw"
  g commit -q -am real-devkitw
  g push -q origin main
  run
  refused "is not the release key devkitw trusts"
}
case_ahead() { # an unpushed commit on main is not origin's main
  fresh
  echo two >"$clone/two"
  g add two
  g commit -q -m two
  run
  refused "main differs from origin's main"
}

shells=(bash)
if command -v zsh >/dev/null; then
  shells+=(zsh)
else
  echo "SKIP zsh: not installed"
fi
for sh in "${shells[@]}"; do
  shell=("$sh")
  [[ $sh == zsh ]] && shell+=(-f) # no startup files but the global zshenv
  t "$sh: tags and pushes a signed annotated tag" case_tags
  t "$sh: tags main when run from another branch" case_other_branch
  t "$sh: a branch named like the tag does not stop the push" case_branch_named
  t "$sh: an ignored module in the clone's root is not imported" case_shadow_module
  t "$sh: refuses a tree with a modified file" case_dirty
  t "$sh: refuses a tree with a staged file" case_staged
  t "$sh: refuses a tree with an untracked file" case_untracked
  t "$sh: refuses a tree with an untracked file under status.showUntrackedFiles=no" case_untracked_hidden
  t "$sh: refuses a file that only another branch ignores" case_ignored_elsewhere
  t "$sh: an existing tag is explained" case_exists
  t "$sh: a tag only the clone holds is explained" case_exists_local
  t "$sh: a tag only origin holds is rejected at the push, leaving no local tag" case_exists_remote
  t "$sh: a rejected push leaves no local tag" case_push_fails
  t "$sh: a tag that cannot be signed is not created" case_sign_fails
  t "$sh: a local tag that cannot be deleted is not reported deleted" case_delete_fails
  t "$sh: refuses a devkitw without an allowed-signers line" case_no_signers
  t "$sh: refuses a pom without a version" case_no_version
  t "$sh: refuses a key that is not the one devkitw trusts" case_wrong_key
  t "$sh: refuses when main is ahead of origin's" case_ahead
done

[[ $fails == 0 ]] || {
  echo "$fails case(s) failed"
  exit 1
}
