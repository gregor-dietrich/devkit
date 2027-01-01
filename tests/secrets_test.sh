#!/usr/bin/env bash
# Hermetic tests for scripts/secrets.sh: a temp copy of devkit's scripts/
# whose linux_x64 hash is replaced by that of a fixture tarball, holding a
# fake gitleaks that logs its argv; stubs for uname, curl (copies the fixture
# asset, or fails) and tar (logs, then runs the real one); temp git projects.
# No network. Prints PASS/FAIL per case.
set -euo pipefail

prints_nothing() { local s; s=$("$@") && [[ -z $s ]]; } # the command must succeed and print nothing
uncache() { chmod -R u+w "$@" 2>/dev/null || :; rm -rf "$@"; } # the caches are read-only, directories too
root=$(cd "$(dirname "$0")/.." && pwd)
# Physical: the scripts report resolved paths, and macOS's TMPDIR is under the
# /var -> /private/var symlink. Two steps, so set -e catches a failed mktemp.
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
trap 'uncache "$work"' EXIT
# shellcheck disable=SC2046 # one argument per variable name
unset $(git rev-parse --local-env-vars) GITLEAKS_CONFIG GITLEAKS_CONFIG_TOML GIT_TEMPLATE_DIR
export HOME=$work/home XDG_CACHE_HOME=$work/cache GIT_CEILING_DIRECTORIES=$work
export LC_ALL=C # no locale warning in the stderr the cases compare
export GIT_CONFIG_GLOBAL=$work/gitconfig GIT_CONFIG_NOSYSTEM=1 # no signing, no hooks from the user
git config --file "$work/gitconfig" maintenance.auto false # no automatic gc or maintenance (zombies under a PID 1 that does not reap)
git config --file "$work/gitconfig" gc.auto 0
export GIT_ATTR_NOSYSTEM=1 XDG_CONFIG_HOME=$work/xdg-config
export GIT_AUTHOR_NAME=devkit GIT_AUTHOR_EMAIL=devkit@example.invalid
export GIT_COMMITTER_NAME=devkit GIT_COMMITTER_EMAIL=devkit@example.invalid
export LOG=$work/log # every stub and the fake gitleaks append a line here
mkdir -p "$HOME" "$work/plain"
tools=$XDG_CACHE_HOME/devkit/tools
version=$(sed -n 's/^version=//p' "$root/scripts/secrets.sh")
installed=$tools/gitleaks-$version-linux_x64

# The release asset stand-in: a tarball with a gitleaks that logs its argv
# (one bracketed field per argument, so a split or merged one shows)
# and the config variables it sees, logs the git configuration values it would
# run git with, the git directory, work tree and index entries its git sees,
# the files in which its git diff finds an unstaged edit, the status file it was
# given and its locale, runs the git commands the real one runs for its mode
# (none when $FAKE_GL_NO_GIT is set; the ls-remote fails, as no project scanned
# here has a remote), ignoring their status as it does, prints $FAKE_GL_LOG to
# stderr when argv holds $FAKE_GL_LOG_ON, and fails when argv holds
# $FAKE_GL_FAIL.
mkdir "$work/asset"
# shellcheck disable=SC2016 # expands when the fake runs
printf '%s\n' '#!/bin/sh' \
  'echo "gitleaks$(printf " [%s]" "$@") config=${GITLEAKS_CONFIG-unset} toml=${GITLEAKS_CONFIG_TOML-unset}" >>"$LOG"' \
  'cfg() { for k; do printf " %s" "$(git config --get "$k" || echo unset)"; done; }' \
  'echo "gitcfg$(cfg log.showRoot color.ui color.diff diff.noprefix core.quotePath format.pretty log.date log.abbrevCommit diff.renames core.useReplaceRefs core.fsmonitor user.name)" >>"$LOG"' \
  'echo "repo $(git rev-parse --absolute-git-dir --show-toplevel; git ls-files)" | tr "\n" " " >>"$LOG"; echo >>"$LOG"' \
  'echo "unstaged $(git diff --name-only)" | tr "\n" " " >>"$LOG"; echo >>"$LOG"' \
  'echo "status ${DEVKIT_GIT_STATUS-unset}" >>"$LOG"' \
  'echo "locale ${LC_ALL-unset}" >>"$LOG"' \
  '[ -n "${FAKE_GL_NO_GIT-}" ] || case $3 in' \
  '--log-opts=*) git ls-remote --quiet --get-url; git -C . log -p -U0 ${3#--log-opts=} ;;' \
  '--staged) git -C . diff -U0 --no-ext-diff --staged . ;;' \
  '--pre-commit) git -C . diff -U0 --no-ext-diff . ;;' \
  'esac >/dev/null 2>&1' \
  'case " $* " in *" ${FAKE_GL_LOG_ON:-none} "*) printf "%s\n" "$FAKE_GL_LOG" >&2 ;; esac' \
  'case " $* " in *" ${FAKE_GL_FAIL:-none} "*) exit 1 ;; esac' >"$work/asset/gitleaks"
chmod +x "$work/asset/gitleaks"
echo "not the gitleaks binary" >"$work/asset/README.md"
tar -czf "$work/good.tar.gz" -C "$work/asset" gitleaks README.md
tar -czf "$work/bad.tar.gz" -C "$work/asset" README.md

# The devkit under test: scripts/ with the linux_x64 pin moved to the fixture.
# shellcheck source=SCRIPTDIR/../scripts/lib/sha256.sh
. "$root/scripts/lib/sha256.sh"
pinned=$(sed -n 's/^ *Linux\/x86_64) platform=linux_x64 sha256=\([0-9a-f]\{64\}\) ;;$/\1/p' \
  "$root/scripts/secrets.sh")
devkit=$work/devkit
mkdir "$devkit"
cp -R "$root/scripts" "$devkit/"
sed "s/$pinned/$(sha256_of "$work/good.tar.gz")/" "$root/scripts/secrets.sh" >"$devkit/scripts/secrets.sh"

# Stubs, first on PATH; ${PATH#*:} drops their directory again.
mkdir "$work/bin"
stub() { # stub NAME BODY
  printf '#!/bin/sh\n%s\n' "$2" >"$work/bin/$1"
  chmod +x "$work/bin/$1"
}
# shellcheck disable=SC2016 # the bodies expand when the stubs run
{
  stub uname 'case $1 in -s) echo "${FAKE_UNAME_S:-Linux}" ;; -m) echo "${FAKE_UNAME_M:-x86_64}" ;; esac'
  stub curl '[ "$1" != --help ] || { echo "${FAKE_CURL_HELP-}"; exit 0; }
echo "curl $*" >>"$LOG"
[ -z "${FAKE_CURL_FAIL-}" ] || exit 22
while [ $# -gt 0 ]; do [ "$1" = -o ] && cp "$FAKE_ASSET" "$2"; shift; done'
  stub tar 'echo "tar $*" >>"$LOG"; PATH=${PATH#*:}; exec tar "$@"'
  # A concurrent run moves its copy into place just before our mv.
  mkdir "$work/racy"
  printf '#!/bin/sh\n%s\n' 'PATH=${PATH#*:}; cp -R "$1" "$2"; exec mv "$@"' >"$work/racy/mv"
  chmod +x "$work/racy/mv"
  # A move that fails.
  mkdir "$work/failmv"
  printf '#!/bin/sh\nexit 1\n' >"$work/failmv/mv"
  chmod +x "$work/failmv/mv"
  # A git that, for a call starting with $FAKE_GIT_ON, is killed or exits
  # $FAKE_GIT_DO in silence; every other call reaches the real one.
  mkdir "$work/badgit"
  printf '#!/bin/sh\n%s\n' 'case "$*" in "${FAKE_GIT_ON:-none}"*)
  [ "$FAKE_GIT_DO" != kill ] || kill -KILL $$
  exit "$FAKE_GIT_DO" ;;
esac
PATH=${PATH#*:}; exec git "$@"' >"$work/badgit/git"
  chmod +x "$work/badgit/git"
  # A git that shows the arguments it got, writes to stderr and exits 5.
  mkdir "$work/echogit"
  printf '#!/bin/sh\n%s\n' 'printf "[%s]" "$@"; echo warned >&2; exit 5' >"$work/echogit/git"
  chmod +x "$work/echogit/git"
}
export PATH=$work/bin:$PATH FAKE_ASSET=$work/good.tar.gz

# project DIR: a git repository in DIR with two commits
project() {
  rm -rf "$1"
  git init -q -b main "$1"
  echo one >"$1/file"
  git -C "$1" add file
  git -C "$1" commit -q -m one
  echo two >>"$1/file"
  git -C "$1" commit -q -am two
}
proj=$work/proj
project "$proj"

run() { # run [DIR]: the gate over DIR (default $proj); sets rc, out, err
  : >"$LOG"
  rc=0
  out=$(PROJECT_ROOT=${1:-$proj} DEVKIT=$devkit "$devkit/scripts/secrets.sh" 2>"$work/err") || rc=$?
  err=$(<"$work/err")
}
fails=0
t() { # t NAME COMMAND...: report whether COMMAND succeeds
  local name=$1
  shift
  if "$@" && [[ "$out$err" != *Traceback* ]]; then
    echo "PASS $name"
  else
    echo "FAIL $name (rc=$rc, stdout: $out, stderr: $err, log: $(<"$LOG"))"
    fails=$((fails + 1))
  fi
}
logged() { grep -q "^$1" "$LOG"; } # logged PREFIX: a log line starts with PREFIX
nothing_cached() { ! compgen -G "$tools/gitleaks-*" >/dev/null && ! compgen -G "$tools/.tmp.*" >/dev/null; }
one_error() { [[ $rc == 1 && $err == "ERROR: lint-secrets: "*"$1"* && $err != *$'\n'* ]]; }
scans=("git . --log-opts=HEAD --text --diff-merges=remerge --no-textconv" "git . --staged" "git . --pre-commit")
scanned() { # scanned SCAN...: the fake gitleaks ran exactly these, in order
  local want=() scan
  for scan in "$@"; do want+=("gitleaks [git] [.] [${scan#git . }] [--redact] [--no-banner] [--verbose] config=unset toml=unset"); done
  [[ $(grep '^gitleaks ' "$LOG" || :) == "$(printf '%s\n' "${want[@]}")" ]]
}

case_mismatch() {
  FAKE_ASSET=$work/bad.tar.gz run
  one_error "sha256 mismatch" && logged curl && ! logged tar && nothing_cached
}
case_no_download() {
  FAKE_CURL_FAIL=1 run
  one_error "cannot download https://github.com/" && nothing_cached
}
case_install() {
  run
  [[ $rc == 0 && -z $err && -x $installed/gitleaks ]] &&
    prints_nothing find "$installed" ! -type l -perm -u+w &&
    [[ $(ls -A "$installed") == gitleaks ]] && ! compgen -G "$tools/.tmp.*" >/dev/null &&
    grep -q "^curl -fsSL --globoff --proto =https --tlsv1.2 --connect-timeout 10 --max-time 300 --max-filesize 100M --retry 3 --retry-connrefused --retry-max-time 300 -o $tools/.tmp.[^ ]*/asset.tar.gz https://github.com/gitleaks/gitleaks/releases/download/v$version/gitleaks_${version}_linux_x64.tar.gz$" "$LOG" &&
    grep -q "^tar -xzf $tools/.tmp.[^ ]*/asset.tar.gz -C $tools/.tmp.[^ ]* gitleaks$" "$LOG" || return 1
  run
  [[ $rc == 0 ]] && ! logged curl && ! logged tar
}
case_race() { # a concurrent run's install wins; ours is discarded
  uncache "$installed"
  PATH=$work/racy:$PATH run
  [[ $rc == 0 && -z $err && $(ls -A "$installed") == gitleaks ]] &&
    ! compgen -G "$tools/.tmp.*" >/dev/null && scanned "${scans[@]}"
}
case_move_fails() { # a move that fails fails in one line, and no temp dir is left
  uncache "$installed"
  PATH=$work/failmv:$PATH run
  one_error "cannot move the downloaded gitleaks into $installed" && [[ ! -e $installed ]] &&
    ! compgen -G "$tools/.tmp.*" >/dev/null
}
case_dangling_link() { # a link to nowhere at the tool dir is an entry: no download over it
  uncache "$installed"
  mkdir -p "$tools"
  ln -s "$work/nowhere" "$installed"
  run
  local ok=0
  one_error "$installed has no gitleaks; remove it (chmod -R u+w '$installed'; rm -rf '$installed') and retry" &&
    ! logged curl && [[ -L $installed ]] || ok=1
  rm -f "$installed"
  return $ok
}
case_platforms() { # each pinned platform fetches its own asset (the fake fails its pin)
  local uname platform
  for uname in Linux/aarch64:linux_arm64 Linux/arm64:linux_arm64 Darwin/x86_64:darwin_x64 Darwin/arm64:darwin_arm64; do
    platform=${uname#*:} uname=${uname%:*}
    FAKE_UNAME_S=${uname%/*} FAKE_UNAME_M=${uname#*/} run
    one_error "sha256 mismatch" && grep -q "/gitleaks_${version}_$platform.tar.gz$" "$LOG" &&
      ! logged tar || return 1
  done
}
case_unsupported() {
  FAKE_UNAME_S=FreeBSD FAKE_UNAME_M=amd64 run
  one_error "FreeBSD/amd64" && ! logged curl && ! logged gitleaks || return 1
  FAKE_UNAME_M=i686 run
  one_error "Linux/i686" && ! logged curl
}
case_three_scans() {
  run
  [[ $rc == 0 && -z $err ]] && scanned "${scans[@]}" && ! grep -q '^gitleaks \[dir\]' "$LOG"
}
# gl_log LEVEL MESSAGE: a gitleaks log line, coloured as gitleaks 8.30.1 writes it
gl_log() { printf '\e[90m11:57PM\e[0m \e[31m%s\e[0m \e[1m%s\e[0m' "$1" "$2"; }
case_git_error() { # gitleaks exits 0 when git fails under it; the gate does not
  local scan
  for scan in "${scans[@]#git . }"; do
    FAKE_GL_LOG_ON=$scan FAKE_GL_LOG=$(gl_log ERR '[git] fatal: unable to read 0123abcd') run
    [[ $rc == 1 && $out == *"[git] fatal: unable to read 0123abcd"* ]] &&
      [[ $err == "ERROR: lint-secrets: git failed under gitleaks git $scan "*$'\n'"ERROR: lint-secrets: gitleaks failed"* ]] &&
      scanned "${scans[@]}" || return 1
  done
  FAKE_GL_LOG_ON=--staged FAKE_GL_LOG=$'\e[31mERR\e[0m \e[1m[git] fatal: no timestamp\e[0m' run
  [[ $rc == 1 && $err == "ERROR: lint-secrets: git failed under gitleaks git --staged "* ]] || return 1
  # Controls: git at another level, and another error, do not fail the gate.
  FAKE_GL_LOG_ON=--staged FAKE_GL_LOG=$(gl_log INF '[git] note') run
  [[ $rc == 0 && -z $err ]] || return 1
  FAKE_GL_LOG_ON=--staged FAKE_GL_LOG=$(gl_log ERR 'something [git] said') run
  [[ $rc == 0 && -z $err ]]
}
case_git_config() { # the overrides beat the repository's config and an outer git -c; the caller's stay
  local kv
  project "$work/cfg"
  for kv in log.showRoot=false color.ui=always color.diff=always diff.noprefix=true core.quotePath=false \
    format.pretty=oneline log.date=relative log.abbrevCommit=true diff.renames=false core.useReplaceRefs=true core.fsmonitor=true; do
    git -C "$work/cfg" config "${kv%%=*}" "${kv#*=}"
  done
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.name GIT_CONFIG_VALUE_0=caller run "$work/cfg"
  [[ $rc == 0 && $(grep -c '^gitcfg true never never false true medium default false true false false caller$' "$LOG") == 3 ]] || return 1
  GIT_CONFIG_PARAMETERS="'log.showRoot'='false' 'color.ui'='always'" \
    GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.name GIT_CONFIG_VALUE_0=caller run "$work/cfg"
  [[ $rc == 0 && $(grep -c '^gitcfg true never never false true medium default false true false false caller$' "$LOG") == 3 ]]
}
case_fsmonitor() { # an fsmonitor hook that reports no change does not hide an unstaged edit from git diff
  local dir=$work/monitored
  project "$dir"
  printf '#!/bin/sh\nprintf "tok\\0"\n' >"$work/fsmonitor" && chmod +x "$work/fsmonitor"
  git -C "$dir" config core.fsmonitor "$work/fsmonitor"
  git -C "$dir" update-index --fsmonitor
  git -C "$dir" status --porcelain >/dev/null
  echo edit >>"$dir/file"
  prints_nothing git -C "$dir" diff --name-only || return 1 # the premise: a plain git diff misses the edit
  run "$dir"
  [[ $rc == 0 && $(grep -cFx "unstaged file " "$LOG") == 3 ]]
}
case_git_pointers() {
  local pointer
  project "$work/other"
  git -C "$work/other" mv file elsewhere
  mkdir "$proj/.git/below" # as a linked worktree's or a submodule's git directory is
  cp "$work/other/.git/index" "$proj/.git/below/index"
  for pointer in GIT_DIR="$work/other/.git" GIT_WORK_TREE="$work/other" GIT_INDEX_FILE="$work/other/.git/index" \
    GIT_INDEX_FILE="$proj/.git/below/index" GIT_INDEX_FILE="$proj/.git/no-index"; do
    export "${pointer?}"
    run
    unset "${pointer%%=*}"
    [[ $rc == 0 && -z $err && $(grep -cFx "repo $proj/.git $proj file " "$LOG") == 3 ]] && scanned "${scans[@]}" || return 1
  done
}
case_commit_index() { # the temporary index git commit -a hands its hook, by the path the shell came by
  local path ok=0
  ln -s "$proj" "$work/link"
  cp "$work/other/.git/index" "$proj/.git/index.lock"
  for path in "$proj" "$work/link"; do
    GIT_INDEX_FILE=$path/.git/index.lock run
    [[ $rc == 0 && $(grep -cFx "repo $proj/.git $proj elsewhere " "$LOG") == 3 ]] || ok=1
  done
  rm -f "$proj/.git/index.lock"
  return $ok
}
conflicted() { # conflicted DIR: a project whose merge left conflicts in file (changed on both sides), ours and theirs (each deleted on that side)
  project "$1"
  touch "$1/ours" "$1/theirs"
  git -C "$1" add ours theirs
  git -C "$1" commit -q -m files
  git -C "$1" switch -q -c side
  git -C "$1" rm -q theirs
  echo side | tee "$1/file" >"$1/ours"
  git -C "$1" commit -q -am side
  git -C "$1" switch -q main
  git -C "$1" rm -q ours
  echo main | tee "$1/file" >"$1/theirs"
  git -C "$1" commit -q -am main
  ! git -C "$1" merge -q side >/dev/null 2>&1
}
case_conflict() { # a conflicted tree fails before any scan, naming each file once
  conflicted "$work/conflict" && run "$work/conflict" && one_error "unresolved conflicts in file, ours, theirs, " &&
    ! logged gitleaks || return 1
  # Below the top level only the project's own files count.
  mkdir "$work/conflict/sub" && run "$work/conflict/sub" && [[ $rc == 0 && -z $err ]] && scanned "${scans[@]}"
}
case_conflict_commit() { # git commit -a after a conflict: the index it hands a project's own hook holds the file as resolved
  conflicted "$work/conflict" || return 1
  cp "$work/conflict/.git/index" "$work/index"
  GIT_INDEX_FILE=$work/index git -C "$work/conflict" add -A
  mv "$work/index" "$work/conflict/.git/index.lock"
  GIT_INDEX_FILE=$work/conflict/.git/index.lock run "$work/conflict"
  [[ $rc == 0 && -z $err ]] && scanned "${scans[@]}"
}
case_conflict_unknown() { # a git that cannot list the conflicts is no tree without one
  FAKE_GIT_ON="-c core.quotePath=true ls-files" FAKE_GIT_DO=128 PATH=$work/badgit:$PATH run
  one_error "git cannot list the files with conflicts" && ! logged gitleaks
}
case_scan_fails() { # the other two still run, and the gate fails at the end
  local scan
  for scan in "${scans[@]#git . }"; do
    FAKE_GL_FAIL=$scan run
    one_error "rotate it; history keeps a committed one" && [[ $err == *.gitleaksignore* ]] &&
      scanned "${scans[@]}" || return 1
  done
}
# The git call each of the scans makes, as $FAKE_GIT_ON.
gitcalls=("-C . log -p " "-C . diff -U0 --no-ext-diff --staged " "-C . diff -U0 --no-ext-diff .")
# git_fails DO STATUS: each scan in turn, its git ending as FAKE_GIT_DO=DO, fails
# alone, naming STATUS.
git_fails() {
  local i scan
  for i in 0 1 2; do
    scan=${scans[i]#git . }
    FAKE_GIT_ON=${gitcalls[i]} FAKE_GIT_DO=$1 PATH=$work/badgit:$PATH run
    [[ $rc == 1 && $err == "ERROR: lint-secrets: git failed under gitleaks git $scan (exit status $2), so that scan is incomplete"$'\n'"ERROR: lint-secrets: gitleaks failed"* ]] &&
      scanned "${scans[@]}" || return 1
  done
}
case_git_killed() { git_fails kill 137; }
case_git_silent() { git_fails 3 3; }
case_no_git() { # a gitleaks that never runs git leaves no record
  local scan
  FAKE_GL_NO_GIT=1 run
  [[ $rc == 1 ]] && scanned "${scans[@]}" || return 1
  for scan in "${scans[@]#git . }"; do
    [[ $err == *"ERROR: lint-secrets: git failed under gitleaks git $scan (exit status not recorded), so that scan is incomplete"* ]] ||
      return 1
  done
  # One that failed before it ran git has said why.
  FAKE_GL_NO_GIT=1 FAKE_GL_FAIL=--staged run
  [[ $rc == 1 && $err != *"gitleaks git --staged ("* && $err == *"gitleaks git --pre-commit (exit status not recorded)"* ]]
}
case_locale() { # git warns in English, and bash not at all of an uninstalled locale; gitleaks fails on either
  LC_ALL=POSIX run
  [[ $rc == 0 && $(grep -c '^locale C$' "$LOG") == 3 ]]
}
case_rev_parse() { # neither a failing rev-parse nor a missing commit skips the history scan
  local oid
  FAKE_GIT_ON="rev-parse -q --verify" FAKE_GIT_DO=128 PATH=$work/badgit:$PATH run
  one_error "git rev-parse failed (exit status 128)" && ! logged gitleaks || return 1
  project "$work/lost"
  oid=$(git -C "$work/lost" rev-parse HEAD)
  rm -f "$work/lost/.git/objects/${oid:0:2}/${oid:2}"
  run "$work/lost"
  [[ $rc == 1 && $err == *"git failed under gitleaks git --log-opts=HEAD "*"(exit status 128)"* ]] && scanned "${scans[@]}"
}
case_wrapper() { # the next git on PATH, no function, gets the arguments; its output and status come back; no path is recorded
  local wrapper=$devkit/scripts/lib/git_status
  rc=0
  : >"$work/record"
  # shellcheck disable=SC2317,SC2329 # bash -p keeps the wrapper from calling it
  out=$(git() { echo function; } && export -f git &&
    DEVKIT_GIT_STATUS=$work/record PATH=$wrapper:$work/echogit:$PATH "$wrapper/git" -C . diff "a \\cb" 2>&1) || rc=$?
  err=''
  [[ $rc == 5 && $out == "[-C][.][diff][a \\cb]warned" && $(<"$work/record") == "5 -C . diff" ]]
}
case_no_leftovers() { # neither the log nor the status file survives, pass or fail
  local fail file
  mkdir "$work/tmpdir"
  for fail in none --staged; do
    FAKE_GL_FAIL=$fail TMPDIR=$work/tmpdir run
    [[ $rc == $([[ $fail == none ]] && echo 0 || echo 1) && -z $(ls -A "$work/tmpdir") &&
      $(grep -c '^status /' "$LOG") == 3 ]] || return 1
    while read -r _ file; do [[ ! -e ${file%/*} ]] || return 1; done < <(grep '^status ' "$LOG")
  done
}
case_shallow() {
  git clone -q --depth 1 "file://$proj" "$work/shallow"
  run "$work/shallow"
  one_error "shallow clone; lint-secrets scans the full history: check out with full history (actions/checkout fetch-depth: 0)" &&
    ! logged gitleaks
}
case_unborn() {
  git init -q -b main "$work/unborn"
  echo staged >"$work/unborn/file"
  git -C "$work/unborn" add file
  run "$work/unborn"
  [[ $rc == 0 && -z $err && $out == *"no commit yet; skipping the history scan"* ]] &&
    scanned "${scans[@]:1}"
}
case_config_env() {
  GITLEAKS_CONFIG=$work/other.toml GITLEAKS_CONFIG_TOML='[extend]' run
  [[ $rc == 0 ]] && scanned "${scans[@]}"
}
case_not_a_work_tree() {
  run "$work/plain"
  one_error "is not a git work tree" && ! logged curl && ! logged gitleaks
}
case_pins() { # every arm of the shipped script pins a platform and a sha256
  local arms
  # shellcheck disable=SC2016 # the script's literal text
  arms=$(sed -n '/^case "$(uname -s)\/$(uname -m)" in$/,/^esac$/p' "$root/scripts/secrets.sh")
  [[ $(grep -c ') platform=' <<<"$arms") == 4 &&
    $(grep -cE '^  [A-Za-z0-9_/ |]+\) platform=[a-z0-9_]+ sha256=[0-9a-f]{64} ;;$' <<<"$arms") == 4 &&
    $(grep -c '^  \*) die ' <<<"$arms") == 1 && $(wc -l <<<"$arms") -eq 7 ]] &&
    [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
}
case_sha256_of() { # the concatenation, in order
  printf 'ab' >"$work/ab" && printf 'a' >"$work/a" && printf 'b' >"$work/b"
  [[ $(sha256_of "$work/a" "$work/b") == "$(sha256_of "$work/ab")" &&
    $(sha256_of "$work/ab") == fb8e20fc2e4c3f248c60c39bd652f3c1347298bb977b8b4d5903b85055620603 ]]
}

t "1 a mismatched asset fails before tar, caching nothing" case_mismatch
t "2 a failed download fails, caching nothing" case_no_download
t "3 a matching asset installs read-only; the next run downloads nothing" case_install
t "3b a concurrent install wins; ours is discarded" case_race
t "3c a failed move fails in one line and leaves no temp dir" case_move_fails
t "3d a dangling link at the tool dir fails without a download" case_dangling_link
t "4 each pinned platform fetches its own asset" case_platforms
t "5 an unsupported platform fails before any download" case_unsupported
t "6 the three scans run in order, and never dir" case_three_scans
t "7 a failing scan does not stop the others; the gate fails at the end" case_scan_fails
t "7b a git error gitleaks exits 0 on fails that scan" case_git_error
t "7c git config overrides reach gitleaks' git, after the caller's" case_git_config
t "7c2 an edit an fsmonitor hook hides from a plain git diff reaches gitleaks' git" case_fsmonitor
t "7ca an inherited GIT_DIR, GIT_WORK_TREE or GIT_INDEX_FILE does not lead the scans elsewhere" case_git_pointers
t "7cb the index that git commit hands its hook is the one read" case_commit_index
t "7cc a file with an unresolved conflict fails before any scan" case_conflict
t "7cd the index git commit -a prepares after a conflict passes" case_conflict_commit
t "7ce a git that cannot list the conflicts fails" case_conflict_unknown
t "7d a git killed by a signal fails that scan" case_git_killed
t "7e a git failing without a word fails that scan" case_git_silent
t "7f a gitleaks that runs no git fails every scan" case_no_git
t "7g gitleaks and its git run in the C locale" case_locale
t "7h the git wrapper passes the call to the next git on PATH" case_wrapper
t "7i no log or status file is left, pass or fail" case_no_leftovers
t "7j a git rev-parse that fails is no unborn HEAD" case_rev_parse
t "8 a shallow clone fails before any scan" case_shallow
t "9 an unborn HEAD skips the history scan and passes" case_unborn
t "10 GITLEAKS_CONFIG and GITLEAKS_CONFIG_TOML do not reach gitleaks" case_config_env
t "11 a directory that is not a work tree fails" case_not_a_work_tree
t "12 every platform arm pins a sha256" case_pins
t "13 sha256_of hashes the concatenation" case_sha256_of

[[ $fails == 0 ]] || {
  echo "$fails case(s) failed"
  exit 1
}
