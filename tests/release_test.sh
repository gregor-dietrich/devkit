#!/usr/bin/env bash
# Hermetic tests for scripts/release.sh and scripts/pin_release.sh. Per case, a
# fresh bare origin and a clone of it with one commit on main holding copies of
# release.sh, lib/inert.sh and java/parent/pom.xml, a copy of the real devkitw
# whose signers line carries a throwaway SSH key's public key (swap_signers,
# tests/swap_signers.sh), and a Makefile whose audit target refuses a GATES,
# logs the HEAD it ran at and fails or moves HEAD on demand; the clone's
# release.sh signs with that key through DEVKIT_RELEASE_KEY and runs that
# devkitw before the push. git reads no user or system config, ignore or
# attributes file, and not the caller's template directory, and runs no
# automatic gc or maintenance; devkitw's cache root (XDG_CACHE_HOME) is the
# test's own. Prints PASS/FAIL per case.
# Needs git 2.36 or later (the script's floor; 2.34.1 signs with SSH, but its
# %(contents:subject) keeps the signature block; a tag whose signing failed
# is refused by the script's own signature-block check, whatever the git
# version), ssh-keygen (OpenSSH 8.1 or later), make and python3.
# pin_release.sh runs from a copy of it and lib/release_tag.sh, against a
# fixture devkit.toml and a stub make (two cases also put a stub git first on
# PATH).
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'chmod -R u+w "$work" 2>/dev/null || :; rm -rf "$work"' EXIT
# shellcheck disable=SC2046 # one argument per variable name
unset $(git rev-parse --local-env-vars) GIT_CEILING_DIRECTORIES GIT_TEMPLATE_DIR XDG_CONFIG_HOME SSH_AUTH_SOCK DEVKIT_RELEASE_COMMIT MAKEFLAGS MFLAGS GNUMAKEFLAGS MAKELEVEL MAKEFILES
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
git config --global init.defaultBranch main # no signing config: the script passes its own

# The tag the script means: v + the version of the pom it reads.
tag=v$(python3 -c 'import sys, xml.etree.ElementTree as ET; print(ET.parse(sys.argv[1]).getroot().findtext("{http://maven.apache.org/POM/4.0.0}version").strip())' "$root/java/parent/pom.xml")

origin=$work/origin.git clone=$work/clone
read -r keytype keyblob _ <"$work/key.pub"
printf 'devkit-release namespaces="git" %s %s\n' "$keytype" "$keyblob" >"$work/signers" # as devkitw's line
# shellcheck disable=SC2016 # $GATES is the recipe's shell's
printf 'audit:\n\t@test -z "$$GATES"\n\t@git rev-parse HEAD >>"%s"\n\t@test ! -e "%s"\n\t@test ! -e "%s" || sh "%s"\n' "$work/audit.log" "$work/audit.fail" "$work/audit.move" "$work/audit.move" >"$work/Makefile"
fresh() { # a new bare origin and a clone of it, one commit on main; the script's TMPDIR, the cache and what the audit logs or does emptied
  chmod -R u+w "$work/tmp" "$work/cache" 2>/dev/null || : # a sealed cache is read-only
  rm -rf "$origin" "$clone" "$work/tmp" "$work/cache" "$work/audit.log" "$work/audit.fail" "$work/audit.move"
  mkdir "$work/tmp" # the script's TMPDIR: it must leave nothing in it
  git init -q --bare "$origin"
  git clone -q "$origin" "$clone" 2>/dev/null
  mkdir -p "$clone/java/parent" "$clone/scripts/lib"
  cp "$root/scripts/release.sh" "$clone/scripts/release.sh"
  cp "$root/scripts/lib/inert.sh" "$clone/scripts/lib/inert.sh"
  cp "$work/Makefile" "$clone/Makefile"
  cp "$root/java/parent/pom.xml" "$clone/java/parent/pom.xml"
  cp "$work/devkitw" "$clone/devkitw"
  git -C "$clone" add .
  git -C "$clone" commit -q -m one
  git -C "$clone" push -q origin main
}
g() { git -C "$clone" "$@"; }
tags() { git -C "$1" tag -l | sort | tr '\n' ' ' || echo tag-list-failed; } # a failing git tag -l prints tag-list-failed, which no assertion expects
answer='echo y' # the command whose output release.sh reads as the answer to its prompt
run() { # the clone's release.sh, from rundir; sets rc, out, err and the tags before
  before="$(tags "$origin")|$(tags "$clone")"
  rc=0
  out=$(cd "${rundir:-$clone}" && env DEVKIT_RELEASE_KEY="$work/key" TMPDIR="$work/tmp" "$clone/scripts/release.sh" 2>"$work/err" < <(eval "$answer")) || rc=$?
  err=$(<"$work/err")
}
no_tmp() { ! compgen -G "$work/tmp/*" >/dev/null; } # nothing left in the script's TMPDIR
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
tagged() { # [ORIGIN_TAGS [CLONE_TAGS [COMMIT]]]: a tag the throwaway key signed, locally and on origin, on COMMIT, default origin's main (tag lists as `tags` prints them, default "$tag ")
  [[ $rc == 0 && "$(tags "$origin")" == "${1-$tag }" && "$(tags "$clone")" == "${2-$tag }" ]] &&
    [[ $(g cat-file -t "refs/tags/$tag") == tag ]] && signed &&
    [[ $(g tag -l --format='%(contents:subject)' "$tag") == "devkit $tag" ]] &&
    [[ $(g rev-parse "refs/tags/$tag^{commit}") == "${3-$(git -C "$origin" rev-parse refs/heads/main)}" ]] && no_tmp
}
audited() { [[ -s $work/audit.log && $(<"$work/audit.log") == "$(g rev-parse "refs/tags/$tag^{commit}")" ]]; } # the audit ran once, at the commit tagged
elsewhere() { # COMMAND: run or bump with git's variables naming another repository, which has a higher release tag and is behind its origin; both are left as they were
  local other=$work/other theirs st
  rm -rf "$other" "$other.git"
  git init -q --bare "$other.git"
  git clone -q "$other.git" "$other" 2>/dev/null
  echo theirs >"$other/theirs"
  git -C "$other" add theirs
  git -C "$other" commit -q -m theirs
  git -C "$other" tag -a -m theirs v99.0.0
  git -C "$other" push -q origin main v99.0.0
  git -C "$other" commit -q --allow-empty -m ahead
  git -C "$other" push -q origin main
  git -C "$other" reset -q --hard HEAD^
  theirs=$(git -C "$other" for-each-ref; git -C "$other.git" for-each-ref)
  GIT_DIR=$other/.git GIT_WORK_TREE=$other GIT_INDEX_FILE=$other/.git/index "$1"
  st=$(git -C "$other" status --porcelain) && [[ -z $st ]] &&
    [[ $(git -C "$other" for-each-ref; git -C "$other.git" for-each-ref) == "$theirs" ]]
}
case_elsewhere() {
  fresh
  elsewhere run && tagged && [[ ! -e $clone/theirs ]]
}
case_tags() {
  fresh
  run
  tagged && audited && [[ $out == *"Pushed tag $tag. Next, from main: make pin-release"* ]]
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
case_dirty() { # refused before the audit, not only after the prompt
  fresh
  echo dirty >>"$clone/devkitw"
  run
  refused "working tree is not clean" && [[ ! -e $work/audit.log ]]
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
case_sign_fails() { # a tag that cannot be signed is not created (or, where git creates it unsigned, is deleted), and nothing is pushed
  fresh
  g config gpg.ssh.program false
  run
  [[ $rc != 0 && ( $err == *"unable to sign the tag"* || $err == *"carries no signature; deleted local"* ) &&
    $err != *"tag push failed"* && $err != *"devkitw check"* ]] && untouched && no_tmp
}
junksign() { # a signer that exits 0 and writes a signature file without a signature block
  # shellcheck disable=SC2016 # the $ are the stub's own
  printf '#!/bin/sh\nfor a; do last=$a; done\necho junk >"$last.sig"\n' >"$work/junksign" && chmod +x "$work/junksign"
}
unsigned_premise() { # git tag -s under junksign succeeds and leaves no signature block
  local obj
  g -c gpg.format=ssh -c gpg.ssh.program="$work/junksign" -c user.signingKey="$work/key" tag -a -s premise-tag -m x || return 1
  obj=$(g cat-file tag premise-tag) && g tag -d premise-tag >/dev/null &&
    [[ $obj != *'-----BEGIN SSH SIGNATURE-----'* ]]
}
case_unsigned() { # a signer that succeeds without signing yields a tag the script deletes, not pushes
  fresh
  junksign
  unsigned_premise || return 1
  g config gpg.ssh.program "$work/junksign"
  run
  refused "tag $tag carries no signature; deleted local $tag, nothing pushed" && [[ $err != *"devkitw check"* ]]
}
case_unsigned_delete_fails() { # an unsigned tag that cannot be deleted is named, not reported deleted
  fresh
  junksign
  unsigned_premise || return 1
  g config gpg.ssh.program "$work/junksign"
  rm -rf "$work/stubs"
  mkdir "$work/stubs"
  # shellcheck disable=SC2016 # the $ are the stub's own
  printf '#!/bin/sh\n[ "$1" = tag ] && [ "$2" = -d ] && exit 1\nexec %s "$@"\n' "$(command -v git)" >"$work/stubs/git"
  chmod +x "$work/stubs/git"
  PATH=$work/stubs:$PATH run
  [[ $rc != 0 && $err == *"carries no signature, and deleting local $tag failed: run git tag -d $tag before any other push"* &&
    $err != *"deleted local"* && "$(tags "$clone")" == "$tag " && -z $(tags "$origin") ]] && no_tmp
}
case_fsmonitor_hidden_edit() { # an fsmonitor hook that reports no change does not hide an edit from the clean check
  local st
  fresh
  printf '#!/bin/sh\nprintf "tok\\0"\n' >"$work/fsmonitor" && chmod +x "$work/fsmonitor"
  g config core.fsmonitor "$work/fsmonitor"
  g update-index --fsmonitor
  g status --porcelain >/dev/null
  echo edit >>"$clone/devkitw"
  st=$(g status --porcelain) && [[ -z $st ]] || return 1 # the premise: a plain status misses the edit
  run
  refused "working tree is not clean" && [[ $err == *" M devkitw"* ]]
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
case_quoted_status() { # the status lines the script repeats quote a file name's C1 bytes, whatever core.quotePath says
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
case_unreadable_untracked_dir_c1() { # the same, with a directory name holding a C1 character, which the repeated line replaces
  local d
  fresh
  d=$clone/$'a\xc2\x9bb'
  mkdir "$d"
  echo x >"$d/f"
  chmod 000 "$d"
  run
  chmod 700 "$d"
  refused "git status cannot read all of it (above)" && [[ $err == *"Permission denied"* && $err == *"'a?b/'"* && $err != *$'\x9b'* ]]
}
case_status_fails_c1() { # a C1 byte in git's own message about a failed status is replaced in what the script repeats
  fresh
  g config status.renames $'b\xc2\x9bogus'
  [[ $(g status --porcelain 2>&1) == *$'\x9b'* ]] || return 1 # the premise: git prints the byte raw, and the status fails
  run
  refused "cannot read the working tree's status (git status failed)" && [[ $err != *$'\x9b'* && $err == *"'b?ogus'"* ]]
}
case_unreadable_tracked_dir_escapes() { # git prints an unreadable tracked directory's name raw, ESC and C1 byte in it: both are replaced, the line break between the two lines is kept
  local d
  fresh
  d=$clone/$'a\x1b[1m\xc2\x9bb'
  mkdir "$d"
  echo x >"$d/f"
  g add .
  g commit -q -m dir
  g push -q origin main
  echo more >>"$clone/devkitw"
  chmod 000 "$d"
  [[ $(g status --porcelain 2>&1) == *$'\x1b'*$'\x9b'*$'\n M devkitw'* ]] || { chmod 700 "$d"; return 1; } # the premise: ESC and the C1 byte raw in a first line, the edit on a second
  run
  chmod 700 "$d"
  refused "working tree is not clean" && [[ $err != *$'\x1b'* && $err != *$'\x9b'* && $err == *'a?[1m?b/f: Permission denied'$'\n'* && $err == *$'\n M devkitw\n'* ]]
}
case_status_fails_escapes() { # a failing clean filter's stderr reaches git's output raw: its ESC is replaced, the line break between its lines kept
  fresh
  printf 'devkitw filter=x\n' >"$clone/.git/info/attributes"
  g config filter.x.required true
  # fails only under --no-optional-locks (the script's status; git exports GIT_OPTIONAL_LOCKS=0 for it), so the git calls before it pass
  # shellcheck disable=SC2016 # the $ are the filter's own
  g config filter.x.clean '[ "${GIT_OPTIONAL_LOCKS-}" = 0 ] && { printf "one\033[1m\nline2\n" >&2; exit 1; }; cat'
  # a time stamp ahead of every index file's: git trusts an entry's stat data only when the index was written after it, so the script's status, after git switch recorded this stamp, still reads the content, through the filter
  touch -t 203701010000 "$clone/devkitw"
  # the premise: that status fails, its output holding the raw ESC and the two lines
  [[ $(g --no-optional-locks status --porcelain 2>&1) == *$'\x1b[1m\nline2\n'* ]] && ! g --no-optional-locks status --porcelain >/dev/null 2>&1 || return 1
  run
  refused "cannot read the working tree's status (git status failed)" && [[ $err != *$'\x1b'* && $err == *'one?[1m'$'\n''line2'$'\n'* ]]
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
case_replace_ref_status() { # a replace ref that makes a plain status read the tree as clean does not hide a staged edit
  local new
  fresh
  echo more >>"$clone/devkitw"
  g add devkitw
  new=$(g commit-tree -m one "$(g write-tree)") && g replace "$(g rev-parse HEAD)" "$new"
  # the premise: a plain status reads clean, one that ignores replace refs does not
  [[ -z $(g status --porcelain) && $(g --no-replace-objects status --porcelain) == "M  devkitw" ]] || return 1
  run
  refused "working tree is not clean" && [[ $err == *"M  devkitw"* ]]
}
case_replace_ref_tag_object() { # a replace ref on the new tag object cannot make an unsigned tag pass the signature-block check
  local unsigned signed
  fresh
  junksign
  local -x GIT_COMMITTER_DATE='2000-01-01T00:00:00Z' # the tag object the script creates, at a fixed date, unsigned under junksign
  g -c gpg.format=ssh -c gpg.ssh.program="$work/junksign" -c user.signingKey="$work/key" tag -a -s "$tag" -m "devkit $tag"
  unsigned=$(g rev-parse "refs/tags/$tag")
  g tag -d "$tag" >/dev/null
  g -c gpg.format=ssh -c user.signingKey="$work/key" tag -a -s signedtmp -m "devkit $tag"
  signed=$(g rev-parse refs/tags/signedtmp)
  g tag -d signedtmp >/dev/null
  [[ $unsigned != "$signed" ]] || return 1
  g replace "$unsigned" "$signed"
  g config gpg.ssh.program "$work/junksign"
  # the premise: a plain read of the unsigned tag object shows a signature
  [[ $(g cat-file tag "$unsigned") == *'-----BEGIN SSH SIGNATURE-----'* ]] || return 1
  # the script must create exactly $unsigned, or the replace ref would not apply and the case would prove nothing: log the new oid of the tag ref
  rm -f "$work/tagoids"
  # shellcheck disable=SC2016 # the $ are the hook's own
  printf '#!/bin/sh\n[ "$1" = committed ] || exit 0\nwhile read -r old new ref; do [ "$ref" = "refs/tags/%s" ] && echo "$new" >>"%s"; done\nexit 0\n' "$tag" "$work/tagoids" >"$clone/.git/hooks/reference-transaction"
  chmod +x "$clone/.git/hooks/reference-transaction"
  run
  refused "tag $tag carries no signature; deleted local $tag, nothing pushed" && [[ $err != *"devkitw check"* ]] &&
    [[ $(head -n1 "$work/tagoids") == "$unsigned" ]]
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
case_from_subdir() { # the checks read the clone's top level, not the directory the script is called from
  local release
  fresh
  rundir=$clone/java run
  tagged || return 1
  patch_release || return 1
  rundir=$clone/java DEVKIT_RELEASE_COMMIT=$release run
  tagged "$tag " "$tag " "$release"
}
pom_version() { # VERSION: the clone's parent pom is the real one at VERSION, its first <version>
  awk -v v="$1" '!d && sub(/<version>[^<]*<\/version>/, "<version>" v "</version>") { d = 1 } 1' \
    "$root/java/parent/pom.xml" >"$clone/java/parent/pom.xml"
}
patch_release() { # a patch release as merged: sets release to its commit, on a branch from main at an older version; main, which moved on, is merged into the branch and the branch into main
  fresh
  pom_version 0.0.1
  echo 'echo "the release commit'\''s release.sh ran" >&2; exit 1' >"$clone/scripts/release.sh"
  g commit -q -am old
  g switch -q -c release
  pom_version "${tag#v}"
  g commit -q -am release
  release=$(g rev-parse HEAD)
  g switch -q main
  cp "$root/devkitw" "$clone/devkitw" # main's own devkitw trusts another key
  cp "$root/scripts/release.sh" "$clone/scripts/release.sh"
  g commit -q -am later
  g switch -q release
  g merge -q --no-edit main >/dev/null
  g switch -q main
  g merge -q --no-ff --no-edit release >/dev/null
  g push -q origin main
  # the premise: main's tip names the release's version too, but is another tree, with another release.sh
  [[ $(g show HEAD:java/parent/pom.xml) == "$(<"$root/java/parent/pom.xml")" && $(g rev-parse HEAD:devkitw) != "$(g rev-parse "$release:devkitw")" &&
    $(g show "$release:scripts/release.sh") == *'.sh ran'* && $(g show HEAD:scripts/release.sh) == "$(<"$root/scripts/release.sh")" ]]
}
case_older_commit() { # DEVKIT_RELEASE_COMMIT is tagged with its own key and devkitw, not main's
  local release
  patch_release || return 1
  DEVKIT_RELEASE_COMMIT=$release run
  tagged "$tag " "$tag " "$release" && audited && [[ $(g rev-parse HEAD) == "$release" ]] && ! g symbolic-ref -q HEAD >/dev/null &&
    [[ $(g rev-parse refs/heads/main) == "$(git -C "$origin" rev-parse refs/heads/main)" ]] # detached, and main not moved
}
case_ambiguous_name() { # a name a tag and a branch share is checked out as the ancestor check read it: the tag
  local release
  patch_release || return 1
  g tag shared "$release"
  g branch shared main
  DEVKIT_RELEASE_COMMIT=shared run
  tagged "$tag " "shared $tag " "$release"
}
case_merge_commit() { # a patch release's merge commit is refused, and so is the commit that brought main into its branch
  local release
  patch_release || return 1
  run
  refused "HEAD is a merge commit: set DEVKIT_RELEASE_COMMIT" || return 1
  DEVKIT_RELEASE_COMMIT=$(g rev-parse release) run
  refused "HEAD is a merge commit: set DEVKIT_RELEASE_COMMIT"
}
case_merge_replace_ref() { # a replace ref does not hide that main's tip is a merge commit, nor put a commit on main
  local release twin
  patch_release || return 1
  twin=$(g commit-tree -p HEAD^1 -m twin 'HEAD^{tree}') && g replace HEAD "$twin"
  ! g rev-parse --verify --quiet 'HEAD^2' >/dev/null || return 1 # the premise
  run
  refused "HEAD is a merge commit: set DEVKIT_RELEASE_COMMIT" || return 1
  fresh
  release=$(g commit-tree -p HEAD -m release 'HEAD^{tree}')
  twin=$(g commit-tree -p "$release" -m twin 'HEAD^{tree}') && g replace HEAD "$twin"
  g merge-base --is-ancestor "$release" HEAD || return 1 # the premise
  DEVKIT_RELEASE_COMMIT=$release run
  refused "DEVKIT_RELEASE_COMMIT ($release) is not on origin's main"
}
case_not_release_commit() { # a commit the release branch got after main was merged into it holds all of main: refused, though it edits the pom, and though a replace ref makes it look like the one that set the version
  local release old
  patch_release || return 1
  old=$(g rev-parse "$release^")
  g switch -q release
  echo '<!-- a fix from the review -->' >>"$clone/java/parent/pom.xml"
  g commit -q -am fix
  release=$(g rev-parse HEAD)
  g switch -q main
  g merge -q --no-ff --no-edit release >/dev/null
  g push -q origin main
  DEVKIT_RELEASE_COMMIT=$release run
  refused "DEVKIT_RELEASE_COMMIT ($release) does not change the version in java/parent/pom.xml: it is not the release commit" || return 1
  g replace "$release^" "$(g commit-tree -m twin "$old^{tree}")"
  [[ $(g diff "$release^" "$release" -- java/parent/pom.xml) == *'-  <version>0.0.1</version>'* ]] || return 1 # the premise
  DEVKIT_RELEASE_COMMIT=$release run
  refused "DEVKIT_RELEASE_COMMIT ($release) does not change the version in java/parent/pom.xml: it is not the release commit"
}
case_commit_empty() { # a variable that is set but empty is refused, not taken as unset
  fresh
  DEVKIT_RELEASE_COMMIT='' run
  refused "DEVKIT_RELEASE_COMMIT () is not on origin's main"
}
case_commit_switch_fails() { # an edit that keeps git from checking the commit out stops the script on main
  local release
  patch_release || return 1
  echo edit >>"$clone/devkitw"
  DEVKIT_RELEASE_COMMIT=$release run
  refused "DEVKIT_RELEASE_COMMIT ($release) is not on origin's main, or cannot be checked out" &&
    [[ $(g symbolic-ref --short HEAD) == main ]]
}
case_commit_not_on_main() { # a release commit that is not on main, as after a squash merge, is refused, and so is a name of nothing
  local release
  fresh
  g switch -q -c release
  g commit -q --allow-empty -m release
  release=$(g rev-parse HEAD)
  DEVKIT_RELEASE_COMMIT=$release run
  refused "DEVKIT_RELEASE_COMMIT ($release) is not on origin's main" &&
    [[ $(g symbolic-ref --short HEAD) == main ]] || return 1
  DEVKIT_RELEASE_COMMIT=nonsense run
  refused "DEVKIT_RELEASE_COMMIT (nonsense) is not on origin's main, or cannot be checked out"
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

case_audit_fails() { # a failing audit refuses, before any tag
  fresh
  : >"$work/audit.fail"
  run
  refused "make audit failed (above); nothing tagged" && [[ -s $work/audit.log ]]
}
case_gates() { # GATES=release, which would have devkit's make fetch and link the pinned release, reaches neither the audit nor the push's gate
  fresh
  # shellcheck disable=SC2016 # the $ are the hook's own
  printf '#!/bin/sh\n[ -z "${GATES-}" ]\n' >"$clone/.git/hooks/pre-push" && chmod +x "$clone/.git/hooks/pre-push"
  GATES=release run
  tagged
}
case_audit_moves_main() { # a commit made in the clone during the audit is not tagged, nor is the checked one, which the audit may not have read
  fresh
  echo 'git commit -q --allow-empty -m moved' >"$work/audit.move"
  run
  refused "HEAD moved since the checks; nothing tagged" && [[ $(g log -1 --format=%s) == moved ]]
}
case_audit_switches_to_main() { # nor is main, switched to while the audit of a patch release's commit runs
  local release
  patch_release || return 1
  echo 'git switch -q main' >"$work/audit.move"
  DEVKIT_RELEASE_COMMIT=$release run
  refused "HEAD moved since the checks; nothing tagged" && [[ $(g symbolic-ref --short HEAD) == main ]]
}
case_audit_outer_flags() { # an outer make's -n or a MAKEFILES .IGNORE: neither skips the audit nor lets it fail unseen
  fresh
  : >"$work/audit.fail"
  echo .IGNORE: >"$work/ignore.mk"
  local flags
  for flags in MAKEFLAGS=n GNUMAKEFLAGS=-n MAKEFILES="$work/ignore.mk"; do
    env "$flags" make -s -C "$clone" audit >/dev/null 2>&1 || return 1 # the premise: under it a failing audit passes
    rm -f "$work/audit.log"
    local -x "${flags?}"
    run
    unset "${flags%%=*}"
    refused "make audit failed" && [[ -s $work/audit.log ]] || return 1
  done
}
case_not_confirmed() { # after the checks, anything but y stops it: another letter, an empty line, a longer word, the end of the input, also right after a y
  local answer
  fresh
  for answer in 'echo n' 'echo N' 'echo Y' 'echo q' echo 'echo yes' 'echo ay' 'printf y' :; do
    run
    refused "not confirmed; nothing tagged" && [[ -s $work/audit.log && $err == *"Ready to sign and push $tag, of this commit:"$'\n'"  $(g rev-parse HEAD) one"$'\n'* ]] || return 1
  done
}
case_prompt_commit() { # the prompt shows the commit's own subject, made inert: not a replace ref's, nor git's signature check
  local answer='echo n' subject=$'a\e[31mb' shown
  fresh
  g -c gpg.format=ssh -c user.signingKey="$work/key" commit -q -S --allow-empty -m "$subject"
  g push -q origin main
  g replace HEAD "$(g commit-tree -m twin -p HEAD^ "HEAD^{tree}")"
  g config log.showSignature true
  shown=$(g show -s --format=%s) && [[ $shown == twin ]] || return 1 # the premises
  shown=$(g --no-replace-objects show -s --format=%s 2>/dev/null) && [[ $shown == *?"$subject" ]] || return 1
  run
  refused "not confirmed; nothing tagged" && [[ $err == *"Ready to sign and push $tag, of this commit:"$'\n'"  $(g rev-parse HEAD) a?[31mb"$'\n'* ]]
}
at_prompt() { # COMMAND: run, and once the prompt shows, COMMAND in the clone and a y; without the prompt, no y
  # shellcheck disable=SC2016 # expands in run
  local answer='for _ in {1..100}; do ! grep -q "^Ready to sign" "$work/err" || break; sleep 0.1; done; grep -q "^Ready to sign" "$work/err" && (cd "$clone" && '"$1"') && echo y'
  run
}
case_moves_at_prompt() { # a commit made in the clone while the prompt waits is not tagged
  fresh
  at_prompt 'git commit -q --allow-empty -m moved'
  refused "HEAD moved since the checks; nothing tagged" && [[ $(g log -1 --format=%s) == moved ]]
}
case_edit_at_prompt() { # nor is the checked one once a file was edited, which the push's gate would read
  fresh
  at_prompt 'echo edit >>devkitw'
  refused "working tree is not clean" && [[ $err == *"Ready to sign"* ]]
}
case_misfiled_notes() { # X.Y.0 is refused while HEAD holds the upgrade file named after it; X.Y.1, whose steps that file takes, is not, nor is the next minor
  local tag=v7.8.0
  fresh
  pom_version 7.8.0
  mkdir -p "$clone/docs/upgrade"
  echo steps >"$clone/docs/upgrade/from-v7.8.x.md"
  g add .
  g commit -q -m release
  g push -q origin main
  run
  refused "docs/upgrade/from-v7.8.x.md already exists, but v7.8.0 is only being released: its steps belong in the file named after the release before it" || return 1
  tag=v7.8.1
  pom_version 7.8.1
  g commit -q -am patch
  g push -q origin main
  run
  tagged || return 1
  tag=v7.9.0
  pom_version 7.9.0
  g commit -q -am minor
  g push -q origin main
  run
  tagged "v7.8.1 v7.9.0 " "v7.8.1 v7.9.0 "
}
case_outdated_script() { # a clone whose script is older than origin's main's is refused, and tags on the next run
  local path
  for path in scripts/release.sh scripts/lib/inert.sh; do
    fresh
    echo '# newer' >>"$clone/$path"
    g commit -q -am newer
    g push -q origin main
    g reset -q --hard HEAD~1
    run
    refused "scripts/release.sh or scripts/lib/inert.sh was not main's copy: run the same command again" || return 1
    run
    tagged || return 1
  done
}
case_edited_script() { # an uncommitted edit to the script is refused
  fresh
  echo '# edit' >>"$clone/scripts/release.sh"
  run
  refused "scripts/release.sh or scripts/lib/inert.sh was not main's copy"
}

bump_toml='[devkit]\nurl = "u"\nversion = "%s"\ncommit = "%s"\n\n[other]\nversion = "keep"\ncommit = "keep"\n' # the fixture devkit.toml, as a printf format of the [devkit] version and commit
bump_text() { # [VERSION COMMIT]: the fixture devkit.toml text, as first written by default
  # shellcheck disable=SC2059 # bump_toml is a format
  printf "$bump_toml" "${1-v0.0.1}" "${2-0000}"
}
bump_fixture() { # a clone-less checkout "$work/bump" (origin remote, devkit.toml = bump_toml) and a stub make; origin holds annotated v1.0.0 and v1.2.0 and two nested refs, refs/tags/zzz/refs/tags/v99.0.0 (the highest by name) and refs/tags/x/refs/tags/v1.2.0 (peeling to v1.0.0's commit); sets peeled to v1.2.0's commit; returns the premise: the nested v99.0.0 sorts first, the other nested ref sorts above v1.2.0, and the peeled lookup of v1.2.0 matches it too
  fresh
  g tag -a -m one v1.0.0
  g commit -q --allow-empty -m two
  g tag -a -m two v1.2.0
  g push -q origin refs/tags/v1.0.0 refs/tags/v1.2.0
  git -C "$origin" update-ref refs/tags/zzz/refs/tags/v99.0.0 "$(g rev-parse HEAD)"
  # a nested ref ending in the chosen tag, peeling to another commit: the peeled lookup tail-matches it too
  git -C "$origin" update-ref refs/tags/x/refs/tags/v1.2.0 "$(g rev-parse refs/tags/v1.0.0)"
  rm -rf "$work/bump" "$work/stubs" "$work/make.args"
  mkdir -p "$work/bump/scripts/lib" "$work/stubs"
  cp "$root/scripts/pin_release.sh" "$work/bump/scripts/"
  cp "$root/scripts/lib/release_tag.sh" "$work/bump/scripts/lib/"
  git -C "$work/bump" init -q
  git -C "$work/bump" remote add origin "$origin"
  bump_text >"$work/bump/devkit.toml"
  # shellcheck disable=SC2016 # the $ are the stub's own
  printf '#!/bin/sh\nprintf "%%s\\n" "$*${GIT_DIR-}${GIT_WORK_TREE-}${GIT_INDEX_FILE-}" >>"%s"\n' "$work/make.args" >"$work/stubs/make"
  chmod +x "$work/stubs/make"
  peeled=$(g rev-parse 'refs/tags/v1.2.0^{commit}')
  # the premise: the nested refs sort above v1.2.0, and a tail match takes the x-nested one for a v* tag
  [[ $(g ls-remote --tags --refs --sort=-v:refname origin 'refs/tags/v*' | cut -f2 | tr '\n' ' ') == 'refs/tags/zzz/refs/tags/v99.0.0 refs/tags/x/refs/tags/v1.2.0 refs/tags/v1.2.0 refs/tags/v1.0.0 ' &&
    $(g ls-remote origin 'refs/tags/v1.2.0^{}' | cut -f2) == *refs/tags/x/refs/tags/v1.2.0^{}* ]]
}
bump_origin_tag() { # NAME [light]: a tag NAME (annotated unless light) on a new commit, pushed to origin; sets peeled to that commit
  g commit -q --allow-empty -m "$1"
  if [[ ${2-} == light ]]; then g tag "$1"; else g tag -a -m x "$1"; fi
  g push -q origin "refs/tags/$1"
  peeled=$(g rev-parse "refs/tags/$1^{commit}")
}
stub_git() { # a git on the stub PATH that first runs the shell fragment $1 (it sees "$@"), then the real git
  printf '#!/bin/sh\n%s\nexec %s "$@"\n' "$1" "$(command -v git)" >"$work/stubs/git"
  chmod +x "$work/stubs/git"
}
bump() { # the checkout's pin_release.sh; sets rc, out and err
  rc=0
  out=$(cd "$work/bump" && env PATH="$work/stubs:$PATH" scripts/pin_release.sh 2>"$work/err") || rc=$?
  err=$(<"$work/err")
}
bump_unchanged() { # devkit.toml untouched, no backup left, make never run
  [[ $(<"$work/bump/devkit.toml") == "$(bump_text)" && ! -e "$work/bump/devkit.toml.bak" && ! -e "$work/make.args" ]]
}
bump_taken() { # TAG COMMIT: devkit.toml names them, the other section is left alone, make ran
  [[ $rc == 0 && $(<"$work/bump/devkit.toml") == "$(bump_text "$1" "$2")" &&
    ! -e "$work/bump/devkit.toml.bak" && $(<"$work/make.args") == "lint-repo GATES=release" ]]
}
case_bump_tag() { # the highest release-shaped name, compared whole, and its peeled commit land in devkit.toml, the other section is left alone, make runs
  bump_fixture || return 1
  bump
  bump_taken v1.2.0 "$peeled"
}
case_bump_elsewhere() { # bump_taken's make.args would also hold a variable that reached make
  bump_fixture || return 1
  elsewhere bump && bump_taken v1.2.0 "$peeled"
}
case_bump_ls_remote_fails() { # a failing ls-remote stops the script before devkit.toml changes, and before its own no-tag message
  bump_fixture || return 1
  # shellcheck disable=SC2016 # the $ are the stub's own
  stub_git 'for a; do [ "$a" = ls-remote ] && exit 128; done'
  bump
  [[ $rc != 0 && $err != *"no release tag (vX.Y.Z) on origin"* && $err != *"no peeled commit"* ]] && bump_unchanged
}
case_bump_peel_fails() { # a failing peeled lookup alone stops the script silently: none of its own messages
  bump_fixture || return 1
  # shellcheck disable=SC2016 # the $ are the stub's own
  stub_git 'l= p=; for a; do case $a in ls-remote) l=1 ;; *"^{}") p=1 ;; esac; done; [ -n "$l" ] && [ -n "$p" ] && exit 128'
  # the premise: under the stub the tag listing works and only the lookup that ends in ^{} fails
  (cd "$work/bump" && export PATH=$work/stubs:$PATH && git ls-remote --tags origin >/dev/null && ! git ls-remote origin 'refs/tags/v1.2.0^{}' >/dev/null 2>&1) || return 1
  bump
  [[ $rc != 0 && $err != *"no release tag (vX.Y.Z) on origin"* && $err != *"no peeled commit"* ]] && bump_unchanged
}
case_bump_nested_only() { # a nested refs/tags/.../refs/tags/v99.0.0 alone is no release tag
  bump_fixture || return 1
  git -C "$origin" update-ref -d refs/tags/v1.0.0
  git -C "$origin" update-ref -d refs/tags/v1.2.0
  bump
  [[ $rc != 0 && $err == *"no release tag (vX.Y.Z) on origin"* ]] && bump_unchanged
}
case_bump_release_shape() { # vfoo is never taken; an rc is taken over the release below it, and its final over the rc
  bump_fixture || return 1
  bump_origin_tag vfoo
  bump_origin_tag v1.2.1-rc1
  # the premise: vfoo sorts above the rc, which sorts above v1.2.0, so a plain "first name" would take vfoo
  [[ $(g -c versionsort.suffix=-rc -c versionsort.suffix=rc ls-remote --tags --refs --sort=-v:refname origin 'refs/tags/v*' | cut -f2 | tr '\n' ' ') == *refs/tags/vfoo\ refs/tags/v1.2.1-rc1\ refs/tags/v1.2.0\ * ]] || return 1
  bump
  bump_taken v1.2.1-rc1 "$peeled" || return 1
  bump_origin_tag v1.2.1
  bump_text >"$work/bump/devkit.toml"
  rm -f "$work/make.args"
  bump
  bump_taken v1.2.1 "$peeled"
}
case_bump_outer_flags() { # an outer make's flags do not reach the lint
  bump_fixture || return 1
  # shellcheck disable=SC2016 # the $ are the stub's own
  printf '#!/bin/sh\n[ -z "${MAKEFLAGS-}${GNUMAKEFLAGS-}${MAKEFILES-}" ] && printf "%%s\\n" "$*" >>"%s"\n' "$work/make.args" >"$work/stubs/make"
  MAKEFLAGS=e GNUMAKEFLAGS=-e MAKEFILES=/dev/null bump
  bump_taken v1.2.0 "$peeled"
}
case_bump_other_spelling() { # a version or commit line the edit does not match is said, not passed over with the old one
  local key
  for key in version commit; do
    bump_fixture || return 1
    sed -i.orig "s/^$key = /$key  = /" "$work/bump/devkit.toml" && rm "$work/bump/devkit.toml.orig"
    bump
    [[ $rc != 0 && $err == *"devkit.toml does not pin v1.2.0 at $peeled"* && ! -e $work/make.args ]] || return 1
  done
}
case_bump_lightweight() { # the highest release tag being lightweight is named, not a silent stop
  bump_fixture || return 1
  bump_origin_tag v1.3.0 light
  bump
  [[ $rc != 0 && $err == *"tag v1.3.0 has no peeled commit"* ]] && bump_unchanged
}

t "tags and pushes a signed annotated tag" case_tags
t "a failing audit refuses and creates no tag" case_audit_fails
t "an outer make's flags neither skip the audit nor hide its failure" case_audit_outer_flags
t "GATES=release reaches neither the audit nor the push's gate" case_gates
t "refuses when main gains a commit during the audit" case_audit_moves_main
t "refuses when main is switched to during a patch release's audit" case_audit_switches_to_main
t "refuses without a y at the prompt, which names the tag and the commit" case_not_confirmed
t "the prompt shows the commit's own subject, with control characters replaced" case_prompt_commit
t "refuses when main gains a commit while the prompt waits" case_moves_at_prompt
t "refuses when a file is edited while the prompt waits" case_edit_at_prompt
t "X.Y.0 is refused while its own upgrade file exists, X.Y.1 and the next minor are not" case_misfiled_notes
t "refuses a script older than origin's main's, and tags on the next run" case_outdated_script
t "refuses an uncommitted edit to the script" case_edited_script
t "tags main when run from another branch" case_other_branch
t "release under another repository's GIT_DIR acts on devkit's clone" case_elsewhere
t "a branch named like the tag does not stop the push" case_branch_named
t "an ignored module in the clone's root is not imported" case_shadow_module
t "refuses a tree with a modified file" case_dirty
t "the status lines it repeats quote C1 bytes under core.quotePath=false" case_quoted_status
t "refuses a tree with a staged file" case_staged
t "refuses a tree with an untracked file" case_untracked
t "refuses a tree with an untracked file under status.showUntrackedFiles=no" case_untracked_hidden
t "refuses a file that only another branch ignores" case_ignored_elsewhere
t "an existing tag is explained" case_exists
t "a tag only the clone holds is explained" case_exists_local
t "a tag only origin holds is rejected at the push, leaving no local tag" case_exists_remote
t "a rejected push leaves no local tag" case_push_fails
t "a tag that cannot be signed is not created, or is deleted" case_sign_fails
t "a tag the signer left without a signature block is deleted, not pushed" case_unsigned
t "an unsigned tag that cannot be deleted is named, not reported deleted" case_unsigned_delete_fails
t "a C1 byte in git's message about a failed status is replaced" case_status_fails_c1
[[ $(id -u) == 0 ]] || t "ESC and C1 bytes in an unreadable tracked directory's name are replaced, the line break kept" case_unreadable_tracked_dir_escapes
t "a failing clean filter's ESC is replaced in the status the script repeats, its line break kept" case_status_fails_escapes
t "a replace ref that hides a staged edit from a plain status does not hide it" case_replace_ref_status
t "a replace ref on the new tag object does not make an unsigned tag pass" case_replace_ref_tag_object
t "an fsmonitor hook reporting no change does not hide an edit" case_fsmonitor_hidden_edit
t "a local tag that cannot be deleted is not reported deleted" case_delete_fails
t "refuses a devkitw without an allowed-signers line" case_no_signers
t "refuses a pom without a version" case_no_version
t "refuses a key that is not the one devkitw trusts" case_wrong_key
t "a git status that fails is refused, not read as clean" case_status_fails
[[ $(id -u) == 0 ]] || t "a directory git status cannot read is refused, not read as clean" case_unreadable_untracked_dir
[[ $(id -u) == 0 ]] || t "an unreadable directory with a C1 name is refused, the name's C1 character replaced" case_unreadable_untracked_dir_c1
t "push.followTags sends no other local tag" case_follow_tags
t "a tag HEAD's devkitw refuses is deleted, not pushed" case_devkitw_refuses
t "a tag the check refused and that cannot be deleted is named, not reported deleted" case_check_delete_fails
t "the key and the version come from HEAD, not from hidden working-tree edits" case_hidden_edits
t "replace refs do not change the key, the version or the devkitw that HEAD holds" case_replace_refs
t "refuses a dirty submodule that submodule.<name>.ignore=all hides" case_submodule_ignore_all
t "the check verifies with an empty cache, ignoring a cached checkout" case_cache_not_trusted
t "refuses when main is ahead of origin's" case_ahead
t "tags the commit DEVKIT_RELEASE_COMMIT names, behind main's tip, with its own key and devkitw" case_older_commit
t "a DEVKIT_RELEASE_COMMIT that names a tag and a branch is checked out as it was checked" case_ambiguous_name
t "refuses a merge commit, as main's tip and as DEVKIT_RELEASE_COMMIT" case_merge_commit
t "replace refs hide neither a merge commit nor that a commit is not on main" case_merge_replace_ref
t "refuses a DEVKIT_RELEASE_COMMIT that does not change the version, as one after main was merged in" case_not_release_commit
t "refuses an empty DEVKIT_RELEASE_COMMIT" case_commit_empty
t "refuses a DEVKIT_RELEASE_COMMIT it cannot check out" case_commit_switch_fails
t "refuses a DEVKIT_RELEASE_COMMIT that is not on origin's main" case_commit_not_on_main
t "a tag named main on origin is not pulled" case_origin_tag_main
t "runs from a subdirectory of the clone" case_from_subdir
t "pin-release takes the highest release-shaped name, compared whole, and its peeled commit" case_bump_tag
t "pin-release under another repository's GIT_DIR reads devkit's origin" case_bump_elsewhere
t "pin-release stops on a failing ls-remote, devkit.toml unchanged" case_bump_ls_remote_fails
t "pin-release stops silently on a failing peeled lookup, devkit.toml unchanged" case_bump_peel_fails
t "pin-release takes only release-shaped names, an rc below its final" case_bump_release_shape
t "pin-release names a lightweight highest tag" case_bump_lightweight
t "pin-release clears an outer make's flags" case_bump_outer_flags
t "pin-release says when devkit.toml does not hold the new pin" case_bump_other_spelling
t "pin-release does not take a nested refs/tags/.../v* ref for a release tag" case_bump_nested_only

[[ $fails == 0 ]] || {
  echo "$fails case(s) failed"
  exit 1
}
