#!/bin/bash -p
# Hermetic tests for scripts/hooks.sh and the hooks it installs. Per case, a
# fresh clone of a local bare origin holding a stub project: devkit.toml with
# a pin, .devkit linking to it, and a Makefile whose lint-repo and test
# targets log to $HOOK_LOG, fail when FAIL names them, and test also runs the
# shell code in DURING. DEVKIT is this repository; git reads no user or system
# config, ignore or attributes file, and not the caller's template directory,
# and runs no automatic gc or maintenance. Prints PASS/FAIL per case.
# An inherited shell function could replace git or any command of the cases' own
# calls: under -p this shell imports none, and scripts/gate.sh's six strip lines,
# run here before anything else (and before set -u, as there), keep every bash
# the cases start from importing one (a removal loop would call declare, read
# and unset, which one can replace).
# Exactly the six lines: a range whose end stopped matching would run to the end of gate.sh.
strip=$(sed -n '/^\[\[ -o privileged \]\]/,/^unset dk_e /p' "$(dirname "$0")/../scripts/gate.sh") || strip=
[[ $(wc -l <<<"$strip") -eq 6 && ${strip##*$'\n'} == "unset dk_e "* ]] ||
  { echo "ERROR: the six strip lines could not be read from scripts/gate.sh" >&2; exit 1; }
eval "$strip"
unset strip
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
# Physical: hooks.sh reports resolved paths, and macOS's TMPDIR is under the
# /var -> /private/var symlink. Two steps: inside a substitution a failed
# mktemp would leave `cd ""`, which bash 3.2 accepts, and the trap would remove
# the caller's directory.
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
fifo_writer= # set here, so the trap never kills an ambient PID
trap '[[ -z $fifo_writer ]] || kill "$fifo_writer" 2>/dev/null || :; rm -rf "$work"' EXIT # and the FIFO writer case_gate_maven_config_fifo may leave
# shellcheck disable=SC2046 # one argument per variable name
unset $(git rev-parse --local-env-vars) CI FAIL GIT_CEILING_DIRECTORIES GIT_TEMPLATE_DIR
# What the hooks and make gate react to: an ambient one would change the cases.
unset ONLY MAVEN_ARGS MAVEN_OPTS MAVEN_DEBUG_OPTS JDK_ALTERNATE_VM MAVEN_BASEDIR JAVA_TOOL_OPTIONS JDK_JAVA_OPTIONS _JAVA_OPTIONS OPENJ9_JAVA_OPTIONS IBM_JAVA_OPTIONS PYTEST_ADDOPTS PYTEST_PLUGINS COVERAGE_RCFILE COVERAGE_FORCE_CONFIG PYTHONOPTIMIZE MAVEN_SKIP_RC BASH_ENV DEVKIT_UNEXPORTED \
  X Y D SEL NOPE F d p r MAKEFLAGS MFLAGS GNUMAKEFLAGS MAKELEVEL MAKEFILES
export HOME=$work/home GIT_CONFIG_GLOBAL=$work/gitconfig GIT_CONFIG_NOSYSTEM=1
git config --file "$work/gitconfig" maintenance.auto false # no automatic gc or maintenance (zombies under a PID 1 that does not reap)
git config --file "$work/gitconfig" gc.auto 0
export GIT_ATTR_NOSYSTEM=1 XDG_CONFIG_HOME=$work/xdg-config
export GIT_AUTHOR_NAME=devkit GIT_AUTHOR_EMAIL=devkit@example.invalid
export GIT_COMMITTER_NAME=devkit GIT_COMMITTER_EMAIL=devkit@example.invalid
export DEVKIT=$root HOOK_LOG=$work/hook.log LC_ALL=C
mkdir -p "$HOME"
managed="pre-commit pre-push post-checkout post-merge post-rewrite"
stamp="# devkit:managed-hook"
pin=0123456789abcdef0123456789abcdef01234567
other=fedcba9876543210fedcba9876543210fedcba98
sentinel=$work/branch-code-ran

# The served project, once; each case clones a copy of its bare origin.
src=$work/src
git init -q -b main "$src"
printf '[devkit]\nurl = "file:///nowhere"\nversion = "v9.9.9"\ncommit = "%s"\n' "$pin" >"$src/devkit.toml"
printf '/.devkit\n' >"$src/.gitignore"
# bash, as common.mk sets: a dash /bin/sh would drop an exported function.
printf '%s\n' 'SHELL := /bin/bash' '.PHONY: lint-repo test' 'lint-repo test:' \
  $'\t@echo "$@ index=$${GIT_INDEX_FILE-unset} dir=$${GIT_DIR-unset}" >>"$$HOOK_LOG"' \
  $'\t@[ "$${FAIL-}" != "$@" ] || { echo "INTENDED $@ FAILURE"; exit 23; }' \
  $'\t@[ "$@" != test ] || eval "$${DURING-}"' >"$src/Makefile"
# The listing target make gate and pre-push run: common.mk's own rule.
sed -n '/^gate-makefiles:/,/^$/p' "$root/make/common.mk" >>"$src/Makefile"
echo one >"$src/file"
git -C "$src" add -A
git -C "$src" commit -q -m one
git clone -q --bare "$src" "$work/origin-template.git"

fresh() { # a new origin and clone; sets clone, hooks
  rm -rf "$work/case"
  mkdir "$work/case"
  cp -R "$work/origin-template.git" "$work/case/origin.git"
  clone=$work/case/clone hooks=$work/case/clone/.git/hooks
  git clone -q "$work/case/origin.git" "$clone"
  ln -s "$work/cache/$pin" "$clone/.devkit"
  : >"$HOOK_LOG"
  rm -f "$sentinel"
}

run() { # run CMD...: in the clone; sets rc, out (stdout), err (stderr)
  rc=0
  out=$(cd "$clone" && "$@" 2>"$work/err") || rc=$?
  err=$(<"$work/err")
}
say() { # say CMD...: in the clone; sets rc, out (stdout and stderr, as git shows a hook's)
  rc=0 err=""
  out=$(cd "$clone" && "$@" 2>&1) || rc=$?
}
install() { run env PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" install; }
status() { run env PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" status; }
# sysrc: a machine-wide mavenrc that exists, which the cases cannot move. The
# gate records nothing while Maven would run one, so gate() skips it unless the
# caller sets MAVEN_SKIP_RC itself (a case of the rc-file screen passes it
# empty); the stub Makefile runs no Maven.
sysrc() {
  local f
  for f in /usr/local/etc/mavenrc /etc/mavenrc; do
    [[ ! -e $f ]] || { echo "$f"; return 0; }
  done
  return 1
}
gate() { # gate [VAR=value...]
  local skip=()
  sysrc >/dev/null && [[ " $* " != *" MAVEN_SKIP_RC="* ]] && skip=(MAVEN_SKIP_RC=1)
  run env PROJECT_ROOT="$clone" ${skip[@]+"${skip[@]}"} "$@" "$root/scripts/gate.sh" # bash 3.2: an empty "${skip[@]}" is unbound under set -u
}
g() { git -C "$clone" "$@"; }
logged() { [[ "$(<"$HOOK_LOG")" == "$1" ]]; }
quiet() { [[ $rc == 0 && -z $out && -z $err ]]; }
non_utf8_refused() { # true, with a SKIP line, when this file system refuses a name that is not UTF-8 (APFS): non_utf8_refused "ref name" | "file name"
  if ! (: >"$work/$(printf 't\233')") 2>/dev/null; then
    echo "SKIP a $1 that is not UTF-8 (this file system refuses such names)" >&2
    return 0
  fi
  rm -f "$work/$(printf 't\233')"
  return 1
}
failing_sed() { # failing_sed DIR: a sed in DIR that fails on an argument holding the byte 0x9F, else runs the real one
  mkdir -p "$1"
  # shellcheck disable=SC2016 # expanded when the shim runs, not here
  printf '#!/bin/bash\nfor a; do [[ "$a" != *"$(printf "\\237")"* ]] || exit 1; done\nexec %q "$@"\n' "$(command -v sed)" >"$1/sed"
  chmod +x "$1/sed"
}
prints_nothing() { local s; s=$("$@") && [[ -z $s ]]; } # the command must succeed and print nothing: a failing status is not clean
stamped() { [[ -x $1 && ! -L $1 ]] && grep -qxF "$stamp" "$1"; }
foreign() { # foreign HOOK: a hook of the user's own, which logs its stdin
  printf '#!/bin/sh\ncat >"%s"\n' "$work/$1.stdin" >"$hooks/$1"
  chmod +x "$hooks/$1"
}
fails=0
t() { # t NAME COMMAND...: report whether COMMAND succeeds
  local name=$1
  shift
  if "$@"; then
    echo "PASS $name"
  else
    echo "FAIL $name (rc=$rc, stdout: $out, stderr: $err, log: $(<"$HOOK_LOG"))"
    fails=$((fails + 1))
  fi
}

# Installing.
case_install() {
  fresh
  install
  [[ $rc == 0 && -z $err && $out == *"Installed pre-commit hook."* ]] || return 1
  local hook
  for hook in $managed; do stamped "$hooks/$hook" || return 1; done
}
case_idempotent() {
  fresh
  install
  install
  [[ $rc == 0 && -z $err && $(grep -c 'already installed\.$' <<<"$out") == 5 &&
    $(wc -l <<<"$out") -eq 5 ]]
}
case_stale_refreshed() {
  fresh
  install
  echo '# local edit' >>"$hooks/pre-commit"
  chmod -x "$hooks/post-merge"
  install
  [[ $rc == 0 && -z $err && $out == *"Updated pre-commit hook"* &&
    $out == *"Updated post-merge hook"* ]] &&
    ! grep -q 'local edit' "$hooks/pre-commit" && stamped "$hooks/post-merge"
}
# shellcheck disable=SC2016 # the hook lines, literally
case_foreign_kept() { # and the lines it advises run the gate
  fresh
  foreign pre-commit
  foreign pre-push
  cp "$hooks/pre-commit" "$work/mine"
  install
  [[ $rc == 0 && -z $err ]] && cmp -s "$hooks/pre-commit" "$work/mine" &&
    stamped "$hooks/pre-commit.devkit" && stamped "$hooks/pre-push.devkit" || return 1
  [[ $out == *'           "$(dirname "$0")/pre-commit.devkit" "$@" || exit $?'* &&
    $out == *'           dk_refs=$(mktemp) || exit $?'* ]] || return 1
  local advised
  advised=$(sed -n 's/^           //p' <<<"$out")
  { echo '#!/bin/sh' && sed -n 1p <<<"$advised" && echo 'echo mine >"$HOOK_LOG.mine"'; } >"$hooks/pre-commit"
  { echo '#!/bin/sh' && sed -n 2,4p <<<"$advised" && sed 1d "$work/mine" |
    sed "s|pre-commit.stdin|pre-push.stdin|"; } >"$hooks/pre-push"
  install
  [[ $out == *"Hook pre-commit is not devkit's but already calls pre-commit.devkit"* &&
    $out == *"Hook pre-push is not devkit's but already calls pre-push.devkit"* ]] || return 1
  echo two >>"$clone/file"
  say env FAIL=lint-repo git commit -qam two
  [[ $rc != 0 && $(g rev-list --count HEAD) == 1 && ! -e $HOOK_LOG.mine ]] || return 1
  say git commit -qam two
  [[ $rc == 0 && -e $HOOK_LOG.mine ]] || return 1
  : >"$HOOK_LOG"
  say git push -q origin main
  [[ $rc == 0 && "$(<"$work/pre-push.stdin")" == "refs/heads/main $(g rev-parse HEAD) "* ]] &&
    logged $'lint-repo index=unset dir=unset\ntest index=unset dir=unset'
}
case_dangling_symlink() {
  fresh
  ln -s "$work/case/nowhere/hook" "$hooks/pre-commit"
  install
  [[ $rc == 0 && -z $err && -L $hooks/pre-commit &&
    $(readlink "$hooks/pre-commit") == "$work/case/nowhere/hook" &&
    ! -e $work/case/nowhere ]] && stamped "$hooks/pre-commit.devkit"
}
case_orphan_removed() {
  fresh
  foreign pre-commit
  install
  rm "$hooks/pre-commit"
  install
  [[ $rc == 0 && -z $err && $out == *"Removed the orphaned pre-commit.devkit"* &&
    ! -e $hooks/pre-commit.devkit ]] && stamped "$hooks/pre-commit"
}
case_moved_aside_refreshed() { # by hook managers, to .legacy and .old
  fresh
  install
  mv "$hooks/pre-commit" "$hooks/pre-commit.legacy"
  mv "$hooks/pre-push" "$hooks/pre-push.old"
  echo '# older copy' >>"$hooks/pre-commit.legacy"
  foreign pre-commit
  foreign pre-push
  install
  [[ $rc == 0 && -z $err && $out == *"runs as pre-commit.legacy"* &&
    $out == *"it runs devkit's copy $hooks/pre-push.old"* &&
    ! -e $hooks/pre-commit.devkit && ! -e $hooks/pre-push.devkit ]] &&
    ! grep -q 'older copy' "$hooks/pre-commit.legacy" && stamped "$hooks/pre-commit.legacy"
}
refused() { # refused DIR: install refuses, says the remedy, creates nothing at DIR
  install
  [[ $rc == 1 && -z $out && $err == *"git config core.hooksPath \"$clone/.git/hooks\""* &&
    ! -e $1 && ! -e $hooks/pre-commit ]]
}
case_refuse_work_tree() {
  fresh
  g config core.hooksPath .githooks
  refused "$clone/.githooks"
}
case_refuse_outside() {
  fresh
  g config core.hooksPath "$work/case/shared-hooks"
  refused "$work/case/shared-hooks"
}
case_accept_git_dir() {
  fresh
  g config core.hooksPath "$clone/.git/custom-hooks"
  install
  [[ $rc == 0 && -z $err && ! -e $hooks/pre-commit ]] && stamped "$clone/.git/custom-hooks/pre-commit"
}
case_foreign_git_dir() { # as run from a hook of another repository
  local other=$work/case/other hook var
  for var in GIT_DIR="$other/.git" GIT_WORK_TREE="$other"; do
    fresh
    git init -q -b main "$other"
    run env "$var" PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" install
    [[ $rc == 0 && -z $err ]] || return 1
    for hook in $managed; do stamped "$hooks/$hook" && [[ ! -e $other/.git/hooks/$hook ]] || return 1; done
    run env "$var" PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" status
    quiet || return 1
  done
}
case_tilde() {
  fresh
  # shellcheck disable=SC2088 # git expands it, not the shell
  g config core.hooksPath '~/hooks'
  HOME=$clone/.git/home install
  [[ $rc == 0 && -z $err && ! -e "$clone/~" ]] && stamped "$clone/.git/home/hooks/pre-commit"
}
case_make_targets() { # common.mk's wiring
  fresh
  run make -s -f "$root/make/common.mk" hooks
  [[ $rc == 0 && -z $err ]] && stamped "$hooks/pre-push" || return 1
  run make -s -f "$root/make/common.mk" check-hooks
  quiet
}
case_shellcheck() { # the rendered hooks
  fresh
  install
  local hook
  for hook in $managed; do shellcheck "$hooks/$hook" || return 1; done
}

# Gates.
case_switch_runs_nothing() { # nor does a merge: a branch supplies every part
  fresh
  install
  g switch -q -c evil
  local dir
  rm "$clone/.devkit"
  for dir in scripts/hooks .devkit/scripts/hooks; do
    mkdir -p "$clone/$dir"
    for part in pre-commit pre-push pin-notice stale-base-notice; do
      printf '#!/bin/bash\ntouch "%s"\n' "$sentinel" >"$clone/$dir/$part.sh"
    done
  done
  printf '#!/bin/sh\ntouch "%s"\n' "$sentinel" >"$clone/devkitw"
  # shellcheck disable=SC2016 # a make function, for the Makefile
  printf '$(shell touch "%s")\n' "$sentinel" | cat - "$clone/Makefile" >"$work/Makefile"
  mv "$work/Makefile" "$clone/Makefile"
  sed -i.bak "s/$pin/$other/; s/v9.9.9/v6.6.6/" "$clone/devkit.toml"
  rm "$clone/devkit.toml.bak"
  g add -A
  g add -f .devkit
  g commit -q --no-verify -m evil
  say git switch -q main
  ln -s "$work/cache/$pin" "$clone/.devkit"
  say git switch evil
  [[ $rc == 0 && $out == *"NOTE: devkit.toml now pins devkit v6.6.6 (fedcba987654)"* ]] || return 1
  say git switch main
  say git merge --no-edit evil
  [[ $rc == 0 && $out == *"NOTE: devkit.toml now pins devkit v6.6.6"* && ! -e $sentinel ]]
}
case_pre_commit_blocks() {
  fresh
  install
  echo two >>"$clone/file"
  say env FAIL=lint-repo git commit -qam two
  [[ $rc != 0 && $out == *"INTENDED lint-repo FAILURE"* && $(g rev-list --count HEAD) == 1 ]] &&
    logged "lint-repo index=unset dir=unset"
}
case_pre_commit_outer_flags() { # a commit from inside make -i, or a MAKEFILES .IGNORE:, still fails
  fresh
  install
  echo two >>"$clone/file"
  echo .IGNORE: >"$work/ignore.mk"
  local flags
  for flags in MAKEFLAGS=i GNUMAKEFLAGS=-i MAKEFILES="$work/ignore.mk"; do
    say env FAIL=lint-repo "$flags" git commit -qam two
    [[ $rc != 0 && $out == *"INTENDED lint-repo FAILURE"* && $(g rev-list --count HEAD) == 1 ]] || return 1
  done
}
case_pre_commit_env() { # a partial commit, which hands the hook a temporary index
  fresh
  install
  echo two >>"$clone/file"
  say git commit -q -m two file
  [[ $rc == 0 && $out == "pre-commit: make lint-repo"* && $(g rev-list --count HEAD) == 2 ]] &&
    logged "lint-repo index=unset dir=unset"
}
case_no_verify() {
  fresh
  install
  echo two >>"$clone/file"
  say env FAIL=lint-repo git commit -q --no-verify -am two
  [[ $rc == 0 && $(g rev-list --count HEAD) == 2 ]] && logged ""
}
case_pre_push() {
  fresh
  install
  g commit -q --no-verify --allow-empty -m two
  say git push -q origin main
  [[ $rc == 0 && $(g rev-parse origin/main) == $(g rev-parse HEAD) ]] && { unwarned || [[ $out != *WARNING* ]]; } &&
    logged $'lint-repo index=unset dir=unset\ntest index=unset dir=unset' || return 1
  g commit -q --no-verify --allow-empty -m three
  say env FAIL=test git push -q origin main
  [[ $rc != 0 && $(g rev-parse origin/main) != $(g rev-parse HEAD) ]]
}
case_pre_push_warns() { # a ref that is not HEAD, a dirty tree
  fresh
  install
  g branch other
  g switch -q other
  g commit -q --no-verify --allow-empty -m other
  g switch -q main
  echo dirt >"$clone/untracked"
  say git push -q origin other
  [[ $rc == 0 && $out == *"WARNING: pushing refs/heads/other, which is not HEAD."* &&
    $out == *"WARNING: the work tree is dirty"* ]] && logged $'lint-repo index=unset dir=unset\ntest index=unset dir=unset'
}
case_pre_push_not_head_inert() { # the not-HEAD warning shows a C1 byte in a pushed ref name as ?, in C and UTF-8 locales
  local loc c1 u1 c
  c1=$(printf '\233') u1=$(printf '\302\233')
  for loc in C C.UTF-8; do
    for c in "$c1" "$u1"; do
      # A bare 0x9B in a ref name: a loose ref is a file, and APFS refuses non-UTF-8 names, so it is skipped, visibly, there.
      if [[ $c == "$c1" ]]; then
        ! non_utf8_refused "ref name" || continue
      fi
      fresh
      install
      g commit -q --no-verify --allow-empty -m other
      g tag "t${c}g"
      g reset -q --hard HEAD~1
      say env LC_ALL=$loc git push -q origin "refs/tags/t${c}g"
      [[ $rc == 0 && $out == *"WARNING: pushing refs/tags/t?g, which is not HEAD."* && $out != *"$c1"* ]] && logged "$both" || return 1
    done
  done
  return 0
}
case_pre_push_status_fails() { # git status fails, so the tree may be dirty
  fresh
  install
  g commit -q --no-verify --allow-empty -m one
  g config status.renames bogus
  [[ -z $(g --no-optional-locks status --porcelain 2>/dev/null) ]] && ! prints_nothing g --no-optional-locks status --porcelain 2>/dev/null || return 1
  say git push -q origin main
  [[ $rc == 0 && $out == *"WARNING: git status failed"* && $out != *"work tree is dirty"* ]] && logged $'lint-repo index=unset dir=unset\ntest index=unset dir=unset'
}
case_pre_push_warns_hidden() { # untracked dirt that status.showUntrackedFiles=no hides from a plain status
  fresh
  install
  g commit -q --no-verify --allow-empty -m one
  g config status.showUntrackedFiles no
  echo dirt >"$clone/untracked"
  prints_nothing g --no-optional-locks status --porcelain || return 1
  say git push -q origin main
  [[ $rc == 0 && $out == *"WARNING: the work tree is dirty"* ]] && logged $'lint-repo index=unset dir=unset\ntest index=unset dir=unset'
}
case_pre_push_warns_submodule() { # a dirty submodule that submodule.<name>.ignore=all hides from a plain status
  fresh
  install
  local sub=$work/case/sub
  git init -q "$sub" && echo x >"$sub/f" && git -C "$sub" add f && git -C "$sub" commit -q -m s
  g -c protocol.file.allow=always submodule -q add "$sub" sm
  g commit -q --no-verify -m sm
  g config submodule.sm.ignore all
  echo dirt >>"$clone/sm/f"
  prints_nothing g --no-optional-locks status --porcelain || return 1
  say git push -q origin main
  [[ $rc == 0 && $out == *"WARNING: the work tree is dirty"* ]] && logged $'lint-repo index=unset dir=unset\ntest index=unset dir=unset'
}
unreadable() { # unreadable DIR: an untracked directory git status cannot read, to be made readable again with readable
  mkdir "$clone/$1"
  echo x >"$clone/$1/f"
  chmod 000 "$clone/$1"
}
readable() { chmod 700 "$clone/$1"; } # before the assertions, so fresh's rm -rf cannot fail
case_pre_push_warns_unreadable() { # a directory git status cannot read is not a clean tree
  fresh
  install
  g commit -q --no-verify --allow-empty -m one
  unreadable d
  say git push -q origin main
  readable d
  [[ $rc == 0 && $out == *"WARNING: the work tree is dirty or git status cannot read all of it"* && $out != *"git status failed"* ]] &&
    logged $'lint-repo index=unset dir=unset\ntest index=unset dir=unset'
}
case_pre_push_deletion() {
  fresh
  install
  g push -q --no-verify origin main:refs/heads/gone
  say git push -q origin :gone
  [[ $rc == 0 && $out == *"nothing but deletions"* ]] && logged "" &&
    { g ls-remote --exit-code origin refs/heads/gone >/dev/null; [[ $? == 2 ]]; }
}
case_pre_push_no_refs() { # installed as pre-push: nothing to push
  fresh
  install
  run "$hooks/pre-push" origin "$work/case/origin.git" </dev/null
  quiet && logged ""
}
case_pre_push_side_no_refs() { # called from a foreign hook: gate HEAD
  fresh
  foreign pre-push
  install
  run "$hooks/pre-push.devkit" origin "$work/case/origin.git" </dev/null
  [[ $rc == 0 && -z $err && $out == *"git sent no refs"* ]] &&
    logged $'lint-repo index=unset dir=unset\ntest index=unset dir=unset'
}
case_pre_push_only() { # ONLY left in the shell never narrows the push gate
  fresh
  install
  g commit -q --no-verify --allow-empty -m two
  # shellcheck disable=SC2016 # DURING is evaluated by the stage's recipe
  say env ONLY=x DURING='echo "only=${ONLY-unset}" >>"$HOOK_LOG"' git push -q origin main
  [[ $rc == 0 && $out == *"pre-push: ignoring ONLY (it is 'x'); the push gate is never narrowed"* ]] &&
    logged "$both"$'\nonly=unset'
}
case_pre_push_environment() { # variables that can skip or deselect tests: warn, still gate
  fresh
  install
  local spec var n=0 ok=0
  for spec in "MAVEN_ARGS=-q|MAVEN_ARGS is set (it can skip tests)." \
    "MAVEN_BASEDIR=/x|MAVEN_BASEDIR is set (it moves .mvn/ and the gate configurations, which can skip tests)." \
    "MAVEN_OPTS=-Dx=y|MAVEN_OPTS holds -D (it can skip tests)." \
    "MAVEN_DEBUG_OPTS=-version|MAVEN_DEBUG_OPTS is set (the launcher hands it to java, which can skip tests)." \
    "JDK_ALTERNATE_VM=/x|JDK_ALTERNATE_VM is set (java loads another JVM from it, which can skip tests)." \
    "MAVEN_OPTS=-XXaltjvm=/x|MAVEN_OPTS holds -XXaltjvm (it can skip tests)." \
    "JAVA_TOOL_OPTIONS=-J-XXaltjvm=/x|JAVA_TOOL_OPTIONS holds -J-XXaltjvm (it can skip tests)." \
    "JAVA_TOOL_OPTIONS=-Dx=y|JAVA_TOOL_OPTIONS holds -D (it can skip tests)." \
    "JDK_JAVA_OPTIONS=-Dx=y|JDK_JAVA_OPTIONS holds -D (it can skip tests)." \
    "_JAVA_OPTIONS=-Dx=y|_JAVA_OPTIONS holds -D (it can skip tests)." \
    "OPENJ9_JAVA_OPTIONS=-Dx=y|OPENJ9_JAVA_OPTIONS holds -D (it can skip tests)." \
    "IBM_JAVA_OPTIONS=-Dx=y|IBM_JAVA_OPTIONS holds -D (it can skip tests)." \
    "MAVEN_OPTS=@file|MAVEN_OPTS holds @argfile (it can skip tests)." \
    "JDK_JAVA_OPTIONS=\"@file\"|JDK_JAVA_OPTIONS holds @argfile (it can skip tests)." \
    "JDK_JAVA_OPTIONS=--list-modules|JDK_JAVA_OPTIONS holds --list-modules (it can skip tests)." \
    "JAVA_TOOL_OPTIONS=-XX:VMOptionsFile=x|JAVA_TOOL_OPTIONS holds -XX:VMOptionsFile (it can skip tests)." \
    "_JAVA_OPTIONS=-XX:Flags=x|_JAVA_OPTIONS holds -XX:Flags (it can skip tests)." \
    "MAVEN_OPTS=-version|MAVEN_OPTS holds -version (it can skip tests)." \
    "MAVEN_OPTS=-Xmx1g --dry-run|MAVEN_OPTS holds --dry-run (it can skip tests)." \
    "MAVEN_OPTS=-Xshare:dump|MAVEN_OPTS holds -Xshare:dump (it can skip tests)." \
    "MAVEN_OPTS=-XX:AOTMode=create|MAVEN_OPTS holds -XX:AOTMode=create (it can skip tests)." \
    "MAVEN_OPTS=--module=x/y|MAVEN_OPTS holds --module (it can skip tests)." \
    "MAVEN_OPTS=-?|MAVEN_OPTS holds -? (it can skip tests)." \
    "MAVEN_OPTS=-fullversion|MAVEN_OPTS holds -fullversion (it can skip tests)." \
    "MAVEN_OPTS=--full-version|MAVEN_OPTS holds --full-version (it can skip tests)." \
    "MAVEN_OPTS=-Xinternalversion|MAVEN_OPTS holds -Xinternalversion (it can skip tests)." \
    "MAVEN_OPTS=-XX:+PrintFlagsInitial|MAVEN_OPTS holds -XX:+PrintFlagsInitial (it can skip tests)." \
    "JAVA_TOOL_OPTIONS=-XX:+PrintSharedArchiveAndExit|JAVA_TOOL_OPTIONS holds -XX:+PrintSharedArchiveAndExit (it can skip tests)." \
    "MAVEN_OPTS=-Xoptionsfile=x|MAVEN_OPTS holds -Xoptionsfile (it can skip tests)." \
    "JAVA_TOOL_OPTIONS=-\"D\"x=y|JAVA_TOOL_OPTIONS holds -D (it can skip tests)." \
    "JAVA_TOOL_OPTIONS=-XX:AOTMode=\"create\"|JAVA_TOOL_OPTIONS holds -XX:AOTMode=create (it can skip tests)." \
    "JDK_JAVA_OPTIONS='-version'|JDK_JAVA_OPTIONS holds -version (it can skip tests)." \
    "MAVEN_OPTS=$(printf -- '-Xmx1g\t-version')|MAVEN_OPTS holds -version (it can skip tests)." \
    "MAVEN_OPTS=--version|MAVEN_OPTS holds --version (it can skip tests)." \
    "MAVEN_OPTS=-help|MAVEN_OPTS holds -help (it can skip tests)." \
    "MAVEN_OPTS=--help|MAVEN_OPTS holds --help (it can skip tests)." \
    "MAVEN_OPTS=-h|MAVEN_OPTS holds -h (it can skip tests)." \
    "MAVEN_OPTS=-X|MAVEN_OPTS holds -X (it can skip tests)." \
    "MAVEN_OPTS=--help-extra|MAVEN_OPTS holds --help-extra (it can skip tests)." \
    "MAVEN_OPTS=-d|MAVEN_OPTS holds -d (it can skip tests)." \
    "MAVEN_OPTS=--describe-module|MAVEN_OPTS holds --describe-module (it can skip tests)." \
    "MAVEN_OPTS=--validate-modules|MAVEN_OPTS holds --validate-modules (it can skip tests)." \
    "MAVEN_OPTS=-jar|MAVEN_OPTS holds -jar (it can skip tests)." \
    "MAVEN_OPTS=-m|MAVEN_OPTS holds -m (it can skip tests)." \
    "MAVEN_OPTS=--module|MAVEN_OPTS holds --module (it can skip tests)." \
    "MAVEN_OPTS=-XX:+JVMCIPrintProperties|MAVEN_OPTS holds -XX:+JVMCIPrintProperties (it can skip tests)." \
    "MAVEN_OPTS=-XX:+ReplayCompiles|MAVEN_OPTS holds -XX:+ReplayCompiles (it can skip tests)." \
    "MAVEN_OPTS=-javaagent:/x.jar|MAVEN_OPTS holds -javaagent (it can skip tests)." \
    "JDK_JAVA_OPTIONS=-agentpath:/x.so|JDK_JAVA_OPTIONS holds -agentpath (it can skip tests)." \
    "MAVEN_OPTS=-agentlib:jdwp=transport=dt_socket|MAVEN_OPTS holds -agentlib (it can skip tests)." \
    "JAVA_TOOL_OPTIONS=-Xrunjdwp:transport=dt_socket|JAVA_TOOL_OPTIONS holds -Xrun (it can skip tests)." \
    "MAVEN_OPTS=-Xlog:help|MAVEN_OPTS holds -Xlog:help (it can skip tests)." \
    "MAVEN_OPTS=-XX:StartFlightRecording:help|MAVEN_OPTS holds -XX:StartFlightRecording:help (it can skip tests)." \
    "JAVA_TOOL_OPTIONS=-Xmx1g -XX:StartFlightRecording=help|JAVA_TOOL_OPTIONS holds -XX:StartFlightRecording=help (it can skip tests)." \
    "MAVEN_OPTS=-Dfoo=help|MAVEN_OPTS holds -D (it can skip tests)." \
    "PYTEST_ADDOPTS=-k x|PYTEST_ADDOPTS is set (it can deselect tests)." \
    "PYTEST_PLUGINS=x|PYTEST_PLUGINS is set (it can deselect tests)." \
    "COVERAGE_RCFILE=x|COVERAGE_RCFILE is set (it can skew coverage)." \
    "COVERAGE_FORCE_CONFIG=x|COVERAGE_FORCE_CONFIG is set (it can skew coverage)." \
    "PYTHONOPTIMIZE=1|PYTHONOPTIMIZE is set (it can strip asserts)." \
    "BASH_ENV=/dev/null|BASH_ENV is set (bash sources it in every recipe, where a function it defines can replace a command the tests run)."; do
    n=$((n + 1))
    var=${spec%%|*}
    g commit -q --no-verify --allow-empty -m "env$n"
    : >"$HOOK_LOG"
    say env "$var" git push -q origin main
    [[ $rc == 0 && $out == *"WARNING: ${spec#*|}"* ]] && logged "$both" || return 1
  done
  g commit -q --no-verify --allow-empty -m ignoredmvn
  : >"$HOOK_LOG"
  mkdir -p "$clone/.mvn"
  echo -DskipTests >"$clone/.mvn/maven.config"
  echo .mvn/maven.config >>"$clone/.git/info/exclude"
  say git push -q origin main
  [[ $rc == 0 && $out == *"WARNING: git ignores .mvn/ files Maven reads: .mvn/maven.config (they can skip tests)."* ]] && logged "$both" || return 1
  g commit -q --no-verify --allow-empty -m ignoredext
  : >"$HOOK_LOG"
  echo '<extensions/>' >"$clone/.mvn/extensions.xml"
  echo .mvn/extensions.xml >>"$clone/.git/info/exclude"
  say git push -q origin main
  [[ $rc == 0 && $out == *"WARNING: git ignores .mvn/ files Maven reads: .mvn/extensions.xml, .mvn/maven.config (they can skip tests)."* ]] && logged "$both" || return 1
  rm "$clone/.mvn/maven.config" "$clone/.mvn/extensions.xml"
  g commit -q --no-verify --allow-empty -m last
  : >"$HOOK_LOG"
  say env MAVEN_OPTS=-Xmx1g git push -q origin main # no -D: no warning
  [[ $rc == 0 ]] && { unwarned || [[ $out != *WARNING* ]]; } && logged "$both" || return 1
  g commit -q --no-verify --allow-empty -m negated
  : >"$HOOK_LOG"
  say env JAVA_TOOL_OPTIONS=-XX:-DisableExplicitGC git push -q origin main # -D inside a word
  [[ $rc == 0 ]] && { unwarned || [[ $out != *WARNING* ]]; } && logged "$both" || return 1
  g commit -q --no-verify --allow-empty -m notterminal
  : >"$HOOK_LOG"
  say env MAVEN_OPTS='-Xmx1g -Xss1m -Xshare:auto -XX:AOTMode=auto --module-path=x -showversion -da -XX:-DisableExplicitGC -XX:+PrintFlagsFinal -XshowSettings:all -Xlog:gc -verbose:gc --add-opens=java.base/java.lang=ALL-UNNAMED -ea' git push -q origin main # none ends java, reads a file or loads code
  [[ $rc == 0 ]] && { unwarned || [[ $out != *WARNING* ]]; } && logged "$both" || return 1
  g commit -q --no-verify --allow-empty -m quoted
  : >"$HOOK_LOG"
  say env JAVA_TOOL_OPTIONS='-Xmx1g "-Dx=a b"' git push -q origin main
  [[ $rc == 0 && $out == *"WARNING: JAVA_TOOL_OPTIONS holds -D"* ]] && logged "$both" || return 1
  g commit -q --no-verify --allow-empty -m badbyte
  : >"$HOOK_LOG"
  # An invalid byte under a UTF-8 locale must not make the match fail open.
  say env LC_ALL=C.UTF-8 MAVEN_OPTS=$'\xe9 -version' git push -q origin main
  [[ $rc == 0 && $out == *"WARNING: MAVEN_OPTS holds -version (it can skip tests)."* ]] && logged "$both" || return 1
  g commit -q --no-verify --allow-empty -m rc
  : >"$HOOK_LOG"
  echo 'MAVEN_OPTS=-DskipTests' >"$HOME/.mavenrc"
  say git push -q origin main
  ok=0
  [[ $rc == 0 && $out == *"WARNING: $HOME/.mavenrc exists, and a plain mvn runs it (it can skip tests)."* ]] && logged "$both" || ok=1
  rm -f "$HOME/.mavenrc"
  [[ $ok == 0 ]] || return 1
  g commit -q --no-verify --allow-empty -m skiprc
  : >"$HOOK_LOG"
  echo 'MAVEN_OPTS=-DskipTests' >"$HOME/.mavenrc"
  say env MAVEN_SKIP_RC=1 git push -q origin main # no rc-file warning at all
  [[ $rc == 0 && $out != *"mavenrc"* ]] && logged "$both" || ok=1
  rm -f "$HOME/.mavenrc"
  [[ $ok == 0 ]] || return 1
  g commit -q --no-verify --allow-empty -m props
  : >"$HOOK_LOG"
  settings_xml props
  say git push -q origin main
  [[ $rc == 0 && $out == *"WARNING: $HOME/.m2/settings.xml sets profile properties (they can skip tests)."* ]] && logged "$both" || ok=1
  rm -f "$HOME/.m2/settings.xml"
  [[ $ok == 0 ]] || return 1
  g commit -q --no-verify --allow-empty -m benign
  : >"$HOOK_LOG"
  settings_xml benign
  say git push -q origin main # a mirror, and properties only in a comment
  [[ $rc == 0 && $out != *"settings.xml"* ]] && logged "$both" || ok=1
  rm -f "$HOME/.m2/settings.xml"
  [[ $ok == 0 ]] || return 1
  g commit -q --no-verify --allow-empty -m extensions
  : >"$HOOK_LOG"
  mkdir -p "$HOME/.m2"
  : >"$HOME/.m2/extensions.xml" # any content; MAVEN_SKIP_RC does not matter
  say env MAVEN_SKIP_RC=1 git push -q origin main
  [[ $rc == 0 && $out == *"WARNING: $HOME/.m2/extensions.xml exists, and Maven loads its core extensions (they can skip tests)."* ]] && logged "$both" || ok=1
  rm -f "$HOME/.m2/extensions.xml"
  [[ $ok == 0 ]]
}
case_pre_push_home_files() { # settings.xml activeProfiles, a directory at extensions.xml, ignored .mvn/ files
  fresh
  install
  local spec n=0 kind want text="WARNING: $HOME/.m2/settings.xml activates a profile it does not define (a project profile can skip tests)."
  for spec in act_none:warn act_own:quiet act_comment:quiet act_mixed:warn act_ws:quiet; do
    n=$((n + 1))
    kind=${spec%:*} want=${spec#*:}
    g commit -q --no-verify --allow-empty -m "act$n"
    : >"$HOOK_LOG"
    settings_xml "$kind"
    say git push -q origin main
    rm -f "$HOME/.m2/settings.xml"
    [[ $rc == 0 ]] && logged "$both" || return 1
    if [[ $want == warn ]]; then [[ $out == *"$text"* ]] || return 1; else [[ $out != *"activates a profile"* ]] || return 1; fi
  done
  g commit -q --no-verify --allow-empty -m extdir
  : >"$HOOK_LOG"
  mkdir -p "$HOME/.m2/extensions.xml" # Maven loads only a regular file
  say env MAVEN_SKIP_RC=1 git push -q origin main
  rmdir "$HOME/.m2/extensions.xml"
  [[ $rc == 0 && $out != *"extensions.xml"* ]] && logged "$both" || return 1
  local ex=$clone/.git/info/exclude pre="WARNING: git ignores .mvn/ files Maven reads:" post="(they can skip tests)."
  mkdir -p "$clone/.mvn/wrapper"
  g commit -q --no-verify --allow-empty -m jvmconfig
  : >"$HOOK_LOG"
  echo -Xmx1g >"$clone/.mvn/jvm.config"
  echo .mvn/jvm.config >"$ex"
  say git push -q origin main
  [[ $rc == 0 && $out == *"$pre .mvn/jvm.config $post"* ]] && logged "$both" || return 1
  g commit -q --no-verify --allow-empty -m mvndir
  : >"$HOOK_LOG"
  echo x >"$clone/.mvn/maven.config"
  echo .mvn/ >"$ex"
  say git push -q origin main
  [[ $rc == 0 && $out == *"$pre .mvn/jvm.config, .mvn/maven.config $post"* ]] && logged "$both" || return 1
  g commit -q --no-verify --allow-empty -m wrapper
  : >"$HOOK_LOG"
  rm "$clone/.mvn/jvm.config" "$clone/.mvn/maven.config"
  echo jar >"$clone/.mvn/wrapper/maven-wrapper.jar"
  echo .mvn/wrapper/ >"$ex"
  say git push -q origin main # Maven does not read .mvn/wrapper/
  [[ $rc == 0 && $out != *".mvn/"* ]] && logged "$both"
}
case_pre_push_linked_mvn() { # a committed link at .mvn or at a .mvn/ file Maven reads warns, and the gate runs
  local f
  for f in .mvn/maven.config .mvn/extensions.xml .mvn/jvm.config .mvn; do
    linked "$work/case/outside.${f#.}" "$f" && install || return 1
    : >"$HOOK_LOG"
    say git push -q origin main
    [[ $rc == 0 && $out == *"WARNING: $link_pre: $f $link_post."* ]] && logged "$both" || return 1
  done
  linked ../../local.cfg .mvn/wrapper/x && install || return 1
  : >"$HOOK_LOG"
  say git push -q origin main # Maven does not read .mvn/wrapper/
  [[ $rc == 0 && $out != *".mvn"* ]] && logged "$both"
}
case_pre_push_outer_flags() { # a push from inside make -i, or a MAKEFILES .IGNORE:, still fails
  fresh
  install
  g commit -q --no-verify --allow-empty -m two
  local before
  before=$(g rev-parse origin/main)
  say env FAIL=test MAKEFLAGS=i git push -q origin main
  [[ $rc != 0 && $out == *"INTENDED test FAILURE"* && $(g rev-parse origin/main) == "$before" ]] || return 1
  echo .IGNORE: >"$work/ignore.mk"
  say env FAIL=test MAKEFILES="$work/ignore.mk" git push -q origin main
  [[ $rc != 0 && $out == *"INTENDED test FAILURE"* && $(g rev-parse origin/main) == "$before" ]] || return 1
  say env FAIL=test GNUMAKEFLAGS=-i git push -q origin main # read by GNU make 4
  [[ $rc != 0 && $out == *"INTENDED test FAILURE"* && $(g rev-parse origin/main) == "$before" ]]
}
case_part_status() { # a failing gate part ends the hook; a failing notice never does
  fresh
  local fake=$work/case/devkit
  mkdir -p "$fake/scripts/hooks"
  cp "$root"/scripts/hooks/*.sh "$fake/scripts/hooks/"
  printf '#!/bin/bash\nexit 7\n' >"$fake/scripts/hooks/pre-commit.sh"
  printf '#!/bin/bash\nexit 9\n' >"$fake/scripts/hooks/pin-notice.sh"
  printf '#!/bin/bash\ntouch "%s"\n' "$sentinel" >"$fake/scripts/hooks/stale-base-notice.sh"
  DEVKIT=$fake install
  run "$hooks/pre-commit"
  [[ $rc == 7 ]] || return 1
  run "$hooks/post-checkout" "$pin" "$pin" 1
  quiet && [[ -e $sentinel ]]
}
case_outside_project() { # a copy in a tree that is no devkit project does nothing
  fresh
  install
  rm "$clone/devkit.toml"
  echo two >>"$clone/file"
  say env FAIL=lint-repo git commit -qam two
  [[ $rc == 0 && -z $out ]] && logged ""
}

# Notices.
case_pin_mismatch() {
  fresh
  install
  rm "$clone/.devkit"
  say git switch -c b1
  [[ $rc == 0 && $out == *"NOTE: devkit.toml now pins devkit v9.9.9 (0123456789ab), but .devkit points at nothing; run 'make check'"* ]] || return 1
  ln -s "$work/cache/$other" "$clone/.devkit"
  say git switch main
  [[ $rc == 0 && $out == *"but .devkit points at fedcba987654;"* ]] || return 1
  say git commit -q --no-verify --amend --allow-empty -m amended # post-rewrite
  [[ $rc == 0 && $out == *"NOTE: devkit.toml now pins"* ]]
}
case_pin_inert() { # the notice drops control characters and C1 bytes, in any locale
  local loc cut kept
  # Dropped: a bare 0x9B (invalid UTF-8, which key reads under LC_ALL=C in any
  # locale), U+009B, ESC, U+20AC, U+4E01 (its 0x80-0x9F byte follows another
  # continuation byte), DEL, U+0080 and U+009F. Kept: U+00E9 and U+00A0.
  kept=$(printf '\303\251\302\240')
  for loc in C C.UTF-8; do
    # In UTF-8 ${linked:0:12} counts characters, so the cut keeps one more.
    cut=abcdefghi
    [[ $loc == C ]] || cut=abcdefghij
    fresh
    install
    printf '[devkit]\nurl = "file:///nowhere"\nversion = "v%s9%s.%s9%s.9%s"\ncommit = "%s"\n' \
      "$(printf '\233')" "$(printf '\302\233')" "$(printf '\033')" \
      "$kept$(printf '\342\202\254\344\270\201\177\302\200\302\237')" "$(printf '\033')" "$pin" >"$clone/devkit.toml"
    rm "$clone/.devkit"
    ln -s "$work/cache/ab$(printf '\302\233')cd$(printf '\033')efghijklmnop" "$clone/.devkit"
    say env LC_ALL=$loc git switch -c b1
    [[ $rc == 0 && $out == *"NOTE: devkit.toml now pins devkit v9.9$kept.9 (0123456789ab), but .devkit points at $cut;"* ]] || return 1
  done
}
case_pin_silent() { # matched; and on a file checkout
  fresh
  install
  say git switch -q -c b1
  [[ $rc == 0 && -z $out ]] || return 1
  rm "$clone/.devkit"
  echo two >>"$clone/file"
  say git checkout -- file
  [[ $rc == 0 && -z $out ]]
}
case_pin_symlinked_toml() {
  fresh
  install
  rm "$clone/.devkit"
  mv "$clone/devkit.toml" "$clone/real.toml"
  ln -s real.toml "$clone/devkit.toml"
  say git switch -q -c b1
  [[ $rc == 0 && -z $out ]]
}
behind() { # origin/main one commit with new content ahead of main, freshly fetched
  git clone -q "$work/case/origin.git" "$work/case/other"
  echo newer >"$work/case/other/newer"
  git -C "$work/case/other" add newer
  git -C "$work/case/other" commit -q -m newer
  git -C "$work/case/other" push -q origin main
  g fetch -q
}
case_stale_base() {
  fresh
  install
  behind
  say git switch -c feature
  [[ $rc == 0 && $out == *"WARNING: feature does not contain origin/main"* &&
    $out == *"rebase it: git rebase refs/remotes/origin/main."* && $out != *"minutes ago"* ]] || return 1
  say git switch main
  [[ $rc == 0 && $out == *"WARNING: main does not contain origin/main"* &&
    $out == *"git pull --ff-only"* && $out == *"--ff-only refs/remotes/origin/main)"* ]] || return 1
  say git switch -c "fe$(printf '\303\237')at"
  [[ $rc == 0 && $out == *"WARNING: the checked-out branch does not contain origin/main ("* &&
    $out == *"git rebase refs/remotes/origin/main."* ]]
}
case_stale_base_nocasematch() { # a branch Main is not the default branch main under an exported BASHOPTS=nocasematch; main is deleted first, so a case-insensitive file system can hold Main
  fresh
  install
  behind
  g switch -q --detach
  g branch -q -D main
  say env BASHOPTS=nocasematch git switch -c Main
  [[ $rc == 0 && $out == *"WARNING: Main does not contain origin/main"* &&
    $out == *"rebase it: git rebase refs/remotes/origin/main."* && $out != *--ff-only* ]]
}
case_stale_base_silent() { # on a current base, and on a detached HEAD
  fresh
  install
  say git switch -q -c feature
  [[ $rc == 0 && -z $out ]] || return 1
  behind
  say git switch -q --detach main
  [[ $rc == 0 && -z $out ]] || return 1
  say git switch -c current origin/main
  [[ $rc == 0 && $out != *WARNING* ]]
}
base_at() { # base_at TREE PARENT...: origin/main is a new commit of TREE with these parents
  local tree=$1 p parents=()
  shift
  for p; do parents+=(-p "$p"); done
  g update-ref refs/remotes/origin/main "$(g commit-tree "$tree" "${parents[@]}" -m base)"
}
stacked() { # a branch lower, checked out, one commit ahead of main, and origin/main the merge commit of it
  fresh
  install
  g switch -q -c lower
  echo lower >"$clone/lower"
  g add lower
  g commit -q -m lower
  base_at 'lower^{tree}' main lower
}
warns_stale() { [[ $rc == 0 && $out == *"WARNING: $1 does not contain origin/main"* ]]; } # warns_stale BRANCH: what the last say printed
case_stale_base_same_content() { # silent when the branch lacks only the merge commit of its stacked base, those of two stacked bases, or a merge commit that kept the base's own content; a log.* setting git log fails on changes nothing
  stacked
  say git switch -c upper
  ! g merge-base --is-ancestor origin/main upper || return 1 # the premise: the branch lacks the merge commit
  [[ $rc == 0 && $out != *WARNING* ]] || return 1
  echo upper >"$clone/upper"
  g add upper
  g commit -q -m upper
  base_at 'upper^{tree}' origin/main upper
  base_at 'upper^{tree}' origin/main main # the tree of its first parent, where the others have that of their last
  [[ $(g rev-list --count upper..origin/main) == 3 ]] || return 1
  g config log.date bogus
  ! g log -1 >/dev/null 2>&1 || return 1
  say git switch -c top
  [[ $rc == 0 && $out != *WARNING* ]]
}
case_stale_base_treeless() { # a clone without the merge base's tree fetches none: with its origin gone it is as silent
  stacked
  g switch -q -c upper
  echo upper >"$clone/upper"
  g add upper
  g commit -q -m upper
  g push -q --no-verify origin lower upper refs/remotes/origin/main:refs/heads/main
  git -C "$work/case/origin.git" config uploadpack.allowFilter true
  clone=$work/case/treeless hooks=$work/case/treeless/.git/hooks
  git clone -q --filter=tree:0 --branch upper "file://$work/case/origin.git" "$clone"
  ln -s "$work/cache/$pin" "$clone/.devkit"
  install
  mv "$work/case/origin.git" "$work/case/gone.git"
  ! g cat-file -e 'origin/lower^{tree}' 2>/dev/null || return 1 # the premise: that tree would have to be fetched
  say git switch -c treeless
  [[ $rc == 0 && $out != *WARNING* ]]
}
case_stale_base_new_content() { # warns when the base took a change back, merged the branch and kept nothing of it, has two merge bases with it or none, and when git cannot list or read the commits
  local change other merge shim=$work/case/shim
  stacked
  base_at 'main^{tree}' "$(g commit-tree 'lower^{tree}' -p main -m change)"
  say git switch -c keeps
  warns_stale keeps || return 1
  base_at 'main^{tree}' main lower
  say git switch -c dropped
  warns_stale dropped || return 1
  # The base rejects a change the branch merged. Of the two merge bases git names the newer first, whose tree is the base's.
  change=$(GIT_COMMITTER_DATE=2020-01-01T00:00:00Z g commit-tree 'lower^{tree}' -p main -m change)
  other=$(g commit-tree 'main^{tree}' -p main -m other)
  g update-ref refs/heads/both "$(g commit-tree 'lower^{tree}' -p "$change" -p "$other" -m both)"
  base_at 'main^{tree}' "$other" "$change"
  [[ $(g merge-base origin/main both) == "$other" ]] || return 1
  say git switch both
  warns_stale both || return 1
  g update-ref refs/heads/unrelated "$(g commit-tree 'main^{tree}' -m unrelated)"
  say git switch unrelated
  warns_stale unrelated || return 1
  base_at 'lower^{tree}' main lower
  merge=$(g rev-parse origin/main)
  base_at 'lower^{tree}' origin/main
  say git switch -c whole lower
  [[ $rc == 0 && $out != *WARNING* ]] || return 1 # the premise: silent while git can list and read every commit
  mkdir "$shim"
  # shellcheck disable=SC2016 # expanded when the shim runs, not here
  printf '#!/bin/sh\n[ "$1" != rev-list ] || exit 1\nexec "%s" "$@"\n' "$(command -v git)" >"$shim/git"
  chmod +x "$shim/git"
  run env PATH="$shim:$PATH" "$hooks/post-checkout" x x 1 # called by hand: git puts its own directory before the shim
  warns_stale whole || return 1
  rm -f "$clone/.git/objects/${merge:0:2}/${merge:2}"
  say git switch -c broken lower
  warns_stale broken
}
case_stale_base_inert() { # a base name holding a C1 byte is named origin/HEAD in both warnings, a branch name holding one (or made only of such bytes) "the checked-out branch" in the stale-base warning, the advice names refs/remotes/origin/HEAD, the comparison and the reflog path keep the raw names, and a base that is a tree prints nothing, in C and UTF-8 locales
  local loc c1 u1 c tip probe
  c1=$(printf '\233') u1=$(printf '\302\233')
  for loc in C C.UTF-8; do
    for c in "$c1" "$u1"; do
      # A bare 0x9B in a ref name: a loose ref is a file, and APFS refuses non-UTF-8 names, so it is skipped, visibly, there.
      if [[ $c == "$c1" ]]; then
        ! non_utf8_refused "ref name" || continue
      fi
      fresh
      install
      behind
      g update-ref "refs/remotes/origin/tr${c}unk" "$(g rev-parse origin/main)"
      g symbolic-ref refs/remotes/origin/HEAD "refs/remotes/origin/tr${c}unk"
      g update-ref -d refs/remotes/origin/main
      g update-ref "refs/heads/fe${c}at" HEAD
      tip=$(g rev-parse "refs/remotes/origin/tr${c}unk")
      say env LC_ALL=$loc git switch "fe${c}at"
      [[ $rc == 0 && $out == *"WARNING: the checked-out branch does not contain origin/HEAD ("* &&
        $out == *"on an older default branch than"* && $out == *"git rebase refs/remotes/origin/HEAD."* ]] || return 1
      # git's own "Switched to branch" line carries the raw name: check the notice only.
      [[ "WARNING${out#*WARNING}" != *"$c1"* ]] || return 1
      # A branch made only of such bytes is named too.
      g update-ref "refs/heads/${c}${c}" HEAD
      say env LC_ALL=$loc git switch "${c}${c}"
      [[ $rc == 0 && $out == *"WARNING: the checked-out branch does not contain origin/HEAD ("* &&
        "WARNING${out#*WARNING}" != *"$c1"* ]] || return 1
      # The default branch is compared by its raw name.
      g update-ref "refs/heads/tr${c}unk" HEAD
      say env LC_ALL=$loc git switch "tr${c}unk"
      [[ $rc == 0 && $out == *"--ff-only refs/remotes/origin/HEAD)"* && "WARNING${out#*WARNING}" != *"$c1"* ]] || return 1
      # A branch named like the filtered name is not the default branch.
      g update-ref refs/heads/trunk HEAD
      say env LC_ALL=$loc git switch trunk
      [[ $rc == 0 && $out == *"git rebase refs/remotes/origin/HEAD."* && $out != *"--ff-only"* &&
        "WARNING${out#*WARNING}" != *"$c1"* ]] || return 1
      # The reflog path keeps the raw name: only that reflog is evidence of a fetch.
      g update-ref refs/heads/up "$tip"
      rm -f "$clone/.git/FETCH_HEAD" "$clone/.git/logs/refs/remotes/origin/HEAD"
      mkdir -p "$clone/.git/logs/refs/remotes/origin"
      : >"$clone/.git/logs/refs/remotes/origin/tr${c}unk"
      say env LC_ALL=$loc git switch up
      [[ $rc == 0 && $out != *fetched* ]] || return 1
      # The age warning names the base too.
      rm -rf "$clone/.git/logs/refs/remotes/origin"
      say env LC_ALL=$loc git switch main
      [[ $rc == 0 && $out == *"WARNING: origin/HEAD has never been fetched"* &&
        $out == *"its newest default branch may"* && "WARNING${out#*WARNING}" != *"$c1"* ]] || return 1
      # A base that is a tree, not a commit, is no base: the tip lookup's stderr stays off the terminal. Last, as it
      # replaces the base the steps above use.
      g update-ref "refs/remotes/origin/tr${c}unk" "$(g rev-parse 'HEAD^{tree}')"
      probe=$(g rev-parse --verify --quiet "refs/remotes/origin/tr${c}unk^{commit}" 2>&1 >/dev/null)
      [[ $probe == *"$c1"* ]] || return 1
      say env LC_ALL=$loc git switch -c tree-base
      [[ $rc == 0 && $out != *"$c1"* && $out != *"expected commit"* && $out != *WARNING* ]] || return 1
    done
  done
  return 0
}
case_stale_base_kept_names() { # a base whose name holds no filtered byte (é) is printed raw, in the advice as refs/remotes/origin/tr<name>; ß and Ā, at the edges of 0x80-0x9F, are named origin/HEAD
  local loc n
  for loc in C C.UTF-8; do
    for n in $'\303\251' $'\303\237' $'\304\200'; do
      fresh
      install
      behind
      g update-ref "refs/remotes/origin/tr$n" "$(g rev-parse origin/main)"
      g symbolic-ref refs/remotes/origin/HEAD "refs/remotes/origin/tr$n"
      g update-ref -d refs/remotes/origin/main
      g update-ref refs/heads/feat HEAD
      say env LC_ALL=$loc git switch feat
      if [[ $n == $'\303\251' ]]; then
        [[ $rc == 0 && $out == *"WARNING: feat does not contain origin/tr$n ("* &&
          $out == *"git rebase refs/remotes/origin/tr$n."* ]] || return 1
      else
        [[ $rc == 0 && $out == *"WARNING: feat does not contain origin/HEAD ("* &&
          $out == *"git rebase refs/remotes/origin/HEAD."* ]] || return 1
      fi
    done
  done
  return 0
}
case_stale_base_inert_fails() { # a failing filter names the base from origin/HEAD origin/HEAD, leaves the fallback its name, and names the branch "the checked-out branch"; the advice names refs/remotes/origin/main for the fallback and refs/remotes/origin/HEAD for a base from origin/HEAD
  local shim=$work/case/sedshim
  fresh
  install
  behind
  failing_sed "$shim"
  g symbolic-ref --delete refs/remotes/origin/HEAD
  say env PATH="$shim:$PATH" git switch -c f1
  [[ $rc == 0 && $out == *"WARNING: the checked-out branch does not contain origin/main ("* &&
    $out == *"git rebase refs/remotes/origin/main."* && $out != *origin/HEAD* ]] || return 1
  g symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  say env PATH="$shim:$PATH" git switch -c f2
  [[ $rc == 0 && $out == *"does not contain origin/HEAD ("* && $out == *"git rebase refs/remotes/origin/HEAD."* ]]
}
case_stale_base_origin_head() {
  fresh
  install
  g update-ref refs/remotes/origin/trunk "$(g commit-tree "$(g mktree </dev/null)" -p HEAD -m newer)"
  g symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
  g update-ref -d refs/remotes/origin/main
  say git switch -c feature
  [[ $rc == 0 && $out == *"WARNING: feature does not contain origin/trunk"* &&
    $out == *"git rebase refs/remotes/origin/trunk."* ]]
}
case_stale_base_tag_named() { # a local tag origin/main does not make origin/HEAD's target unreadable, and the advice names the full ref it cannot shadow
  fresh
  install
  behind
  g symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  g tag origin/main HEAD
  say git switch -c feature
  [[ $rc == 0 && $out == *"WARNING: feature does not contain origin/main"* &&
    $out == *"git rebase refs/remotes/origin/main."* ]]
}
case_stale_base_branch_tag_named() { # a local tag main does not turn the default branch into heads/main
  fresh
  install
  behind
  g tag main HEAD
  say git switch -c feature
  say git switch main
  [[ $rc == 0 && $out == *"WARNING: main does not contain origin/main"* &&
    $out == *"git pull --ff-only"* && $out != *heads/main* ]]
}
case_stale_fetch() {
  fresh
  install
  find "$clone/.git/logs/refs/remotes" -type f -exec touch -t 200001010000 {} +
  say git switch -c feature
  [[ $rc == 0 && $out == *"WARNING: origin/main was last fetched more than 60 minutes ago"* &&
    $out != *"does not contain"* ]] || return 1
  rm -rf "$clone/.git/logs/refs/remotes"
  say git switch main
  [[ $rc == 0 && $out == *"WARNING: origin/main has never been fetched here"* ]]
}
case_stale_fetch_find_fails() { # a find that fails does not make the fetch count as fresh
  fresh
  install
  say git switch -c quiet
  [[ $rc == 0 && $out != *"minutes ago"* ]] || return 1
  mkdir "$work/case/shim"
  printf '#!/bin/sh\nexit 1\n' >"$work/case/shim/find"
  chmod +x "$work/case/shim/find"
  say env PATH="$work/case/shim:$PATH" git switch -c feature
  [[ $rc == 0 && $out == *"WARNING: origin/main was last fetched more than 60 minutes ago"* ]]
}
case_stale_fetch_failglob() { # an exported BASHOPTS=failglob does not end the notice at the worktrees glob, which matches nothing here; bash older than 4.1 imports no BASHOPTS, so there it checks nothing
  fresh
  install
  find "$clone/.git/logs/refs/remotes" -type f -exec touch -t 200001010000 {} +
  say env BASHOPTS=failglob git switch -c feature
  [[ $rc == 0 && $out == *"WARNING: origin/main was last fetched more than 60 minutes ago"* &&
    $out != *"no match"* ]] || return 1
  rm -rf "$clone/.git/logs/refs/remotes"
  say env BASHOPTS=failglob git switch main
  [[ $rc == 0 && $out == *"WARNING: origin/main has never been fetched here"* ]]
}
case_stale_fetch_noglob() { # an exported SHELLOPTS=noglob does not leave the worktrees glob literal, so a sibling worktree's fresh FETCH_HEAD still counts
  fresh
  g worktree add -q -b sibling "$work/case/sibling"
  install
  touch "$clone/.git/worktrees/sibling/FETCH_HEAD" || return 1
  find "$clone/.git/logs/refs/remotes" -type f -exec touch -t 200001010000 {} +
  [[ ! -e $clone/.git/FETCH_HEAD ]] || touch -t 200001010000 "$clone/.git/FETCH_HEAD"
  say git switch -c a
  [[ $rc == 0 && $out != *"minutes ago"* ]] || return 1
  say env SHELLOPTS=noglob git switch -c b
  [[ $rc == 0 && $out != *"minutes ago"* ]] || return 1
  # Positive control: with the sibling's FETCH_HEAD aged too, the warning prints.
  touch -t 200001010000 "$clone/.git/worktrees/sibling/FETCH_HEAD" || return 1
  say env SHELLOPTS=noglob git switch -c c
  [[ $rc == 0 && $out == *"WARNING: origin/main was last fetched more than 60 minutes ago"* ]]
}
case_stale_fetch_exported_set() { # an exported function named set does not run in the notices, so the fetch-age warning still prints
  if ! unimported; then
    fresh
    install
    find "$clone/.git/logs/refs/remotes" -type f -exec touch -t 200001010000 {} +
    say env 'BASH_FUNC_set%%=() { exit 0; }' git switch -c feature
    [[ $rc == 0 && $out == *"WARNING: origin/main was last fetched more than 60 minutes ago"* ]]
  fi
}
case_notice_posix_off() { # the notice hooks and scripts/hooks.sh leave POSIX mode on the line right after the strip block; the others write no such line
  fresh
  install
  local h f off strip
  for h in post-checkout post-merge post-rewrite; do
    f=$hooks/$h
    off=$(grep -nF '[[ ! -o posix ]] || set +o posix' "$f" | head -n 1 | cut -d: -f1) || return 1
    strip=$(grep -n '^unset dk_e ' "$f" | head -n 1 | cut -d: -f1) || return 1
    [[ -n $off && -n $strip ]] && ((off == strip + 1)) || return 1
  done
  for h in pre-commit pre-push; do
    [[ -f $hooks/$h ]] || return 1
    ! grep -qF 'set +o posix' "$hooks/$h" || return 1
  done
  f=$root/scripts/hooks.sh
  off=$(grep -nxF '[[ ! -o posix ]] || set +o posix' "$f" | head -n 1 | cut -d: -f1) || return 1
  strip=$(grep -n '^unset dk_e ' "$f" | head -n 1 | cut -d: -f1) || return 1
  [[ -n $off && -n $strip ]] && ((off == strip + 1))
}
case_stale_base_posix() { # POSIX mode in the hooks' bash: bites only where /bin/bash is older than 5.1 (macOS's 3.2), where the parts' process substitution is a syntax error; where /bin/bash is 5.1 or later (CI's) it checks the notice's output under POSIX mode only
  fresh
  install
  behind
  say env POSIXLY_CORRECT=1 git switch -c feature
  [[ $rc == 0 && $out == *"WARNING: feature does not contain origin/main"* &&
    $out == *"rebase it: git rebase refs/remotes/origin/main."* && $out != *"minutes ago"* &&
    $out != *"syntax error"* ]] || return 1
  say env SHELLOPTS=posix git switch -q -c other
  [[ $rc == 0 && $out == *"WARNING: other does not contain origin/main"* && $out != *"syntax error"* ]]
}

# The advisory behind make check.
case_status_missing() {
  fresh
  status
  [[ $rc == 0 && -z $err && $out == "NOTE: the git hooks $managed are not installed"*"run 'make hooks'"* &&
    $out != *$'\n'* ]]
}
case_status_stale() {
  fresh
  install
  echo '# local edit' >>"$hooks/post-merge"
  chmod -x "$hooks/pre-commit"
  status
  [[ $rc == 0 && -z $err && $out == *"WARNING: the installed git hooks post-merge differ"* &&
    $out == *"WARNING: the installed git hooks pre-commit are not executable"* ]]
}
case_status_silent() {
  fresh
  install
  status
  quiet
}
case_status_foreign() {
  fresh
  foreign pre-commit
  install
  status
  quiet || return 1
  echo '# local edit' >>"$hooks/pre-commit.devkit"
  status
  [[ $rc == 0 && $out == *"hooks pre-commit.devkit differ"* ]]
}
case_status_ci() {
  fresh
  CI=true status
  quiet
}
case_status_no_work_tree() {
  fresh
  mkdir "$work/case/plain"
  rc=0
  out=$(cd "$work/case/plain" && GIT_CEILING_DIRECTORIES=$work PROJECT_ROOT=$work/case/plain \
    "$root/scripts/hooks.sh" status 2>"$work/err") || rc=$?
  err=$(<"$work/err")
  quiet
}

# Review hardening: symlinks, path tricks, layouts install refuses.
regular_copy() { [[ -f $1 && ! -L $1 ]] && stamped "$1"; }
case_symlink_tracked() { # an equal-content symlink to a tracked file
  fresh
  install
  cp "$hooks/pre-commit" "$clone/tracked-hook"
  g add tracked-hook
  g commit -q --no-verify -m tracked
  cp "$clone/tracked-hook" "$work/case/before"
  ln -sf "$clone/tracked-hook" "$hooks/pre-commit"
  status
  [[ $rc == 0 && $out == *"hooks pre-commit differ"* ]] || return 1
  install
  [[ $rc == 0 && -z $err && $out == *"Updated pre-commit hook"* ]] && regular_copy "$hooks/pre-commit" &&
    cmp -s "$clone/tracked-hook" "$work/case/before" && prints_nothing g status --porcelain
}
case_symlink_side() { # a symlinked pre-commit.devkit beside a foreign hook
  fresh
  foreign pre-commit
  install
  mv "$hooks/pre-commit.devkit" "$work/case/outside"
  cp "$work/case/outside" "$work/case/before"
  ln -s "$work/case/outside" "$hooks/pre-commit.devkit"
  status
  [[ $rc == 0 && $out == *"hooks pre-commit.devkit differ"* ]] || return 1
  install
  [[ $rc == 0 && -z $err && $out == *"Updated the pre-commit copy beside"* ]] &&
    regular_copy "$hooks/pre-commit.devkit" && cmp -s "$work/case/outside" "$work/case/before"
}
case_symlink_ours_outside() { # an "ours" pre-commit symlink to an outside file
  fresh
  install
  mv "$hooks/pre-commit" "$work/case/outside"
  cp "$work/case/outside" "$work/case/before"
  ln -s "$work/case/outside" "$hooks/pre-commit"
  mv "$hooks/pre-push" "$hooks/pre-push.legacy"
  foreign pre-push
  mv "$hooks/pre-push.legacy" "$work/case/outside-legacy"
  ln -s "$work/case/outside-legacy" "$hooks/pre-push.legacy"
  status
  [[ $rc == 0 && $out == *"hooks pre-commit pre-push.legacy differ"* ]] || return 1
  install
  [[ $rc == 0 && -z $err ]] && regular_copy "$hooks/pre-commit" &&
    regular_copy "$hooks/pre-push.legacy" && cmp -s "$work/case/outside" "$work/case/before"
}
case_refuse_dotdot() { # .git/x/../../githooks only looks inside .git
  fresh
  g config core.hooksPath .git/x/../../githooks
  refused "$clone/githooks" && [[ ! -e $clone/.git/x ]]
}
case_hooks_dir_symlink() { # .git/hooks leading into the work tree, or outside
  fresh
  local dir
  for dir in "$clone/githooks" "$work/case/shared"; do
    rm -rf "$hooks"
    mkdir -p "$dir"
    ln -s "$dir" "$hooks"
    install
    [[ $rc == 1 && -z $out && $err == *"git config core.hooksPath \"$clone/.git/hooks\""* ]] &&
      prints_nothing ls -A "$dir" || return 1
    status
    [[ $rc == 0 && -z $err && $out == "NOTE: core.hooksPath sends this clone's hooks to $dir, outside its git directory"* &&
      $out != *$'\n'* ]] || return 1
  done
}
case_below_top() { # a project in a subdirectory of the repository
  fresh
  mkdir "$clone/sub"
  run env PROJECT_ROOT="$clone/sub" "$root/scripts/hooks.sh" install
  [[ $rc == 1 && -z $out && ! -e $hooks/pre-commit &&
    $err == "ERROR: make hooks needs the project at the git top level ($clone); hooks there would do nothing." ]] || return 1
  run env PROJECT_ROOT="$clone/sub" "$root/scripts/hooks.sh" status
  [[ $rc == 0 && -z $err && $out == "NOTE: this project is below the git top level ($clone)"* && $out != *$'\n'* ]]
}
case_worktree() { # make hooks from a linked worktree: the common hooks dir
  fresh
  g worktree add -q "$work/case/wt"
  run make -s -C "$work/case/wt" -f "$root/make/common.mk" hooks
  [[ $rc == 0 && -z $err && ! -e $work/case/wt/.git/hooks ]] && stamped "$hooks/pre-commit"
}
case_make_n_check() { # make check runs the advisory
  fresh
  run make -n -f "$root/make/common.mk" check
  [[ $rc == 0 && $out == *"\"$root/scripts/hooks.sh\" status"* ]]
}
case_pre_push_env() { # run with git's pointers set, as git runs it
  fresh
  install
  run env GIT_DIR="$clone/.git" GIT_INDEX_FILE="$clone/.git/index" "$hooks/pre-push" origin \
    "$work/case/origin.git" <<<"refs/heads/main $(g rev-parse HEAD) refs/heads/main $(printf '0%.0s' {1..40})"
  [[ $rc == 0 && -z $err ]] && { unwarned || [[ $out != *WARNING* ]]; } &&
    logged $'lint-repo index=unset dir=unset\ntest index=unset dir=unset'
}
case_status_outside() { # one line, not a NOTE per hook
  fresh
  g config core.hooksPath "$work/case/shared"
  status
  [[ $rc == 0 && -z $err && $out == "NOTE: core.hooksPath sends this clone's hooks to $work/case/shared, outside its git directory, so devkit's git hooks are not installed"* &&
    $out != *$'\n'* ]]
}
case_side_refused() { # a pre-commit.devkit install did not write
  fresh
  foreign pre-commit
  local kind
  for kind in dir file link; do
    rm -rf "$hooks/pre-commit.devkit"
    case $kind in
      dir) mkdir "$hooks/pre-commit.devkit" ;;
      file) echo mine >"$hooks/pre-commit.devkit" ;;
      link) ln -s "$work/case/nowhere" "$hooks/pre-commit.devkit" ;;
    esac
    install
    [[ $rc == 1 && $err == "ERROR: $hooks/pre-commit.devkit is not devkit's copy; move it away and re-run 'make hooks'." ]] &&
      stamped "$hooks/pre-push" || return 1
  done
  [[ -L $hooks/pre-commit.devkit && ! -e $work/case/nowhere ]]
}
case_moved_aside_orphan() { # foreign hook, ours moved aside: the side copy goes
  fresh
  install
  cp "$hooks/pre-commit" "$hooks/pre-commit.devkit"
  mv "$hooks/pre-commit" "$hooks/pre-commit.legacy"
  foreign pre-commit
  install
  [[ $rc == 0 && -z $err && $out == *"Removed the orphaned pre-commit.devkit"* &&
    ! -e $hooks/pre-commit.devkit ]] && stamped "$hooks/pre-commit.legacy"
}

# make gate and the pre-push skip.
rec() { echo "$clone/.git/devkit-verified-head"; }
both=$'lint-repo index=unset dir=unset\ntest index=unset dir=unset'
gated() { # a pushable commit that passed the gate; the log is empty again
  fresh
  install
  g commit -q --no-verify --allow-empty -m two
  gate
  [[ $rc == 0 && -z $err && $out == "make gate: recorded $(g rev-parse HEAD | cut -c1-12) as verified;"* &&
    "$(<"$(rec)")" == "$(g rev-parse HEAD)" ]] && logged "$both" || return 1
  : >"$HOOK_LOG"
}
case_gate_records_and_skips() {
  gated || return 1
  say git push -q origin main
  [[ $rc == 0 && $out == "pre-push: HEAD $(g rev-parse HEAD | cut -c1-12) passed 'make gate' on this clean tree; skipping the gate" &&
    $(g rev-parse origin/main) == $(g rev-parse HEAD) ]] && logged ""
}
case_gate_skip_ignores_only() { # the record-skip path stays silent about ONLY
  gated || return 1
  say env ONLY=x git push -q origin main
  [[ $rc == 0 && $out == "pre-push: HEAD $(g rev-parse HEAD | cut -c1-12) passed 'make gate' on this clean tree; skipping the gate" ]] &&
    logged ""
}
case_gate_pre_push_reruns() { # another commit, a dirty tree, assume-unchanged, skip-worktree
  local kind
  for kind in commit untracked assume skip; do
    gated || return 1
    case $kind in
      commit) g commit -q --no-verify --allow-empty -m three ;;
      untracked) echo dirt >"$clone/untracked" ;;
      assume) g update-index --assume-unchanged file && echo two >>"$clone/file" ;;
      skip) g update-index --skip-worktree file && echo two >>"$clone/file" ;;
    esac
    say git push -q origin main
    [[ $rc == 0 && $out != *skipping* ]] && logged "$both" || return 1
  done
}
case_gate_failure() { # no record, and the record of an earlier pass goes
  gated || return 1
  gate FAIL=test
  [[ $rc != 0 && $out == *"INTENDED test FAILURE"* && $out != *NOTE* && ! -e $(rec) ]]
}
case_gate_only() {
  fresh
  gate ONLY=x
  [[ $rc == 2 && -z $out && $err == "ERROR: make gate runs the whole push gate and records the result; unset ONLY (it is 'x')." ]] &&
    logged "" && [[ ! -e $(rec) ]] || return 1
  run make -s -f Makefile -f "$root/make/common.mk" gate ONLY=x
  [[ $rc != 0 && $err == *"unset ONLY"* ]] && logged "" && [[ ! -e $(rec) ]]
}
unwarned() { # true, with a SKIP line, when a machine-wide mavenrc makes "no warning" untestable
  local f
  f=$(sysrc) || return 1
  echo "SKIP: $f exists; not asserting the absence of a warning" >&2
}
settings_xml() { # settings_xml KIND [FILE]: writes FILE, $HOME/.m2/settings.xml by default
  local file=${2-$HOME/.m2/settings.xml}
  mkdir -p "$(dirname "$file")"
  case $1 in
    props) echo '<settings><profiles><profile><id>p</id><properties><skipTests>true</skipTests></properties></profile></profiles></settings>' ;;
    act_none) echo '<settings><activeProfiles><activeProfile>p</activeProfile></activeProfiles></settings>' ;;
    act_own) echo '<settings><profiles><profile><id>p</id></profile></profiles><activeProfiles><activeProfile>p</activeProfile></activeProfiles></settings>' ;;
    act_comment) echo '<settings><!-- <activeProfiles><activeProfile>p</activeProfile></activeProfiles> --></settings>' ;;
    act_mixed) echo '<settings><profiles><profile><id>a</id></profile></profiles><activeProfiles><activeProfile>a</activeProfile><activeProfile>b</activeProfile></activeProfiles></settings>' ;;
    act_ws) printf '%s\n' '<settings><profiles><profile><id> p </id></profile></profiles><activeProfiles><activeProfile>' '  p' '</activeProfile></activeProfiles></settings>' ;;
    benign) printf '%s\n' '<settings><mirrors><mirror><id>m</id><url>https://example.invalid</url></mirror></mirrors>' \
      '<!-- <profiles><profile><id>p</id>' '<properties><skipTests>true</skipTests></properties>' \
      '</profile></profiles> -->' '</settings>' ;;
  esac >"$file"
}
norecord() { # norecord REASON [VAR=value...]: passes, runs both stages, records nothing
  local why=$1
  shift
  gate "$@"
  [[ $rc == 0 && $out == "NOTE: make gate passed but did not record HEAD: $why." && ! -e $(rec) ]] &&
    logged "$both"
}
case_gate_dirty_start() {
  local kind
  for kind in untracked assume skip; do
    fresh
    case $kind in
      untracked) echo dirt >"$clone/untracked" ;;
      assume) g update-index --assume-unchanged file && echo two >>"$clone/file" ;;
      skip) g update-index --skip-worktree file && echo two >>"$clone/file" ;;
    esac
    norecord "the tree was not clean at the start" || return 1
  done
}
case_gate_unreadable_dir() { # a directory git status cannot read is not a clean start
  fresh
  unreadable d
  norecord "the tree was not clean at the start"
  local rc_=$? # the chmod must not hide the verdict
  readable d
  return $rc_
}
case_pre_push_no_skip_unreadable() { # a recorded HEAD does not skip the gate once a directory is unreadable
  gated || return 1
  unreadable d
  say git push -q origin main
  readable d
  [[ $rc == 0 && $out != *skipping* ]] && logged "$both"
}
case_gate_ignored_mvn() { # .mvn/ files Maven reads, ignored by git
  local ex pre="git ignores .mvn/ files Maven reads:" post="(they can skip tests)"
  fresh
  ex=$clone/.git/info/exclude
  mkdir -p "$clone/.mvn/wrapper"
  echo -DskipTests >"$clone/.mvn/maven.config"
  echo .mvn/maven.config >>"$ex"
  norecord "$pre .mvn/maven.config $post" || return 1
  : >"$HOOK_LOG"
  echo '<extensions/>' >"$clone/.mvn/extensions.xml"
  echo .mvn/extensions.xml >>"$ex"
  norecord "$pre .mvn/extensions.xml, .mvn/maven.config $post" || return 1
  : >"$HOOK_LOG"
  # An ignored jvm.config, alone.
  rm "$clone/.mvn/maven.config" "$clone/.mvn/extensions.xml"
  echo -Xmx1g >"$clone/.mvn/jvm.config"
  echo .mvn/jvm.config >"$ex"
  norecord "$pre .mvn/jvm.config $post" || return 1
  : >"$HOOK_LOG"
  # Ignored through a directory pattern: the read files are named, the wrapper's is not.
  echo x >"$clone/.mvn/maven.config"
  echo jar >"$clone/.mvn/wrapper/maven-wrapper.jar"
  echo .mvn/ >"$ex"
  norecord "$pre .mvn/jvm.config, .mvn/maven.config $post" || return 1
  : >"$HOOK_LOG"
  # Ignored through core.excludesFile.
  rm "$clone/.mvn/jvm.config"
  printf '%s\n' .mvn/maven.config .mvn/wrapper/ >"$work/excludes"
  : >"$ex"
  g config core.excludesFile "$work/excludes"
  norecord "$pre .mvn/maven.config $post" || return 1
  g config --unset core.excludesFile
  : >"$HOOK_LOG"
  # .mvn/wrapper/ is not read by Maven: recorded. A committed .mvn/jvm.config too.
  rm "$clone/.mvn/maven.config"
  echo -Xmx1g >"$clone/.mvn/jvm.config"
  echo .mvn/wrapper/maven-wrapper.jar >"$ex"
  g add -f .mvn/jvm.config
  g commit -q --no-verify -m jvmconfig
  gate
  [[ $rc == 0 && $out == "make gate: recorded"* ]] || return 1
}
case_gate_home_files() { # settings.xml activeProfiles and a directory at extensions.xml
  fresh
  local spec kind want ok=0
  for spec in act_none:no act_own:yes act_comment:yes act_mixed:no act_ws:yes; do
    kind=${spec%:*} want=${spec#*:}
    : >"$HOOK_LOG"
    settings_xml "$kind"
    if [[ $want == no ]]; then
      norecord "$HOME/.m2/settings.xml activates a profile it does not define (a project profile can skip tests)" || ok=1
    else
      gate
      [[ $rc == 0 && $out == "make gate: recorded"* ]] || ok=1
      rm -f "$(rec)"
    fi
    rm -f "$HOME/.m2/settings.xml"
    [[ $ok == 0 ]] || return 1
  done
  : >"$HOOK_LOG"
  mkdir -p "$HOME/.m2/extensions.xml" # Maven loads only a regular file
  gate MAVEN_SKIP_RC=1
  rmdir "$HOME/.m2/extensions.xml"
  [[ $rc == 0 && $out == "make gate: recorded"* ]]
}
case_gate_ignored_mvn_during() { # an ignored file that appears during the run
  fresh
  norecord "git ignores .mvn/ files Maven reads that appeared during the run: .mvn/maven.config (they can skip tests)" \
    DURING='mkdir -p .mvn && echo x >.mvn/maven.config && echo .mvn/maven.config >>.git/info/exclude'
}
link_pre="Maven reads .mvn/ files through a link" link_post="(its target can differ per machine and skip tests)"
linked() { # linked TARGET PATH...: a fresh clone with each PATH committed as a link to TARGET, git ignoring local.cfg and local.mvn/
  local target=$1 f
  shift
  fresh
  mkdir "$clone/local.mvn" "$work/case/outside.mvn"
  tee "$clone/local.cfg" "$clone/local.mvn/maven.config" "$work/case/outside.cfg" "$work/case/outside.mvn/maven.config" >/dev/null <<<-DskipTests
  printf '%s\n' /local.cfg /local.mvn/ >>"$clone/.git/info/exclude"
  for f; do
    mkdir -p "$(dirname "$clone/$f")"
    ln -s "$target" "$clone/$f"
  done
  g add -A && g commit -q --no-verify -m link && [[ -z $(g status --porcelain) ]]
}
case_gate_linked_mvn() { # a committed link at .mvn or at a .mvn/ file Maven reads
  local f
  for f in maven.config extensions.xml jvm.config; do
    linked ../local.cfg ".mvn/$f" && norecord "$link_pre: .mvn/$f $link_post" || return 1
    linked "$work/case/outside.cfg" ".mvn/$f" && norecord "$link_pre: .mvn/$f $link_post" || return 1
  done
  linked ../local.cfg .mvn/jvm.config .mvn/maven.config && norecord "$link_pre: .mvn/maven.config, .mvn/jvm.config $link_post" || return 1
  # .mvn itself: git's listing of ignored files does not look through it.
  linked local.mvn .mvn && norecord "$link_pre: .mvn $link_post" || return 1
  linked "$work/case/outside.mvn" .mvn && norecord "$link_pre: .mvn $link_post" || return 1
  # Wherever it leads, a tracked file too; one Maven does not read is recorded.
  linked ../devkit.toml .mvn/jvm.config && norecord "$link_pre: .mvn/jvm.config $link_post" || return 1
  linked ../../local.cfg .mvn/wrapper/x && gate && [[ $rc == 0 && $out == "make gate: recorded"* ]]
}
case_gate_linked_mvn_during() { # an ignored link at .mvn that appears during the run
  fresh
  norecord "$link_pre that appeared during the run: .mvn $link_post" \
    DURING='echo /.mvn >>.git/info/exclude && ln -s /nowhere .mvn'
}
# Committed POM profiles that activate on the environment or on a file.
pom_pre="the project's POMs depend on ambient state:" pom_post="(they can skip tests or switch a gate off)"
fx() { # fx PATH: an <activation> on a file that exists
  echo "<file><exists>$1</exists></file>"; }
pf() { # pf PATH: a POM holding one profile, activated by that file
  prof "$(fx "$1")"; }
prof() { # prof ACTIVATION [ID]: a POM holding one profile
  printf '<project><profiles><profile><id>%s</id><activation>%s</activation></profile></profiles></project>' "${2-p}" "$1"
}
pomproj() { # pomproj [FILE CONTENT]...: a fresh clone with the files committed; any file, Python projects too
  fresh
  while [[ $# -gt 0 ]]; do
    mkdir -p "$(dirname "$clone/$1")"
    printf '%s\n' "$2" >"$clone/$1"
    shift 2
  done
  g add -A && g commit -q --no-verify -m poms
}
ignored() { # ignored FILE...: creates the files in the clone, which git ignores
  local f
  for f; do
    mkdir -p "$(dirname "$clone/$f")"
    echo x >"$clone/$f"
    echo "/$f" >>"$clone/.git/info/exclude"
  done
}
nr() { # nr LINE [VAR=value...]: no record, naming the pom_ambient LINE
  local line=$1
  shift
  : >"$HOOK_LOG"
  norecord "$pom_pre $line $pom_post" "$@"
}
yesrec() { # yesrec [VAR=value...]: recorded
  : >"$HOOK_LOG"
  gate "$@"
  [[ $rc == 0 && $out == "make gate: recorded"* ]]
}
mk_pre="make reads makefiles that are not regular files of the project git tracks:" mk_post="(they can change what the gate runs)"
mk_lines() { # mk_lines LINE...: a fresh clone with the LINEs committed at the end of its Makefile
  fresh
  printf '%s\n' "$@" >>"$clone/Makefile"
  g commit -q --no-verify -am makefile
}
untracked() { # untracked FILE...: creates the empty files, which git ignores
  local f
  for f; do ignored "$f" && : >"$clone/$f" || return 1; done
}
no_target() { # a GNUmakefile git ignores, with the stages' targets and without gate-makefiles
  echo /GNUmakefile >>"$clone/.git/info/exclude"
  sed '/^gate-makefiles:/,$d' "$clone/Makefile" >"$clone/GNUmakefile"
}
devkit_common() { # an empty common.mk where the clone's .devkit link leads
  mkdir -p "$work/cache/$pin/make" && : >"$work/cache/$pin/make/common.mk"
}
mkno() { # mkno NAMES: no record, naming the makefiles NAMES
  : >"$HOOK_LOG"
  norecord "$mk_pre $1 $mk_post"
}
# shellcheck disable=SC2016 # the backticks are literal
mk_unlisted='the makefiles make reads could not be listed (`make gate-makefiles` has to print them)'
# shellcheck disable=SC2016 # make expands these, not this shell
mk_delegated() { # a GNUmakefile git ignores hands other goals to the Makefile, whose own list is clean
  fresh
  no_target
  printf '%%: force\n\t@$(MAKE) -f Makefile $@\nforce: ;\n' >>"$clone/GNUmakefile"
  : >"$HOOK_LOG"
  gate # make also says it has nothing to do for the GNUmakefile itself
  [[ $rc == 0 && $out == *"NOTE: make gate passed but did not record HEAD: $mk_unlisted." && ! -e $(rec) ]] && logged "$both"
}
mk_git_dir() { mk_lines '-include .git/local.mk' && : >"$clone/.git/local.mk" && mkno .git/local.mk; }
mk_dir_link() { # reached through an ignored link to a tracked directory
  mk_lines '-include conf/settings.mk' && mkdir "$clone/conf-dev" && : >"$clone/conf-dev/settings.mk" &&
    g add -A && g commit -q --no-verify -m conf && ln -s conf-dev "$clone/conf" && echo /conf >>"$clone/.git/info/exclude" &&
    mkno conf/settings.mk
}
mk_spaced() { # both words of the name are tracked, one as a directory
  mk_lines 'include docs?local.mk' && mkdir "$clone/docs" && : >"$clone/docs/README" && : >"$clone/local.mk" &&
    g add -A && g commit -q --no-verify -m words && untracked 'docs local.mk' && mkno docs
}
mk_lowercase() { # make reads makefile before Makefile
  fresh
  if [[ -e $clone/MAKEFILE ]]; then
    echo "SKIP a lowercase makefile (this file system ignores case)" >&2
    return 0
  fi
  echo /makefile >>"$clone/.git/info/exclude"
  cp "$clone/Makefile" "$clone/makefile" && mkno makefile
}
submodule_mk() { # submodule_mk NAME: a fresh clone including sm/NAME, sm a submodule that tracks tracked.mk
  fresh
  local sub=$work/case/sub
  git init -q "$sub" && : >"$sub/tracked.mk" && git -C "$sub" add -A && git -C "$sub" commit -q -m s &&
    g -c protocol.file.allow=always submodule -q add "$sub" sm &&
    echo "include sm/$1" >>"$clone/Makefile" && g commit -q --no-verify -am sm
}
mk_submodule_ignored() {
  local dir
  submodule_mk local.mk && dir=$(git -C "$clone/sm" rev-parse --absolute-git-dir) && mkdir -p "$dir/info" &&
    echo /local.mk >>"$dir/info/exclude" && : >"$clone/sm/local.mk" && mkno sm/local.mk
}
mk_submodule_flagged() { # an edit git status does not show, and strictly_clean reads no submodule's flags
  submodule_mk tracked.mk && git -C "$clone/sm" update-index --skip-worktree tracked.mk &&
    echo 'X := 1' >"$clone/sm/tracked.mk" && mkno sm/tracked.mk
}
# shellcheck disable=SC2016 # make expands these, not this shell
mk_env_name() { # an exported variable named like one of the screen's locals reaches the listing as it does the stages
  mk_lines '-include $(names).mk' && untracked local.mk && : >"$HOOK_LOG" && norecord "$mk_pre local.mk $mk_post" names=local
}
mk_submodule_tracked() { submodule_mk tracked.mk && yesrec && logged "$both"; }
# shellcheck disable=SC2016 # make expands these, not this shell
mk_makeflags() { # the stages run with MAKEFLAGS cleared, so the listing does too
  mk_lines 'ifdef LOCAL' '-include .env' 'endif' && untracked .env && yesrec MAKEFLAGS=LOCAL=1 && logged "$both"
}
# shellcheck disable=SC2016 # make expands these, not this shell
mk_shell_value() { # a $(shell $(MAKE)) keeps its value: -s would drop the echoed command from it
  fresh
  mkdir "$clone/sub"
  printf 'version:\n\techo 1.0\n' >"$clone/sub/Makefile"
  printf '%s\n' 'V := $(shell $(MAKE) --no-print-directory -C sub version)' 'ifeq ($(filter echo,$(V)),)' '$(error version is $(V))' 'endif' >>"$clone/Makefile"
  g add -A && g commit -q --no-verify -m sub && yesrec && logged "$both"
}
case_gate_makefiles_refused() {
  mk_delegated && mk_git_dir && mk_dir_link && mk_spaced && mk_lowercase && mk_submodule_ignored && mk_submodule_flagged && mk_env_name || return 1
  mk_lines '-include local.mk' && untracked local.mk && mkno local.mk || return 1
  fresh
  echo /GNUmakefile >>"$clone/.git/info/exclude"
  cp "$clone/Makefile" "$clone/GNUmakefile"
  mkno GNUmakefile || return 1
  fresh
  no_target
  : >"$HOOK_LOG"
  norecord "$mk_unlisted" || return 1
  fresh
  echo /local.mk >>"$clone/.git/info/exclude"
  mv "$clone/Makefile" "$clone/local.mk" && ln -s local.mk "$clone/Makefile" && g add -A && g commit -q --no-verify -m link || return 1
  mkno Makefile || return 1
  mk_lines 'include ../outside.mk' && : >"$work/case/outside.mk" && mkno ../outside.mk || return 1
  mk_lines 'include my?local.mk' && untracked 'my local.mk' && mkno 'my, local.mk' || return 1
  mk_lines '-include .env' && untracked .env && mkno .env || return 1
  mk_lines 'include ct*.mk' && untracked $'ct\001l.mk' && mkno 'ct?l.mk' || return 1
  # The project's own make/common.mk is not devkit's.
  devkit_common && mk_lines 'include make/common.mk' && untracked make/common.mk && mkno make/common.mk
}
# shellcheck disable=SC2016 # make expands these, not this shell
case_gate_makefiles_recorded() { # and the listing runs no stage recipe: each stage logs once
  mk_lines '-include missing.mk' && yesrec && logged "$both" || return 1
  fresh
  echo 'X := 1' >"$clone/local.mk"
  echo 'include local.mk' >>"$clone/Makefile"
  g add -A && g commit -q --no-verify -m local && yesrec && logged "$both" || return 1
  # Read only when test is not a goal: the listing names the stages' goals.
  mk_lines 'ifeq ($(filter test,$(MAKECMDGOALS)),)' '-include .env' 'endif' && untracked .env && yesrec && logged "$both" || return 1
  fresh
  : >"$work/case/outside.mk"
  yesrec MAKEFILES="$work/case/outside.mk" && logged "$both" || return 1
  # Output of the Makefile's own around the marker line.
  mk_lines '$(info before)' 'export LATE = $(info after)' && : >"$HOOK_LOG" && gate && logged "$both" || return 1
  [[ $rc == 0 && $out == *$'\nmake gate: recorded'* ]] || return 1
  mk_submodule_tracked && mk_makeflags && mk_shell_value || return 1
  # devkit's own files, through the link .devkit is.
  devkit_common && mk_lines 'include .devkit/make/common.mk' && yesrec && logged "$both"
}
# shellcheck disable=SC2016 # make expands these, not this shell
case_pre_push_makefiles() { # the hook warns on the same makefiles, and still gates
  pushed() { install && : >"$HOOK_LOG" && say env "$@" git push -q origin main && [[ $rc == 0 ]] && logged "$both"; }
  mk_lines '-include local.mk' && untracked local.mk && pushed || return 1
  [[ $out == *"WARNING: $mk_pre local.mk $mk_post."* ]] || return 1
  fresh
  no_target
  g commit -q --no-verify --allow-empty -m two && pushed || return 1
  [[ $out == *'WARNING: could not list the makefiles make reads (`make gate-makefiles` has to print them); the gate runs anyway.'* ]] || return 1
  mk_lines 'ifeq ($(filter test,$(MAKECMDGOALS)),)' '-include .env' 'endif' && untracked .env || return 1
  : >"$work/case/outside.mk"
  pushed MAKEFILES="$work/case/outside.mk" && [[ $out != *makefiles* ]]
}
# shellcheck disable=SC2016 # the ${...} are literal Maven expressions
case_gate_pom_env() { # profiles activated by an environment variable
  local env_x='<property><name>env.X</name></property>'
  pomproj pom.xml "$(prof "$env_x")"
  nr "pom.xml: the environment variable X is set" X=a || return 1
  pomproj pom.xml "$(prof '<property><name>env.X</name><value>v</value></property>')"
  nr "pom.xml: the environment variable X is set" X=w || return 1
  pomproj pom.xml "$(prof '<property><name>!env.X</name></property>')"
  nr "pom.xml: the environment variable X is set" X=a || return 1
  yesrec || return 1 # unset
  yesrec X= || return 1 # empty counts as unset
  pomproj pom.xml "$(prof '<property><name> env.A-B </name></property>')"
  nr "pom.xml: env.A-B is not a variable name the scan can check" || return 1
  pomproj pom.xml "$(prof '<property><name>env.d</name></property>')"
  nr "pom.xml: the environment variable d is set" d=a || return 1 # a name the scan's own variables use
  pomproj pom.xml '<project><profiles><profile><activation><file><exists>absent</exists></file></activation></profile><profile><activation><property><name>env.d</name></property></activation></profile></profiles></project>'
  nr "pom.xml: the environment variable d is set" d=a || return 1 # a local of the scan must not shadow it
  pomproj pom.xml '<project><profiles><profile><activation><file><exists>absent</exists></file></activation></profile><profile><activation><property><name>env.p</name></property></activation></profile></profiles></project>'
  nr "pom.xml: the environment variable p is set" p=a || return 1
  pomproj pom.xml '<project><profiles><profile><activation><file><exists>${basedir}/absent</exists></file></activation></profile><profile><activation><property><name>env.r</name></property></activation></profile></profiles></project>'
  nr "pom.xml: the environment variable r is set" r=a || return 1
  pomproj pom.xml "<project><!-- $(prof "$env_x") --></project>"
  yesrec X=a
}
case_gate_pom_scope() { # which POMs are read
  local env_x='<property><name>env.X</name></property>'
  pomproj pom.xml '<project><modules><module>mod</module></modules></project>' \
    mod/pom.xml "$(prof "$env_x" | sed 's|<project>|<project><parent><artifactId>r</artifactId></parent>|')" # default parent: ../pom.xml, a cycle
  nr "mod/pom.xml: the environment variable X is set" X=a || return 1
  pomproj pom.xml '<project><profiles><profile><id>q</id><modules><module>mod</module></modules></profile></profiles></project>' \
    mod/pom.xml "$(prof "$env_x")"
  nr "mod/pom.xml: the environment variable X is set" X=a || return 1
  pomproj pom.xml '<project><modules><module>mod/other.xml</module></modules></project>' mod/other.xml "$(prof "$env_x")"
  nr "mod/other.xml: the environment variable X is set" X=a || return 1
  pomproj pom.xml '<project><parent><relativePath>parent/pom.xml</relativePath></parent></project>' parent/pom.xml "$(prof "$env_x")"
  nr "parent/pom.xml: the environment variable X is set" X=a || return 1
  pomproj pom.xml '<project><parent><artifactId>r</artifactId></parent></project>' ../pom.xml "$(prof "$env_x")"
  yesrec X=a # the default parent, ../pom.xml, lies outside the tree
}
# shellcheck disable=SC2016 # the ${...} are literal Maven expressions
case_gate_pom_files() { # profiles activated by a file
  local act ok=0
  for act in flag '${basedir}/flag' '${project.basedir}/flag' '${project.rootDirectory}/flag'; do
    pomproj pom.xml "$(pf "$act")"
    ignored flag
    nr "pom.xml: $act exists and git does not track it" || return 1
  done
  pomproj pom.xml "$(pf '${env.D}/flag')"
  ignored flag
  nr "pom.xml: the environment variable D is set" D=/nowhere || return 1
  yesrec || return 1 # D unset: the path is literal
  pomproj pom.xml "$(pf '${user.home}/x')"
  echo x >"$HOME/x"
  nr 'pom.xml: ${user.home}/x exists and git does not track it' || ok=1
  rm -f "$HOME/x"
  [[ $ok == 0 ]] || return 1
  pomproj pom.xml "$(pf '${foo}/x')"
  nr 'pom.xml: ${foo}/x depends on a property' || return 1
  pomproj pom.xml "$(pf file)" # tracked
  yesrec || return 1
  pomproj pom.xml "$(pf dir)" dir/f x # a tracked directory
  yesrec || return 1
  pomproj pom.xml "$(pf absent)"
  yesrec || return 1
  pomproj pom.xml "$(prof '<file><missing>flag</missing></file>')"
  ignored flag
  nr "pom.xml: flag exists and git does not track it" || return 1
  # The root's relative path, found only in a module's directory.
  pomproj pom.xml "<project><modules><module>mod</module></modules>$(prof "$(fx only)" | sed 's|^<project>||')" mod/pom.xml '<project/>'
  ignored mod/only
  nr "pom.xml: only exists and git does not track it" || return 1
  pomproj pom.xml "$(pf '*.flag')"
  ignored a.flag
  yesrec
}
case_gate_pom_during() { # an ignored file that appears during the run
  pomproj pom.xml "$(prof '<file><exists>flag</exists></file>')"
  : >"$HOOK_LOG"
  norecord "the project's POMs depend on ambient state that appeared during the run: pom.xml: flag exists and git does not track it $pom_post" \
    DURING='echo x >flag && echo /flag >>.git/info/exclude'
}
case_pre_push_poms() { # the hook warns on the same profiles, and still gates
  local env_x='<property><name>env.X</name></property>' file_x='<file><exists>flag</exists></file>' spec kind var want
  for spec in "env|X=a|pom.xml: the environment variable X is set" \
    "file|F=1|pom.xml: flag exists and git does not track it" \
    "module|X=a|mod/pom.xml: the environment variable X is set" \
    "parent|X=a|parent/pom.xml: the environment variable X is set" \
    "bsmodule|X=a|mod/sub/pom.xml: the environment variable X is set" \
    "slashfile|X=a|parent/pom.xml: the environment variable X is set" \
    "ignoredparent|F=1|build/pom.xml: git does not track this POM" \
    "unset|F=1|" "tracked|F=1|" "absent|F=1|"; do
    kind=${spec%%|*} var=${spec#*|} want=${var#*|} var=${var%%|*}
    case $kind in
      env | unset) pomproj pom.xml "$(prof "$env_x")" ;;
      file | absent) pomproj pom.xml "$(prof "$file_x")" ;;
      module) pomproj pom.xml '<project><modules><module>mod</module></modules></project>' mod/pom.xml "$(prof "$env_x")" ;;
      parent) pomproj pom.xml '<project><parent><relativePath>parent/pom.xml</relativePath></parent></project>' parent/pom.xml "$(prof "$env_x")" ;;
      bsmodule) pomproj pom.xml '<project><modules><module>mod\sub</module></modules></project>' mod/sub/pom.xml "$(prof "$env_x")" ;; # Maven reads a \ as a /
      slashfile) pomproj pom.xml '<project><parent><relativePath>parent\pom.xml\</relativePath></parent></project>' parent/pom.xml "$(prof "$env_x")" ;; # a trailing separator on a file is dropped
      ignoredparent) pomproj pom.xml '<project><parent><relativePath>build/pom.xml</relativePath></parent></project>' && ignored build/pom.xml ;;
      tracked) pomproj pom.xml "$(prof "$file_x")" flag x ;;
    esac
    [[ $kind != file ]] || ignored flag
    install
    : >"$HOOK_LOG"
    say env "$var" git push -q origin main
    [[ $rc == 0 ]] && logged "$both" || return 1
    if [[ -n $want ]]; then [[ $out == *"WARNING: $pom_pre $want $pom_post."* ]] || return 1; else [[ $out != *"ambient state"* ]] || return 1; fi
  done
}
case_gate_pom_queue() { # several POMs at once, several profiles in one, one hit per line
  local env_x='<property><name>env.X</name></property>' two
  pomproj pom.xml '<project><modules><module>m1</module><module>m2</module><module>m3</module></modules></project>' \
    m1/pom.xml '<project/>' m2/pom.xml '<project/>' m3/pom.xml "$(prof "$env_x")"
  nr "m3/pom.xml: the environment variable X is set" X=a || return 1
  two='<project><profiles><profile><activation>%s</activation></profile><profile><activation>%s</activation></profile></profiles></project>'
  # shellcheck disable=SC2059 # the format is the template above
  pomproj pom.xml "$(printf "$two" "$env_x" '<property><name>env.Y</name></property>')"
  nr "pom.xml: the environment variable X is set, pom.xml: the environment variable Y is set" X=a Y=b || return 1
  # shellcheck disable=SC2059
  pomproj pom.xml "$(printf "$two" "$env_x" "$env_x")"
  nr "pom.xml: the environment variable X is set" X=a
}
# shellcheck disable=SC2016 # the ${...} are literal Maven expressions
case_gate_pom_env_refs() { # ${env.N} in a path: set counts, empty included; the rest of the path is still checked
  pomproj pom.xml "$(pf '${env.X}flag')"
  ignored flag
  nr "pom.xml: the environment variable X is set" X= || return 1 # Maven substitutes the empty value
  yesrec || return 1 # unset: the path stays literal
  pomproj pom.xml "$(pf '${foo}${env.NOPE}')"
  nr 'pom.xml: ${foo}${env.NOPE} depends on a property' || return 1
  pomproj pom.xml "$(pf '${env.}/x')"
  nr 'pom.xml: env. is not a variable name the scan can check' || return 1
  pomproj pom.xml "$(pf '${env.A-B}/x')"
  nr 'pom.xml: env.A-B is not a variable name the scan can check'
}
case_gate_pom_tags() { # tags with whitespace and attributes, and one that only looks like a tag
  local env_x='<property><name>env.X</name></property>' open='<project><profiles><profile>' close='</profile></profiles></project>'
  pomproj pom.xml "$open<activation >$env_x</activation >$close"
  nr "pom.xml: the environment variable X is set" X=a || return 1
  pomproj pom.xml "$open<activation xml:space=\"preserve\">$env_x</activation>$close"
  nr "pom.xml: the environment variable X is set" X=a || return 1
  pomproj pom.xml "$open<activation><property ><name foo=\"1\">env.X</name ></property ></activation>$close"
  nr "pom.xml: the environment variable X is set" X=a || return 1
  pomproj pom.xml "$open<activation><file ><exists >ignored</exists ></file ></activation>$close"
  ignored ignored
  nr "pom.xml: ignored exists and git does not track it" || return 1
  pomproj pom.xml "<project><names>x</names>$open<activation>$env_x</activation>$close"
  nr "pom.xml: the environment variable X is set" X=a || return 1
  pomproj pom.xml '<project><modules ><module >mod</module ></modules ></project>' mod/pom.xml "$(prof "$env_x")"
  nr "mod/pom.xml: the environment variable X is set" X=a || return 1
  pomproj pom.xml '<project><parent ><relativePath >parent/pom.xml</relativePath ></parent ></project>' parent/pom.xml "$(prof "$env_x")"
  nr "parent/pom.xml: the environment variable X is set" X=a
}
# shellcheck disable=SC2016 # the ${...} are literal Maven expressions
case_gate_pom_forms() { # names, values and paths the scan does not resolve
  pomproj pom.xml "$(prof '<property><name>${env.SEL}</name></property>')"
  nr 'pom.xml: ${env.SEL} in an activation depends on a property' SEL=env.X X=1 || return 1
  pomproj pom.xml "$(prof '<property><name>x</name><value>${env.Y}</value></property>')"
  nr 'pom.xml: ${env.Y} in an activation depends on a property' Y=1 || return 1
  local path
  for path in 'flags\skip' 'sub/../x' 'flag/'; do
    pomproj pom.xml "$(pf "$path")"
    nr "pom.xml: $path is a path the scan does not resolve" || return 1
  done
  pomproj pom.xml "$(pf '${project.rootDirectory}/flag')" mod/x x
  yesrec || return 1
  pomproj pom.xml '<project><modules><module>mod</module></modules></project>' mod/pom.xml "$(pf '${project.rootDirectory}/flag')"
  ignored mod/flag
  nr 'mod/pom.xml: ${project.rootDirectory}/flag exists and git does not track it' || return 1
  pomproj pom.xml "$(pf .git)"
  yesrec || return 1 # every checkout has one
  pomproj pom.xml "$(pf dir)"
  ignored dir/f
  nr "pom.xml: dir exists and git does not track it" || return 1 # a directory
  pomproj pom.xml "$(prof '<property><name>foo</name></property>')"
  yesrec X=a
}
# shellcheck disable=SC2016 # the ${...} are literal Maven expressions
case_gate_pom_reactor() { # what the walk lists, and what it notes
  local env_x='<property><name>env.X</name></property>'
  pomproj pom.xml '<project><parent><relativePath>build/pom.xml</relativePath></parent></project>'
  ignored build/pom.xml
  nr "build/pom.xml: git does not track this POM" || return 1
  pomproj pom.xml '<project><modules><module>${m}</module></modules></project>'
  nr 'pom.xml: module ${m} holds a property' || return 1
  pomproj pom.xml '<project><modules><module>../outside</module></modules></project>'
  mkdir -p "$work/case/outside"
  echo '<project/>' >"$work/case/outside/pom.xml"
  nr "pom.xml: module ../outside resolves outside the project" || return 1
  pomproj pom.xml '<project><modules><module>gone</module></modules></project>'
  yesrec || return 1 # a module that does not exist: Maven fails the build
  pomproj pom.xml '<project><modules><module>mod/sub</module></modules></project>' \
    mod/pom.xml "$(prof "$env_x")" mod/sub/pom.xml '<project><parent><artifactId>r</artifactId></parent></project>'
  nr "mod/pom.xml: the environment variable X is set" X=a || return 1 # the default parent
  pomproj pom.xml '<project><modules><module>mod/sub</module></modules></project>' \
    mod/pom.xml "$(prof "$env_x")" mod/sub/pom.xml '<project><parent><relativePath/></parent></project>'
  yesrec X=a || return 1 # an empty relativePath names no parent
  pomproj pom.xml '<project><parent><relativePath>parent</relativePath></parent></project>' parent/pom.xml "$(prof "$env_x")"
  nr "parent/pom.xml: the environment variable X is set" X=a || return 1
  # Maven reads a \ in a <module> or a <relativePath> as a /; the note names the text as written.
  pomproj pom.xml '<project><modules><module>mod\sub</module></modules></project>' mod/sub/pom.xml "$(prof "$env_x")"
  nr "mod/sub/pom.xml: the environment variable X is set" X=a || return 1
  pomproj pom.xml '<project><modules><module>mod</module></modules></project>' \
    mod/pom.xml '<project><parent><relativePath>..\parent\pom.xml</relativePath></parent></project>' parent/pom.xml "$(prof "$env_x")"
  nr "parent/pom.xml: the environment variable X is set" X=a || return 1
  pomproj pom.xml '<project><modules><module>..\outside</module></modules></project>'
  mkdir -p "$work/case/outside"
  echo '<project/>' >"$work/case/outside/pom.xml"
  nr 'pom.xml: module ..\outside resolves outside the project' || return 1
  # A trailing separator on a POM file is dropped, as Maven's File normalisation does.
  pomproj pom.xml '<project><modules><module>mod</module></modules></project>' \
    mod/pom.xml '<project><parent><relativePath>..\parent\pom.xml\</relativePath></parent></project>' parent/pom.xml "$(prof "$env_x")"
  nr "parent/pom.xml: the environment variable X is set" X=a || return 1
  pomproj pom.xml '<project><modules><module>sub/pom.xml/</module></modules></project>' sub/pom.xml "$(prof "$env_x")"
  nr "sub/pom.xml: the environment variable X is set" X=a || return 1
  # Maven's String.trim keeps U+2002, so the directory m<U+2002> is the module, in a UTF-8 locale too.
  pomproj pom.xml "<project><modules><module>m$(printf '\342\200\202')</module></modules></project>" "m$(printf '\342\200\202')/pom.xml" "$(prof "$env_x")"
  nr "m?/pom.xml: the environment variable X is set" X=a LC_ALL=C.UTF-8 || return 1
  # A module directory named like an option is no option to cd.
  pomproj pom.xml '<project><modules><module>-P</module><module>-</module></modules></project>' -P/pom.xml '<project/>' -/pom.xml '<project/>'
  yesrec || return 1
  # The directory -P and the option-like name - are walked too: resolve_pom prefixes ./ to a top-relative DIR, ambient_file to PATH.
  pomproj pom.xml '<project><modules><module>-P</module><module>-</module></modules></project>' \
    -P/pom.xml '<project><modules><module>x</module></modules></project>' -P/x/pom.xml "$(prof "$env_x")" -/pom.xml '<project/>'
  nr "-P/x/pom.xml: the environment variable X is set" X=a || return 1
  # A directory with a tracked file in an option-named module is tracked: ambient_file's directory branch enters it.
  pomproj pom.xml '<project><modules><module>-P</module></modules></project>' -P/pom.xml "$(pf d)" -P/d/f x
  yesrec || return 1
  # A CDPATH holding a copy of a nested module's path is not searched: the operand starts with ./.
  pomproj pom.xml '<project><modules><module>mod</module></modules></project>' \
    mod/pom.xml '<project><modules><module>sub</module></modules></project>' mod/sub/pom.xml "$(prof "$env_x")"
  mkdir -p "$work/case/cdp/mod/sub"
  echo '<project/>' >"$work/case/cdp/mod/sub/pom.xml"
  nr "mod/sub/pom.xml: the environment variable X is set" X=a CDPATH="$work/case/cdp" || return 1
}
# shellcheck disable=SC2016 # the ${m} is a literal Maven expression
case_gate_inert_fails() { # a failing inert still leaves a note, so the record is refused
  local shim=$work/case/sedshim
  pomproj pom.xml '<project><modules><module>${m}</module></modules></project>'
  failing_sed "$shim"
  nr '?' PATH="$shim:$PATH"
}
# shellcheck disable=SC2016 # the ${...} are literal Maven expressions
case_gate_inert() { # ASCII controls and C1 bytes in POM text and in file names reach the terminal as ?, in C and UTF-8 locales
  local loc c1 u1 esc text n
  c1=$(printf '\233') u1=$(printf '\302\233') esc=$(printf '\033')
  for loc in C C.UTF-8; do
    # Each text sits between a and b; a 0x80-0x9F byte follows a non-C1 continuation byte in U+4E01.
    for text in "$c1" "$u1" "$esc" "$(printf '\342\202\254')" "$(printf '\344\270\201')" "$(printf '\177')" "$(printf '\302\200')" "$(printf '\302\237')"; do
      pomproj pom.xml "<project><modules><module>\${a${text}b}</module></modules></project>"
      nr 'pom.xml: module ${a?b} holds a property' LC_ALL=$loc || return 1
    done
    n=$(printf '\303\251') # U+00E9 and U+00A0 pass unchanged
    for text in "$n" "$(printf '\302\240')"; do
      pomproj pom.xml "<project><modules><module>\${a${text}b}</module></modules></project>"
      nr "pom.xml: module \${a${text}b} holds a property" LC_ALL=$loc || return 1
    done
    for text in "$u1" "$esc"; do
      pomproj pyproject.toml '[project]'
      ignored "t${text}/conftest.py"
      norecord "$pytest_pre t?/conftest.py $pytest_post" LC_ALL=$loc || return 1
    done
    # A bare 0x9B in a name: APFS refuses non-UTF-8 names, so it is skipped, visibly, there.
    if ! non_utf8_refused "file name"; then
      pomproj pyproject.toml '[project]'
      ignored "t${c1}/conftest.py"
      norecord "$pytest_pre t?/conftest.py $pytest_post" LC_ALL=$loc || return 1
    fi
  done
  # A file name inside an ignored .mvn/maven.config directory is printed as ?, with core.quotePath=false (which prints the name raw).
  pomproj pyproject.toml '[project]'
  g config core.quotePath false
  ignored ".mvn/maven.config/t${u1}"
  norecord "git ignores .mvn/ files Maven reads: .mvn/maven.config/t? (they can skip tests)" || return 1
}
case_gate_pom_text() { # processing instructions and .mvn/maven.config
  local env_x='<property><name>env.X</name></property>'
  pomproj pom.xml "<?x <!-- ?>$(prof "$env_x")"
  nr "pom.xml: holds a processing instruction" X=a || return 1
  pomproj pom.xml $'<?xml version="1.0"?>\n'"$(prof "$env_x")"
  nr "pom.xml: the environment variable X is set" X=a || return 1
  yesrec || return 1 # a leading XML declaration is no processing instruction
  local opt
  for opt in '-f alt/pom.xml' '--file=alt/pom.xml' '-falt/pom.xml' '-T 2 --file alt/pom.xml'; do
    pomproj pom.xml '<project/>' .mvn/maven.config "$opt"
    nr ".mvn/maven.config names the POM to build" || return 1
  done
  pomproj pom.xml '<project/>' maven.cfg '-f alt/pom.xml' # a link to a regular file is read, as Maven reads it
  mkdir "$clone/.mvn" && ln -s ../maven.cfg "$clone/.mvn/maven.config" && g add -A && g commit -q --no-verify -m link || return 1
  : >"$HOOK_LOG"
  norecord "$link_pre: .mvn/maven.config $link_post; $pom_pre .mvn/maven.config names the POM to build $pom_post" || return 1
  pomproj pom.xml '<project/>' .mvn/maven.config '-fae'
  yesrec
}
# Settings files .mvn/maven.config names.
settings_pre=".mvn/maven.config: settings file" settings_post="sets profile properties or activates a profile it does not define, and is not a regular file of the project git tracks"
mvnconf() { # mvnconf TEXT: commits TEXT (with %b escapes) as .mvn/maven.config
  mkdir -p "$clone/.mvn"
  printf '%b\n' "$1" >"$clone/.mvn/maven.config"
  g add .mvn/maven.config && g commit -q --no-verify --allow-empty -m config
  rm -f "$(rec)"
}
named_files() { # a project without POMs: s.xml and " s.xml" ignored with profile properties, mirrors.xml ignored without, ok.xml committed with them
  fresh
  ignored s.xml ' s.xml' mirrors.xml
  settings_xml props "$clone/s.xml"
  settings_xml props "$clone/ s.xml"
  settings_xml benign "$clone/mirrors.xml"
  settings_xml props "$clone/ok.xml"
  g add ok.xml && g commit -q --no-verify -m ok
}
settings_unread="depends on a property or cannot be read"
# shellcheck disable=SC2016 # the ${...} are literal Maven expressions
set_session_root() {
  named_files
  mvnconf '-s\n${session.rootDirectory}/s.xml'
  nr "$settings_pre \${session.rootDirectory}/s.xml $settings_post"
}
set_git_dir() {
  named_files
  settings_xml props "$clone/.git/s.xml"
  mvnconf '-s\n.git/s.xml'
  nr "$settings_pre .git/s.xml $settings_post"
}
set_dir_link() { # reached through an ignored link to a tracked directory
  named_files
  settings_xml props "$clone/cfg/s.xml"
  g add cfg && g commit -q --no-verify -m cfg && ln -s cfg "$clone/lnk" && echo /lnk >>"$clone/.git/info/exclude" || return 1
  mvnconf '-s\nlnk/s.xml'
  nr "$settings_pre lnk/s.xml $settings_post"
}
set_missing() {
  named_files
  mvnconf '-s\nmissing.xml'
  nr "$settings_pre missing.xml $settings_unread"
}
# shellcheck disable=SC2016 # the ${...} are literal Maven expressions
set_ok_session() {
  named_files
  mvnconf '-s\n${session.rootDirectory}/ok.xml'
  yesrec
}
set_long_options() { # Maven's other long options that start with s name no settings file, and take no value
  local spec
  named_files
  for spec in '--show-version' '--strict-checksums' '-show-version\ns.xml'; do
    mvnconf "$spec"
    yesrec || return 1
  done
}
# shellcheck disable=SC2016 # the ${...} are literal Maven expressions
case_gate_settings_named() {
  local spec opt
  named_files
  for opt in s gs settings global-settings; do
    for spec in "-$opt\ns.xml" "--$opt\ns.xml" "-$opt=s.xml" "--$opt=s.xml"; do
      mvnconf "$spec"
      nr "$settings_pre s.xml $settings_post" || return 1
    done
  done
  # Joined, CRLF, CR alone, blank and comment lines before the value, and a second file after one that does not count.
  for spec in '-ss.xml' '-s\r\ns.xml\r' '-s\rs.xml' '-s\n\n# c\ns.xml' '-B\n-gs\nok.xml\n-s\ns.xml'; do
    mvnconf "$spec"
    nr "$settings_pre s.xml $settings_post" || return 1
  done
  mvnconf '-s s.xml' # Maven keeps the space in the path
  nr "$settings_pre  s.xml $settings_post" || return 1
  settings_xml act_none "$clone/s.xml"
  mvnconf '-s\ns.xml'
  nr "$settings_pre s.xml $settings_post" || return 1
  ln -s s.xml "$clone/link.xml" && g add link.xml && g commit -q --no-verify -m link || return 1
  mvnconf '-s\nlink.xml'
  nr "$settings_pre link.xml $settings_post" || return 1
  settings_xml props "$work/case/out.xml"
  mvnconf "-s\n$work/case/out.xml"
  nr "$settings_pre $work/case/out.xml $settings_post" || return 1
  settings_xml props "$HOME/s.xml"
  mvnconf '-s\n${user.home}/s.xml'
  nr "$settings_pre \${user.home}/s.xml $settings_post" || return 1
  rm "$HOME/s.xml"
  mvnconf '-s\n${env.X}/s.xml'
  nr "$settings_pre \${env.X}/s.xml $settings_unread" || return 1
  # Recorded: no properties, a tracked file and a commented-out option.
  for spec in '-s\nmirrors.xml' '-s\nok.xml' '#-s=s.xml\n-B' '#-s\n#s.xml'; do
    mvnconf "$spec"
    yesrec || return 1
  done
  set_session_root && set_git_dir && set_dir_link && set_missing && set_ok_session && set_long_options
}
case_gate_settings_named_during() { # a named file written during the run
  fresh
  echo /s.xml >>"$clone/.git/info/exclude"
  settings_xml benign "$clone/s.xml"
  mvnconf '-s\ns.xml'
  : >"$HOOK_LOG"
  norecord "the project's POMs depend on ambient state that appeared during the run: $settings_pre s.xml $settings_post $pom_post" \
    DURING='echo "<properties>" >s.xml'
}
case_pre_push_settings_named() { # the hook warns on the same files, and still gates
  named_files
  mvnconf '-s\ns.xml'
  install
  : >"$HOOK_LOG"
  say git push -q origin main
  [[ $rc == 0 && $out == *"WARNING: $pom_pre $settings_pre s.xml $settings_post $pom_post."* ]] && logged "$both" || return 1
  mvnconf '-s\nmirrors.xml'
  : >"$HOOK_LOG"
  say git push -q origin main
  [[ $rc == 0 && $out != *"settings file"* ]] && logged "$both"
}
case_gate_maven_config_fifo() { # a FIFO at .mvn/maven.config is not opened, as Maven skips it (git lists no FIFO, so the tree stays clean)
  local status=0
  pomproj pom.xml '<project/>'
  mkdir "$clone/.mvn" && mkfifo "$clone/.mvn/maven.config" || return 1
  # Blocks until the FIFO is opened for reading. It restores INT and QUIT as run.sh's check does, so a Ctrl-C ends it.
  { trap - INT QUIT; printf -- '-f alt/pom.xml\n' >"$clone/.mvn/maven.config"; } &
  fifo_writer=$!
  yesrec && kill -0 "$fifo_writer" 2>/dev/null || status=1 # recorded, with the writer still blocked: nothing opened the FIFO
  kill "$fifo_writer" 2>/dev/null || :
  wait "$fifo_writer" 2>/dev/null || :
  fifo_writer=
  return "$status"
}
case_gate_pom_scan_failure() { # a scan that fails refuses to record, and the hook warns and gates
  pomproj pom.xml "$(pf flag)"
  printf junk >"$clone/.git/index"
  : >"$HOOK_LOG"
  gate
  [[ $rc == 0 && $out == *"could not scan the project's POMs"* && ! -e $(rec) ]] && logged "$both" || return 1
  install
  : >"$HOOK_LOG"
  say git push -q origin main
  [[ $rc == 0 && $out == *"WARNING: could not scan the project's POMs; the gate runs anyway."* ]] && logged "$both"
}
pytest_pre="git ignores files pytest reads:" pytest_post="(they can deselect tests or skew coverage)"
prewarns() { # prewarns NAMES [VAR=value...]: the hook warns on them, and still gates
  install
  : >"$HOOK_LOG"
  say env DEVKIT_T= ${2+"${@:2}"} git push -q origin main
  [[ $rc == 0 && $out == *"WARNING: $pytest_pre $1 $pytest_post."* ]] && logged "$both"
}
case_gate_ignored_pytest() { # files pytest reads, ignored by git
  local f
  for f in pytest.ini pytest.toml .pytest.toml .pytest.ini tox.ini setup.cfg .coveragerc .coveragerc.toml; do
    pomproj pyproject.toml '[project]'
    ignored "$f"
    norecord "$pytest_pre $f $pytest_post" || return 1
    prewarns "$f" || return 1
  done
  pomproj pyproject.toml '[project]' packages/core/pyproject.toml '[project]'
  ignored packages/core/pytest.ini packages/pyproject.toml
  norecord "$pytest_pre packages/core/pytest.ini, packages/pyproject.toml $pytest_post" || return 1
  pomproj pyproject.toml '[project]'
  ignored tests/conftest.py packages/core/tests/conftest.py
  norecord "$pytest_pre packages/core/tests/conftest.py, tests/conftest.py $pytest_post" || return 1
  pomproj pyproject.toml '[project]'
  echo pytest.ini >"$work/excludes"
  g config core.excludesFile "$work/excludes"
  echo x >"$clone/pytest.ini"
  norecord "$pytest_pre pytest.ini $pytest_post" || return 1
  # Not read, or not counted: recorded.
  pomproj pyproject.toml '[project]'
  ignored .venv/lib/p/conftest.py venv/conftest.py build/conftest.py dist/conftest.py node_modules/conftest.py x.egg/conftest.py \
    _darcs/conftest.py CVS/conftest.py '{arch}/conftest.py' \
    env/pyvenv.cfg env/lib/p/conftest.py docs/pytest.ini
  mkdir -p "$clone/nested"
  git init -q "$clone/nested"
  echo x >"$clone/nested/conftest.py"
  echo x >"$clone/nested/pytest.ini"
  echo /nested/ >>"$clone/.git/info/exclude"
  yesrec || return 1
  pomproj pyproject.toml '[project]' pytest.ini x
  yesrec || return 1
  pomproj other.txt x
  ignored pytest.ini tests/conftest.py
  yesrec || return 1
  pomproj packages/core/pyproject.toml '[project]'
  ignored pytest.ini
  yesrec || return 1
}
case_gate_ignored_pytest_members() { # a member's own directories, a root conftest.py, test* directories, GIT_LITERAL_PATHSPECS
  pomproj pyproject.toml '[project]'
  ignored conftest.py
  norecord "$pytest_pre conftest.py $pytest_post" || return 1
  # A member named like a skipped directory: its files still count.
  pomproj pyproject.toml '[project]' packages/build/pyproject.toml '[project]'
  ignored packages/build/pytest.ini
  norecord "$pytest_pre packages/build/pytest.ini $pytest_post" || return 1
  pomproj pyproject.toml '[project]' packages/build/pyproject.toml '[project]'
  ignored packages/build/tests/conftest.py
  norecord "$pytest_pre packages/build/tests/conftest.py $pytest_post" || return 1
  # pytest loads test*/conftest.py at startup, whatever the directory holds.
  pomproj pyproject.toml '[project]'
  ignored tests/pyvenv.cfg tests/conftest.py
  norecord "$pytest_pre tests/conftest.py $pytest_post" || return 1
  pomproj pyproject.toml '[project]'
  ignored pytest.ini
  norecord "$pytest_pre pytest.ini $pytest_post" GIT_LITERAL_PATHSPECS=1 || return 1
  # A directory named pyvenv.cfg is no virtual environment.
  pomproj pyproject.toml '[project]'
  mkdir -p "$clone/src/pyvenv.cfg"
  ignored src/sub/conftest.py
  norecord "$pytest_pre src/sub/conftest.py $pytest_post" || return 1
  # A member path git quotes (a double quote) still reaches the screen.
  pomproj pyproject.toml '[project]' 'q"m/pyproject.toml' '[project]'
  ignored 'q"m/pytest.ini'
  norecord "$pytest_pre q\"m/pytest.ini $pytest_post" || return 1
  pomproj pyproject.toml '[project]'
  ignored env/conda-meta/history env/lib/p/conftest.py
  yesrec || return 1
  pomproj pyproject.toml '[project]'
  ignored tests/build/conftest.py
  yesrec || return 1
}
case_gate_ignored_pytest_screen() { # conftest.py above a project directory, __pycache__, a path git quotes, directory patterns, a failing listing
  local d shim
  # pytest loads the conftest.py of every directory above its session directory.
  for d in build .hidden; do
    pomproj pyproject.toml '[tool.pytest.ini_options]' "$d/core/pyproject.toml" '[project]'
    ignored "$d/conftest.py"
    norecord "$pytest_pre $d/conftest.py $pytest_post" || return 1
    prewarns "$d/conftest.py" || return 1
  done
  # A newline in a project directory's name would forge the top level's key.
  pomproj pyproject.toml '[project]'
  mkdir -p "$clone/"$'a\n'
  echo '[project]' >"$clone/"$'a\n/pyproject.toml'
  g add -A && g commit -q --no-verify -m newline
  ignored pytest.ini
  norecord "the files pytest reads could not be screened" || return 1
  # Only the screen's listing fails (not the gitlink one, ls-files -s): strictly_clean passes, and nothing records.
  pomproj pyproject.toml '[project]'
  shim=$work/shim
  mkdir -p "$shim"
  printf '#!/bin/bash\nif [[ " $* " == *" ls-files "* && " $* " == *" -z "* && " $* " != *" -s "* ]]; then exit 1; fi\nexec %q "$@"\n' "$(command -v git)" >"$shim/git"
  chmod +x "$shim/git"
  norecord "the files pytest reads could not be screened" PATH="$shim:$PATH" || return 1
  pomproj pyproject.toml '[project]' packages/core/pyproject.toml '[project]'
  ignored src/__pycache__/conftest.py packages/core/src/__pycache__/conftest.py
  yesrec || return 1
  # A path git would quote, in a virtual environment.
  pomproj pyproject.toml '[project]'
  ignored 'env/q"d/conftest.py' env/pyvenv.cfg
  yesrec || return 1
  # Ignored by a directory pattern.
  pomproj pyproject.toml '[project]'
  mkdir -p "$clone/.venv/lib/x"
  echo x >"$clone/.venv/pyvenv.cfg"
  echo x >"$clone/.venv/lib/x/conftest.py"
  echo .venv/ >>"$clone/.git/info/exclude"
  yesrec || return 1
  pomproj pyproject.toml '[project]'
  mkdir -p "$clone/scratch"
  echo x >"$clone/scratch/conftest.py"
  echo scratch/ >>"$clone/.git/info/exclude"
  norecord "$pytest_pre scratch/conftest.py $pytest_post"
}
case_gate_ignored_pytest_files() { # venv markers and test modules, ignored by git
  local f
  pomproj pyproject.toml '[project]' tests/unit/test_u.py x
  ignored tests/unit/pyvenv.cfg
  norecord "$pytest_pre tests/unit/pyvenv.cfg $pytest_post" || return 1
  prewarns tests/unit/pyvenv.cfg || return 1
  pomproj pyproject.toml '[project]' tests/unit/test_u.py x
  ignored tests/unit/conda-meta/history
  norecord "$pytest_pre tests/unit/conda-meta/history $pytest_post" || return 1
  prewarns tests/unit/conda-meta/history || return 1
  for f in tests/test_scratch.py pkg/x_test.py; do
    pomproj pyproject.toml '[project]'
    ignored "$f"
    norecord "$pytest_pre $f $pytest_post" || return 1
    prewarns "$f" || return 1
  done
  # The hook warns whatever the pathspec switches say; GLOB and NOGLOB together make git die.
  pomproj pyproject.toml '[project]'
  ignored pytest.ini
  prewarns pytest.ini GIT_GLOB_PATHSPECS=1 GIT_NOGLOB_PATHSPECS=1 || return 1
  # A skipped directory's name folds nothing under nocasematch.
  pomproj pyproject.toml '[project]'
  ignored BUILD/conftest.py
  norecord "$pytest_pre BUILD/conftest.py $pytest_post" BASHOPTS=nocasematch || return 1
  pomproj pyproject.toml '[project]'
  ignored .venv/pyvenv.cfg env/pyvenv.cfg pyvenv.cfg .venv/lib/p/test_x.py build/test_x.py env/test_x.py
  yesrec || return 1
}
case_gate_pathspec_switches() { # inherited GIT_*_PATHSPECS neither hide nor invent anything
  pomproj pom.xml "$(pf Foo.txt)" foo.txt x
  ignored Foo.txt
  nr "pom.xml: Foo.txt exists and git does not track it" GIT_ICASE_PATHSPECS=1 || return 1
  pomproj pom.xml "$(pf file)" # tracked
  yesrec GIT_LITERAL_PATHSPECS=1 || return 1
}
case_gate_literal_pathspecs() { # an inherited GIT_LITERAL_PATHSPECS does not blind strictly_clean
  fresh
  g update-index --skip-worktree file && echo two >>"$clone/file"
  norecord "the tree was not clean at the start" GIT_LITERAL_PATHSPECS=1 || return 1
  gated || return 1
  g update-index --skip-worktree file && echo two >>"$clone/file"
  say env GIT_LITERAL_PATHSPECS=1 git push -q origin main
  [[ $rc == 0 && $out != *skipping* ]] && logged "$both"
}
case_gate_ignored_pytest_during() { # an ignored file that appears during the run
  pomproj pyproject.toml '[project]'
  norecord "git ignores files pytest reads that appeared during the run: pytest.ini $pytest_post" \
    DURING='echo x >pytest.ini && echo /pytest.ini >>.git/info/exclude'
}
case_pre_push_ignored_pytest() { # the hook warns on the same files, and still gates
  pomproj pyproject.toml '[project]'
  ignored pytest.ini tests/conftest.py .venv/lib/p/conftest.py
  git init -q "$clone/nested"
  echo x >"$clone/nested/conftest.py"
  echo /nested/ >>"$clone/.git/info/exclude"
  install
  : >"$HOOK_LOG"
  say git push -q origin main
  [[ $rc == 0 && $out == *"WARNING: $pytest_pre pytest.ini, tests/conftest.py $pytest_post."* ]] && logged "$both"
}
case_pre_push_inert() { # the hook's warnings show a C1 byte in a file name as ?, in C and UTF-8 locales, the ignored .mvn/ file warning too
  local loc c1 u1 mvn
  c1=$(printf '\233') u1=$(printf '\302\233')
  for loc in C C.UTF-8; do
    pomproj pyproject.toml '[project]'
    ignored "t${u1}/conftest.py"
    prewarns "t?/conftest.py" LC_ALL=$loc || return 1
    # A bare 0x9B in a name: APFS refuses non-UTF-8 names, so it is skipped, visibly, there.
    if ! non_utf8_refused "file name"; then
      pomproj pyproject.toml '[project]'
      ignored "t${c1}/conftest.py"
      prewarns "t?/conftest.py" LC_ALL=$loc || return 1
    fi
  done
  # A file name inside an ignored .mvn/maven.config directory is printed as ?, with core.quotePath=false (which prints the name raw).
  pomproj pyproject.toml '[project]'
  g config core.quotePath false
  ignored ".mvn/maven.config/t${u1}"
  install
  : >"$HOOK_LOG"
  say git push -q origin main
  mvn="WARNING: git ignores .mvn/ files Maven reads: .mvn/maven.config/t? (they can skip tests)."
  [[ $rc == 0 && $out == *"$mvn"* ]] && logged "$both"
}
# shellcheck disable=SC2016 # the function body is bash code for the script under test
hide_status='() { case " $* " in *" status "*) return 0 ;; esac; command git "$@"; }' # a git that reports every tree clean
# shellcheck disable=SC2016 # the function body is bash code for the script under test
hide_top='() { case " $* " in *" --show-toplevel "*) return 1 ;; esac; command git "$@"; }' # a git whose top-level lookup fails
plain() { (cd "$clone" && env "$@"); } # plain VAR=value... CMD...: in the clone, as a plain shell runs it
unimported() { # true, with a SKIP line, when /bin/bash imports no BASH_FUNC_<name>%% (the premise of the function cases)
  local s
  s=$(env 'BASH_FUNC_devkit_probe%%=() { :; }' /bin/bash -c 'declare -F') && [[ $s != *devkit_probe* ]] || return 1
  echo "SKIP: /bin/bash imports no BASH_FUNC_<name>%% variable; not asserting the removal of an exported function" >&2
}
hidden() { # the clone's status is empty although file holds an edit (the premise of the cases below)
  prints_nothing g --no-optional-locks status --porcelain && [[ $(<"$clone/file") == two ]]
}
strip() { # strip: a clean filter that maps "two" to the committed "one", for file; edit then changes the content, not the size
  echo 'file filter=strip' >>"$clone/.git/info/attributes"
  g config filter.strip.clean 'sed s/two/one/'
}
edit() { echo two >"$clone/file"; }
case_gate_clean_filter() { # a clean filter can make an edit read as clean
  local reason="git reads tracked files through a clean filter or the ident attribute (it can hide an edit): strip"
  fresh
  strip
  edit
  hidden || return 1
  norecord "$reason" || return 1
  # The same through a C-quoted path, which no edit is needed to find.
  fresh
  echo x >"$clone/é.q"
  g add é.q && g commit -q --no-verify -m q
  [[ $(g ls-files) == *'"\303\251.q"'* ]] || return 1
  echo '*.q filter=strip' >>"$clone/.git/info/attributes"
  # Not a conforming process filter: the screen refuses before any status
  # hashes the file through it, so git's reaction to the handshake is moot.
  g config filter.strip.process 'cat'
  norecord "$reason" || return 1
  # An attribute whose driver is not configured, and a driver no path uses.
  fresh
  echo 'file filter=nope' >>"$clone/.git/info/attributes"
  g config filter.other.clean cat
  gate
  [[ $rc == 0 && $out == "make gate: recorded"* && -f $(rec) ]] || return 1
  # The same, with the attribute unset, set or unspecified by a later line
  # (a set one names the driver "set", which is not configured).
  local later
  for later in 'file -filter' 'file filter' 'file !filter'; do
    fresh
    printf '%s\n' 'file filter=strip' "$later" >>"$clone/.git/info/attributes"
    g config filter.strip.clean 'sed s/two/one/'
    gate
    [[ $rc == 0 && $out == "make gate: recorded"* && -f $(rec) ]] || return 1
  done
  # A driver literally named set is a driver, not the attribute's state.
  fresh
  echo 'file filter=set' >>"$clone/.git/info/attributes"
  g config filter.set.clean cat
  norecord "git reads tracked files through a clean filter or the ident attribute (it can hide an edit): set"
}
case_gate_clean_filter_two() { # two configured drivers at once are both named
  fresh
  echo x >"$clone/other"
  g add other && g commit -q --no-verify -m o
  printf '%s\n' 'file filter=strip' 'other filter=cat2' >>"$clone/.git/info/attributes"
  g config filter.strip.clean cat
  g config filter.cat2.clean cat
  norecord "git reads tracked files through a clean filter or the ident attribute (it can hide an edit): strip, cat2"
}
case_gate_clean_filter_during() { # a filter that applies to a file that appeared during the run
  fresh
  norecord "a clean filter or ident attribute that appeared during the run applies to tracked files (it can hide an edit): strip" \
    DURING='echo "file filter=strip" >>.git/info/attributes && git config filter.strip.clean cat'
}
stale() { # a stat a clean filter validated, kept after the filter is removed: status reads the edit as clean
  strip
  sleep 1 # the edit's timestamp must differ from the index's
  edit
  g status --porcelain >/dev/null
  sleep 1
  g status --porcelain >/dev/null
  g config --unset filter.strip.clean
  hidden || return 1
}
case_gate_stale_stat() { # the stat of a removed clean filter cannot hide an edit
  fresh
  stale || return 1
  norecord "the tree was not clean at the start"
}
case_pre_push_stale_stat() {
  gated || return 1
  stale || return 1
  say git push -q origin main
  [[ $rc == 0 && $out != *skipping* ]] && logged "$both"
}
case_gate_clean_filter_submodule() { # a clean filter a submodule's own configuration applies to its files
  fresh
  local sub=$work/case/sub
  git init -q "$sub" && echo x >"$sub/f" && git -C "$sub" add f && git -C "$sub" commit -q -m s
  g -c protocol.file.allow=always submodule -q add "$sub" sm
  g commit -q --no-verify -m sm
  echo 'f filter=strip' >>"$clone/.git/modules/sm/info/attributes"
  git -C "$clone/sm" config filter.strip.clean cat
  norecord "git reads tracked files through a clean filter or the ident attribute (it can hide an edit): sm:strip"
}
case_gate_ident() { # ident collapses $Id: sha $ to $Id$, so a same-size edit inside it reads clean
  fresh
  echo 'file ident' >>"$clone/.git/info/attributes"
  # shellcheck disable=SC2016 # the literal keyword
  echo '$Id$' >"$clone/file"
  g add file && g commit -q --no-verify -m id
  rm "$clone/file" && g checkout -q -- file
  # shellcheck disable=SC2016 # the literal keyword
  [[ $(<"$clone/file") == '$Id: '*' $' ]] || return 1
  local before
  before=$(<"$clone/file")
  # -i.bak: BSD sed takes the word after a bare -i as the backup suffix.
  sed -i.bak 's/[0-9a-f]\{40\}/0000000000000000000000000000000000000000/' "$clone/file" && rm "$clone/file.bak"
  [[ $(<"$clone/file") != "$before" ]] || return 1 # the same-size edit happened
  prints_nothing g --no-optional-locks status --porcelain || return 1
  norecord "git reads tracked files through a clean filter or the ident attribute (it can hide an edit): ident attribute"
}
case_gate_dedup_collisions() { # the dedup key is the submodule and the driver, not their joined label
  local sub=$work/case/sub
  fresh
  git init -q "$sub" && echo x >"$sub/f" && git -C "$sub" add f && git -C "$sub" commit -q -m s
  g -c protocol.file.allow=always submodule -q add "$sub" .a
  g -c protocol.file.allow=always submodule -q add "$sub" a
  g commit -q --no-verify -m sm
  local m
  for m in .a a; do
    echo 'f filter=strip' >>"$clone/.git/modules/$m/info/attributes"
    git -C "$clone/$m" config filter.strip.clean cat
  done
  norecord "git reads tracked files through a clean filter or the ident attribute (it can hide an edit): .a:strip, a:strip" || return 1
  # A top-level driver named sm:strip and submodule sm's driver strip.
  fresh
  git init -q "$sub" && echo x >"$sub/f" && git -C "$sub" add f && git -C "$sub" commit -q -m s
  g -c protocol.file.allow=always submodule -q add "$sub" sm
  g commit -q --no-verify -m sm
  echo 'f filter=strip' >>"$clone/.git/modules/sm/info/attributes"
  git -C "$clone/sm" config filter.strip.clean cat
  echo 'file filter=sm:strip' >>"$clone/.git/info/attributes"
  g config filter.sm:strip.clean cat
  norecord "git reads tracked files through a clean filter or the ident attribute (it can hide an edit): sm:strip, sm:strip"
}
case_gate_gitlink_unlisted() { # an embedded repository: git submodule cannot list its filters
  fresh
  git init -q "$clone/emb" && echo x >"$clone/emb/f" && git -C "$clone/emb" add f && git -C "$clone/emb" commit -q -m e
  g add emb 2>/dev/null
  g commit -q --no-verify -m emb
  [[ $(g ls-files -s emb) == 160000* ]] || return 1
  norecord "a gitlink has no .gitmodules entry: emb (git submodule cannot list its clean filters)"
}
replaced() { # replaced DIR FILE: stage an edit of FILE and replace HEAD by a commit holding it, so git sees no change
  local tree fake
  echo two >"$1/$2"
  git -C "$1" add "$2"
  tree=$(git -C "$1" write-tree)
  fake=$(git -C "$1" commit-tree "$tree" -m fake)
  git -C "$1" replace -f "$(git -C "$1" rev-parse HEAD)" "$fake"
  prints_nothing git -C "$1" --no-optional-locks status --porcelain
}
case_gate_replace_ref() { # a replace ref hides an edit from a plain status
  fresh
  replaced "$clone" file || return 1
  prints_nothing g --no-optional-locks status --porcelain || return 1
  norecord "the tree was not clean at the start" || return 1
  # The same in a submodule, where --no-replace-objects does not reach.
  fresh
  local sub=$work/case/sub
  git init -q "$sub" && echo x >"$sub/f" && git -C "$sub" add f && git -C "$sub" commit -q -m s
  g -c protocol.file.allow=always submodule -q add "$sub" sm
  g commit -q --no-verify -m sm
  replaced "$clone/sm" f || return 1
  prints_nothing g --no-optional-locks status --porcelain || return 1
  norecord "the tree was not clean at the start"
}
case_pre_push_clean_filter() { # the record does not skip the gate while a clean filter applies
  gated || return 1
  strip
  edit
  hidden || return 1
  say git push -q origin main
  [[ $rc == 0 && $out != *skipping* ]] && logged "$both"
}
fsmonitor() { # fsmonitor: a hook that reports no change (version 1: no output), with status having marked every entry valid
  printf '#!/bin/sh\nexit 0\n' >"$work/fsmonitor-hook"
  chmod +x "$work/fsmonitor-hook"
  g config core.fsmonitor "$work/fsmonitor-hook"
  g config core.fsmonitorHookVersion 1
  g status --porcelain >/dev/null
  g status --porcelain >/dev/null
  sleep 1 # the edit's timestamp must differ from the index's
  edit
}
# Both fsmonitor cases are pinned by the fresh-index status as well as by the
# flag, so neither flag is pinned on its own.
case_gate_fsmonitor() { # an fsmonitor hook that misses an edit
  fresh
  fsmonitor
  hidden || return 1
  norecord "the tree was not clean at the start"
}
case_pre_push_fsmonitor() {
  gated || return 1
  fsmonitor
  hidden || return 1
  say git push -q origin main
  [[ $rc == 0 && $out != *skipping* ]] && logged "$both"
}
case_gate_env() { # git's local environment variables are unset, as pre-push does
  fresh
  gate GIT_DIR="$clone/.git" GIT_INDEX_FILE="$work/no-such-index"
  [[ $rc == 0 && $out == "make gate: recorded"* && -f $(rec) ]] && logged "$both" || return 1
  # Injected configuration cannot hide an edit either.
  fresh
  strip
  g config --unset filter.strip.clean
  edit
  [[ -n $(g --no-optional-locks status --porcelain) ]] || return 1
  local params="'filter.strip.clean=sed s/two/one/'"
  GIT_CONFIG_PARAMETERS=$params prints_nothing g --no-optional-locks status --porcelain || return 1
  norecord "the tree was not clean at the start" GIT_CONFIG_PARAMETERS="$params"
}
case_gate_functions() { # the script's own shell imports no exported function and sources no BASH_ENV, and no stage's bash gets one
  local envwhy="BASH_ENV is set (bash sources it in every recipe, where a function it defines can replace a command the tests run)"
  if ! unimported; then
    fresh
    echo dirt >"$clone/untracked"
    prints_nothing plain "BASH_FUNC_git%%=$hide_status" /bin/bash -c 'git status --porcelain' || return 1
    norecord "the tree was not clean at the start" "BASH_FUNC_git%%=$hide_status" || return 1
    fresh
    # shellcheck disable=SC2016 # DURING is evaluated by the stage's recipe
    gate 'BASH_FUNC_devkit_probe%%=() { :; }' DURING='declare -F >>"$HOOK_LOG"'
    [[ $rc == 0 && $out == "make gate: recorded"* && -e $(rec) ]] && logged "$both" || return 1
    fresh
    # shellcheck disable=SC2016 # DURING is evaluated by the stage's recipe
    gate 'BASH_FUNC_devkit_probe%%=() { :; }' DURING='[[ -z ${DEVKIT_UNEXPORTED+x} ]] || echo MARKER >>"$HOOK_LOG"' # the restart's marker never reaches a stage
    [[ $rc == 0 && $out == "make gate: recorded"* && -e $(rec) ]] && logged "$both" || return 1
  fi
  # BASH_ENV is not sourced by the script's own shell (-p), so a git function it defines reaches the screens no more than an exported one: the dirt is
  # seen and the only reason left is BASH_ENV itself, which the recipes still source. A readonly one changes nothing either.
  fresh
  echo dirt >"$clone/untracked"
  printf 'git%s\n' "$hide_status" >"$work/bash_env"
  prints_nothing plain BASH_ENV="$work/bash_env" /bin/bash -c 'git status --porcelain' || return 1
  norecord "the tree was not clean at the start; $envwhy" BASH_ENV="$work/bash_env" || return 1
  fresh
  echo dirt >"$clone/untracked"
  printf 'git%s\nreadonly -f git\n' "$hide_status" >"$work/bash_env"
  prints_nothing plain BASH_ENV="$work/bash_env" /bin/bash -c 'git status --porcelain' || return 1
  norecord "the tree was not clean at the start; $envwhy" BASH_ENV="$work/bash_env" || return 1
  fresh
  printf '%s\n' 'f() { :; }' 'readonly -f f' >"$work/bash_env"
  norecord "$envwhy" BASH_ENV="$work/bash_env"
}
case_pre_push_functions() { # the hook runs without an exported function or BASH_ENV in its own shell, before it decides to skip, before its own top-level lookup and before its stages
  local bash_env=$work/bash_env envwarn='WARNING: BASH_ENV is set ('
  gated || return 1
  if ! unimported; then
    echo dirt >"$clone/untracked"
    prints_nothing plain "BASH_FUNC_git%%=$hide_status" /bin/bash -c 'git status --porcelain' || return 1
    say env "BASH_FUNC_git%%=$hide_status" git push -q origin main
    [[ $rc == 0 && $out != *skipping* ]] && logged "$both" || return 1
    rm "$clone/untracked"
    g commit -q --no-verify --allow-empty -m three
    : >"$HOOK_LOG"
    # shellcheck disable=SC2016 # DURING is evaluated by the stage's recipe
    say env 'BASH_FUNC_devkit_probe%%=() { :; }' DURING='declare -F >>"$HOOK_LOG"' git push -q origin main
    [[ $rc == 0 ]] && logged "$both" || return 1
    g commit -q --no-verify --allow-empty -m top
    : >"$HOOK_LOG"
    ! plain "BASH_FUNC_git%%=$hide_top" /bin/bash -c 'git rev-parse --show-toplevel' || return 1
    say env "BASH_FUNC_git%%=$hide_top" git push -q origin main
    [[ $rc == 0 ]] && logged "$both" || return 1 # the hook's own top-level lookup ran without it
  fi
  # Through BASH_ENV, which the hook's own shell no longer sources (-p; the recipes still do): the screens and the
  # top-level lookup see the real git, so the dirt is seen, the gate runs and the warning names BASH_ENV, whether the
  # function is readonly or not. What failed before (a readonly one the removal could not remove ended the hook
  # closed, or warned "could not be removed") no longer happens: the hook's own shell never held it.
  gated || return 1
  echo dirt >"$clone/untracked"
  printf 'git%s\n' "$hide_status" >"$bash_env"
  prints_nothing plain BASH_ENV="$bash_env" /bin/bash -c 'git status --porcelain' || return 1
  say env BASH_ENV="$bash_env" git push -q origin main
  [[ $rc == 0 && $out != *skipping* && $out == *"$envwarn"* ]] && logged "$both" || return 1
  gated || return 1
  echo dirt >"$clone/untracked" # an empty BASH_ENV still skips a clean tree (below)
  printf 'git%s\n' "$hide_top" >"$bash_env"
  ! plain BASH_ENV="$bash_env" /bin/bash -c 'git rev-parse --show-toplevel' || return 1
  say env BASH_ENV="$bash_env" git push -q origin main
  [[ $rc == 0 && $out != *skipping* ]] && logged "$both" || return 1
  gated || return 1
  echo dirt >"$clone/untracked" # a clean recorded tree would skip
  printf 'git%s\nreadonly -f git\n' "$hide_top" >"$bash_env"
  ! plain BASH_ENV="$bash_env" /bin/bash -c 'git rev-parse --show-toplevel' || return 1
  say env BASH_ENV="$bash_env" git push -q origin main
  [[ $rc == 0 && $out != *skipping* && $out == *"$envwarn"* && $(g rev-parse origin/main) == "$(g rev-parse HEAD)" ]] && logged "$both" || return 1 # the gate ran and the push went through
  gated || return 1
  echo dirt >"$clone/untracked"
  printf 'git%s\nreadonly -f git\n' "$hide_status" >"$bash_env"
  prints_nothing plain BASH_ENV="$bash_env" /bin/bash -c 'git status --porcelain' || return 1
  say env BASH_ENV="$bash_env" git push -q origin main
  [[ $rc == 0 && $out != *skipping* && $out == *"$envwarn"* ]] && logged "$both" || return 1
  # Nor does it end pre-commit's hook before its gate: the gate runs and the commit goes through.
  fresh
  install
  echo two >>"$clone/file"
  printf 'git%s\nreadonly -f git\n' "$hide_top" >"$bash_env"
  say env BASH_ENV="$bash_env" git commit -qam two
  [[ $rc == 0 && $(g rev-list --count HEAD) == 2 ]] && logged "lint-repo index=unset dir=unset" || return 1
  # An empty BASH_ENV file changes nothing and the record still skips.
  gated || return 1
  say env BASH_ENV=/dev/null git push -q origin main
  [[ $rc == 0 && $out == *"skipping the gate" ]] && logged ""
}
case_hooks_script_functions() { # make hooks renders and make check-hooks compares with no exported function in the script's shell, and an exported set does not end make hooks
  if ! unimported; then
    fresh
    prints_nothing env 'BASH_FUNC_sed%%=() { :; }' /bin/bash -c 'sed p' <<< x || return 1
    run env 'BASH_FUNC_sed%%=() { :; }' 'BASH_FUNC_set%%=() { exit 0; }' PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" install
    [[ $rc == 0 && -z $err ]] && grep -qF "skipping the gate" "$hooks/pre-push" || return 1
    run env 'BASH_FUNC_sed%%=() { :; }' make -s -f "$root/make/common.mk" check-hooks
    quiet
  fi
}
case_exported_builtins() { # #383: an exported declare, read, unset, command, exit or git defeats nothing: make gate and both gating hooks still screen and run their stages
  local fns=('BASH_FUNC_declare%%=() { return 0; }' 'BASH_FUNC_read%%=() { return 1; }' 'BASH_FUNC_unset%%=() { :; }' 'BASH_FUNC_command%%=() { return 1; }' 'BASH_FUNC_exit%%=() { :; }' "BASH_FUNC_git%%=$hide_status")
  unimported && return 0 # SKIP: nothing is imported, so nothing is exported to defeat
  fresh
  echo dirt >"$clone/untracked"
  norecord "the tree was not clean at the start" "${fns[@]}" || return 1
  gated || return 1
  echo dirt >"$clone/untracked"
  say env "${fns[@]}" git push -q origin main
  [[ $rc == 0 && $out != *skipping* ]] && logged "$both" || return 1
  fresh
  install
  echo two >>"$clone/file"
  say env FAIL=lint-repo "${fns[@]}" git commit -qam two
  [[ $rc != 0 && $out == *"INTENDED lint-repo FAILURE"* && $(g rev-list --count HEAD) == 1 ]] &&
    logged "lint-repo index=unset dir=unset"
}
case_broken_env() { # an env that ignores -u leaves the exported function in place: make gate and the hooks refuse, record nothing and run no stage
  local msg='ERROR: an exported shell function (BASH_FUNC_*) is still in the environment after the restart without them, or DEVKIT_UNEXPORTED was set; refusing to run.' shim=$work/shim real fn='BASH_FUNC_devkit_probe%%=() { :; }'
  unimported && return 0 # SKIP: no exported function stays in the environment
  real=$(command -v env) || return 1
  rm -rf "$shim"
  mkdir "$shim"
  # bash -p, not sh: dash drops BASH_FUNC_* itself, which would make a broken env look like a working one.
  # shellcheck disable=SC2016 # the shim's own code
  printf '%s\n' '#!/bin/bash -p' 'while [[ ${1-} == -u ]]; do shift 2; done' "exec '$real' \"\$@\"" >"$shim/env"
  chmod +x "$shim/env"
  fresh
  gate PATH="$shim:$PATH" "$fn"
  [[ $rc == 1 && $err == *"$msg"* && ! -e $(rec) ]] && logged "" || return 1
  fresh
  install
  g commit -q --no-verify --allow-empty -m two
  say env PATH="$shim:$PATH" "$fn" git push -q origin main
  [[ $rc != 0 && $out == *"$msg"* && ! -e $(rec) && $(g rev-parse origin/main) != "$(g rev-parse HEAD)" ]] && logged ""
}
case_spoofed_name() { # where /proc lists the environment, a value holding a line that looks like an exported function is no refusal
  [[ -f /proc/self/environ && -r /proc/self/environ ]] || { echo "SKIP a spoofed BASH_FUNC_ name (no /proc: env lists the environment, and the spoof refuses)" >&2; return 0; }
  fresh
  gate "DEVKIT_PROBE=x
BASH_FUNC_devkit_spoof%%=() { :; }"
  [[ $rc == 0 && $out == "make gate: recorded"* && -e $(rec) ]] && logged "$both"
}
case_without_p() { # a shell that starts a script without -p (bash <script>) is refused before anything runs: make gate, a hook and make hooks
  local msg='by its path or with bash -p'
  fresh
  install
  run env PROJECT_ROOT="$clone" /bin/bash "$root/scripts/gate.sh"
  [[ $rc != 0 && $err == *"$msg"* && ! -e $(rec) ]] && logged "" || return 1
  run /bin/bash "$hooks/pre-push" </dev/null
  [[ $rc != 0 && $err == *"$msg"* && ! -e $(rec) ]] && logged "" || return 1
  run env PROJECT_ROOT="$clone" /bin/bash "$root/scripts/hooks.sh" status
  [[ $rc != 0 && $err == *"$msg"* ]] || return 1
  # Not folded by nocasematch from a BASH_ENV rc: set -o physical puts P in $-, which *p* would match.
  printf '%s\n' 'set -o physical; shopt -s nocasematch' >"$work/rc"
  run env PROJECT_ROOT="$clone" BASH_ENV="$work/rc" /bin/bash "$root/scripts/gate.sh"
  [[ $rc != 0 && $err == *"$msg"* && ! -e $(rec) ]] && logged ""
}
case_strip_copy() { # the six strip lines alone, as a script: the restart survives a path holding =, a slashless name and a missing exec bit; the env fallback fails closed; the marker is checked
  local strip dir=$work/a=b fn='BASH_FUNC_devkit_probe%%=() { :; }' msg='is still in the environment after the restart' reached='REACHED00' shim=$work/strip-shim spoof
  strip=$(sed -n '/^\[\[ -o privileged \]\]/,/^unset dk_e /p' "$root/scripts/gate.sh")
  (($(wc -l <<<"$strip") == 6)) || return 1
  rm -rf "$dir" "$shim"
  mkdir -p "$dir" "$shim"
  mk() { # mk FILE [ENVIRON]: the strip lines as a script, reading ENVIRON in place of /proc/self/environ
    local text=${strip//\/proc\/self\/environ/${2:-/proc/self/environ}}
    # shellcheck disable=SC2016 # the script's own code
    printf '%s\n' '#!/bin/bash -p' "$text" 'echo "REACHED $(compgen -A function | wc -l) $(/bin/bash -c "compgen -A function" | wc -l)"' >"$1"
    chmod +x "$1"
  }
  reached() { [[ $rc == 0 && ${out// /} == "$reached" ]]; }
  fresh
  # The env fallback (no /proc file) refuses when env fails or a spoofed name stays: neither needs a function bash imports.
  mk "$work/noproc.sh" /nonexistent/environ
  printf '%s\n' '#!/bin/sh' 'exit 1' >"$shim/env"
  chmod +x "$shim/env"
  run env "$fn" PATH="$shim:$PATH" /bin/bash -p "$work/noproc.sh"
  [[ $rc == 1 && $err == "ERROR: env failed"* ]] || return 1
  spoof="x
BASH_FUNC_devkit_spoof%%=() { :; }"
  run env "DEVKIT_PROBE=$spoof" /bin/bash -p "$work/noproc.sh"
  [[ $rc == 1 && $err == *"$msg"* ]] || return 1
  unimported && return 0 # SKIP the rest: no exported function is left to strip
  mk "$dir/strip.sh"
  # By absolute path: exec rather than env, whose operand holding = would be an assignment.
  # shellcheck disable=SC2016 # the inner shell expands $1
  run env "$fn" /bin/bash -p -c 'exec "$1"' x "$dir/strip.sh"
  reached || return 1
  run bash -c 'cd "$1" && exec env "$2" /bin/bash -p strip.sh' x "$dir" "$fn"
  reached || return 1
  cp "$dir/strip.sh" "$work/noexec.sh"
  chmod -x "$work/noexec.sh"
  run env "$fn" /bin/bash -p "$work/noexec.sh"
  reached || return 1
  # The env fallback lists, strips and restarts.
  run env "$fn" /bin/bash -p "$work/noproc.sh"
  reached || return 1
  # A preset marker refuses next to an exported function and passes alone.
  run env DEVKIT_UNEXPORTED=1 "$fn" /bin/bash -p "$dir/strip.sh"
  [[ $rc == 1 && $err == *"$msg"* ]] || return 1
  run env DEVKIT_UNEXPORTED=1 /bin/bash -p "$dir/strip.sh"
  reached
}
case_shebangs() { # the scripts and every rendered hook run under bash's privileged mode
  local f names
  read -ra names <<<"$managed"
  fresh
  install
  for f in "$root/scripts/gate.sh" "$root/scripts/hooks.sh" "${names[@]/#/$hooks/}"; do
    [[ $(head -n 1 "$f") == '#!/bin/bash -p' ]] || return 1
  done
}
case_notice_inert_parity() { # the stale-base notice's inert is pin-notice.sh's, indentation aside
  local a b
  a=$(sed -n '/^ *inert() {/,/^ *}/p' "$root/scripts/hooks/pin-notice.sh" | sed 's/^[[:space:]]*//')
  b=$(sed -n '/^ *inert() {/,/^ *}/p' "$root/scripts/hooks/stale-base-notice.sh" | sed 's/^[[:space:]]*//')
  [[ -n $a && $(grep -c '^inert() {$' <<<"$a") == 1 && $(grep -c '^inert() {$' <<<"$b") == 1 && $a == "$b" ]]
}
case_jvm_screen_parity() { # the hook stays self-contained, so the three copies (gate.sh, the hook, mvn_checked.sh's regexes) must not drift
  local strip names=(jvm_option strip_comments sets_properties activates_project_profile trim ignored_mvn ignored_pytest pytest_skips inert printable pathspec_git strictly_clean clean_filters identifier xml_texts normalize_tags note_ambient read_pom ambient_file candidate_ambient resolve_pom reactor_poms maven_config_file ambient_settings collect_env check_path check_activation ambient_profiles env_hits pom_scan linked_mvn ambient_makefiles project_file) a b alt line f
  alt=$(IFS='|' && echo "${names[*]}")
  local extract="/^(file_re|exit_re|jvm_re|help_re|dq)=/p;/^($alt)\\(\\)/,/^}/p"
  a=$(sed -En "$extract" "$root/scripts/gate.sh")
  b=$(sed -En "$extract" "$root/scripts/hooks/pre-push.sh")
  # The six lines that run the script under -p and strip the exported functions: the contiguous block from the first line of code to the
  # unset of the helpers, exactly six; scripts/hooks.sh holds it at its top level, and every rendered hook holds it too.
  fresh
  install
  strip=$(sed -n '/^\[\[ -o privileged \]\]/,/^unset dk_e /p' "$root/scripts/gate.sh")
  (($(wc -l <<<"$strip") == 6)) || return 1
  for f in "$root/scripts/gate.sh" "$root/scripts/hooks.sh" "$hooks/pre-push"; do
    [[ $(grep -vEm1 '^[[:space:]]*(#|$)' "$f") == "${strip%%$'\n'*}" && $(sed -n '/^\[\[ -o privileged \]\]/,/^unset dk_e /p' "$f") == "$strip" ]] || return 1
  done
  # render()'s copy in scripts/hooks.sh is the same lines, each single-quoted.
  while IFS= read -r line; do
    [[ $(grep -cF -- "'$line'" "$root/scripts/hooks.sh") == 1 ]] || return 1
  done <<<"$strip"
  # Every listed helper was extracted: a name changed in both files drops out.
  [[ $(grep -c '_re=' <<<"$a") == 4 && $(grep -cE '^[a-z_]+\(\) \{' <<<"$a") == "${#names[@]}" && $a == "$b" ]] || return 1
  local gate_exit checked_exit gate_file checked_file
  gate_exit=$(grep '^exit_re=' "$root/scripts/gate.sh") || return 1
  checked_exit=$(grep '^exit_re=' "$root/scripts/lib/mvn_checked.sh") || return 1
  [[ $gate_exit == exit_re=\'?*\' && $(grep -c '^exit_re=' <<<"$gate_exit") == 1 && $(grep -c '^exit_re=' <<<"$checked_exit") == 1 && $gate_exit == "$checked_exit" ]] || return 1
  gate_file=$(sed -n "s/^file_re='\\([^']*\\)'$/\\1/p" "$root/scripts/gate.sh")
  checked_file=$(sed -n "s/^jvm_file_re='\\([^']*\\)'$/\\1/p" "$root/scripts/lib/mvn_checked.sh")
  [[ -n $gate_file && -n $checked_file && $(grep -c '^file_re=' "$root/scripts/gate.sh") == 1 && $(grep -c '^jvm_file_re=' "$root/scripts/lib/mvn_checked.sh") == 1 && $gate_file == "-D|$checked_file" ]] || return 1
  # gate.sh's help_re is the core between its word edges; mvn_checked.sh's jvm_help_re is that core
  # anchored to the whole word
  local gate_help core checked_help
  gate_help=$(grep '^help_re=' "$root/scripts/gate.sh") || return 1
  checked_help=$(grep '^jvm_help_re=' "$root/scripts/lib/mvn_checked.sh") || return 1
  core=${gate_help#"help_re='(^|[[:space:]])("}
  core=${core%")([[:space:]]|\$)'"}
  [[ $core == -* && $core != *"help_re"* && $(grep -c '^help_re=' "$root/scripts/gate.sh") == 1 && $(grep -c '^jvm_help_re=' "$root/scripts/lib/mvn_checked.sh") == 1 && $checked_help == "jvm_help_re='^$core\$'" ]] || return 1
  # The variables the JVM options screen reads: gate.sh's for-loop list is the hook's, and with
  # MAVEN_DEBUG_OPTS (which has its own check there) is, as a set, mvn_checked.sh's two lists; and
  # the copies that unset them (forced_args.sh's excluded environment variables, the parent's two
  # <excludedEnvironmentVariables>, surefire's and failsafe's, which must be equal, and get_maven.sh's
  # java_version) hold mvn_checked.sh's jvm_vars (get_maven.sh's, with JDK_ALTERNATE_VM).
  local loop_re='^ *for var in (MAVEN_OPTS [^;]*); do$' gate_vars hook_vars launcher jvm forced excluded unset_names
  [[ $(grep -cE "$loop_re" "$root/scripts/gate.sh") == 1 && $(grep -cE "$loop_re" "$root/scripts/hooks/pre-push.sh") == 1 ]] || return 1
  gate_vars=$(sed -En "s/$loop_re/\\1/p" "$root/scripts/gate.sh")
  hook_vars=$(sed -En "s/$loop_re/\\1/p" "$root/scripts/hooks/pre-push.sh")
  launcher=$(sed -n "s/^launcher_vars='\([^']*\)'\$/\1/p" "$root/scripts/lib/mvn_checked.sh")
  jvm=$(sed -n "s/^jvm_vars='\([^']*\)'\$/\1/p" "$root/scripts/lib/mvn_checked.sh")
  [[ -n $gate_vars && $gate_vars == "$hook_vars" && -n $launcher && -n $jvm ]] || return 1
  [[ $(tr ' ' '\n' <<<"$gate_vars MAVEN_DEBUG_OPTS" | sort) == "$(tr ' ' '\n' <<<"$launcher $jvm" | sort)" ]] || return 1
  forced=$(sed -n 's/^jvm_option_vars=\([^ ]*\)$/\1/p' "$root/scripts/lib/forced_args.sh")
  excluded=$(sed -n 's|.*<excludedEnvironmentVariables[^>]*>\([^<]*\)</excludedEnvironmentVariables>.*|\1|p' "$root/java/parent/pom.xml")
  unset_names=$(sed -n '/^java_version() {/,/^}/p' "$root/scripts/lib/get_maven.sh" | grep -oE -- '-u [A-Za-z0-9_]+' | cut -c4-)
  [[ -n $forced && -n $unset_names && $(grep -c '^jvm_option_vars=' "$root/scripts/lib/forced_args.sh") == 1 &&
    $(tr ',' '\n' <<<"$forced" | sort) == "$(tr ' ' '\n' <<<"$jvm" | sort)" &&
    $(grep -c . <<<"$excluded") == 2 && $(sort -u <<<"$excluded" | grep -c .) == 1 &&
    $(grep -cE '^ *<excludedEnvironmentVariables' "$root/java/parent/pom.xml") == 2 &&
    $(sort -u <<<"$excluded" | tr ',' '\n' | sort) == "$(tr ' ' '\n' <<<"$jvm" | sort)" &&
    $(sort <<<"$unset_names") == "$(tr ' ' '\n' <<<"$jvm JDK_ALTERNATE_VM" | sort)" ]]
}
case_status_override_copies() { # the status override of strictly_clean is held verbatim by the status reads that copy it
  local override spec
  # shellcheck disable=SC2016 # sed's own \$ anchors and \( groups
  override=$(sed -n '/^strictly_clean() {/,/^}/p' "$root/scripts/gate.sh" | sed -n '/^ *status=\$(git /{s/^ *status=\$(git \(.*\) \\$/\1/p;q;}')
  [[ $override == --no-replace-objects* ]] || return 1 # the extraction found the first status call's overrides
  # Each copy is anchored to the status read itself: a comment or prose naming the flags proves nothing.
  # shellcheck disable=SC2016 # the anchors are literal text
  for spec in scripts/tag.sh:'STATUS=$(git ' scripts/branch.sh:'STATUS=$(git ' scripts/release.sh:'st=$(git ' scripts/hooks/pre-push.sh:'tree_status=$(git '; do
    grep -qF -e "${spec#*:}$override " "$root/${spec%%:*}" || return 1
  done
}
case_gate_environment() { # variables that can skip or deselect tests
  fresh
  norecord "MAVEN_ARGS is set (it can skip tests)" MAVEN_ARGS=-q || return 1
  : >"$HOOK_LOG"
  norecord "MAVEN_BASEDIR is set (it moves .mvn/ and the gate configurations, which can skip tests)" MAVEN_BASEDIR=/x || return 1
  : >"$HOOK_LOG"
  norecord "MAVEN_DEBUG_OPTS is set (the launcher hands it to java, which can skip tests)" MAVEN_DEBUG_OPTS=-version || return 1
  : >"$HOOK_LOG"
  norecord "JDK_ALTERNATE_VM is set (java loads another JVM from it, which can skip tests)" JDK_ALTERNATE_VM=/x || return 1
  : >"$HOOK_LOG"
  norecord "MAVEN_OPTS holds -XXaltjvm (it can skip tests)" MAVEN_OPTS=-XXaltjvm=/x || return 1
  : >"$HOOK_LOG"
  local var
  for var in MAVEN_OPTS JAVA_TOOL_OPTIONS JDK_JAVA_OPTIONS _JAVA_OPTIONS OPENJ9_JAVA_OPTIONS IBM_JAVA_OPTIONS; do
    norecord "$var holds -D (it can skip tests)" "$var=-Dx=y" || return 1
    : >"$HOOK_LOG"
  done
  local spec
  for spec in 'MAVEN_OPTS=@file|MAVEN_OPTS holds @argfile' \
    'JDK_JAVA_OPTIONS="@file"|JDK_JAVA_OPTIONS holds @argfile' \
    'JDK_JAVA_OPTIONS=--list-modules|JDK_JAVA_OPTIONS holds --list-modules' \
    'JAVA_TOOL_OPTIONS=-XX:VMOptionsFile=x|JAVA_TOOL_OPTIONS holds -XX:VMOptionsFile' \
    '_JAVA_OPTIONS=-XX:Flags=x|_JAVA_OPTIONS holds -XX:Flags' \
    'MAVEN_OPTS=-version|MAVEN_OPTS holds -version' \
    'MAVEN_OPTS=-Xmx1g --dry-run|MAVEN_OPTS holds --dry-run' \
    'MAVEN_OPTS=-Xshare:dump|MAVEN_OPTS holds -Xshare:dump' \
    'MAVEN_OPTS=-XX:AOTMode=create|MAVEN_OPTS holds -XX:AOTMode=create' \
    'MAVEN_OPTS=--module=x/y|MAVEN_OPTS holds --module' \
    'MAVEN_OPTS=-?|MAVEN_OPTS holds -?' \
    'MAVEN_OPTS=-fullversion|MAVEN_OPTS holds -fullversion' \
    'MAVEN_OPTS=--full-version|MAVEN_OPTS holds --full-version' \
    'MAVEN_OPTS=-Xinternalversion|MAVEN_OPTS holds -Xinternalversion' \
    'MAVEN_OPTS=-XX:+PrintFlagsInitial|MAVEN_OPTS holds -XX:+PrintFlagsInitial' \
    'JAVA_TOOL_OPTIONS=-XX:+PrintSharedArchiveAndExit|JAVA_TOOL_OPTIONS holds -XX:+PrintSharedArchiveAndExit' \
    'MAVEN_OPTS=-Xoptionsfile=x|MAVEN_OPTS holds -Xoptionsfile' \
    'JAVA_TOOL_OPTIONS=-"D"x=y|JAVA_TOOL_OPTIONS holds -D' \
    'JAVA_TOOL_OPTIONS=-XX:AOTMode="create"|JAVA_TOOL_OPTIONS holds -XX:AOTMode=create' \
    "JDK_JAVA_OPTIONS='-version'|JDK_JAVA_OPTIONS holds -version" \
    "MAVEN_OPTS=$(printf -- '-Xmx1g\t-version')|MAVEN_OPTS holds -version" \
    'MAVEN_OPTS=--version|MAVEN_OPTS holds --version' \
    'MAVEN_OPTS=-help|MAVEN_OPTS holds -help' \
    'MAVEN_OPTS=--help|MAVEN_OPTS holds --help' \
    'MAVEN_OPTS=-h|MAVEN_OPTS holds -h' \
    'MAVEN_OPTS=-X|MAVEN_OPTS holds -X' \
    'MAVEN_OPTS=--help-extra|MAVEN_OPTS holds --help-extra' \
    'MAVEN_OPTS=-d|MAVEN_OPTS holds -d' \
    'MAVEN_OPTS=--describe-module|MAVEN_OPTS holds --describe-module' \
    'MAVEN_OPTS=--validate-modules|MAVEN_OPTS holds --validate-modules' \
    'MAVEN_OPTS=-jar|MAVEN_OPTS holds -jar' \
    'MAVEN_OPTS=-m|MAVEN_OPTS holds -m' \
    'MAVEN_OPTS=--module|MAVEN_OPTS holds --module' \
    'MAVEN_OPTS=-XX:+JVMCIPrintProperties|MAVEN_OPTS holds -XX:+JVMCIPrintProperties' \
    'MAVEN_OPTS=-XX:+ReplayCompiles|MAVEN_OPTS holds -XX:+ReplayCompiles' \
    'MAVEN_OPTS=-javaagent:/x.jar|MAVEN_OPTS holds -javaagent' \
    'JDK_JAVA_OPTIONS=-agentpath:/x.so|JDK_JAVA_OPTIONS holds -agentpath' \
    'MAVEN_OPTS=-agentlib:jdwp=transport=dt_socket|MAVEN_OPTS holds -agentlib' \
    'JAVA_TOOL_OPTIONS=-Xrunjdwp:transport=dt_socket|JAVA_TOOL_OPTIONS holds -Xrun' \
    'MAVEN_OPTS=-Xlog:help|MAVEN_OPTS holds -Xlog:help' \
    'MAVEN_OPTS=-XX:StartFlightRecording:help|MAVEN_OPTS holds -XX:StartFlightRecording:help' \
    'JAVA_TOOL_OPTIONS=-Xmx1g -XX:StartFlightRecording=help|JAVA_TOOL_OPTIONS holds -XX:StartFlightRecording=help' \
    'MAVEN_OPTS=-Dfoo=help|MAVEN_OPTS holds -D'; do
    norecord "${spec#*|} (it can skip tests)" "${spec%%|*}" || return 1
    : >"$HOOK_LOG"
  done
  norecord "MAVEN_OPTS holds -version (it can skip tests)" LC_ALL=C.UTF-8 $'MAVEN_OPTS=\xe9 -version' || return 1 # invalid byte, UTF-8 locale
  : >"$HOOK_LOG"
  norecord "PYTEST_ADDOPTS is set (it can deselect tests)" "PYTEST_ADDOPTS=-k x" || return 1
  : >"$HOOK_LOG"
  norecord "PYTEST_PLUGINS is set (it can deselect tests)" PYTEST_PLUGINS=x || return 1
  : >"$HOOK_LOG"
  norecord "COVERAGE_RCFILE is set (it can skew coverage)" COVERAGE_RCFILE=x || return 1
  : >"$HOOK_LOG"
  norecord "COVERAGE_FORCE_CONFIG is set (it can skew coverage)" COVERAGE_FORCE_CONFIG=x || return 1
  : >"$HOOK_LOG"
  norecord "PYTHONOPTIMIZE is set (it can strip asserts)" PYTHONOPTIMIZE=1 || return 1
  : >"$HOOK_LOG"
  norecord "BASH_ENV is set (bash sources it in every recipe, where a function it defines can replace a command the tests run)" BASH_ENV=/dev/null || return 1
  : >"$HOOK_LOG"
  norecord "JAVA_TOOL_OPTIONS holds -D (it can skip tests)" 'JAVA_TOOL_OPTIONS=-Xmx1g "-Dx=a b"' || return 1
  : >"$HOOK_LOG"
  gate MAVEN_OPTS='-Xmx1g -XX:-DisableExplicitGC' # no option starts with -D: recorded
  [[ $rc == 0 && $out == "make gate: recorded"* ]] || return 1
  rm -f "$(rec)"
  : >"$HOOK_LOG"
  gate MAVEN_OPTS='-Xmx1g -Xss1m -Xshare:auto -XX:AOTMode=auto --module-path=x -showversion -da -XX:-DisableExplicitGC -XX:+PrintFlagsFinal -XshowSettings:all -Xlog:gc -verbose:gc --add-opens=java.base/java.lang=ALL-UNNAMED -ea' # none ends java, reads a file or loads code
  [[ $rc == 0 && $out == "make gate: recorded"* ]] || return 1
  rm -f "$(rec)"
  : >"$HOOK_LOG"
  # A plain mvn runs a mavenrc file unless MAVEN_SKIP_RC is non-empty. A machine-wide
  # one cannot be moved, so it is named first in the reason, as the gate does.
  local f lead="" ok=0
  for f in /usr/local/etc/mavenrc /etc/mavenrc; do
    [[ ! -e $f ]] || lead="$lead$f exists, and a plain mvn runs it (it can skip tests); "
  done
  echo 'MAVEN_OPTS=-DskipTests' >"$HOME/.mavenrc"
  norecord "$lead$HOME/.mavenrc exists, and a plain mvn runs it (it can skip tests)" MAVEN_SKIP_RC= || ok=1
  : >"$HOOK_LOG"
  gate MAVEN_SKIP_RC=1 # the launcher skips every rc file: recorded
  [[ $rc == 0 && $out == "make gate: recorded"* ]] || ok=1
  rm -f "$HOME/.mavenrc" "$(rec)"
  [[ $ok == 0 ]] || return 1
  : >"$HOOK_LOG"
  settings_xml props
  norecord "${lead}$HOME/.m2/settings.xml sets profile properties (they can skip tests)" MAVEN_SKIP_RC= || ok=1
  rm -f "$HOME/.m2/settings.xml"
  [[ $ok == 0 ]] || return 1
  : >"$HOOK_LOG"
  settings_xml benign # a mirror, and properties only in a comment: recorded
  gate
  [[ $rc == 0 && $out == "make gate: recorded"* ]] || ok=1
  rm -f "$HOME/.m2/settings.xml"
  [[ $ok == 0 ]] || return 1
  : >"$HOOK_LOG"
  mkdir -p "$HOME/.m2"
  : >"$HOME/.m2/extensions.xml" # any content, and MAVEN_SKIP_RC does not stop Maven loading it
  norecord "${lead}$HOME/.m2/extensions.xml exists, and Maven loads its core extensions (they can skip tests)" MAVEN_SKIP_RC= || ok=1
  : >"$HOOK_LOG"
  norecord "$HOME/.m2/extensions.xml exists, and Maven loads its core extensions (they can skip tests)" MAVEN_SKIP_RC=1 || ok=1
  rm -f "$HOME/.m2/extensions.xml"
  [[ $ok == 0 ]]
}
case_gate_no_reflog() {
  fresh
  rm "$clone/.git/logs/HEAD"
  norecord "no HEAD reflog (core.logAllRefUpdates), so a HEAD move could not be detected"
}
case_gate_nested() { # a project below the top level does not speak for it
  fresh
  mkdir "$clone/sub"
  cp "$clone/Makefile" "$clone/sub/"
  g add sub
  g commit -q --no-verify -m sub
  gate PROJECT_ROOT="$clone/sub"
  [[ $rc == 0 && $out == "NOTE: make gate passed but did not record HEAD: the project is not the git top level, whose gate pre-push runs." &&
    ! -e $(rec) ]] && logged "$both"
}
case_gate_tree_changed() {
  fresh
  norecord "the tree changed during the run" DURING='echo dirt >untracked'
}
case_gate_head_moved() { # and came back to the same SHA; and stayed moved
  fresh
  local before
  before=$(g rev-parse HEAD)
  norecord "HEAD moved during the run" DURING='git commit -q --no-verify --allow-empty -m tmp && git reset -q --hard HEAD~1' || return 1
  [[ $(g rev-parse HEAD) == "$before" ]] || return 1
  : >"$HOOK_LOG"
  # touch -r gives HEAD and its reflog the marker's mtime, which find -newer
  # does not count, as find does not count a touch within the marker's
  # timestamp tick (#290): only the reflog's size sees the move, on every
  # userland.
  # shellcheck disable=SC2016 # DURING is evaluated by the stage's recipe
  norecord "HEAD moved during the run" DURING='git commit -q --no-verify --allow-empty -m tmp && git reset -q --hard HEAD~1 && set -- .git/devkit-verified-head.* && [ $# = 1 ] && touch -r "$1" .git/HEAD .git/logs/HEAD' || return 1
  [[ $(g rev-parse HEAD) == "$before" ]] || return 1
  : >"$HOOK_LOG"
  norecord "HEAD moved during the run" DURING='git commit -q --no-verify --allow-empty -m tmp'
}
case_gate_reflog_not_file() { # an empty reflog replaced by a directory, whose wc prints 0 too
  fresh
  : >"$clone/.git/logs/HEAD"
  # shellcheck disable=SC2016 # DURING is evaluated by the stage's recipe
  norecord "HEAD moved during the run" DURING='set -- .git/devkit-verified-head.* && [ $# = 1 ] && rm .git/logs/HEAD && mkdir .git/logs/HEAD && touch -r "$1" .git/logs/HEAD'
}
case_gate_reflog_fifo() { # a FIFO in its place at the end is not opened (it would block wc)
  fresh
  local opened=$work/fifo-opened status=0
  rm -f "$opened"
  # The writer blocks until something opens the FIFO for reading, then leaves
  # OPENED behind; its output goes nowhere, so run's capture does not wait on it.
  # shellcheck disable=SC2016 # DURING is evaluated by the stage's recipe
  norecord "HEAD moved during the run" OPENED="$opened" DURING='set -- .git/devkit-verified-head.* && [ $# = 1 ] && rm .git/logs/HEAD && mkfifo .git/logs/HEAD && touch -r "$1" .git/logs/HEAD && { { trap - INT QUIT; printf x >.git/logs/HEAD && : >"$OPENED"; } </dev/null >/dev/null 2>&1 & }' || status=1
  [[ ! -e $opened ]] || status=1 # nothing opened the FIFO
  # Opened read-write, a FIFO does not block (Linux, macOS): it releases the writer.
  exec 3<>"$clone/.git/logs/HEAD" && exec 3<&- || status=1
  return "$status"
}
case_gate_unreadable_reflog() { # at the start and at the end, without a word on stderr
  fresh
  chmod 000 "$clone/.git/logs/HEAD"
  norecord "the HEAD reflog could not be read" && [[ -z $err ]]
  local rc_=$? # the chmod must not hide the verdict
  chmod 600 "$clone/.git/logs/HEAD"
  ((rc_ == 0)) || return 1
  fresh
  # chmod changes no mtime, so only the size read sees it.
  norecord "HEAD moved during the run" DURING='chmod 000 .git/logs/HEAD' && [[ -z $err ]]
  rc_=$?
  chmod 600 "$clone/.git/logs/HEAD"
  return $rc_
}
case_gate_outer_flags() { # an outer make -i, or a MAKEFILES .IGNORE:, must not reach the stages
  fresh
  run env FAIL=test make -i -s -f Makefile -f "$root/make/common.mk" gate
  [[ $out == *"INTENDED test FAILURE"* && ! -e $(rec) ]] || return 1
  echo .IGNORE: >"$work/ignore.mk"
  gate FAIL=test MAKEFILES="$work/ignore.mk"
  [[ $rc != 0 && ! -e $(rec) ]] || return 1
  gate FAIL=test GNUMAKEFLAGS=-i # read by GNU make 4
  [[ $rc != 0 && ! -e $(rec) ]]
}
case_gate_record_directory() {
  fresh
  mkdir "$(rec)"
  gate
  [[ $rc == 0 && $err == "WARNING: make gate passed but could not record HEAD in .git/devkit-verified-head." ]] &&
    prints_nothing ls -A "$(rec)" && ! compgen -G "$clone/.git/devkit-verified-head.*" >/dev/null
}
case_gate_reftable() {
  if ! git init -q --ref-format=reftable "$work/probe" 2>/dev/null; then
    echo "NOTE the reftable case is skipped: this git cannot make a reftable repository" >&2
    return 0
  fi
  fresh
  rm -rf "$clone"
  git clone -q --ref-format=reftable "$work/case/origin.git" "$clone"
  ln -s "$work/cache/$pin" "$clone/.devkit"
  gate
  [[ $rc == 0 && $out == "NOTE: make gate passed but did not record HEAD: the reftable ref backend"* && ! -e $(rec) ]]
}
case_gate_worktree() { # a linked worktree's record is its own
  fresh
  install
  g commit -q --no-verify --allow-empty -m two
  g worktree add -q --detach "$work/case/wt" >/dev/null 2>&1 # its post-checkout notice
  git -C "$work/case/wt" commit -q --no-verify --allow-empty -m three
  g reset -q --hard "$(git -C "$work/case/wt" rev-parse HEAD)"
  gate PROJECT_ROOT="$work/case/wt"
  [[ $rc == 0 && $out == "make gate: recorded"* && -f $clone/.git/worktrees/wt/devkit-verified-head && ! -e $(rec) ]] || return 1
  : >"$HOOK_LOG"
  say git push -q origin main
  [[ $rc == 0 && $out != *skipping* ]] && logged "$both"
}

# blame.ignoreRevsFile configuration and advisory status.
case_blame_absent() {
  fresh
  install
  [[ $rc == 0 && -z $err && $out != *blame.ignoreRevsFile* ]] || return 1
  local cfg_rc=0
  g config --local --get-all blame.ignoreRevsFile >/dev/null 2>&1 || cfg_rc=$?
  [[ $cfg_rc -eq 1 ]] || return 1
  status
  quiet
}
case_blame_regular() {
  fresh
  echo "line one" >"$clone/blamed"
  g add blamed
  g commit -q -m "initial blamed"
  local first_sha reformat_sha
  first_sha=$(g rev-parse HEAD)
  echo "line one reformatted" >"$clone/blamed"
  g commit -qa -m "reformat blamed"
  reformat_sha=$(g rev-parse HEAD)
  printf '%s\n' "$reformat_sha" >"$clone/.git-blame-ignore-revs"
  g add .git-blame-ignore-revs
  g commit -q -m "add blame ignore revs"
  install
  [[ $rc == 0 && -z $err && $out == *"Configured blame.ignoreRevsFile = .git-blame-ignore-revs."* ]] || return 1
  [[ $(g config --local --get-all blame.ignoreRevsFile) == .git-blame-ignore-revs ]] || return 1
  [[ $(g blame --porcelain blamed | sed -n '1s/ .*//p') == "$first_sha" ]] || return 1
  install
  [[ $rc == 0 && -z $err && $out == *"blame.ignoreRevsFile already configured."* ]] || return 1
  [[ $(g config --local --get-all blame.ignoreRevsFile | wc -l) -eq 1 ]] || return 1
  status
  quiet
}
case_blame_non_regular() {
  local kind
  for kind in valid-link dangling-link dir; do
    fresh
    install
    case $kind in
      valid-link)
        printf '%s\n' "$(g rev-parse HEAD)" >"$work/case/target"
        ln -s "$work/case/target" "$clone/.git-blame-ignore-revs"
        ;;
      dangling-link)
        ln -s "$work/case/nowhere" "$clone/.git-blame-ignore-revs"
        ;;
      dir)
        mkdir "$clone/.git-blame-ignore-revs"
        ;;
    esac
    install
    [[ $rc == 0 && -z $err &&
      $out == *"WARNING: .git-blame-ignore-revs is not a regular file; leaving blame.ignoreRevsFile alone."* ]] || return 1
    { g config --local --get-all blame.ignoreRevsFile >/dev/null 2>&1; [[ $? == 1 ]]; } || return 1
    status
    quiet || return 1
  done
}
case_blame_local_overrides() {
  local mode expected_msg
  for mode in custom multi empty multi-ours reset-ours; do
    fresh
    install
    printf '%s\n' "$(g rev-parse HEAD)" >"$clone/.git-blame-ignore-revs"
    case $mode in
      custom)
        g config --local blame.ignoreRevsFile .my-revs
        expected_msg="WARNING: blame.ignoreRevsFile is already set in this clone's git config; leaving it alone."
        ;;
      multi)
        g config --local --add blame.ignoreRevsFile .my-revs
        g config --local --add blame.ignoreRevsFile .other-revs
        expected_msg="WARNING: blame.ignoreRevsFile is already set in this clone's git config; leaving it alone."
        ;;
      empty)
        g config --local blame.ignoreRevsFile ""
        expected_msg="WARNING: blame.ignoreRevsFile is already set in this clone's git config; leaving it alone."
        ;;
      multi-ours)
        g config --local --add blame.ignoreRevsFile .my-revs
        g config --local --add blame.ignoreRevsFile .git-blame-ignore-revs
        expected_msg="blame.ignoreRevsFile already configured."
        ;;
      reset-ours)
        g config --local --add blame.ignoreRevsFile .git-blame-ignore-revs
        g config --local --add blame.ignoreRevsFile ""
        expected_msg="WARNING: blame.ignoreRevsFile is already set in this clone's git config; leaving it alone."
        ;;
    esac
    local before
    before=$(g config --local --get-all blame.ignoreRevsFile; printf .)
    install
    [[ $rc == 0 && -z $err && $out == *"$expected_msg"* ]] || return 1
    [[ $mode != multi-ours || $out != *"WARNING:"* ]] || return 1
    g config --local --get-all blame.ignoreRevsFile >/dev/null 2>&1 || return 1
    [[ $(g config --local --get-all blame.ignoreRevsFile; printf .) == "$before" ]] || return 1
    status
    quiet || return 1
  done
}
case_blame_global() {
  local global_cfg=$work/case/global-gitconfig
  # 1. Global custom path, local unset: status emits NOTE, install sets local and leaves global untouched.
  fresh
  install
  printf '%s\n' "$(g rev-parse HEAD)" >"$clone/.git-blame-ignore-revs"
  git config --file "$global_cfg" blame.ignoreRevsFile /other/revs
  run env GIT_CONFIG_GLOBAL="$global_cfg" PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" status
  [[ $rc == 0 && -z $err &&
    $out == "NOTE: .git-blame-ignore-revs exists, but blame.ignoreRevsFile is not configured in this clone; run 'make hooks' so git blame ignores its commits." ]] || return 1
  run env GIT_CONFIG_GLOBAL="$global_cfg" PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" install
  [[ $rc == 0 && -z $err && $out == *"Configured blame.ignoreRevsFile = .git-blame-ignore-revs."* ]] || return 1
  [[ $(g config --local --get-all blame.ignoreRevsFile) == .git-blame-ignore-revs ]] || return 1
  [[ $(git config --file "$global_cfg" --get-all blame.ignoreRevsFile) == /other/revs ]] || return 1

  # 2. Global sets .git-blame-ignore-revs, local unset: status silent, install still sets local.
  fresh
  install
  printf '%s\n' "$(g rev-parse HEAD)" >"$clone/.git-blame-ignore-revs"
  git config --file "$global_cfg" blame.ignoreRevsFile .git-blame-ignore-revs
  run env GIT_CONFIG_GLOBAL="$global_cfg" PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" status
  quiet || return 1
  run env GIT_CONFIG_GLOBAL="$global_cfg" PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" install
  [[ $rc == 0 && -z $err && $out == *"Configured blame.ignoreRevsFile = .git-blame-ignore-revs."* ]] || return 1
  [[ $(g config --local --get-all blame.ignoreRevsFile) == .git-blame-ignore-revs ]] || return 1

  # 3. Global sets .git-blame-ignore-revs, local sets "" opt-out: install warns, status silent.
  fresh
  install
  printf '%s\n' "$(g rev-parse HEAD)" >"$clone/.git-blame-ignore-revs"
  git config --file "$global_cfg" blame.ignoreRevsFile .git-blame-ignore-revs
  g config --local blame.ignoreRevsFile ""
  run env GIT_CONFIG_GLOBAL="$global_cfg" PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" status
  quiet || return 1
  run env GIT_CONFIG_GLOBAL="$global_cfg" PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" install
  [[ $rc == 0 && -z $err &&
    $out == *"WARNING: blame.ignoreRevsFile is already set in this clone's git config; leaving it alone."* ]] || return 1
  g config --local --get-all blame.ignoreRevsFile >/dev/null 2>&1 &&
    [[ $(g config --local --get-all blame.ignoreRevsFile; printf .) == $'\n.' ]]
}
case_blame_command_scope() {
  fresh
  install
  printf '%s\n' "$(g rev-parse HEAD)" >"$clone/.git-blame-ignore-revs"
  run env GIT_CONFIG_PARAMETERS="'blame.ignoreRevsFile=.git-blame-ignore-revs'" \
    PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" status
  [[ $rc == 0 && -z $err &&
    $out == "NOTE: .git-blame-ignore-revs exists, but blame.ignoreRevsFile is not configured in this clone; run 'make hooks' so git blame ignores its commits." ]] || return 1
  run env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=blame.ignoreRevsFile GIT_CONFIG_VALUE_0=.git-blame-ignore-revs \
    PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" status
  [[ $rc == 0 && -z $err &&
    $out == "NOTE: .git-blame-ignore-revs exists, but blame.ignoreRevsFile is not configured in this clone; run 'make hooks' so git blame ignores its commits." ]] || return 1
  run env GIT_CONFIG_PARAMETERS="'blame.ignoreRevsFile=.git-blame-ignore-revs'" \
    GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=blame.ignoreRevsFile GIT_CONFIG_VALUE_0=.git-blame-ignore-revs \
    PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" install
  [[ $rc == 0 && -z $err && $out == *"Configured blame.ignoreRevsFile = .git-blame-ignore-revs."* ]] || return 1
  [[ $(g config --local --get-all blame.ignoreRevsFile) == .git-blame-ignore-revs ]] || return 1

  # GIT_CONFIG_PARAMETERS cannot steer extensions.worktreeConfig in either direction.
  fresh
  printf '%s\n' "$(g rev-parse HEAD)" >"$clone/.git-blame-ignore-revs"
  g add .git-blame-ignore-revs
  g commit -q -m "add ignore file"
  g worktree add -q "$work/case/wt"
  run env GIT_CONFIG_PARAMETERS="'extensions.worktreeConfig=true'" \
    PROJECT_ROOT="$work/case/wt" "$root/scripts/hooks.sh" install
  [[ $rc == 0 && -z $err && $out == *"Configured blame.ignoreRevsFile = .git-blame-ignore-revs."* ]] || return 1
  [[ $(g config --local --get-all blame.ignoreRevsFile) == .git-blame-ignore-revs ]] || return 1
  [[ ! -e $clone/.git/worktrees/wt/config.worktree ]] || return 1

  fresh
  g config core.repositoryformatversion 1
  g config extensions.worktreeConfig true
  g worktree add -q -b wt "$work/case/wt"
  printf '%s\n' "$(g rev-parse HEAD)" >"$work/case/wt/.git-blame-ignore-revs"
  run env GIT_CONFIG_PARAMETERS="'extensions.worktreeConfig=false'" \
    PROJECT_ROOT="$work/case/wt" "$root/scripts/hooks.sh" install
  [[ $rc == 0 && -z $err && $out == *"Configured blame.ignoreRevsFile = .git-blame-ignore-revs."* ]] || return 1
  [[ $(git -C "$work/case/wt" config --worktree --get-all blame.ignoreRevsFile) == .git-blame-ignore-revs ]] || return 1
  { g config --local --get-all blame.ignoreRevsFile >/dev/null 2>&1; [[ $? == 1 ]]; } || return 1

  # Exported GIT_CONFIG=/dev/null does not hide a pre-existing clone-local override.
  local val
  for val in .my-revs ""; do
    fresh
    install
    printf '%s\n' "$(g rev-parse HEAD)" >"$clone/.git-blame-ignore-revs"
    g config --local blame.ignoreRevsFile "$val"
    local before
    before=$(g config --local --get-all blame.ignoreRevsFile; printf .)
    run env GIT_CONFIG=/dev/null PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" status
    quiet || return 1
    run env GIT_CONFIG=/dev/null PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" install
    [[ $rc == 0 && -z $err &&
      $out == *"WARNING: blame.ignoreRevsFile is already set in this clone's git config; leaving it alone."* ]] || return 1
    g config --local --get-all blame.ignoreRevsFile >/dev/null 2>&1 || return 1
    [[ $(g config --local --get-all blame.ignoreRevsFile; printf .) == "$before" ]] || return 1
  done
}
case_blame_refusal_guards() {
  fresh
  printf '%s\n' "$(g rev-parse HEAD)" >"$clone/.git-blame-ignore-revs"
  g config core.hooksPath "$work/case/shared"
  install
  [[ $rc == 1 && -z $out && $err == *"git config core.hooksPath"* ]] || return 1
  { g config --local --get-all blame.ignoreRevsFile >/dev/null 2>&1; [[ $? == 1 ]]; } || return 1
  status
  [[ $rc == 0 && -z $err &&
    $out == "NOTE: core.hooksPath sends this clone's hooks to $work/case/shared, outside its git directory, so devkit's git hooks are not installed; 'make hooks' says what to do." &&
    $out != *blame.ignoreRevsFile* ]] || return 1

  fresh
  printf '%s\n' "$(g rev-parse HEAD)" >"$clone/.git-blame-ignore-revs"
  mkdir "$clone/sub"
  printf '%s\n' "$(g rev-parse HEAD)" >"$clone/sub/.git-blame-ignore-revs"
  run env PROJECT_ROOT="$clone/sub" "$root/scripts/hooks.sh" install
  [[ $rc == 1 && -z $out && $err == "ERROR: make hooks needs the project at the git top level ($clone); hooks there would do nothing." ]] || return 1
  { g config --local --get-all blame.ignoreRevsFile >/dev/null 2>&1; [[ $? == 1 ]]; } || return 1
  run env PROJECT_ROOT="$clone/sub" "$root/scripts/hooks.sh" status
  [[ $rc == 0 && -z $err &&
    $out == "NOTE: this project is below the git top level ($clone), where devkit's git hooks would do nothing, so they are not installed." &&
    $out != *blame.ignoreRevsFile* ]]
}
case_blame_worktrees() {
  # Default (no extensions.worktreeConfig): install from linked worktree writes shared .git/config.
  fresh
  printf '%s\n' "$(g rev-parse HEAD)" >"$clone/.git-blame-ignore-revs"
  g add .git-blame-ignore-revs
  g commit -q -m "add ignore file"
  g worktree add -q "$work/case/wt"
  run env PROJECT_ROOT="$work/case/wt" "$root/scripts/hooks.sh" install
  [[ $rc == 0 && -z $err && $out == *"Configured blame.ignoreRevsFile = .git-blame-ignore-revs."* ]] || return 1
  [[ $(g config --local --get-all blame.ignoreRevsFile) == .git-blame-ignore-revs ]] || return 1
  [[ ! -e $clone/.git/worktrees/wt/config.worktree ]] || return 1

  # With extensions.worktreeConfig=true: writes worktree config only; sibling worktree without file keeps working.
  fresh
  g config core.repositoryformatversion 1
  g config extensions.worktreeConfig true
  g worktree add -q -b wt "$work/case/wt"
  printf '%s\n' "$(g rev-parse HEAD)" >"$work/case/wt/.git-blame-ignore-revs"
  run env PROJECT_ROOT="$work/case/wt" "$root/scripts/hooks.sh" install
  [[ $rc == 0 && -z $err && $out == *"Configured blame.ignoreRevsFile = .git-blame-ignore-revs."* ]] || return 1
  [[ $(git -C "$work/case/wt" config --worktree --get-all blame.ignoreRevsFile) == .git-blame-ignore-revs ]] || return 1
  { g config --local --get-all blame.ignoreRevsFile >/dev/null 2>&1; [[ $? == 1 ]]; } || return 1
  run g blame file
  [[ $rc == 0 && -z $err ]] || return 1

  # When local already has .git-blame-ignore-revs and worktree is unset: already configured without duplicating.
  git -C "$work/case/wt" config --worktree --unset-all blame.ignoreRevsFile
  g config --local blame.ignoreRevsFile .git-blame-ignore-revs
  run env PROJECT_ROOT="$work/case/wt" "$root/scripts/hooks.sh" install
  [[ $rc == 0 && -z $err && $out == *"blame.ignoreRevsFile already configured."* ]] || return 1
  { git -C "$work/case/wt" config --worktree --get-all blame.ignoreRevsFile >/dev/null 2>&1; [[ $? == 1 ]]; } || return 1
  [[ $(git -C "$work/case/wt" config --get-all blame.ignoreRevsFile) == .git-blame-ignore-revs ]]
}
case_blame_config_error() {
  # Direct blame_ignore_state read error (exit > 1 from git config) fails install closed and keeps status quiet.
  fresh
  install
  printf '%s\n' "$(g rev-parse HEAD)" >"$clone/.git-blame-ignore-revs"
  local shim=$work/case/shim
  mkdir -p "$shim"
  # shellcheck disable=SC2016 # expanded when the shim runs, not here
  printf '#!/bin/bash\nif [[ $1 == config && " $* " == *" blame.ignoreRevsFile"* ]]; then exit 128; fi\nexec %q "$@"\n' \
    "$(command -v git)" >"$shim/git"
  chmod +x "$shim/git"
  run env PATH="$shim:$PATH" PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" install
  [[ $rc == 1 && $err == *"ERROR: cannot read blame.ignoreRevsFile from git config."* ]] || return 1
  run env PATH="$shim:$PATH" PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" status
  quiet || return 1

  # extensions.worktreeConfig read error (exit > 1 from git config) fails install closed.
  fresh
  install
  printf '%s\n' "$(g rev-parse HEAD)" >"$clone/.git-blame-ignore-revs"
  shim=$work/case/shim
  mkdir -p "$shim"
  # shellcheck disable=SC2016 # expanded when the shim runs, not here
  printf '#!/bin/bash\nif [[ $1 == config && " $* " == *" --local --get --bool extensions.worktreeConfig"* ]]; then exit 128; fi\nexec %q "$@"\n' \
    "$(command -v git)" >"$shim/git"
  chmod +x "$shim/git"
  run env PATH="$shim:$PATH" PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" install
  [[ $rc == 1 && $err == *"ERROR: cannot read extensions.worktreeConfig from git config."* ]] || return 1

  # blame.ignoreRevsFile write error fails install closed.
  fresh
  install
  printf '%s\n' "$(g rev-parse HEAD)" >"$clone/.git-blame-ignore-revs"
  shim=$work/case/shim
  mkdir -p "$shim"
  # shellcheck disable=SC2016 # expanded when the shim runs, not here
  printf '#!/bin/bash\nif [[ $1 == config && " $* " == *" --local blame.ignoreRevsFile .git-blame-ignore-revs"* ]]; then exit 4; fi\nexec %q "$@"\n' \
    "$(command -v git)" >"$shim/git"
  chmod +x "$shim/git"
  run env PATH="$shim:$PATH" PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" install
  [[ $rc == 1 && $err == *"ERROR: cannot set blame.ignoreRevsFile in this clone's git config."* ]]
}
case_blame_status_note() {
  fresh
  install
  printf '%s\n' "$(g rev-parse HEAD)" >"$clone/.git-blame-ignore-revs"
  status
  [[ $rc == 0 && -z $err &&
    $out == "NOTE: .git-blame-ignore-revs exists, but blame.ignoreRevsFile is not configured in this clone; run 'make hooks' so git blame ignores its commits." &&
    $out != *$'\n'* ]] || return 1
  CI=true status
  quiet || return 1
  install
  [[ $rc == 0 && -z $err ]] || return 1
  status
  quiet
}
case_blame_nocasematch() {
  local global_cfg=$work/case/global-gitconfig
  fresh
  install
  printf '%s\n' "$(g rev-parse HEAD)" >"$clone/.git-blame-ignore-revs"
  git config --file "$global_cfg" blame.ignoreRevsFile .GIT-BLAME-IGNORE-REVS
  run env BASHOPTS=nocasematch GIT_CONFIG_GLOBAL="$global_cfg" PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" status
  [[ $rc == 0 && -z $err &&
    $out == "NOTE: .git-blame-ignore-revs exists, but blame.ignoreRevsFile is not configured in this clone; run 'make hooks' so git blame ignores its commits." ]] || return 1

  fresh
  install
  printf '%s\n' "$(g rev-parse HEAD)" >"$clone/.git-blame-ignore-revs"
  g config --local blame.ignoreRevsFile .GIT-BLAME-IGNORE-REVS
  run env BASHOPTS=nocasematch PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" install
  [[ $rc == 0 && -z $err &&
    $out == *"WARNING: blame.ignoreRevsFile is already set in this clone's git config; leaving it alone."* &&
    $out != *"already configured."* ]] || return 1
  [[ $(g config --local --get-all blame.ignoreRevsFile) == .GIT-BLAME-IGNORE-REVS ]] || return 1
  run env BASHOPTS=nocasematch PROJECT_ROOT="$clone" "$root/scripts/hooks.sh" status
  quiet
}

t "install writes five executable stamped copies" case_install
t "a second install changes nothing and says so" case_idempotent
t "a stale or non-executable copy is refreshed" case_stale_refreshed
t "a foreign hook is kept; the lines install advises run the gates" case_foreign_kept
t "a dangling foreign symlink is never written through" case_dangling_symlink
t "an orphaned side copy is removed once the hook is ours again" case_orphan_removed
t "copies a hook manager moved to .legacy/.old are refreshed in place" case_moved_aside_refreshed
t "a hooks path inside the work tree is refused" case_refuse_work_tree
t "a hooks path outside the git directory is refused" case_refuse_outside
t "a hooks path inside the git directory is accepted" case_accept_git_dir
t "a ~ in core.hooksPath is expanded" case_tilde
t "install and status under a foreign GIT_DIR or GIT_WORK_TREE act on the project's clone" case_foreign_git_dir
t "make hooks and make check-hooks run the script" case_make_targets
t "the rendered hooks are shellcheck-clean" case_shellcheck
t "switching to and merging a branch runs none of its code" case_switch_runs_nothing
t "pre-commit blocks a commit when lint-repo fails" case_pre_commit_blocks
t "pre-commit's gate sees no GIT_INDEX_FILE or GIT_DIR" case_pre_commit_env
t "pre-commit: outer make flags do not reach lint-repo" case_pre_commit_outer_flags
t "--no-verify bypasses pre-commit" case_no_verify
t "pre-push runs lint-repo and test, and blocks on a failure" case_pre_push
t "pre-push warns on a ref that is not HEAD and on a dirty tree" case_pre_push_warns
t "pre-push warns when git status fails" case_pre_push_status_fails
t "pre-push warns on untracked dirt that status.showUntrackedFiles=no hides" case_pre_push_warns_hidden
t "pre-push warns on a dirty submodule that submodule.<name>.ignore=all hides" case_pre_push_warns_submodule
if [[ $(id -u) != 0 ]]; then # root reads a file or directory whatever its mode
  t "pre-push warns when git status cannot read a directory" case_pre_push_warns_unreadable
  t "make gate records nothing when git status cannot read a directory" case_gate_unreadable_dir
  t "pre-push does not skip the gate when git status cannot read a directory" case_pre_push_no_skip_unreadable
  t "make gate records nothing, with nothing on stderr, when the HEAD reflog cannot be read at the start or the end" case_gate_unreadable_reflog
fi
t "pre-push ignores a deletion-only push" case_pre_push_deletion
t "pre-push installed directly exits 0 on zero refs" case_pre_push_no_refs
t "pre-push.devkit with zero refs runs the gate" case_pre_push_side_no_refs
t "pre-push ignores ONLY and says so" case_pre_push_only
t "gate.sh, hooks.sh and the rendered hooks' preamble hold the six -p and BASH_FUNC_ strip lines verbatim, and gate.sh and pre-push the JVM options screen, the settings.xml checks, ignored_mvn, linked_mvn, ignored_pytest, pytest_skips, inert, printable, pathspec_git, strictly_clean, clean_filters, ambient_settings, ambient_makefiles, project_file and the POM profile scan identically, and, as a third copy, mvn_checked.sh's JVM options regexes (exit, file and help) match gate.sh's and its variable lists are gate.sh's, and forced_args.sh's, the parent POM's and get_maven.sh's copies of them match" case_jvm_screen_parity
t "pin-notice.sh and stale-base-notice.sh define inert identically, indentation aside" case_notice_inert_parity
t "make tag, make branch and make release hold strictly_clean's status override verbatim" case_status_override_copies
t "make gate imports no exported shell function and sources no BASH_ENV in its own shell, so none hides an untracked file, and no stage sees an exported one; it records nothing under BASH_ENV, readonly function or not" case_gate_functions
t "an exported declare, read, unset, command, exit and git stop neither make gate from screening nor pre-push and pre-commit from gating" case_exported_builtins
t "an env that ignores -u makes make gate and pre-push refuse, with no record and no stage" case_broken_env
t "make gate, pre-push and make hooks run through bash without -p refuse before anything runs" case_without_p
t "the six strip lines alone, run as a script, restart through bash -p whatever the script path is (one holding =, a slashless name, no exec bit), refuse when the env fallback cannot list the environment or a function stays or the marker is preset beside one, and pass otherwise" case_strip_copy
t "where /proc lists the environment, a value holding a BASH_FUNC_ line makes make gate refuse nothing" case_spoofed_name
t "make gate, make hooks and every rendered hook start with #!/bin/bash -p" case_shebangs
t "pre-push and pre-commit run without an exported function or BASH_ENV in their own shell: before they skip, before their top-level lookup and before their stages; a BASH_ENV function, readonly or not, hides and fails nothing, pre-push warns on BASH_ENV, and an empty BASH_ENV still skips" case_pre_push_functions
t "make hooks renders complete hooks and make check-hooks compares them with an exported sed, and an exported set does not end make hooks" case_hooks_script_functions
t "pre-push warns on variables, BASH_ENV, JVM options, a mavenrc, a settings.xml with properties, ~/.m2/extensions.xml and ignored .mvn/ files that can skip or deselect tests, and still gates" case_pre_push_environment
t "pre-push warns on a settings.xml activeProfile it does not define and on ignored .mvn/ files, not on a directory at ~/.m2/extensions.xml" case_pre_push_home_files
t "pre-push warns on a link at .mvn or at a .mvn/ file Maven reads, not on one under .mvn/wrapper/, and still gates" case_pre_push_linked_mvn
t "pre-push warns on a makefile make reads that is no regular file of the project git tracks, and on a listing that fails, not on the ones make gate records with, and still gates" case_pre_push_makefiles
t "pre-push warns on POM profiles activated by an environment variable or an untracked file, in modules and parents too, a module named with a \\ too, a relativePath with a \\ and a trailing separator too, and still gates" case_pre_push_poms
t "pre-push warns on an ignored settings file .mvn/maven.config names that sets profile properties, not on a mirrors-only one, and still gates" case_pre_push_settings_named
t "pre-push warns on ignored files pytest reads, not on a venv's or a nested repository's, and still gates" case_pre_push_ignored_pytest
t "pre-push shows a C1 byte in an ignored pytest file name or an ignored .mvn/ file name as ?, in C and UTF-8 locales" case_pre_push_inert
t "pre-push shows a C1 byte in a pushed ref name in the not-HEAD warning as ?, in C and UTF-8 locales" case_pre_push_not_head_inert
t "pre-push: outer make flags do not reach the stages" case_pre_push_outer_flags
t "a failing gate part fails the hook, a failing notice never does" case_part_status
t "a copy does nothing outside a devkit project" case_outside_project
t "the pin notice speaks on a mismatch" case_pin_mismatch
t "the pin notice drops control characters and C1 bytes, in C and UTF-8 locales" case_pin_inert
t "the pin notice is silent when matched and on a file checkout" case_pin_silent
t "the pin notice ignores a devkit.toml symlink" case_pin_symlinked_toml
t "stale base: warns when the base tip is missing from HEAD, and names a branch whose name the filter would change \"the checked-out branch\"" case_stale_base
t "stale base: under an exported BASHOPTS=nocasematch, a branch Main behind origin/main gets the rebase advice, not the default branch's" case_stale_base_nocasematch
t "stale base: silent on a current base and a detached HEAD" case_stale_base_silent
t "stale base: silent when the branch lacks only the merge commits of the bases it is stacked on and one that kept the base's own content, whatever log.date says" case_stale_base_same_content
t "stale base: a treeless clone whose origin is gone is as silent, so the notice fetches no tree" case_stale_base_treeless
t "stale base: warns when the base took a change back, merged the branch but kept nothing of it, has two merge bases with it or none, and when git cannot list or read the commits" case_stale_base_new_content
t "stale base: a base name holding a C1 byte is named origin/HEAD in both warnings, a branch name holding one (a branch made only of such bytes too) \"the checked-out branch\" in the stale-base warning, the advice names refs/remotes/origin/HEAD, the comparison and the reflog path keep the raw names, and a base that is a tree prints nothing, in C and UTF-8 locales" case_stale_base_inert
t "stale base: a base name holding é is printed as is (the advice names refs/remotes/origin/tr<name>), one holding ß or Ā (at the edges of 0x80-0x9F) is named origin/HEAD, in C and UTF-8 locales" case_stale_base_kept_names
t "stale base: under a failing filter, a base from origin/HEAD is named origin/HEAD and the origin/main fallback keeps its name, the branch is named \"the checked-out branch\", and the advice names refs/remotes/origin/HEAD and refs/remotes/origin/main" case_stale_base_inert_fails
t "stale base: uses origin/HEAD's target" case_stale_base_origin_head
t "stale base: a local tag named origin/main does not silence it, and the advice names the full ref" case_stale_base_tag_named
t "stale base: a local tag named main leaves the default branch its name" case_stale_base_branch_tag_named
t "stale base: warns when no fetch is recent" case_stale_fetch
t "stale base: a failing find does not make the fetch count as fresh" case_stale_fetch_find_fails
t "stale base: under an exported BASHOPTS=failglob, the fetch-age warning still prints in a clone without linked worktrees" case_stale_fetch_failglob
t "stale base: under an exported SHELLOPTS=noglob, a sibling worktree's fresh FETCH_HEAD still counts, and an aged one gets the warning" case_stale_fetch_noglob
t "stale base: an exported function named set does not run in the notices, so the fetch-age warning still prints" case_stale_fetch_exported_set
t "notice hooks and scripts/hooks.sh leave POSIX mode on the line right after the strip block, and pre-commit and pre-push do not" case_notice_posix_off
t "stale base: under POSIXLY_CORRECT=1 or SHELLOPTS=posix, post-checkout still warns and raises no syntax error" case_stale_base_posix
t "status names missing hooks without failing" case_status_missing
t "status reports stale and non-executable copies" case_status_stale
t "status is silent after install" case_status_silent
t "status does not nag about a foreign hook, but compares its side copy" case_status_foreign
t "status is silent with CI=true" case_status_ci
t "status is silent outside a work tree" case_status_no_work_tree
t "an equal symlink to a tracked file is replaced, never trusted" case_symlink_tracked
t "a symlinked side copy is replaced with a regular file" case_symlink_side
t "an ours-looking symlink to an outside file is replaced" case_symlink_ours_outside
t "a hooks path with .. below the git directory is refused" case_refuse_dotdot
t ".git/hooks symlinked into the work tree or outside is refused" case_hooks_dir_symlink
t "a project below the git top level is refused, and status says so once" case_below_top
t "make hooks from a linked worktree installs into the common hooks dir" case_worktree
t "make -n check names the hooks advisory" case_make_n_check
t "pre-push run with GIT_DIR/GIT_INDEX_FILE set gates without them" case_pre_push_env
t "status names a hooks path outside the git directory once" case_status_outside
t "a side path install did not write is refused" case_side_refused
t "an orphaned side copy goes when a moved-aside copy is ours" case_moved_aside_orphan

t "make gate records a clean passing HEAD, and pre-push then skips its gate" case_gate_records_and_skips
t "pre-push skip stays silent under ONLY" case_gate_skip_ignores_only
t "pre-push still gates after another commit, and on any not strictly clean tree" case_gate_pre_push_reruns
t "make gate: a failing stage fails, records nothing and removes the old record" case_gate_failure
t "make gate refuses ONLY, also on the make command line" case_gate_only
t "make gate records nothing from a tree not strictly clean at the start" case_gate_dirty_start
t "make gate records nothing under MAVEN_ARGS, MAVEN_BASEDIR, PYTEST_ADDOPTS, PYTEST_PLUGINS, COVERAGE_RCFILE, COVERAGE_FORCE_CONFIG, PYTHONOPTIMIZE, BASH_ENV, a JVM option that skips or replaces the tests, a mavenrc, a settings.xml with properties or ~/.m2/extensions.xml" case_gate_environment
t "make gate records nothing for a settings.xml activeProfile it does not define, but does for a directory at ~/.m2/extensions.xml" case_gate_home_files
t "make gate records nothing while git ignores a .mvn/ file Maven reads, but does under .mvn/wrapper/ and for a committed one" case_gate_ignored_mvn
t "make gate records nothing for an ignored .mvn/ file that appeared during the run" case_gate_ignored_mvn_during
t "make gate records nothing with a link at .mvn or at a .mvn/ file Maven reads, wherever it leads, but does with one under .mvn/wrapper/" case_gate_linked_mvn
t "make gate records nothing for a link at .mvn that appeared during the run" case_gate_linked_mvn_during
t "make gate records nothing for a makefile make reads that is ignored (in a submodule or named through a variable too), a link or reached through one, below .git, outside the project or named with a space, or when make cannot list them, as with a makefile that delegates to another make" case_gate_makefiles_refused
t "make gate records with a missing, tracked (in a submodule too) or devkit makefile, one no stage reads or MAKEFILES or MAKEFLAGS would add, around other output and a \$(shell \$(MAKE)), and its listing runs no stage recipe" case_gate_makefiles_recorded
t "make gate records nothing while git ignores a file pytest reads, but does for a venv's conftest.py, a nested repository, a committed file and a project with no tracked root pyproject.toml" case_gate_ignored_pytest
t "make gate counts a conftest.py above a project directory, fails closed on a project directory name with a newline and on a failing listing, and drops __pycache__, a quoted path in a venv and directory-pattern venvs" case_gate_ignored_pytest_screen
t "make gate counts an ignored venv marker beside tracked files and test modules, and a project under BASHOPTS=nocasematch, and drops a skipped directory's or an untracked environment's" case_gate_ignored_pytest_files
t "make gate reads POMs and files the same under GIT_ICASE_PATHSPECS and GIT_LITERAL_PATHSPECS" case_gate_pathspec_switches
t "make gate counts an ignored root conftest.py, a member named build and a test* directory, and ignores GIT_LITERAL_PATHSPECS" case_gate_ignored_pytest_members
t "an inherited GIT_LITERAL_PATHSPECS does not hide a skip-worktree file from make gate or pre-push" case_gate_literal_pathspecs
t "make gate records nothing for an ignored file pytest reads that appeared during the run" case_gate_ignored_pytest_during
t "make gate records nothing while a clean filter applies to a tracked file (also through a C-quoted path or process), but does for an unconfigured driver, an unused one and an unset attribute" case_gate_clean_filter
t "make gate records nothing for a clean filter that applied during the run" case_gate_clean_filter_during
t "make gate names every configured clean driver" case_gate_clean_filter_two
t "pre-push still gates when a clean filter hides an edit from a recorded HEAD" case_pre_push_clean_filter
t "make gate sees an edit under a stat a since-removed clean filter validated" case_gate_stale_stat
t "pre-push still gates in the same case, from a recorded HEAD" case_pre_push_stale_stat
t "make gate records nothing for a clean filter configured in a submodule" case_gate_clean_filter_submodule
t "make gate records nothing for the ident attribute" case_gate_ident
t "make gate names submodule and top-level drivers whose labels collide" case_gate_dedup_collisions
t "make gate records nothing for a gitlink without a .gitmodules entry, and says so" case_gate_gitlink_unlisted
t "make gate sees an edit a replace ref hides, in a submodule too" case_gate_replace_ref
t "make gate sees an edit an fsmonitor hook missed" case_gate_fsmonitor
t "pre-push still gates when an fsmonitor hook hides an edit from a recorded HEAD" case_pre_push_fsmonitor
t "make gate unsets git's local environment variables, so GIT_INDEX_FILE and GIT_CONFIG_PARAMETERS cannot hide anything" case_gate_env
t "make gate records nothing for a POM profile activated by an environment variable, but does for an unset or empty one and a commented-out profile" case_gate_pom_env
t "make gate reads the POMs of modules, profile modules and parents inside the tree, and nothing outside it" case_gate_pom_scope
t "make gate records nothing for a POM profile activated by an untracked or ignored file or a property path, but does for a tracked or absent one" case_gate_pom_files
t "make gate records nothing for a POM profile file that appeared during the run" case_gate_pom_during
t "make gate reads every POM of a queue, two profiles of one POM, and reports an env variable once" case_gate_pom_queue
t "make gate counts a set or empty \${env.N} in a path and still checks the rest of the path" case_gate_pom_env_refs
t "make gate reads tags with whitespace and attributes, and leaves <names> alone" case_gate_pom_tags
t "make gate counts interpolated names and values, paths it cannot resolve, and ignores .git" case_gate_pom_forms
t "make gate counts an untracked POM, a module with a property or outside the tree, and follows default parents, reading a \\ in a module or relativePath as a /, a trailing separator on a POM file as Maven does, and only ASCII whitespace as the edge of a module name, and a directory named like an option" case_gate_pom_reactor
t "make gate keeps a ? note when its inert filter fails, and so refuses the record" case_gate_inert_fails
t "make gate shows ASCII controls and C1 bytes in POM text and file names as ?, in C and UTF-8 locales" case_gate_inert
t "make gate counts a processing instruction and a -f in .mvn/maven.config" case_gate_pom_text
t "make gate records nothing for a settings file .mvn/maven.config names, in every spelling, that sets profile properties or activates an undefined profile and is no regular file git tracks in the project, or that depends on a property or cannot be read, but does for one without either, a tracked one, a commented-out one and other long options starting with s" case_gate_settings_named
t "make gate records nothing for a named settings file written during the run" case_gate_settings_named_during
t "make gate records with a FIFO at .mvn/maven.config, which it does not open (Maven skips it)" case_gate_maven_config_fifo
t "make gate refuses to record when the POM scan fails, and pre-push warns" case_gate_pom_scan_failure
t "make gate records nothing without a HEAD reflog" case_gate_no_reflog
t "make gate records nothing for a project below the git top level" case_gate_nested
t "make gate records nothing when the tree changed during the run" case_gate_tree_changed
t "make gate records nothing when HEAD moved during the run, back or not" case_gate_head_moved
t "make gate records nothing when the HEAD reflog is no longer a regular file at the end" case_gate_reflog_not_file
t "make gate does not open a FIFO in place of the HEAD reflog at the end, and records nothing" case_gate_reflog_fifo
t "make gate: outer make flags do not reach the stages" case_gate_outer_flags
t "make gate warns when the record path is a directory, and exits 0" case_gate_record_directory
t "make gate records nothing in a reftable repository" case_gate_reftable
t "make gate's record is per worktree" case_gate_worktree
t "absent .git-blame-ignore-revs leaves blame.ignoreRevsFile unset and status silent" case_blame_absent
t "regular .git-blame-ignore-revs configures blame.ignoreRevsFile, ignores listed commit in git blame, and is idempotent" case_blame_regular
t "symlink or directory at .git-blame-ignore-revs warns and leaves blame.ignoreRevsFile unset" case_blame_non_regular
t "pre-existing clone-local blame.ignoreRevsFile settings are respected without overwriting" case_blame_local_overrides
t "global blame.ignoreRevsFile interacts properly with status and install" case_blame_global
t "transient command-scope blame.ignoreRevsFile is ignored by status and install" case_blame_command_scope
t "refusal guards block install without configuring blame.ignoreRevsFile and emit no status blame note" case_blame_refusal_guards
t "linked worktrees configure shared or worktree blame.ignoreRevsFile appropriately" case_blame_worktrees
t "git config read or write error fails install closed and emits no status blame note" case_blame_config_error
t "status emits advisory NOTE for unconfigured .git-blame-ignore-revs, silent under CI=true and after install" case_blame_status_note
t "BASHOPTS=nocasematch does not fold blame.ignoreRevsFile path comparisons" case_blame_nocasematch

[[ $fails == 0 ]] || {
  echo "$fails case(s) failed"
  exit 1
}
