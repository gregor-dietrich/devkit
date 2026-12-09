#!/usr/bin/env bash
# Hermetic tests for the release snippet in README.md: the first sh block of
# its "Releasing" section is extracted and run as printed, under bash and,
# when installed, zsh (-f). Per case, a fresh bare origin and a clone of it
# with one commit on main holding a copy of java/parent/pom.xml and a copy of
# the real devkitw whose signers line carries a throwaway SSH key's public key
# (swap_signers, tests/swap_signers.sh); the snippet signs with that key
# through DEVKIT_RELEASE_KEY, passing the signing format and key itself, and
# runs that devkitw before the push. git reads no user or system config,
# ignore or attributes file, and not the caller's template directory, and runs
# no automatic gc or maintenance; devkitw's cache root (XDG_CACHE_HOME) is the
# test's own. Prints PASS/FAIL per case.
# Needs git 2.35 or later (2.34.1 signs with SSH, but still creates a tag
# whose signing failed, and its %(contents:subject) keeps the signature
# block), ssh-keygen (OpenSSH 8.1 or later) and python3; zsh is optional, and
# without it the zsh cases are skipped.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'chmod -R u+w "$work" 2>/dev/null || :; rm -rf "$work"' EXIT
# shellcheck disable=SC2046 # one argument per variable name
unset $(git rev-parse --local-env-vars) GIT_CEILING_DIRECTORIES GIT_TEMPLATE_DIR XDG_CONFIG_HOME SSH_AUTH_SOCK
export HOME=$work/home GIT_CONFIG_NOSYSTEM=1 GIT_ATTR_NOSYSTEM=1
export XDG_CACHE_HOME=$work/cache # never the caller's: devkitw's cache root
export GIT_CONFIG_GLOBAL=$work/gitconfig # never the caller's, nor XDG's
git config --file "$work/gitconfig" maintenance.auto false # no automatic gc or maintenance (zombies under a PID 1 that does not reap)
git config --file "$work/gitconfig" gc.auto 0
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
export LC_ALL=C
mkdir -p "$HOME"
ssh-keygen -q -t ed25519 -N '' -C '' -f "$work/key"
ssh-keygen -q -t ed25519 -N '' -C '' -f "$work/otherkey"
# shellcheck source=SCRIPTDIR/swap_signers.sh
. "$root/tests/swap_signers.sh"
swap_signers "$root/devkitw" "$work/devkitw" "$work/key.pub" # once: `t` runs a case where set -e is off
# A signer that signs git's buffer (the last argument) with the other key, whatever key git names.
# shellcheck disable=SC2016 # the $ are the stub's own
printf '#!/bin/sh\nfor a; do last=$a; done\nexec ssh-keygen -Y sign -n git -f '\''%s'\'' "$last"\n' "$work/otherkey" >"$work/othersign" && chmod +x "$work/othersign"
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
fresh() { # a new bare origin and a clone of it, one commit on main; the snippet's TMPDIR and the cache emptied
  chmod -R u+w "$work/tmp" "$work/cache" 2>/dev/null || : # a sealed cache is read-only
  rm -rf "$origin" "$clone" "$work/tmp" "$work/cache"
  mkdir "$work/tmp" # the snippet's TMPDIR: it must leave nothing in it
  git init -q --bare "$origin"
  git clone -q "$origin" "$clone" 2>/dev/null
  mkdir -p "$clone/java/parent"
  cp "$root/java/parent/pom.xml" "$clone/java/parent/pom.xml"
  cp "$work/devkitw" "$clone/devkitw"
  git -C "$clone" add .
  git -C "$clone" commit -q -m one
  git -C "$clone" push -q origin main
}
g() { git -C "$clone" "$@"; }
tags() { git -C "$1" tag -l | sort | tr '\n' ' ' || echo tag-list-failed; } # a failing git tag -l prints tag-list-failed, which no assertion expects
shell=() # the shell under test, with its flags; a loop below sets it
run() { # the snippet in the clone; sets rc, out, err and the tags before
  before="$(tags "$origin")|$(tags "$clone")"
  rc=0
  out=$(cd "${rundir:-$clone}" && env DEVKIT_RELEASE_KEY="$work/key" TMPDIR="$work/tmp" "${shell[@]}" -c "$snippet" 2>"$work/err") || rc=$?
  err=$(<"$work/err")
}
no_tmp() { ! compgen -G "$work/tmp/*" >/dev/null; } # nothing left in the snippet's TMPDIR
untouched() { [[ $before != *tag-list-failed* && "$(tags "$origin")|$(tags "$clone")" == "$before" ]]; } # no tag created, locally or on origin
refused() { [[ $rc != 0 && $err == *"$1"* ]] && untouched && no_tmp; }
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
tagged() { # [ORIGIN_TAGS [CLONE_TAGS]]: a tag the throwaway key signed, locally and on origin, on origin's main (tag lists as `tags` prints them, default "$tag ")
  [[ $rc == 0 && "$(tags "$origin")" == "${1-$tag }" && "$(tags "$clone")" == "${2-$tag }" ]] &&
    [[ $(g cat-file -t "refs/tags/$tag") == tag ]] && signed &&
    [[ $(g tag -l --format='%(contents:subject)' "$tag") == "devkit $tag" ]] &&
    [[ $(g rev-parse "refs/tags/$tag^{commit}") == "$(git -C "$origin" rev-parse refs/heads/main)" ]] && no_tmp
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
    $(git -C "$origin" rev-parse "refs/tags/$tag") == "$obj" ]] && no_tmp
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
  [[ $rc != 0 && $err == *"unable to sign the tag"* && $err != *"tag push failed"* &&
    $err != *"devkitw check"* ]] && untouched && no_tmp
}
case_delete_fails() { # a deletion that fails is not reported as done
  fresh
  printf '#!/bin/sh\n: >"%s"\nexit 1\n' "$clone/.git/refs/tags/$tag.lock" >"$origin/hooks/pre-receive"
  chmod +x "$origin/hooks/pre-receive"
  run
  [[ $rc != 0 && $err != *"deleted local"* && $err == *"deleting local $tag failed: run git tag -d $tag before any other push"* &&
    "$(tags "$clone")" == "$tag " && -z $(tags "$origin") ]] && no_tmp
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
case_quoted_status() { # the status lines the snippet repeats quote a file name's C1 bytes, whatever core.quotePath says
  fresh
  g config core.quotePath false
  : >"$clone/"$'a\xc2\x9bb'
  [[ $(g status --porcelain) == *$'\x9b'* ]] || return 1 # the premise: unquoted, the byte reaches the output
  run
  refused "working tree is not clean" && [[ $err != *$'\x9b'* && $err == *'\302\233'* ]]
}
case_status_fails() { # a git status that fails is refused, not read as clean
  fresh
  g config status.renames bogus
  ! g status --porcelain >/dev/null 2>&1 || return 1 # the premise
  run
  refused "cannot read the working tree's status (git status failed)"
}
case_unreadable_untracked_dir() { # a directory git status cannot read is refused, not read as clean
  fresh
  mkdir "$clone/d"
  echo x >"$clone/d/f"
  chmod 000 "$clone/d"
  run
  chmod 700 "$clone/d"
  refused "git status cannot read all of it (above)" && [[ $err == *"Permission denied"* ]]
}
case_follow_tags() { # push.followTags sends no other local tag
  fresh
  g config push.followTags true
  g tag -a -m x stray HEAD
  run
  tagged "$tag " "stray $tag " # the stray tag stays local
}
case_devkitw_refuses() { # a tag HEAD's devkitw refuses is deleted, not pushed
  fresh
  g config gpg.ssh.program "$work/othersign"
  run
  refused "devkitw check of $tag failed (above); deleted local $tag, nothing pushed" &&
    [[ $err == *"not signed by devkit's release key"* ]]
}
case_check_delete_fails() { # a refused tag that cannot be deleted is named, not reported deleted
  fresh
  # HEAD's devkitw: `$work/devkitw`'s swapped signers line, then a body that blocks the tag's deletion and fails
  printf '#!/bin/sh\n%s\n: >"%s"\nexit 1\n' "$(grep '^signers=' "$work/devkitw")" "$clone/.git/refs/tags/$tag.lock" >"$clone/devkitw"
  g commit -q -am blocking-devkitw
  g push -q origin main
  run
  [[ $rc != 0 && $err == *"deleting local $tag failed: run git tag -d $tag before any other push"* &&
    $err != *"deleted local $tag, nothing pushed"* && "$(tags "$clone")" == "$tag " && -z $(tags "$origin") ]] && no_tmp
}
case_hidden_edits() { # the key and the version come from HEAD, not from hidden working-tree edits
  local st
  fresh
  g update-index --skip-worktree devkitw
  cp "$root/devkitw" "$clone/devkitw"
  g update-index --assume-unchanged java/parent/pom.xml
  # the first <version>, the project's own (0,/re/ would be GNU sed only)
  awk '!d && sub(/<version>[^<]*<\/version>/, "<version>9.9.9</version>") { d = 1 } 1' \
    "$root/java/parent/pom.xml" >"$clone/java/parent/pom.xml"
  st=$(g status --porcelain) && [[ -z $st ]] || return 1 # the premise
  grep -q '<version>9.9.9</version>' "$clone/java/parent/pom.xml" || return 1
  run
  tagged
}
case_replace_refs() { # replace refs do not change what HEAD holds: the key, the devkitw the check runs, the version
  local st
  fresh
  # the real, unswapped devkitw replaces the committed one: the key would not match
  g replace "$(g rev-parse HEAD:devkitw)" "$(g hash-object -w "$root/devkitw")"
  st=$(g status --porcelain) && [[ -z $st ]] || return 1 # the premise: clean ...
  [[ $(g show HEAD:devkitw) == "$(<"$root/devkitw")" ]] || return 1 # ... and a plain read is replaced
  run
  tagged || return 1
  fresh
  awk '!d && sub(/<version>[^<]*<\/version>/, "<version>9.9.9</version>") { d = 1 } 1' \
    "$root/java/parent/pom.xml" >"$work/pom9"
  g replace "$(g rev-parse HEAD:java/parent/pom.xml)" "$(g hash-object -w "$work/pom9")"
  st=$(g status --porcelain) && [[ -z $st ]] || return 1
  # no `| grep -q`: its early exit SIGPIPEs git show, which pipefail turns into a failed premise
  [[ $(g show HEAD:java/parent/pom.xml) == *'<version>9.9.9</version>'* ]] || return 1
  run
  tagged
}
case_cache_not_trusted() { # the check verifies with an empty cache, not the caller's
  local commit
  fresh
  g config gpg.ssh.program "$work/othersign"
  commit=$(g rev-parse HEAD)
  mkdir -p "$XDG_CACHE_HOME/devkit/$commit"
  echo "$commit $tag" >"$XDG_CACHE_HOME/devkit/$commit/.devkit-commit" # all a cache hit needs
  # the premise: that marker alone makes devkitw succeed, with no tag to verify
  mkdir "$work/premise"
  printf '[devkit]\nurl = "file://%s"\nversion = "%s"\ncommit = "%s"\n' "$clone" "$tag" "$commit" >"$work/premise/devkit.toml"
  g show HEAD:devkitw >"$work/premise/devkitw"
  (cd "$work/premise" && sh ./devkitw path >/dev/null 2>&1) || { rm -rf "$work/premise"; return 1; }
  rm -rf "$work/premise"
  run
  refused "devkitw check of $tag failed (above)" && [[ $err == *"not signed by devkit's release key"* ]]
}
case_ahead() { # an unpushed commit on main is not origin's main
  fresh
  echo two >"$clone/two"
  g add two
  g commit -q -m two
  run
  refused "main differs from origin's main"
}
case_from_subdir() { # the check pins the clone by its top level, not by the directory the snippet runs in
  fresh
  rundir=$clone/java run
  tagged
}
case_origin_tag_main() { # a tag named main on origin is not what main is pulled as
  fresh
  g commit -q --no-verify --allow-empty -m other
  g push -q --no-verify origin HEAD:refs/tags/main
  g reset -q --hard HEAD~1
  run
  tagged "main $tag "
}

case_submodule_ignore_all() { # a dirty submodule that submodule.<name>.ignore=all hides from a plain status is refused
  local sub=$work/sub st
  fresh
  rm -rf "$sub"
  git init -q "$sub" && echo x >"$sub/f" && git -C "$sub" add f && git -C "$sub" commit -q -m s
  g -c protocol.file.allow=always submodule -q add "$sub" sm
  g commit -q -m sm
  g push -q origin main
  g config submodule.sm.ignore all
  echo dirt >>"$clone/sm/f"
  st=$(g status --porcelain 2>&1) && [[ -z $st ]] || return 1 # the premise: a plain status reads it as clean
  run
  refused "working tree is not clean, or git status cannot read all of it (above)"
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
  t "$sh: the status lines it repeats quote C1 bytes under core.quotePath=false" case_quoted_status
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
  t "$sh: a git status that fails is refused, not read as clean" case_status_fails
  [[ $(id -u) == 0 ]] || t "$sh: a directory git status cannot read is refused, not read as clean" case_unreadable_untracked_dir
  t "$sh: push.followTags sends no other local tag" case_follow_tags
  t "$sh: a tag HEAD's devkitw refuses is deleted, not pushed" case_devkitw_refuses
  t "$sh: a tag the check refused and that cannot be deleted is named, not reported deleted" case_check_delete_fails
  t "$sh: the key and the version come from HEAD, not from hidden working-tree edits" case_hidden_edits
  t "$sh: replace refs do not change the key, the version or the devkitw that HEAD holds" case_replace_refs
  t "$sh: refuses a dirty submodule that submodule.<name>.ignore=all hides" case_submodule_ignore_all
  t "$sh: the check verifies with an empty cache, ignoring a cached checkout" case_cache_not_trusted
  t "$sh: refuses when main is ahead of origin's" case_ahead
  t "$sh: a tag named main on origin is not pulled" case_origin_tag_main
  t "$sh: runs from a subdirectory of the clone" case_from_subdir
done

[[ $fails == 0 ]] || {
  echo "$fails case(s) failed"
  exit 1
}
