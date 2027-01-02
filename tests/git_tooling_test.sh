#!/usr/bin/env bash
# Hermetic tests for scripts/branch.sh and scripts/rebase.sh: branch refuses to
# reset an existing branch over uncommitted tracked changes, a git status that
# fails, a directory it cannot read, an edit an fsmonitor hook or a replace ref
# hides or an untracked file in the reset's way, leaving origin untouched (and
# quotes C1 bytes in the status lines it repeats; an edit assume-unchanged or
# skip-worktree hides survives the reset's refusal, and one a clean filter maps
# back to the committed content is overwritten by the reset: an accepted limit,
# docs/contract.md), and otherwise resets and
# pushes it, local or only on origin; a local tag of
# the target's name changes neither that nor a new target's push, neither push
# sends followed tags, and the probe of origin compares whole ref names.
# Ref resolution: a source or target naming a ref is used by its full ref,
# anything else (HEAD~1, a SHA, :/msg, a detached HEAD) by its commit; one
# naming more than one ref (git's ambiguity text shown), a non-commit or nothing
# is refused before any branch changes. rebase rebases locally and leaves the
# remote alone. The git lines they repeat have control and C1 bytes replaced.
# Both act on the project under another repository's GIT_DIR, GIT_WORK_TREE and
# GIT_INDEX_FILE.
# Per case, a fresh bare origin and a clone of it; git reads no user or system
# config, ignore or attributes file, and not the caller's template directory,
# and runs no automatic gc or maintenance. Prints PASS/FAIL per case.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# shellcheck disable=SC2046 # one argument per variable name
unset $(git rev-parse --local-env-vars) CI REVISION GIT_CEILING_DIRECTORIES SSH_AUTH_SOCK GIT_TEMPLATE_DIR
export HOME=$work/home GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL=$work/gitconfig # never the caller's, nor XDG's
git config --file "$work/gitconfig" maintenance.auto false # no automatic gc or maintenance (zombies under a PID 1 that does not reap)
git config --file "$work/gitconfig" gc.auto 0
export GIT_ATTR_NOSYSTEM=1 XDG_CONFIG_HOME=$work/xdg-config
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
export LC_ALL=C
mkdir -p "$HOME"
git config --global init.defaultBranch main

origin=$work/origin.git clone=$work/clone
fresh() { # a new bare origin and a clone of it, one commit on main
  rm -rf "$origin" "$clone"
  git init -q --bare "$origin"
  git clone -q "$origin" "$clone" 2>/dev/null
  echo one >"$clone/file"
  echo shared >"$clone/shared"
  git -C "$clone" add file shared
  git -C "$clone" commit -q -m one
  git -C "$clone" push -q origin main
}
g() { git -C "$clone" "$@"; }
commit_on() { # commit_on FILE TEXT: a commit changing FILE on the current branch
  echo "$2" >"$clone/$1"
  g add "$1"
  g commit -q -m "$2"
}
run() { # run SCRIPT ANSWER...: one answer per line on stdin; sets rc, out and err
  local s=$1
  shift
  rc=0
  out=$(cd "$clone" && env PROJECT_ROOT="$clone" DEVKIT="$root" "$root/scripts/$s" < <(printf '%s\n' "$@") 2>"$work/err") || rc=$?
  err=$(<"$work/err")
}
remote_ref() { # the branch's commit on origin, "absent" only when git says it has none (status 1)
  git -C "$origin" rev-parse -q --verify "refs/heads/$1" || { [[ $? == 1 ]] && echo absent; }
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

case_branch_dirty() { # a tracked modification the checkout would carry is not reset away
  fresh
  g branch feature
  g checkout -q -b work
  echo modified >>"$clone/shared"
  run branch.sh feature origin/main
  [[ $rc == 1 && $err == *"Uncommitted changes would be lost by the reset to origin/main, or git status could not read the tree (above): commit or stash the changes, or fix what git names, first."* ]] &&
    [[ $(g rev-parse --abbrev-ref HEAD) == work ]] &&
    [[ $(<"$clone/shared") == $'shared\nmodified' ]] &&
    [[ $(remote_ref feature) == absent ]]
}
case_branch_status_fails() { # a git status that fails is not a clean tree
  fresh
  g branch feature
  g checkout -q -b work
  g config status.renames bogus # of the commands branch.sh runs before the reset, only git status reads it
  ! g status --porcelain >/dev/null 2>&1 || return 1
  run branch.sh feature origin/main
  [[ $rc == 1 && $err == *"Cannot read the working tree's status (git status failed)."* ]] &&
    [[ $(g rev-parse --abbrev-ref HEAD) == work ]] &&
    [[ $(remote_ref feature) == absent ]]
}
case_branch_submodule_ignore_all() { # a dirty submodule that submodule.<name>.ignore=all hides from a plain status is refused
  local sub=$work/sub st
  fresh
  rm -rf "$sub"
  git init -q "$sub" && echo x >"$sub/f" && git -C "$sub" add f && git -C "$sub" commit -q -m s
  g -c protocol.file.allow=always submodule -q add "$sub" sm
  g commit -q -m sm
  g push -q origin main
  g branch feature
  g checkout -q -b work
  g config submodule.sm.ignore all
  echo dirt >>"$clone/sm/f"
  st=$(g status --porcelain 2>&1) && [[ -z $st ]] || return 1 # the premise: a plain status reads it as clean
  run branch.sh feature origin/main
  [[ $rc == 1 && $err == *"Uncommitted changes would be lost by the reset to"* ]] &&
    [[ $(g rev-parse --abbrev-ref HEAD) == work ]] &&
    [[ $(remote_ref feature) == absent ]]
}
case_branch_quoted_status() { # the status lines branch.sh repeats quote a file name's C1 bytes, whatever core.quotePath says
  local name=$'a\xc2\x9bb'
  fresh
  echo x >"$clone/$name"
  g add "$name"
  g commit -q -m c1
  g push -q origin main
  g branch feature
  g checkout -q -b work
  g config core.quotePath false
  echo y >>"$clone/$name"
  [[ $(g status --porcelain) == *$'\x9b'* ]] || return 1 # the premise: unquoted, the byte reaches the output
  run branch.sh feature origin/main
  [[ $rc == 1 && $err == *"Uncommitted changes"* && $err != *$'\x9b'* && $err == *'\302\233'* ]] &&
    [[ $(remote_ref feature) == absent ]]
}
case_branch_staged() { # a staged-only change is refused too
  fresh
  g branch feature
  g checkout -q -b work
  echo modified >>"$clone/shared"
  g add shared
  run branch.sh feature origin/main
  [[ $rc == 1 && $err == *"Uncommitted changes would be lost by the reset to"* ]] &&
    [[ $(g rev-parse --abbrev-ref HEAD) == work ]] &&
    [[ $(g diff --cached --name-only) == shared ]] &&
    [[ $(remote_ref feature) == absent ]]
}
case_branch_fsmonitor_hidden_edit() { # an fsmonitor hook that reports no change does not hide an edit from the clean check
  local st
  fresh
  g branch feature
  g checkout -q -b work
  printf '#!/bin/sh\nprintf "tok\\0"\n' >"$work/fsmonitor" && chmod +x "$work/fsmonitor"
  g config core.fsmonitor "$work/fsmonitor"
  g update-index --fsmonitor
  g status --porcelain >/dev/null
  echo modified >>"$clone/shared"
  st=$(g status --porcelain) && [[ -z $st ]] || return 1 # the premise: a plain status misses the edit
  run branch.sh feature origin/main
  [[ $rc == 1 && $err == *"Uncommitted changes would be lost by the reset to"* && $err == *" M shared"* ]] &&
    [[ $(g rev-parse --abbrev-ref HEAD) == work ]] &&
    [[ $(<"$clone/shared") == $'shared\nmodified' ]] &&
    [[ $(remote_ref feature) == absent ]]
}
case_branch_hidden_edit() { # case_branch_hidden_edit FLAG: an edit update-index FLAG hides survives: reset --keep refuses after the checkout moved HEAD (an accepted limit), nothing pushed
  local feature st
  fresh
  g branch feature
  g push -q origin feature
  feature=$(g rev-parse feature)
  g checkout -q -b adv
  commit_on shared advanced # the source's version of the file the edit sits on, so the reset has to touch it
  g push -q origin adv:main
  g checkout -q main
  g fetch -q
  echo modified >>"$clone/shared"
  g update-index "$1" shared
  st=$(g status --porcelain) && [[ -z $st ]] || return 1 # the premise: a plain status reads the tree as clean
  run branch.sh feature origin/main
  [[ $rc != 0 ]] &&
    [[ $(g rev-parse --abbrev-ref HEAD) == feature ]] &&
    [[ $(<"$clone/shared") == $'shared\nmodified' ]] &&
    [[ $(g rev-parse feature) == "$feature" ]] &&
    [[ $(remote_ref feature) == "$feature" ]]
}
case_branch_clean_filter_edit() { # an edit a clean filter maps back to the committed content passes the check, and the reset overwrites it where the source differs (an accepted limit, docs/contract.md's branch bullet)
  local st source
  fresh
  g branch feature
  g push -q origin feature
  g checkout -q -b adv
  commit_on file two
  g push -q origin adv:main
  source=$(g rev-parse adv)
  g checkout -q main
  g fetch -q
  echo 'file filter=strip' >"$clone/.git/info/attributes"
  g config filter.strip.clean 'tr A-Z a-z'
  g config filter.strip.smudge cat
  echo ONE >"$clone/file" # the committed "one", in capitals: the same size
  st=$(g status --porcelain) && [[ -z $st ]] || return 1 # the premise: a plain status reads the tree as clean
  run branch.sh feature origin/main
  [[ $rc == 0 && $(<"$clone/file") == two ]] &&
    [[ $(g rev-parse feature) == "$source" ]] &&
    [[ $(remote_ref feature) == "$source" ]]
}
case_branch_inert_lines() { # an ESC and a C1 byte git prints raw are replaced in the lines repeated, and the line end between two lines stays
  local head sub=$'s\x1b\xc2\x9bub' raw
  fresh
  mkdir "$clone/$sub"
  echo tracked >"$clone/$sub/f"
  g add "$sub"
  g commit -q -m sub
  g push -q origin main
  g branch feature
  g checkout -q -b work
  echo modified >>"$clone/shared"
  head=$(g rev-parse HEAD)
  chmod 000 "$clone/$sub"
  raw=$(g status --porcelain 2>&1)
  run branch.sh feature origin/main
  chmod 700 "$clone/$sub"
  # the premise: git prints the name raw, the ESC and the C1 byte included, on a line before the edit's
  [[ $raw == *$'\x1b'*$'\x9b'*$'\n M shared' ]] || return 1
  [[ $rc == 1 && $err != *$'\x1b'* && $err != *$'\x9b'* && $err == *"s??ub/f: Permission denied"$'\n'* && $err == *$'\n M shared\n'* ]] &&
    [[ $(g rev-parse HEAD) == "$head" ]] &&
    [[ $(remote_ref feature) == absent ]]
}
case_branch_status_fails_c1() { # a C1 byte in git's message about a failed status is replaced in the line repeated
  local st
  fresh
  g branch feature
  g checkout -q -b work
  g config status.renames $'b\xc2\x9bogus'
  st=$(g status --porcelain 2>&1) && return 1 # the premise: git fails
  [[ $st == *$'\x9b'* ]] || return 1 # and echoes the byte raw
  run branch.sh feature origin/main
  [[ $rc == 1 && $err == *"Cannot read the working tree's status"* && $err == *"b?ogus"* && $err != *$'\x9b'* ]] &&
    [[ $(g rev-parse --abbrev-ref HEAD) == work ]] &&
    [[ $(remote_ref feature) == absent ]]
}
case_branch_replace_status() { # a replace ref that makes a plain status read the tree as clean does not hide the edit
  local st new
  fresh
  g branch feature
  g checkout -q -b work
  echo edit >>"$clone/shared"
  g add shared
  new=$(g commit-tree -m edited "$(g write-tree)")
  g replace -f "$(g rev-parse HEAD)" "$new"
  st=$(g status --porcelain 2>&1) && [[ -z $st ]] || return 1 # the premise: a plain status prints nothing
  run branch.sh feature origin/main
  [[ $rc == 1 && $err == *"Uncommitted changes would be lost by the reset to"* && $err == *"M  shared"* ]] &&
    [[ $(g rev-parse --abbrev-ref HEAD) == work ]] &&
    [[ $(remote_ref feature) == absent ]]
}
case_branch_current() { # the target is the current branch, with a tracked edit
  local before
  fresh
  g checkout -q -b feature
  commit_on file stale
  g push -q origin feature
  before=$(g rev-parse feature)
  echo modified >>"$clone/shared"
  run branch.sh feature origin/main
  [[ $rc == 1 && $err == *"Uncommitted changes would be lost by the reset to"* ]] &&
    [[ $(g rev-parse feature) == "$before" ]] &&
    [[ $(<"$clone/shared") == $'shared\nmodified' ]] &&
    [[ $(remote_ref feature) == "$before" ]]
}
case_branch_remote_only() { # a target only on origin is refused with a tracked edit
  fresh
  g checkout -q -b feature
  g push -q origin feature
  g checkout -q main
  g branch -q -D feature
  echo modified >>"$clone/shared"
  run branch.sh feature origin/main
  [[ $rc == 1 && $err == *"Uncommitted changes would be lost by the reset to"* ]] &&
    { g show-ref --verify --quiet refs/heads/feature; [[ $? == 1 ]]; } &&
    [[ $(g rev-parse --abbrev-ref HEAD) == main ]] &&
    [[ $(remote_ref feature) == "$(g rev-parse main)" ]]
}
case_branch_untracked() { # an untracked file the source tracks is not overwritten
  fresh
  g branch feature
  commit_on new theirs
  g push -q origin main
  g checkout -q -b work feature
  echo mine >"$clone/new"
  run branch.sh feature origin/main
  [[ $rc != 0 ]] &&
    [[ $(<"$clone/new") == mine ]] &&
    [[ $(remote_ref feature) == absent ]]
}
case_branch_clean() { # a clean tree: the existing branch is reset to the source and pushed
  fresh
  g checkout -q -b feature
  commit_on file stale
  g push -q origin feature
  g checkout -q main
  run branch.sh feature origin/main
  [[ $rc == 0 ]] &&
    [[ $(g rev-parse feature) == "$(g rev-parse origin/main)" ]] &&
    [[ $(git -C "$origin" rev-parse feature) == "$(g rev-parse origin/main)" ]]
}
case_branch_tag_named() { # a local tag named like the target does not make the push ambiguous
  fresh
  g checkout -q -b feature
  commit_on file stale
  g push -q origin feature
  g checkout -q main
  g tag feature
  run branch.sh feature origin/main
  [[ $rc == 0 ]] &&
    [[ $(remote_ref feature) == "$(g rev-parse origin/main)" ]] &&
    { git -C "$origin" rev-parse -q --verify refs/tags/feature >/dev/null; [[ $? == 1 ]]; }
}
case_branch_remote_only_tag_named() { # a target only on origin, beside a local tag of its name, is reset and pushed
  fresh
  g checkout -q -b feature
  commit_on file stale
  g push -q origin feature
  g checkout -q main
  g branch -q -D feature
  g tag feature
  g config branch.autoSetupMerge false # only an explicit --track sets the upstream
  run branch.sh feature origin/main
  [[ $rc == 0 ]] &&
    [[ $(g symbolic-ref -q HEAD) == refs/heads/feature ]] &&
    [[ $(remote_ref feature) == "$(g rev-parse origin/main)" ]] &&
    [[ $(g config branch.feature.merge) == refs/heads/feature ]] &&
    { git -C "$origin" rev-parse -q --verify refs/tags/feature >/dev/null; [[ $? == 1 ]]; }
}
case_branch_new_tag_named() { # a new target beside a local tag of its name is pushed, with its upstream
  fresh
  g tag feature
  run branch.sh feature origin/main
  [[ $rc == 0 ]] &&
    [[ $(remote_ref feature) == "$(g rev-parse origin/main)" ]] &&
    [[ $(g config branch.feature.remote) == origin ]] &&
    [[ $(g config branch.feature.merge) == refs/heads/feature ]]
}
case_branch_follow_tags() { # push.followTags=true sends no local annotated tag along, with a new target or an existing one
  local tags
  fresh
  g config push.followTags true
  g tag -a -m x stray
  run branch.sh feature origin/main
  [[ $rc == 0 && $(remote_ref feature) == "$(g rev-parse origin/main)" ]] || return 1
  tags=$(git -C "$origin" tag -l) && [[ -z $tags ]] || return 1
  g checkout -q main
  commit_on file two
  g push -q --no-follow-tags origin main
  run branch.sh feature origin/main
  [[ $rc == 0 && $(remote_ref feature) == "$(g rev-parse main)" ]] || return 1
  tags=$(git -C "$origin" tag -l) && [[ -z $tags ]]
}
case_branch_probe_whole_name() { # origin's y/feature and x/refs/heads/feature are not the existing branch feature
  fresh
  g push -q origin main:refs/heads/y/feature main:refs/heads/x/refs/heads/feature
  [[ $(g ls-remote --heads origin refs/heads/feature | cut -f2) == *refs/heads/x/refs/heads/feature* ]] || return 1 # the premise: the tail-match returns it
  run branch.sh feature ""
  [[ $rc == 0 ]] &&
    [[ $(g config branch.feature.remote) == origin ]] &&
    [[ $(g config branch.feature.merge) == refs/heads/feature ]] &&
    [[ $(remote_ref feature) == "$(g rev-parse origin/main)" ]]
}
ambiguous_source() { # a tag origin/main at another commit than the remote-tracking branch
  fresh
  commit_on file two
  g tag origin/main
  g reset -q --hard HEAD^
}
case_branch_default_beside_tag() { # the default source is the remote-tracking branch, not a tag of its name
  ambiguous_source
  run branch.sh feature ""
  [[ $rc == 0 ]] &&
    [[ $(remote_ref feature) == "$(g rev-parse refs/remotes/origin/main)" ]] &&
    [[ $(g rev-parse feature) != "$(g rev-parse refs/tags/origin/main)" ]]
}
case_branch_source_ambiguous() { # a typed origin/main beside that tag is refused, whatever core.warnAmbiguousRefs says
  local head cfg
  for cfg in unset false; do
    ambiguous_source
    [[ $cfg == unset ]] || g config core.warnAmbiguousRefs false
    head=$(g rev-parse HEAD)
    run branch.sh feature origin/main
    [[ $rc == 1 && $err == *"refname 'origin/main' is ambiguous"* && $err == *"Refusing origin/main: git warned about it (above)."* ]] &&
      [[ $(g rev-parse HEAD) == "$head" ]] &&
      [[ $(g symbolic-ref -q HEAD) == refs/heads/main ]] &&
      { g rev-parse -q --verify refs/heads/feature >/dev/null; [[ $? == 1 ]]; } &&
      [[ $(remote_ref feature) == absent ]] || return 1
  done
}
case_branch_source_sha() { # a commit id is a source as it is
  local sha
  fresh
  g checkout -q -b side
  commit_on file two # a commit not on origin
  sha=$(g rev-parse HEAD)
  g checkout -q main
  run branch.sh feature "$sha"
  [[ $rc == 0 ]] &&
    [[ $(g rev-parse feature) == "$sha" ]] &&
    [[ $(remote_ref feature) == "$sha" ]]
}
case_branch_source_tag() { # a tag is a source
  local sha
  fresh
  g checkout -q -b side
  commit_on file two # a commit not on origin
  sha=$(g rev-parse HEAD)
  g tag v1
  g checkout -q main
  run branch.sh feature v1
  [[ $rc == 0 ]] &&
    [[ $(g rev-parse feature) == "$sha" ]] &&
    [[ $(remote_ref feature) == "$sha" ]]
}
case_branch_head_parent() { # HEAD~1 is the parent of the commit you stand on, not of the target's tip
  fresh
  commit_on file two
  g push -q origin main
  g checkout -q -b feature
  commit_on other mine
  g push -q origin feature
  g checkout -q main
  run branch.sh feature HEAD~1
  [[ $rc == 0 ]] &&
    [[ $(g rev-parse feature) == "$(g rev-parse main~1)" ]] &&
    [[ $(remote_ref feature) == "$(g rev-parse main~1)" ]]
}
case_branch_detached_head() { # a detached HEAD as source is the commit you stand on, not HEAD of the target
  local x
  fresh
  g checkout -q -b feature
  commit_on other mine
  g push -q origin feature
  g checkout -q main
  commit_on file two
  g push -q origin main
  g checkout -q --detach
  commit_on file detached
  x=$(g rev-parse HEAD)
  run branch.sh feature HEAD
  [[ $rc == 0 ]] &&
    [[ $(g rev-parse feature) == "$x" ]] &&
    [[ $(remote_ref feature) == "$x" ]]
}
case_branch_source_tree_tag() { # a tag of a tree names no commit: refused before any branch changes
  local before
  fresh
  g checkout -q -b feature
  commit_on other mine
  g push -q origin feature
  g checkout -q main
  before=$(g rev-parse feature)
  g tag treetag "$(g rev-parse 'HEAD^{tree}')"
  run branch.sh feature treetag
  [[ $rc == 1 && $err == *"treetag names no commit."* ]] &&
    [[ $(g rev-parse --abbrev-ref HEAD) == main ]] &&
    [[ $(g rev-parse feature) == "$before" ]] &&
    [[ $(remote_ref feature) == "$before" ]]
}
case_branch_source_caret() { # ^main is an exclusion, not a source
  local before
  fresh
  g branch feature
  before=$(g rev-parse feature)
  run branch.sh feature ^main
  [[ $rc == 1 && $err == *"Refusing the source ^main; no branch changed."* ]] &&
    [[ $(g rev-parse --abbrev-ref HEAD) == main ]] &&
    [[ $(g rev-parse feature) == "$before" ]] &&
    [[ $(remote_ref feature) == absent ]]
}
case_branch_source_missing() { # a nonexistent source creates nothing and moves nothing
  local head
  fresh
  head=$(g rev-parse HEAD)
  run branch.sh feature nonexistent
  [[ $rc == 1 && $err == *"nonexistent names no commit."* ]] &&
    { g rev-parse -q --verify refs/heads/feature >/dev/null; [[ $? == 1 ]]; } &&
    [[ $(g rev-parse HEAD) == "$head" ]] &&
    [[ $(g symbolic-ref -q HEAD) == refs/heads/main ]] &&
    [[ $(remote_ref feature) == absent ]]
}
case_branch_default_beside_full_name_tag() { # a tag refs/tags/refs/remotes/origin/main does not make the full default ambiguous
  local tip
  fresh
  tip=$(g rev-parse HEAD)
  commit_on file two
  g tag refs/remotes/origin/main
  g reset -q --hard "$tip"
  run branch.sh feature ""
  [[ $rc == 0 ]] &&
    [[ $(g rev-parse feature) == "$tip" ]] &&
    [[ $(remote_ref feature) == "$tip" ]]
}
case_branch_source_message() { # :/msg names a commit not on origin
  local sha
  fresh
  commit_on file needle
  sha=$(g rev-parse HEAD)
  commit_on file after
  run branch.sh feature ':/needle'
  [[ $rc == 0 ]] &&
    [[ $(g rev-parse feature) == "$sha" ]] &&
    [[ $(remote_ref feature) == "$sha" ]]
}
case_branch_ls_remote_fails() { # origin's branch list unreadable after the fetch: nothing is pushed
  local stub=$work/stub
  fresh
  rm -rf "$stub"
  mkdir "$stub"
  # shellcheck disable=SC2016 # the stub expands its own $1 and $@
  printf '#!/bin/sh\n[ "$1" = ls-remote ] && exit 128\nexec %s "$@"\n' "$(command -v git)" >"$stub/git"
  chmod +x "$stub/git"
  PATH=$stub:$PATH run branch.sh feature ""
  [[ $rc == 1 && $err == *"nothing pushed"* ]] &&
    [[ $(remote_ref feature) == absent ]]
}
case_rebase_ambiguous() { # a typed origin/main beside a tag of that name is refused
  local head
  ambiguous_source
  g checkout -q -b feature
  commit_on other mine
  head=$(g rev-parse HEAD)
  run rebase.sh origin/main
  [[ $rc == 1 && $err == *"refname 'origin/main' is ambiguous"* && $err == *"Refusing origin/main: git warned about it (above)."* ]] &&
    [[ $(g rev-parse HEAD) == "$head" ]]
}
case_branch_source_c1_name() { # git's ambiguity warning names a ref with a C1 byte: the lines repeated have it replaced (the "Refusing" line echoes the typed name)
  local head name=$'b\xc2\x9bx'
  fresh
  g branch "$name"
  g tag "$name"
  g rev-parse --verify -q "refs/tags/$name" >/dev/null || return 1 # the premise: git accepted the name
  head=$(g rev-parse HEAD)
  run branch.sh feature "$name"
  [[ $rc == 1 && $err == *"refname 'b?x' is ambiguous"* && ${err%%$'\n'Refusing*} != *$'\x9b'* && $err == *"git warned about it (above)."* ]] &&
    [[ $(g rev-parse HEAD) == "$head" ]] &&
    [[ $(remote_ref feature) == absent ]]
}
case_rebase_c1_name() { # the same warning, repeated by rebase.sh
  local head name=$'b\xc2\x9bx'
  fresh
  g checkout -q -b feature
  commit_on other mine
  g branch "$name"
  g tag "$name"
  g rev-parse --verify -q "refs/tags/$name" >/dev/null || return 1 # the premise: git accepted the name
  head=$(g rev-parse HEAD)
  run rebase.sh "$name"
  [[ $rc == 1 && $err == *"refname 'b?x' is ambiguous"* && ${err%%$'\n'Refusing*} != *$'\x9b'* && $err == *"git warned about it (above)."* ]] &&
    [[ $(g rev-parse HEAD) == "$head" ]]
}
case_rebase_missing() { # a nonexistent target is refused and HEAD stays
  local head
  fresh
  head=$(g rev-parse HEAD)
  run rebase.sh nonexistent
  [[ $rc == 1 && $err == *"nonexistent names no commit."* && $err == *"Refusing the target nonexistent; no branch changed."* ]] &&
    [[ $(g rev-parse HEAD) == "$head" ]]
}
case_rebase_local() { # rebase rewrites the local branch only
  local remote
  fresh
  g checkout -q -b feature
  commit_on other mine
  g push -q -u origin feature
  remote=$(git -C "$origin" rev-parse feature)
  g checkout -q main
  commit_on file two
  g push -q origin main
  g checkout -q feature
  run rebase.sh origin/main
  [[ $rc == 0 && $out == *"Rebase completed; review it, then push with git push --force-with-lease --force-if-includes."* ]] &&
    [[ $(git -C "$origin" rev-parse feature) == "$remote" ]] &&
    [[ $(g rev-parse feature^) == "$(g rev-parse origin/main)" ]]
}

elsewhere() { # elsewhere SCRIPT ANSWER...: run it with git's variables naming another repository, on a branch behind its own main, which stays as it was, as does its origin
  local other=$work/other before
  rm -rf "$other" "$other.git"
  git clone -q --bare "$origin" "$other.git"
  git clone -q "$other.git" "$other"
  git -C "$other" checkout -q -b feature
  git -C "$other" commit -q --allow-empty -m theirs
  git -C "$other" checkout -q main
  git -C "$other" commit -q --allow-empty -m "their main"
  git -C "$other" push -q origin main
  git -C "$other" checkout -q feature
  echo theirs >"$other/staged" && git -C "$other" add staged # its index differs from the project's
  before=$(git -C "$other" for-each-ref; git -C "$other.git" for-each-ref; git -C "$other" symbolic-ref HEAD)
  export GIT_DIR=$other/.git GIT_WORK_TREE=$other GIT_INDEX_FILE=$other/.git/index
  run "$@"
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
  [[ $(git -C "$other" for-each-ref; git -C "$other.git" for-each-ref; git -C "$other" symbolic-ref HEAD) == "$before" ]]
}
case_branch_elsewhere() {
  fresh
  g branch topic # an existing one, so that branch.sh asks git status, which reads the index
  elsewhere branch.sh topic origin/main &&
    [[ $rc == 0 && $(g rev-parse --abbrev-ref HEAD) == topic && $(remote_ref topic) == "$(g rev-parse origin/main)" ]]
}
case_rebase_elsewhere() {
  fresh
  g checkout -q -b feature
  commit_on file feature
  g checkout -q main
  commit_on shared main
  g push -q origin main
  g checkout -q feature
  elsewhere rebase.sh origin/main &&
    [[ $rc == 0 && $(g rev-parse feature^) == "$(g rev-parse origin/main)" ]]
}

unreadable_dir() { # unreadable_dir DIR: the directory chmod 000 for one branch.sh run, readable again before the caller asserts
  chmod 000 "$clone/$1"
  run branch.sh feature origin/main
  chmod 700 "$clone/$1"
}
case_branch_unreadable_tracked_dir() { # a tracked directory git status cannot read is not a clean tree; its C1 byte is replaced in the line repeated
  local head sub=$'s\xc2\x9bub'
  fresh
  mkdir "$clone/$sub"
  echo tracked >"$clone/$sub/f"
  g add "$sub"
  g commit -q -m sub
  g push -q origin main
  g branch feature
  g checkout -q -b work
  head=$(g rev-parse HEAD)
  unreadable_dir "$sub"
  [[ $rc == 1 && $err == *"s?ub/f: Permission denied"* && $err != *$'\x9b'* && $err == *"git status could not read the tree (above)"* ]] &&
    [[ $(g rev-parse HEAD) == "$head" ]] &&
    [[ $(g rev-parse --abbrev-ref HEAD) == work ]] &&
    [[ $(remote_ref feature) == absent ]]
}
case_branch_unreadable_untracked_dir() { # an untracked directory is read by neither the status nor the reset
  fresh
  g branch feature
  mkdir "$clone/d"
  echo x >"$clone/d/f"
  unreadable_dir d
  [[ $rc == 0 ]] &&
    [[ $(g rev-parse feature) == "$(g rev-parse origin/main)" ]] &&
    [[ $(remote_ref feature) == "$(g rev-parse origin/main)" ]]
}

t "branch onto an existing branch refuses uncommitted tracked changes" case_branch_dirty
t "branch refuses when git status fails" case_branch_status_fails
t "branch refuses a staged-only change" case_branch_staged
t "branch quotes C1 bytes in the status lines it repeats under core.quotePath=false" case_branch_quoted_status
t "branch refuses a dirty submodule that submodule.<name>.ignore=all hides" case_branch_submodule_ignore_all
t "branch refuses an edit an fsmonitor hook hides from a plain status" case_branch_fsmonitor_hidden_edit
t "an assume-unchanged edit survives: the reset refuses, nothing is pushed" case_branch_hidden_edit --assume-unchanged
t "a skip-worktree edit survives: the reset refuses, nothing is pushed" case_branch_hidden_edit --skip-worktree
t "an edit a clean filter maps back to the committed content is overwritten by the reset (an accepted limit)" case_branch_clean_filter_edit
t "branch refuses when git status fails, a C1 byte in its message replaced" case_branch_status_fails_c1
t "branch refuses an edit a replace ref hides from a plain status" case_branch_replace_status
t "branch refuses a tracked edit when the target is the current branch" case_branch_current
t "branch refuses a tracked edit when the target is only on origin" case_branch_remote_only
t "branch refuses where an untracked file is in the reset's way" case_branch_untracked
t "branch onto an existing branch resets and pushes it on a clean tree" case_branch_clean
t "branch resets and pushes an existing target beside a tag of its name" case_branch_tag_named
t "branch resets and pushes a target only on origin beside a tag of its name" \
  case_branch_remote_only_tag_named
t "branch pushes a new target beside a tag of its name, with its upstream" case_branch_new_tag_named
t "branch under push.followTags pushes no local tag, with a new target or an existing one" case_branch_follow_tags
t "branch compares whole ref names when probing origin for the target" case_branch_probe_whole_name
t "branch's default source is the remote-tracking branch beside a tag of its name" case_branch_default_beside_tag
t "branch refuses a source naming more than one ref" case_branch_source_ambiguous
t "branch takes a commit id as a source" case_branch_source_sha
t "branch takes a tag as a source" case_branch_source_tag
t "branch resets to HEAD~1 of the commit it stands on" case_branch_head_parent
t "branch takes a detached HEAD as the commit it stands on" case_branch_detached_head
t "branch refuses a tag of a tree before any branch changes" case_branch_source_tree_tag
t "branch refuses ^main as a source" case_branch_source_caret
t "branch refuses a nonexistent source" case_branch_source_missing
t "branch's default source beside a tag of the full remote-tracking name" case_branch_default_beside_full_name_tag
t "branch takes :/msg as a source" case_branch_source_message
t "branch pushes nothing when origin's branch list is unreadable" case_branch_ls_remote_fails
t "rebase refuses a target naming more than one ref" case_rebase_ambiguous
t "branch repeats git's warning about a source with a C1 byte in its name, replaced" case_branch_source_c1_name
t "rebase repeats git's warning about a target with a C1 byte in its name, replaced" case_rebase_c1_name
t "rebase refuses a nonexistent target" case_rebase_missing
t "rebase rebases locally and does not push" case_rebase_local
t "branch under another repository's GIT_DIR acts on the project" case_branch_elsewhere
t "rebase under another repository's GIT_DIR acts on the project" case_rebase_elsewhere
if [[ $(id -u) != 0 ]]; then # root reads a directory whatever its mode
  t "branch refuses a tracked directory git status cannot read" case_branch_unreadable_tracked_dir
  t "branch replaces an ESC and a C1 byte in the lines repeated, keeping the line end between them" case_branch_inert_lines
  t "branch resets past an untracked directory it cannot read" case_branch_unreadable_untracked_dir
fi

[[ $fails == 0 ]] || {
  echo "$fails case(s) failed"
  exit 1
}
