#!/usr/bin/env bash
# Tests for scripts/java/audit.sh, with a fake Maven in devkit's tools cache (a
# seeded XDG_CACHE_HOME) that logs its arguments, one per line, and the
# NVD_API_KEY it sees, and a decoy (an mvn on PATH) that must stay unused: per
# case, a temp project (pom.xml inheriting devkit's parent, devkit.toml pinned to
# its version), in a git work tree or not, with or without a key in the
# environment and a .env.build, ignored by .gitignore, .git/info/exclude or
# core.excludesFile, tracked, or not in the index. Checks where the key comes
# from, that an unignored .env.build in a work tree is refused, and a tracked one
# refused with its own message, both before Maven runs, that a git which cannot
# answer (dubious ownership, no git) refuses the file while its trace output on
# stderr changes nothing, that CRLF files and
# failing commands in the file are handled, and the goal, the -DfailBuildOnCVSS=0
# fallback and the suppression file argument. A curl stub that fails sits first
# on PATH, so no case can reach the network. Prints PASS/FAIL per check. No
# Maven, no network.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=SCRIPTDIR/../scripts/lib/tree.sh
. "$root/scripts/lib/tree.sh"
work=$(mktemp -d)
# No -- for chmod: macOS's rejects it; || : keeps set -e from ending the trap before rm.
trap 'chmod -R u+w "${work:?}" 2>/dev/null || :; rm -rf -- "${work:?}"' EXIT # the pinned Maven's cache is read-only
version=$(parent_version "$root")
fails=0

# shellcheck disable=SC2046 # one argument per variable name
unset $(git rev-parse --local-env-vars) GIT_TEMPLATE_DIR
export HOME=$work/home XDG_CACHE_HOME=$work/cache GIT_CEILING_DIRECTORIES=$work
export GIT_CONFIG_GLOBAL=$work/gitconfig GIT_CONFIG_NOSYSTEM=1 # no signing, no hooks from the user
git config --file "$work/gitconfig" maintenance.auto false # no automatic gc or maintenance (zombies under a PID 1 that does not reap)
git config --file "$work/gitconfig" gc.auto 0
export GIT_ATTR_NOSYSTEM=1 XDG_CONFIG_HOME=$work/xdg-config
export GIT_AUTHOR_NAME=devkit GIT_AUTHOR_EMAIL=devkit@example.invalid
export GIT_COMMITTER_NAME=devkit GIT_COMMITTER_EMAIL=devkit@example.invalid
mkdir -p "$HOME"

maven=$(maven_version "$root")
mvn_bin=$XDG_CACHE_HOME/devkit/tools/maven-$maven/apache-maven-$maven/bin
mkdir -p "$work/bin" "$mvn_bin"
# shellcheck disable=SC2016 # expands when the fake runs
printf '%s\n' '#!/bin/bash' \
  'printf "%s\n" "$@" >>"$MVN_LOG"' \
  'printf "key=%s\n" "${NVD_API_KEY-unset}" >>"$MVN_LOG"' >"$mvn_bin/mvn"
cat >"$work/bin/mvn" <<'MVN'
#!/bin/bash
echo decoy >>"$MVN_LOG"
exit 1
MVN
printf '#!/bin/sh\nexit 22\n' >"$work/bin/curl"
chmod +x "$mvn_bin/mvn" "$work/bin/mvn" "$work/bin/curl"

# check LABEL COND...: PASS when the command COND... succeeds
check() {
  local label=$1
  shift
  if "$@"; then echo "PASS $label"; else echo "FAIL $label" && fails=$((fails + 1)); fi
}

# new_project NAME [git]: a fresh project $work/NAME, a git work tree with git
new_project() {
  local proj=$work/$1
  mkdir -p "$proj"
  {
    printf '<project xmlns="http://maven.apache.org/POM/4.0.0"><parent><groupId>de.vptr.devkit</groupId>'
    printf '<artifactId>devkit-parent</artifactId><version>%s</version>' "$version"
    printf '<relativePath>.devkit/java/parent/pom.xml</relativePath></parent>'
    printf '<groupId>my.app</groupId><artifactId>my-app</artifactId></project>\n'
  } >"$proj/pom.xml"
  printf '[devkit]\nversion = "v%s"\n' "$version" >"$proj/devkit.toml"
  [[ ${2:-} != git ]] || git -C "$proj" init -q
}

# run_audit NAME [ENV=VALUE...]: audit.sh run in project NAME (or in the
# directory $SUB names below it); leaves the exit status in $rc,
# stderr in $err and the fake Maven's log in $log (empty when it did not run).
# NVD_API_KEY comes only from the arguments; a PATH=... argument replaces the
# default PATH, which holds the decoy mvn and the curl stub first (the stub
# cases pass their stub's directory before those).
run_audit() {
  local name=$1
  shift
  log=$work/$name.mvn.log
  : >"$log"
  rc=0
  err=$(cd "$work/$name" && env -u NVD_API_KEY PATH="$work/bin:$PATH" JAVA_VERSION=25 MVN_LOG="$log" \
    DEVKIT="$root" PROJECT_ROOT="$work/$name${SUB:+/$SUB}" "$@" "$root/scripts/java/audit.sh" 2>&1 >/dev/null) || rc=$?
}

refusal='ERROR: .env.build holds the NVD API key, but git does not ignore it; add .env.build to .gitignore.'
log_has() { grep -qxF -- "$1" "$log"; }
maven_not_run() { [[ ! -s $log ]]; }
no_decoy() { ! grep -qxF decoy "$log"; }
no_suppression() { ! grep -q '^-DsuppressionFile' "$log"; }
refused() { [[ $rc == 1 && $err == "$refusal" ]] && maven_not_run; }
tracked_msg='ERROR: git tracks .env.build, which holds the NVD API key; run git rm --cached .env.build, add .env.build to .gitignore, and treat the key as exposed: request a new one.'
refused_tracked() { [[ $rc == 1 && $err == "$tracked_msg" ]] && maven_not_run; }
# git_stub NAME EXIT [LINE...]: $work/stubs/NAME/git, which prints each LINE to stderr and exits EXIT
git_stub() {
  local dir=$work/stubs/$1 status=$2
  shift 2
  mkdir -p "$dir"
  (($# == 0)) || printf '%s\n' "$@" >"$dir/message"
  printf '#!/bin/sh\n[ ! -f "%s/message" ] || cat "%s/message" >&2\nexit %s\n' "$dir" "$dir" "$status" >"$dir/git"
  chmod +x "$dir/git"
}
refused_saying() { [[ $rc == 1 && $err == "$1" ]] && maven_not_run; }
refused_among() { [[ $rc == 1 && $err == *"$refusal"* ]] && maven_not_run; }
exited() { [[ $rc == "$1" ]]; }
failed() { [[ $rc != 0 ]]; }
says_unset() { [[ $err == *"NVD_API_KEY not set"* ]]; }

# 1: the key in the environment, no .env.build
new_project env
run_audit env NVD_API_KEY=from-env
check "key in the environment: exits 0" exited 0
check "key in the environment: Maven sees it" log_has key=from-env
check "key in the environment: no decoy mvn runs" no_decoy

# 2: an unignored .env.build in a work tree
new_project unignored git
echo 'NVD_API_KEY=from-file' >"$work/unignored/.env.build"
run_audit unignored
check "unignored .env.build in a work tree: refused with the message alone, Maven not run" refused

# 3: ignored through .gitignore, a comment and no export
new_project ignored git
printf '%s\n' '# the key' 'NVD_API_KEY="from-file"' >"$work/ignored/.env.build"
echo .env.build >"$work/ignored/.gitignore"
run_audit ignored
check "ignored .env.build: exits 0" exited 0
check "ignored .env.build: Maven sees the key from the file" log_has key=from-file

# 4: ignored only through core.excludesFile
new_project excluded git
echo 'NVD_API_KEY=from-file' >"$work/excluded/.env.build"
echo .env.build >"$work/excludes"
git -C "$work/excluded" config core.excludesFile "$work/excludes"
run_audit excluded
check "ignored by core.excludesFile only: exits 0" exited 0
check "ignored by core.excludesFile only: Maven sees the key from the file" log_has key=from-file

# 5: tracked, though listed in .gitignore
new_project tracked git
echo 'NVD_API_KEY=from-file' >"$work/tracked/.env.build"
echo .env.build >"$work/tracked/.gitignore"
git -C "$work/tracked" add -f .env.build
run_audit tracked
check "tracked .env.build listed in .gitignore: refused with the tracking message alone, Maven not run" refused_tracked
new_project tracked2 git
echo 'NVD_API_KEY=from-file' >"$work/tracked2/.env.build"
git -C "$work/tracked2" add .env.build
run_audit tracked2
check "tracked .env.build not in .gitignore: refused with the tracking message alone, Maven not run" refused_tracked

# 6: not a git work tree (GIT_CEILING_DIRECTORIES keeps git from looking above $work)
new_project plain
echo 'NVD_API_KEY=from-file' >"$work/plain/.env.build"
run_audit plain
check "no git work tree: exits 0" exited 0
check "no git work tree: Maven sees the key from the file" log_has key=from-file

# 7: CRLF file with a blank line, a comment and export
new_project crlf git
printf '\r\n# the key\r\nexport NVD_API_KEY=%s\r\n' "'from-crlf'" >"$work/crlf/.env.build"
echo .env.build >"$work/crlf/.gitignore"
run_audit crlf
check "CRLF .env.build: exits 0" exited 0
check "CRLF .env.build: Maven sees the key without a CR" log_has key=from-crlf

# 8: a key in the environment makes an unignored .env.build irrelevant
new_project envfile git
echo 'NVD_API_KEY=from-file' >"$work/envfile/.env.build"
run_audit envfile NVD_API_KEY=from-env
check "key in the environment beside an unignored .env.build: exits 0" exited 0
check "key in the environment beside an unignored .env.build: the environment's key wins" log_has key=from-env

# 9: a failing command in .env.build ends the script
new_project failing git
printf '%s\n' false NVD_API_KEY=from-file >"$work/failing/.env.build"
echo .env.build >"$work/failing/.gitignore"
run_audit failing
check "failing command in .env.build: exits non-zero" failed
check "failing command in .env.build: Maven not run" maven_not_run

# 10: neither a key nor a file
new_project nokey git
run_audit nokey
check "no key and no file: exits 1" exited 1
check "no key and no file: says NVD_API_KEY not set" says_unset
check "no key and no file: Maven not run" maven_not_run

# 11, 12: the goal and the suppression file
new_project suppressed
touch "$work/suppressed/dependency-check-suppression.xml"
run_audit suppressed NVD_API_KEY=from-env
check "the goal is aggregate" log_has org.owasp:dependency-check-maven:aggregate
check "the empty-property fallback -DfailBuildOnCVSS=0 is passed" log_has -DfailBuildOnCVSS=0
check "a suppression file at the project root is passed by absolute path" \
  log_has "-DsuppressionFile=$work/suppressed/dependency-check-suppression.xml"
run_audit env NVD_API_KEY=from-env
check "no suppression file: the goal is in the log" log_has org.owasp:dependency-check-maven:aggregate
check "no suppression file: no -DsuppressionFile argument" no_suppression

# 13: ignored only through .git/info/exclude
new_project infoexclude git
echo 'NVD_API_KEY=from-file' >"$work/infoexclude/.env.build"
mkdir -p "$work/infoexclude/.git/info" # a git built without templates creates none
echo .env.build >>"$work/infoexclude/.git/info/exclude"
run_audit infoexclude
check ".git/info/exclude only: exits 0" exited 0
check ".git/info/exclude only: Maven sees the key from the file" log_has key=from-file

# 14: an empty NVD_API_KEY in the environment counts as unset
new_project emptyenv git
echo 'NVD_API_KEY=from-file' >"$work/emptyenv/.env.build"
echo .env.build >"$work/emptyenv/.gitignore"
run_audit emptyenv NVD_API_KEY=
check "empty NVD_API_KEY in the environment: exits 0" exited 0
check "empty NVD_API_KEY in the environment: the ignored file is read" log_has key=from-file

# 15: PROJECT_ROOT a subdirectory of the work tree
new_project subdir git
mkdir "$work/subdir/sub"
cp "$work/subdir/pom.xml" "$work/subdir/devkit.toml" "$work/subdir/sub/"
echo 'NVD_API_KEY=from-file' >"$work/subdir/sub/.env.build"
SUB=sub run_audit subdir
check "subdirectory of a work tree, .env.build not ignored: refused with the message alone, Maven not run" refused
echo .env.build >"$work/subdir/.gitignore"
SUB=sub run_audit subdir
check "subdirectory of a work tree, ignored by the top-level .gitignore: exits 0" exited 0
check "subdirectory of a work tree, ignored by the top-level .gitignore: Maven sees the key" log_has key=from-file

# 16, 17: git cannot answer (stubs first on PATH for these runs only)
new_project dubious git
echo 'NVD_API_KEY=from-file' >"$work/dubious/.env.build"
echo .env.build >"$work/dubious/.gitignore"
# git's own text: the reason is its first line, the last one a command
git_stub dubious 128 "fatal: detected dubious ownership in repository at '/x'" \
  'To add an exception for this directory, call:' '' $'\tgit config --global --add safe.directory /x'
run_audit dubious PATH="$work/stubs/dubious:$work/bin:$PATH"
check "git fails with dubious ownership: refused naming the first line of git's message, Maven not run" refused_saying \
  "ERROR: git cannot say whether it ignores .env.build, which holds the NVD API key (fatal: detected dubious ownership in repository at '/x'); set NVD_API_KEY in the environment instead."
new_project nogit git
echo 'NVD_API_KEY=from-file' >"$work/nogit/.env.build"
echo .env.build >"$work/nogit/.gitignore"
git_stub nogit 127
run_audit nogit PATH="$work/stubs/nogit:$work/bin:$PATH"
check "git exits 127 silently: refused with an empty parenthesis, Maven not run" refused_saying \
  "ERROR: git cannot say whether it ignores .env.build, which holds the NVD API key (); set NVD_API_KEY in the environment instead."

# 18: git's trace on stderr (GIT_TRACE) does not stand in for its answer
run_audit unignored GIT_TRACE=1
check "GIT_TRACE=1 and an unignored .env.build: still refused, Maven not run" refused_among

# 19: an ignored .env.build that sets no key
new_project keyless git
echo '# no key here' >"$work/keyless/.env.build"
echo .env.build >"$work/keyless/.gitignore"
run_audit keyless
check "ignored .env.build without a key: exits 1" exited 1
check "ignored .env.build without a key: says NVD_API_KEY not set" says_unset
check "ignored .env.build without a key: Maven not run" maven_not_run

[[ $fails == 0 ]]
