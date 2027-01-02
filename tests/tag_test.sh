#!/usr/bin/env bash
# Hermetic tests for scripts/tag.sh: the tag shape, the suggestion, the refusals
# (a git older than 2.36 or of unreadable version, HEAD not the tip of origin's
# default branch, a dirty tree (an edit an fsmonitor hook or a replace ref hides
# included) or one whose status cannot be read, a tag without a signature
# block), the push (the full ref, no followed tags) and its failure paths, the
# replacement of control and C1 bytes in the git lines it repeats, and
# scripts/untag.sh: its default, its refusals (a name not release-shaped, a
# failing ls-remote, a nested ref that only tail-matches), its push (no followed
# tags, and not skipped under push.recurseSubmodules=only) and a push or a local
# deletion that fails. Both act on the project under another repository's
# GIT_DIR, GIT_WORK_TREE and GIT_INDEX_FILE.
# Per case, a fresh bare origin and a clone of it; tags are really signed,
# with a throwaway SSH key, except in the cases that sign through a stub
# OpenPGP or X.509 program and those whose stub git drops -s. git reads no
# user or system config, ignore or attributes file, and not the caller's
# template directory, and runs no automatic gc or maintenance. Some cases put
# a stub git first on PATH. Prints PASS/FAIL per case. Needs git 2.36 or later
# and ssh-keygen (OpenSSH 8.1 or later).
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# shellcheck disable=SC2046 # one argument per variable name
unset $(git rev-parse --local-env-vars) CI REVISION GIT_CEILING_DIRECTORIES GIT_TEMPLATE_DIR XDG_CONFIG_HOME SSH_AUTH_SOCK
export HOME=$work/home GIT_CONFIG_NOSYSTEM=1 GIT_ATTR_NOSYSTEM=1
export GIT_CONFIG_GLOBAL=$work/gitconfig # never the caller's, nor XDG's
git config --file "$work/gitconfig" maintenance.auto false # no automatic gc or maintenance (zombies under a PID 1 that does not reap)
git config --file "$work/gitconfig" gc.auto 0
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
export LC_ALL=C
mkdir -p "$HOME"
ssh-keygen -q -t ed25519 -N '' -C '' -f "$work/key"
git config --global gpg.format ssh
git config --global user.signingKey "$work/key"
git config --global init.defaultBranch main

origin=$work/origin.git clone=$work/clone
fresh() { # a new bare origin and a clone of it, one commit on main
  rm -rf "$origin" "$clone"
  git init -q --bare "$origin"
  git clone -q "$origin" "$clone" 2>/dev/null
  echo one >"$clone/file"
  git -C "$clone" add file
  git -C "$clone" commit -q -m one
  git -C "$clone" push -q origin main
}
g() { git -C "$clone" "$@"; }
seed() {
  local t
  for t in "$@"; do g tag "$t"; done
  g push -q origin --tags
}
tags() { git -C "$1" tag -l | sort | tr '\n' ' ' || echo tag-list-failed; } # a failing git tag -l prints tag-list-failed, which no assertion expects
script=tag.sh # a case sets its own with local
run() { run_in <(printf '%s\n' "$1") "${@:2}"; } # run LINE [VAR=value...]: LINE answers the prompt
run_in() { # run_in FILE [VAR=value...]: $script in the clone, reading FILE; sets rc, out, err and the tags before
  local in=$1
  shift
  before="$(tags "$origin")|$(tags "$clone")"
  rc=0
  out=$(cd "$clone" && env PROJECT_ROOT="$clone" DEVKIT="$root" "$@" "$root/scripts/$script" <"$in" 2>"$work/err") || rc=$?
  err=$(<"$work/err")
}
untouched() { [[ $before != *tag-list-failed* && "$(tags "$origin")|$(tags "$clone")" == "$before" ]]; } # no tag created, locally or on origin
refused() { [[ $rc != 0 && $err == *"$1"* ]] && untouched; }
has_tag() { [[ " $(tags "$origin")" == *" $1 "* && " $(tags "$clone")" == *" $1 "* ]]; }
realgit=$(command -v git)
mkdir -p "$work/bin"
cat >"$work/bin/git" <<STUB
#!/bin/sh
# Test stub: STUB_VERSION answers git version (empty: no output, exit 1);
# STUB_NOSIGN drops -s from git tag, leaving a tag without a signature block, as
# a signer that exits 0 without signing would; STUB_LOCK is created after git
# tag, so that deleting the tag fails; STUB_LSREMOTE_FAIL makes git ls-remote
# exit 128. Every call is logged to STUB_LOG.
echo "\$*" >>"\$STUB_LOG"
case \$1 in version | --version) [ -n "\$STUB_VERSION" ] || exit 1; echo "\$STUB_VERSION"; exit 0 ;; esac
if [ "\$1" = ls-remote ] && [ -n "\${STUB_LSREMOTE_FAIL:-}" ]; then exit 128; fi
if [ "\$1" = tag ] && [ -n "\${STUB_NOSIGN:-}" ]; then
  for a; do shift; [ "\$a" = -s ] || set -- "\$@" "\$a"; done
fi
"$realgit" "\$@"
rc=\$?
if [ "\$1" = tag ] && [ -n "\${STUB_LOCK:-}" ]; then : >"\$STUB_LOCK"; fi
exit \$rc
STUB
chmod +x "$work/bin/git"
stub() { # stub VAR=value...: run "1.0.0" with the stub git first on PATH, logging to $work/gitlog
  : >"$work/gitlog"
  run "1.0.0" PATH="$work/bin:$PATH" STUB_LOG="$work/gitlog" "$@"
}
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

# case_suggest EXPECTED SEED...: accepting the default creates EXPECTED, a
# signed annotated tag, locally and on origin.
case_suggest() {
  local want=$1
  shift
  fresh
  seed "$@"
  run ""
  [[ $rc == 0 ]] && has_tag "$want" &&
    [[ $(g cat-file -t "refs/tags/$want") == tag ]] &&
    g cat-file tag "$want" | grep -q 'BEGIN SSH SIGNATURE'
}
case_no_tags() {
  fresh
  run ""
  refused "release tag"
}
case_typed() {
  fresh
  seed v0.5.0
  run "v3.0.0-rc1"
  [[ $rc == 0 ]] && has_tag v3.0.0-rc1
}
case_revision() {
  fresh
  run "" REVISION=1.0.0rc1
  [[ $rc == 0 ]] && has_tag 1.0.0rc1
}
case_ignores_unshaped() { # the latest is the highest release-shaped tag
  fresh
  seed 1.0.0 1.0.0-SNAPSHOT 2.0 junk
  run ""
  [[ $rc == 0 ]] && has_tag 1.0.1
}
case_mixed_prefix() { # git's version sort ranks v0.9.0 above 1.0.0 (contract.md)
  fresh
  seed 1.0.0 v0.9.0
  run ""
  [[ $rc == 0 ]] && has_tag v0.9.1
}
case_bad_shape() { # case_bad_shape VERSION: typed, and as REVISION
  fresh
  seed v0.5.0
  run "$1"
  refused "release tag" || return 1
  run "" REVISION="$1"
  refused "release tag"
}
case_empty_revision_prompts() { # an empty REVISION still prompts
  fresh
  seed v0.5.0
  run "" REVISION=
  [[ $rc == 0 ]] && has_tag v0.5.1
}
case_eof() { # end of input at the prompt (Ctrl-D, no terminal) is no answer
  fresh
  seed v0.5.0
  run_in /dev/null
  refused "No answer"
}
case_revision_named() { # a refused REVISION says where the value came from
  fresh
  run "" REVISION=1.0.0-SNAPSHOT
  refused "(from REVISION)"
}
case_no_remote_head() { # an origin whose HEAD names no branch
  fresh
  git -C "$origin" symbolic-ref HEAD refs/heads/none
  run "1.0.0"
  refused "Cannot read origin's default branch tip"
}
case_head_suffix() { # a ref ending in /HEAD on origin does not hide the tip
  fresh
  g checkout -q -b scratch
  echo scratch >"$clone/file"
  g commit -q -am scratch
  g push -q origin scratch:refs/heads/x/HEAD
  g checkout -q main
  run "1.0.0"
  [[ $rc == 0 ]] && has_tag 1.0.0
}
case_eof_partial() { # an answer without its newline, then end of input, is an answer
  fresh
  run_in <(printf '%s' 1.0.0)
  [[ $rc == 0 ]] && has_tag 1.0.0
}
case_sign_fails() { # a tag that cannot be signed is not created, nor pushed
  fresh
  g config user.signingKey "$work/missing-key"
  run "1.0.0"
  [[ $rc != 0 ]] && untouched
}
case_push_fails() { # a rejected push leaves no tag behind, locally either, and origin may hold it
  fresh
  printf '#!/bin/sh\nexit 1\n' >"$origin/hooks/pre-receive"
  chmod +x "$origin/hooks/pre-receive"
  run "1.0.0"
  refused "Push failed" && [[ $err == *"deleted again"* && $err == *"git ls-remote origin refs/tags/1.0.0"* ]]
}
case_push_delete_fails() { # a local tag that cannot be deleted after a failed push is not reported deleted
  fresh
  printf '#!/bin/sh\n: >"%s"\nexit 1\n' "$clone/.git/refs/tags/1.0.0.lock" >"$origin/hooks/pre-receive"
  chmod +x "$origin/hooks/pre-receive"
  run "1.0.0"
  [[ $rc != 0 && $err == *"Push failed"* && $err == *"deleting the local tag failed (git tag -d 1.0.0)"* && $err != *"deleted again"* &&
    $err == *"git ls-remote origin refs/tags/1.0.0"* &&
    "$(tags "$clone")" == "1.0.0 " && -z $(tags "$origin") ]]
}
case_old_git() { # a git older than 2.36 is refused before anything is fetched or tagged
  fresh
  stub STUB_VERSION="git version 2.34.1"
  refused "make tag needs git 2.36 or later; this is git version 2.34.1." && [[ $(<"$work/gitlog") == "version" ]]
}
case_git_version() { # case_git_version VERSION ok|no: the forms of git's version, as the floor reads them
  fresh
  stub STUB_VERSION="$1"
  if [[ $2 == ok ]]; then [[ $rc == 0 ]] && has_tag 1.0.0; else refused "make tag needs git 2.36 or later"; fi
}
case_unreadable_git() { # a git version that cannot be read is refused
  fresh
  stub STUB_VERSION=
  refused "make tag needs git 2.36 or later; this is an unreadable git version."
}
case_follow_tags() { # push.followTags=true does not send other local annotated tags
  fresh
  g config push.followTags true
  g tag -a -m x stray HEAD
  run "1.0.0"
  [[ $rc == 0 ]] && has_tag 1.0.0 && [[ " $(tags "$origin")" != *" stray "* ]]
}
case_stub_signer() { # case_stub_signer FORMAT ARMOR: tags signed through a stub gpg.FORMAT program are pushed
  fresh
  cat >"$work/gpg" <<'GPG'
#!/bin/sh
cat >/dev/null # read the payload first, as gpg does: git fails the signing when its write hits a closed pipe
echo "[GNUPG:] SIG_CREATED " >&2
printf -- '-----BEGIN %s-----\n\nabc\n-----END %s-----\n' "$STUB_ARMOR" "$STUB_ARMOR"
GPG
  chmod +x "$work/gpg"
  g config gpg.format "$1"
  g config "gpg.$1.program" "$work/gpg"
  g config user.signingKey stubkey
  run "1.0.0" STUB_ARMOR="$2"
  [[ $rc == 0 ]] && has_tag 1.0.0 && [[ $(g cat-file tag 1.0.0) == *"-----BEGIN $2-----"* ]]
}
case_unsigned() { # a git that creates a tag without signing it gets nothing pushed
  fresh
  stub STUB_VERSION="git version 2.47.3" STUB_NOSIGN=1
  refused "Tag 1.0.0 carries no signature" && [[ $err == *"deleted again"* ]]
}
case_unsigned_delete_fails() { # an unsigned tag that cannot be deleted is not reported deleted
  fresh
  stub STUB_VERSION="git version 2.47.3" STUB_NOSIGN=1 STUB_LOCK="$clone/.git/refs/tags/1.0.0.lock"
  [[ $rc != 0 && $err == *"carries no signature"* && $err == *"deleting the local tag failed"* && $err != *"deleted again"* &&
    "$(tags "$clone")" == "1.0.0 " && -z $(tags "$origin") ]]
}
case_branch_named() { # a branch named like the tag, on origin and here, does not stop the push
  fresh
  g branch 1.0.0
  g push -q origin 1.0.0
  run "1.0.0"
  [[ $rc == 0 ]] && has_tag 1.0.0 &&
    [[ $(g rev-parse refs/heads/1.0.0) == "$(git -C "$origin" rev-parse refs/heads/1.0.0)" &&
    $(g rev-parse refs/heads/1.0.0) == "$(g rev-parse main)" ]]
}
case_status_fails() { # a git status that fails is not a clean tree
  fresh
  g config status.renames bogus # of the commands tag.sh runs, only git status reads it
  ! g status --porcelain >/dev/null 2>&1 || return 1
  run "1.0.0"
  refused "Cannot read the working tree's status"
}
case_untag_eof() { # untag at end of input deletes nothing
  local script=untag.sh
  fresh
  seed 1.0.0
  run_in /dev/null
  refused "No answer"
}
case_untag_latest() { # untag defaults to the latest release, an rc sorting before its final
  local script=untag.sh
  fresh
  seed 1.0.0rc1 1.0.0 junk
  run ""
  [[ $rc == 0 && " $(tags "$origin")" != *" 1.0.0 "* && " $(tags "$clone")" != *" 1.0.0 "* ]] &&
    has_tag 1.0.0rc1
}
elsewhere() { # elsewhere LINE: run it with git's variables naming another repository, clean and at its origin's tip with a release tag, both left as they were
  local other=$work/other theirs
  rm -rf "$other" "$other.git"
  git init -q --bare "$other.git"
  git clone -q "$other.git" "$other" 2>/dev/null
  git -C "$other" commit -q --allow-empty -m theirs
  git -C "$other" tag 9.0.0
  git -C "$other" push -q origin main 9.0.0
  theirs=$(git -C "$other" for-each-ref; git -C "$other.git" for-each-ref)
  run "$1" GIT_DIR="$other/.git" GIT_WORK_TREE="$other" GIT_INDEX_FILE="$other/.git/index"
  [[ $(git -C "$other" for-each-ref; git -C "$other.git" for-each-ref) == "$theirs" ]]
}
case_elsewhere() {
  fresh
  seed 1.0.0
  elsewhere "" && [[ $rc == 0 ]] && has_tag 1.0.1
}
case_untag_elsewhere() {
  local script=untag.sh
  fresh
  seed 1.0.0
  elsewhere "" && [[ $rc == 0 && -z $(tags "$origin")$(tags "$clone") ]]
}
case_untag_none() { # no release tag, no default, and an empty answer deletes nothing
  local script=untag.sh
  fresh
  seed junk
  run ""
  refused "No tag given"
}
case_untag_ls_remote_fails() { # origin's tags unreadable: nothing is deleted, the local tag included
  local script=untag.sh
  fresh
  seed 1.0.0
  stub STUB_LSREMOTE_FAIL=1
  refused "Cannot read origin's tags (git ls-remote failed); nothing deleted." && has_tag 1.0.0
}
case_untag_follow_tags() { # push.followTags=true does not send other local annotated tags along with the deletion
  local script=untag.sh
  fresh
  seed 1.0.0
  g config push.followTags true
  g tag -a -m x stray HEAD
  run "1.0.0"
  [[ $rc == 0 && -z $(tags "$origin") && $(tags "$clone") == "stray " ]]
}
case_untag_recurse_submodules() { # push.recurseSubmodules=only, under which a plain git push sends nothing and exits 0, does not keep the tag on origin
  local script=untag.sh
  fresh
  seed 1.0.0
  g config push.recurseSubmodules only
  run "1.0.0"
  [[ $rc == 0 && -z $(tags "$origin")$(tags "$clone") ]]
}
case_untag_push_fails() { # origin refuses the deletion: the local tag is kept too
  local script=untag.sh
  fresh
  seed 1.0.0
  printf '#!/bin/sh\nexit 1\n' >"$origin/hooks/pre-receive"
  chmod +x "$origin/hooks/pre-receive"
  run "1.0.0"
  refused "Push failed; the local tag 1.0.0 is kept." && has_tag 1.0.0
}
case_untag_local_delete_fails() { # a local tag that cannot be deleted once origin's is gone: the message names the command, and a second run, which finds the tag only here, deletes it
  local script=untag.sh lock
  fresh
  seed 1.0.0
  lock=$clone/.git/refs/tags/1.0.0.lock
  printf '#!/bin/sh\n: >"%s"\n' "$lock" >"$origin/hooks/pre-receive"
  chmod +x "$origin/hooks/pre-receive"
  run "1.0.0"
  [[ $rc != 0 && $err == *"Deleting the local tag 1.0.0 failed: run git tag -d 1.0.0 before any other push"* && $out != *"deleted locally"* &&
    -z $(tags "$origin") && $(tags "$clone") == "1.0.0 " ]] || return 1
  rm "$lock"
  run "1.0.0"
  [[ $rc == 0 && $out == *"Tag 1.0.0 not found on remote."* && $out == *"Tag 1.0.0 deleted locally."* && -z $(tags "$clone") ]]
}
case_untag_nested() { # ls-remote tail-matches: x/refs/tags/1.0.0 on origin is not the tag 1.0.0
  local script=untag.sh lr
  fresh
  g push -q origin HEAD:refs/tags/x/refs/tags/1.0.0
  [[ $(git -C "$origin" for-each-ref --format='%(refname)' refs/tags) == refs/tags/x/refs/tags/1.0.0 ]] || return 1
  lr=$(g ls-remote --tags origin refs/tags/1.0.0) && [[ $lr == *$'\trefs/tags/x/refs/tags/1.0.0' ]] || return 1 # the premise: the pattern tail-matches the nested ref
  g fetch -q origin # untag's own fetch brings the nested tag here: take it into the before state
  run "1.0.0"
  [[ $rc == 0 && $out == *"Tag 1.0.0 not found on remote."* && $out == *"Tag 1.0.0 not found locally."* ]] &&
    [[ $(git -C "$origin" for-each-ref --format='%(refname)' refs/tags) == refs/tags/x/refs/tags/1.0.0 ]] &&
    untouched
}
case_untag_bad_shape() { # a name that is no release tag is refused before any delete
  local script=untag.sh
  fresh
  seed 1.0.0 junk
  run "junk"
  refused "Refusing tag 'junk': a release tag is X.Y.Z" && [[ $err == *"nothing deleted."* ]] &&
    has_tag junk && has_tag 1.0.0
}
case_posix_mode() { # release_tag.sh sources and answers under POSIX mode, where bash before 5.1 cannot parse a process substitution; where /bin/bash is 5.1 or later it checks the answer only
  fresh
  seed v1.2.0 v1.10.0 v1.10.0-rc1 junk
  # shellcheck disable=SC2016 # the inner shell expands $1
  [[ $(cd "$clone" && env POSIXLY_CORRECT=1 /bin/bash -c '. "$1"; latest_release_tag' _ "$root/scripts/lib/release_tag.sh") == v1.10.0 ]]
}
case_no_process_substitution() { # the structural half: CI's bash 5.x parses one under POSIX mode, so only the text shows it
  [[ -f $root/scripts/lib/release_tag.sh ]] && ! grep -qF '<(' "$root/scripts/lib/release_tag.sh"
}
case_latest_git_fails() { # a failing git yields no tag and status 0 under errexit in POSIX mode, where bash keeps -e in a command substitution
  # shellcheck disable=SC2016 # the inner shell expands $1 and $x
  [[ $(cd "$work" && env POSIXLY_CORRECT=1 GIT_CEILING_DIRECTORIES="$work" /bin/bash -ec '. "$1"; x=$(latest_release_tag); echo "ok:$x"' _ "$root/scripts/lib/release_tag.sh" 2> /dev/null) == ok: ]]
}
case_behind() {
  fresh
  echo two >"$clone/file"
  g commit -q -am two
  g push -q origin main
  g checkout -q --detach HEAD^
  run "1.0.0"
  refused "tip of origin's default branch" || return 1
  run "" REVISION=1.0.0
  refused "tip of origin's default branch"
}
case_head_symref_c1() { # origin's HEAD names a branch with a C1 byte: the refusal shows it replaced
  local b=$'m\xc2\x9bn'
  fresh
  g push -q origin "main:refs/heads/$b"
  git -C "$origin" symbolic-ref HEAD "refs/heads/$b"
  [[ $(git -C "$origin" symbolic-ref HEAD) == "refs/heads/$b" ]] || return 1 # the premise: git accepted the name
  echo two >"$clone/file"
  g commit -q -am two
  run "1.0.0"
  refused "tip of origin's default branch m?n:" && [[ $err != *$'\x9b'* ]]
}
case_other_branch() {
  fresh
  g checkout -q -b side
  echo side >"$clone/file"
  g commit -q -am side
  g push -q origin side
  run "1.0.0"
  refused "tip of origin's default branch"
}
case_unpushed() { # ahead of origin's tip is not the tip either
  fresh
  echo two >"$clone/file"
  g commit -q -am two
  run "1.0.0"
  refused "tip of origin's default branch"
}
case_dirty() {
  fresh
  echo dirty >>"$clone/file"
  run "1.0.0"
  refused "not clean" || return 1
  run "" REVISION=1.0.0
  refused "not clean"
}
case_quoted_status() { # the status lines tag.sh repeats quote a file name's C1 bytes, whatever core.quotePath says
  fresh
  g config core.quotePath false
  : >"$clone/"$'a\xc2\x9bb'
  [[ $(g status --porcelain) == *$'\x9b'* ]] || return 1 # the premise: unquoted, the byte reaches the output
  run "1.0.0"
  refused "not clean" && [[ $err != *$'\x9b'* && $err == *'\302\233'* ]]
}
case_untracked_hidden() { # the config does not hide untracked files from the gate
  fresh
  g config status.showUntrackedFiles no
  echo new >"$clone/untracked"
  run "1.0.0"
  refused "not clean"
}
case_fsmonitor_hidden_edit() { # an fsmonitor hook that reports no change does not hide an edit from the clean check
  local st
  fresh
  printf '#!/bin/sh\nprintf "tok\\0"\n' >"$work/fsmonitor" && chmod +x "$work/fsmonitor"
  g config core.fsmonitor "$work/fsmonitor"
  g update-index --fsmonitor
  g status --porcelain >/dev/null
  echo edit >>"$clone/file"
  st=$(g status --porcelain) && [[ -z $st ]] || return 1 # the premise: a plain status misses the edit
  run "1.0.0"
  refused "not clean" && [[ $err == *" M file"* ]]
}
case_untracked() {
  fresh
  echo new >"$clone/untracked"
  run "1.0.0"
  refused "not clean" || return 1
  run "" REVISION=1.0.0
  refused "not clean"
}

case_tag_unreadable_untracked_dir() { # a directory git status cannot read is not a clean tree; its C1 byte is replaced in the line repeated
  local d=$'d\xc2\x9bx'
  fresh
  mkdir "$clone/$d"
  echo x >"$clone/$d/f"
  chmod 000 "$clone/$d"
  run "1.0.0"
  chmod 700 "$clone/$d"
  refused "git status cannot read all of it (above)" && [[ $err == *"Permission denied"* && $err == *"'d?x/'"* && $err != *$'\x9b'* ]]
}
case_tag_failing_clean_filter() { # any stderr from git status refuses: a configured clean filter that cannot run
  local st
  fresh
  echo 'file filter=broken' >"$clone/.gitattributes"
  g add .gitattributes
  g commit -q -m attrs
  g push -q origin main
  g config filter.broken.clean nonexistent-cmd
  touch -t 200001010000 "$clone/file" # stat-dirty, so git status hashes it through the filter
  st=$(g --no-optional-locks status --porcelain 2>"$work/e") && [[ -z $st && -s $work/e ]] || return 1 # the premise: git exits 0, prints on stderr only
  run "1.0.0"
  refused "git status cannot read all of it (above)"
}

t "suggests the next patch of v0.5.0" case_suggest v0.5.1 v0.5.0
t "suggests the next patch of 1.2.3, the highest tag winning" case_suggest 1.2.4 1.2.3 1.2.0 1.1.9
t "orders versions numerically: 1.10.0 is above 1.9.9" case_suggest 1.10.1 1.9.9 1.10.0
t "suggests the next rc of 1.0.0rc1" case_suggest 1.0.0rc2 1.0.0rc1
t "suggests the next rc of v2.0.0-rc3" case_suggest v2.0.0-rc4 v2.0.0-rc3
t "an rc sorts before its final: 1.0.0rc1 and 1.0.0 suggest 1.0.1" case_suggest 1.0.1 1.0.0rc1 1.0.0
t "an rc sorts before its final: v1.0.0-rc2 and v1.0.0 suggest v1.0.1" case_suggest v1.0.1 v1.0.0-rc2 v1.0.0
t "orders rc numbers numerically: 1.0.0rc10 is above 1.0.0rc9" case_suggest 1.0.0rc11 1.0.0rc9 1.0.0rc10
t "no tag, no suggestion, and an empty answer is refused" case_no_tags
t "end of input at the prompt tags nothing" case_eof
t "a refused REVISION is named as the source" case_revision_named
t "tags not release-shaped are ignored" case_ignores_unshaped
t "a v-prefixed tag ranks above a bare one in the suggestion" case_mixed_prefix
t "an answer without a trailing newline is taken" case_eof_partial
t "a tag that cannot be signed is not created" case_sign_fails
t "a rejected push leaves no local tag and says origin may hold it" case_push_fails
t "a local tag that cannot be deleted after a failed push is not reported deleted" case_push_delete_fails
t "a git older than 2.36 is refused before anything is fetched" case_old_git
t "git 2.9.5 is refused" case_git_version "git version 2.9.5" no
t "git 1.99.0 is refused" case_git_version "git version 1.99.0" no
t "an unparsable git version is refused" case_git_version "something else" no
t "git 2.35.8 is refused" case_git_version "git version 2.35.8" no
t "git 3.0.0 is taken" case_git_version "git version 3.0.0" ok
case_tag_submodule_ignore_all() { # a dirty submodule that submodule.<name>.ignore=all hides from a plain status is refused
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
  run "1.0.0"
  refused "git status cannot read all of it (above)"
}
case_tag_replace_refs() { # a replace ref does not turn an unsigned tag into a signed one in the signature check
  local unsigned signed
  fresh
  # the tag object tag.sh would create, unsigned (the stub drops -s) at a fixed date, and a signed one to replace it with
  export GIT_COMMITTER_DATE='2000-01-01T00:00:00Z'
  g tag -a -m "Release 1.0.0" 1.0.0 HEAD
  unsigned=$(g rev-parse refs/tags/1.0.0)
  g tag -d 1.0.0 >/dev/null
  g tag -a -s -m "Release 1.0.0" signedtmp HEAD
  signed=$(g rev-parse refs/tags/signedtmp)
  g tag -d signedtmp >/dev/null
  unset GIT_COMMITTER_DATE
  [[ $unsigned != "$signed" ]] || return 1
  g replace "$unsigned" "$signed"
  # the premise: a plain read of the unsigned tag object shows the signature
  [[ $(g cat-file tag "$unsigned") == *'-----BEGIN SSH SIGNATURE-----'* ]] || return 1
  stub STUB_VERSION="git version 2.47.3" STUB_NOSIGN=1 GIT_COMMITTER_DATE='2000-01-01T00:00:00Z'
  refused "Tag 1.0.0 carries no signature"
}

t "a git version that cannot be read is refused" case_unreadable_git
t "git 2.36.0 is taken" case_git_version "git version 2.36.0" ok
t "a git version with an Apple suffix is taken" case_git_version "git version 2.39.5 (Apple Git-154)" ok
t "a git version with a windows suffix is taken" case_git_version "git version 2.45.1.windows.1" ok
t "a tag that carries no signature is deleted and not pushed" case_unsigned
t "an unsigned tag that cannot be deleted is not reported deleted" case_unsigned_delete_fails
t "push.followTags does not push other local tags" case_follow_tags
t "a tag signed with an OpenPGP signature block is pushed" case_stub_signer openpgp "PGP SIGNATURE"
t "a tag signed with an OpenPGP message block is pushed" case_stub_signer openpgp "PGP MESSAGE"
t "a tag signed with an X.509 signed-message block is pushed" case_stub_signer x509 "SIGNED MESSAGE"
t "a branch named like the tag does not stop the push" case_branch_named
case_tag_inert_lines() { # an ESC and a C1 byte git prints raw are replaced in the lines repeated, and the line end between two lines stays
  local d=$'s\x1b\xc2\x9bub' raw
  fresh
  mkdir "$clone/$d"
  echo x >"$clone/$d/f"
  g add "$d"
  g commit -q -m sub
  g push -q origin main
  echo edit >>"$clone/file"
  chmod 000 "$clone/$d"
  raw=$(g status --porcelain 2>&1)
  run "1.0.0"
  chmod 700 "$clone/$d"
  # the premise: git prints the name raw, the ESC and the C1 byte included, on a line before the edit's
  [[ $raw == *$'\x1b'*$'\x9b'*$'\n M file' ]] || return 1
  refused "git status cannot read all of it (above)" &&
    [[ $err != *$'\x1b'* && $err != *$'\x9b'* && $err == *"s??ub/f: Permission denied"$'\n'* && $err == *$'\n M file\n'* ]]
}
case_status_fails_c1() { # a C1 byte in git's message about a failed status is replaced in the line repeated
  local st
  fresh
  g config status.renames $'b\xc2\x9bogus'
  st=$(g status --porcelain 2>&1) && return 1 # the premise: git fails
  [[ $st == *$'\x9b'* ]] || return 1 # and echoes the byte raw
  run "1.0.0"
  refused "Cannot read the working tree's status" && [[ $err == *"b?ogus"* && $err != *$'\x9b'* ]]
}
case_tag_replace_status() { # a replace ref that makes a plain status read the tree as clean does not hide the edit
  local st new
  fresh
  echo edit >>"$clone/file"
  g add file
  new=$(g commit-tree -m edited "$(g write-tree)")
  g replace -f "$(g rev-parse HEAD)" "$new"
  st=$(g status --porcelain 2>&1) && [[ -z $st ]] || return 1 # the premise: a plain status prints nothing
  run "1.0.0"
  refused "not clean" && [[ $err == *"M  file"* ]]
}
t "a failing git status refuses" case_status_fails
t "a C1 byte in git's message about a failed status is replaced in the line repeated" case_status_fails_c1
t "refuses an edit a replace ref hides from a plain status" case_tag_replace_status
t "refuses a dirty submodule that submodule.<name>.ignore=all hides" case_tag_submodule_ignore_all
t "a replace ref does not make an unsigned tag pass the signature check" case_tag_replace_refs
t "a typed version is taken" case_typed
t "REVISION skips the prompt" case_revision
t "an empty REVISION prompts" case_empty_revision_prompts
for v in 1.2 01.2.3 1.2.3-SNAPSHOT 1.2.3rc01 V1.2.3 1.2.3-rc 1.2.3rc 1.2.3.4 v 1.2.3-rc1-x; do
  t "refuses the shape '$v', typed and as REVISION" case_bad_shape "$v"
done
t "refuses when HEAD is behind origin's tip" case_behind
t "refuses when HEAD is a commit not on the default branch" case_other_branch
t "the default branch it names in that refusal has its C1 bytes replaced" case_head_symref_c1
t "refuses when HEAD is ahead of origin's tip" case_unpushed
t "refuses a tree with a modified file" case_dirty
t "the status lines it repeats quote C1 bytes under core.quotePath=false" case_quoted_status
t "refuses a tree with an untracked file" case_untracked
t "refuses an edit an fsmonitor hook hides from a plain status" case_fsmonitor_hidden_edit
t "refuses a tree with an untracked file under status.showUntrackedFiles=no" case_untracked_hidden
if [[ $(id -u) != 0 ]]; then # root reads a directory whatever its mode
  t "refuses a tree with an untracked directory git status cannot read" case_tag_unreadable_untracked_dir
  t "replaces an ESC and a C1 byte in the lines repeated, keeping the line end between them" case_tag_inert_lines
fi
t "refuses a tree whose clean filter fails, though git status exits 0" case_tag_failing_clean_filter
t "refuses when origin's HEAD names no branch" case_no_remote_head
t "a ref ending in /HEAD on origin is not taken for its HEAD" case_head_suffix
t "untag defaults to the latest release tag, an rc before its final" case_untag_latest
t "untag at end of input deletes nothing" case_untag_eof
t "tag under another repository's GIT_DIR acts on the project" case_elsewhere
t "untag under another repository's GIT_DIR acts on the project" case_untag_elsewhere
t "untag refuses a failing ls-remote before deleting anything" case_untag_ls_remote_fails
t "untag under push.followTags pushes no other local tag" case_untag_follow_tags
t "untag deletes the tag on origin under push.recurseSubmodules=only" case_untag_recurse_submodules
t "untag keeps the local tag when origin refuses the deletion" case_untag_push_fails
t "untag says so when the local tag cannot be deleted after origin's, and a second run deletes it" case_untag_local_delete_fails
t "untag compares tag names whole: a nested ref is not the tag" case_untag_nested
t "untag refuses a name that is not release-shaped and deletes nothing" case_untag_bad_shape
t "untag without a release tag has no default and deletes nothing" case_untag_none
t "release_tag.sh sources and finds the latest tag under POSIX mode" case_posix_mode
t "release_tag.sh holds no process substitution" case_no_process_substitution
t "latest_release_tag yields nothing, and status 0, where git fails" case_latest_git_fails

[[ $fails == 0 ]] || {
  echo "$fails case(s) failed"
  exit 1
}
