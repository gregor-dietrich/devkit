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
# answer (dubious ownership, no git) or says the project is in no work tree refuses
# the file while its trace output on stderr changes nothing, that CRLF files, failing
# commands and an exit in the file are handled, that a malformed line leaves the key in no output, and the
# goal, the -DfailBuildOnCVSS=0 fallback and the suppression file argument, and that a
# -DsuppressionFile in MAVEN_ARGS or .mvn/maven.config is refused before Maven runs. The
# fake Maven is called twice, with the same arguments after the goals and the same environment: first for
# the help plugin's effective-pom (the plugin at the version check_frontend_deps.py pins) and
# cyclonedx-maven-plugin's makeAggregateBom, whose file is judged before dependency-check runs, then for the
# help plugin's goal and dependency-check together, whose file is judged again after it; the arguments are the
# forced ones, the settings and internal keys of audit.py in order, then the SBOM's, and the suppression file
# the OSV step writes, which does not exist yet in the first call.
# Between them osv.sh scans the SBOM: a scanner stub sits in the seeded tools cache (logging its arguments,
# directory, environment and the number of Maven runs before it), a curl stub serves a small zip. Checks: the
# scan comes after check-poms and before dependency-check; a finding fails the target but dependency-check
# still runs and gets the rules of what devkit.toml accepts, with the project's own; a failing download, a
# damaged zip, a scanner that exits 127 or 3, a missing SBOM and a scanner that cannot be installed stop with
# 2 before dependency-check; the key reaches neither curl nor the scanner; an osv-scanner.toml in the project
# has no effect; every temporary directory is gone. A refusal (a skipped module nothing
# accepts, an invalid devkit.toml entry, a failing effective-pom) comes before dependency-check, and
# the temporary directory is gone after a pass and after a refusal. The fake writes a report
# under target/ (dependency-check-report.html unless a case sets MVN_REPORT, or
# MVN_REPORT_FILE for a whole name such as dependency-check-junit.xml, or
# MVN_NO_REPORT for none): the report cases check that a run writing none fails
# saying so, that a report left by an earlier run (an HTML or a JUnit one)
# neither counts nor survives, that a JSON and a JUnit report count and the
# printed line names them, and that an inherited failglob or noglob changes
# none of it. The pnpm cases put a fake pnpm first on PATH, which logs its
# arguments, its directory, the key it sees and its stdin. With a pnpm-lock.yaml
# beside a module's pom (at the root, in a module MODULES does not list, or in a
# linked one outside the root), a pnpm whose --help fails is refused before
# Maven with what it printed, and one that starts runs once, at the root, before
# Maven. With the file only below a module, in target/, in node_modules or in a
# nested checkout, pnpm is not run. A find that does not run is refused. A
# curl stub sits first on PATH, so no case can reach the network.
# The license cases: where FRONTEND_DIR is set, frontend_licenses.sh scans the frontend's lockfile before the first
# Maven run (the scanner stub logs the license scan apart), and its failure fails the target however it ends, after
# OSV and dependency-check; the script's own statuses are checked by calling it.
# Prints PASS/FAIL per check. No Maven, no network.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=SCRIPTDIR/../scripts/lib/tree.sh
. "$root/scripts/lib/tree.sh"
work=$(cd "$(mktemp -d)" && pwd -P) # the real path: audit.py compares directories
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
# Called twice by audit.sh, the second time for both goals. A call with the help plugin's effective-pom goal writes the
# effective POM to its -Doutput file (the file MVN_EFFECTIVE names, the second time MVN_EFFECTIVE2 if set, else a minimal
# one of the working directory), logs the key it sees as effective-key, whether an old report was there as report-before
# and the output path as output=, and fails when MVN_EFFECTIVE_FAIL is set. A call with the dependency-check goal writes the
# report the plugin would, named dependency-check-report.$MVN_REPORT (html by default) or, when MVN_REPORT_FILE is set,
# that file name, unless MVN_NO_REPORT is set.
cat >"$mvn_bin/mvn" <<'MVN'
#!/bin/bash
printf "%s\n" "$@" >>"$MVN_LOG"
printf "key=%s\n" "${NVD_API_KEY-unset}" >>"$MVN_LOG"
n=$(($(cat "$MVN_LOG.n" 2>/dev/null || echo 0) + 1))
echo "$n" >"$MVN_LOG.n"
if [[ " $* " == *:effective-pom\ * ]]; then
  printf "effective-key=%s\n" "${NVD_API_KEY-unset}" >>"$MVN_LOG"
  printf "report-before=%s\n" "$([[ -e target/dependency-check-report.html ]] && echo yes || echo no)" >>"$MVN_LOG"
  for arg; do [[ $arg != -Doutput=* ]] || out=${arg#-Doutput=}; done
  printf "output=%s\n" "$out" >>"$MVN_LOG"
  printf "output-before=%s\n" "$([[ -e $out ]] && echo yes || echo no)" >>"$MVN_LOG"
  [[ -z ${MVN_EFFECTIVE_FAIL-} ]] || { echo "maven could not describe the build" >&2; exit 1; }
  source=${MVN_EFFECTIVE-}
  [[ $n == 1 || -z ${MVN_EFFECTIVE2-} ]] || source=$MVN_EFFECTIVE2
  if [[ -n $source ]]; then cp "$source" "$out"; else
    printf '<project><groupId>my.app</groupId><artifactId>my-app</artifactId></project>' >"$out"
  fi
fi
for arg; do
  case $arg in
    -DsuppressionFile=*) supp=${arg#-DsuppressionFile=} ;;
    -DoutputDirectory=*) sbomdir=${arg#-DoutputDirectory=} ;;
    -DoutputName=*) sbomname=${arg#-DoutputName=} ;;
  esac
done
# the suppression file as this call finds it, if it exists
[[ -z ${supp-} || ! -f $supp ]] || cp "$supp" "$MVN_LOG.supp$n"
# cyclonedx-maven-plugin's makeAggregateBom writes the SBOM MVN_SBOM names, else the default one, as DIR/NAME.json
if [[ " $* " == *:makeAggregateBom\ * && -z ${MVN_NO_SBOM-} ]]; then
  mkdir -p "$sbomdir" && cp "${MVN_SBOM:-$SBOM_DEFAULT}" "$sbomdir/$sbomname.json"
fi
[[ " $* " == *:aggregate\ * ]] || exit 0
[[ -z ${MVN_AGG_FAIL-} ]] || { echo "dependency-check failed" >&2; exit 3; }
[[ -n ${MVN_NO_REPORT-} ]] || { mkdir -p target && : >"target/${MVN_REPORT_FILE:-dependency-check-report.${MVN_REPORT:-html}}"; }
MVN
cat >"$work/bin/mvn" <<'MVN'
#!/bin/bash
echo decoy >>"$MVN_LOG"
exit 1
MVN
# the curl stub: logs its arguments and the key it sees to $CURL_LOG; fails when CURL_FAIL is set; interrupts its process
# group at the scanner's download when CURL_INT is set; for `--help all` prints
# nothing; for a download writes the response header (-D) and serves the zip CURL_ZIP, else the default one
cat >"$work/bin/curl" <<'CURL'
#!/bin/bash
printf 'args=%s\nkey=%s\n' "$*" "${NVD_API_KEY-unset}" >>"${CURL_LOG:-/dev/null}"
prev=
for arg; do
  case $prev in -o) target=$arg ;; -D) headers=$arg ;; esac
  prev=$arg
done
[[ -z ${CURL_FAIL-} ]] || exit 22
# an interrupt during the scanner's download, sent to the whole process group as a terminal sends it
[[ -z ${CURL_INT-} || " $* " != *osv-scanner/releases/* ]] || { kill -INT 0; exit 1; }
[[ -n ${target-} ]] || exit 0
[[ -z ${headers-} ]] || printf 'HTTP/2 200\r\nlast-modified: Fri, 18 Dec 2026 23:48:30 GMT\r\n\r\n' >"$headers"
cp "${CURL_ZIP:-$DB_ZIP}" "$target"
CURL
chmod +x "$mvn_bin/mvn" "$work/bin/mvn" "$work/bin/curl"

# the pinned scanner of get_osv_scanner.sh, seeded into the tools cache under its version and platform: a stub that logs to
# $SCAN_LOG what it sees (arguments, working directory, the key, the size of its --config file, how many Maven runs came
# before it, the database directory), exits 127 when its SBOM is missing, else writes the report REPORT_FILE names
# (default: no finding) and exits SCAN_RC. The license scan (--licenses) logs to $SCAN_LOG.licenses, the lockfile it reads
# included, writes the report LICENSE_REPORT names (default: one MIT package) and exits LICENSE_RC
osv_version=$(sed -n 's/^version=//p' "$root/scripts/lib/get_osv_scanner.sh")
case $(uname -m) in x86_64) osv_arch=amd64 ;; aarch64 | arm64) osv_arch=arm64 ;; *) osv_arch=$(uname -m) ;; esac
scanner=$XDG_CACHE_HOME/devkit/tools/osv-scanner-$osv_version-$(uname -s | tr '[:upper:]' '[:lower:]')_$osv_arch/osv-scanner
mkdir -p "${scanner%/*}"
cat >"$scanner" <<'SCANNER'
#!/bin/bash
prev=
for arg; do
  case $prev in --output-file) report=$arg ;; --config) config=$arg ;; esac
  prev=$arg
done
seen() {
  printf 'args=%s\ncwd=%s\nkey=%s\n' "$*" "$PWD" "${NVD_API_KEY-unset}"
  printf 'offline=%s\n' "${OSV_SCANNER_OFFLINE-unset}"
  printf 'config-size=%s\nmaven-runs=%s\n' "$(wc -c <"$config" | tr -d ' ')" "$(cat "$MVN_LOG.n" 2>/dev/null || echo 0)"
}
if [[ " $* " == *' --licenses='* ]]; then
  { seen "$@" && printf 'lockfile=%s\n' "$(cat "${*: -1}")"; } >>"$SCAN_LOG.licenses"
  cp "${LICENSE_REPORT:-$REPORT_MIT}" "$report"
  exit "${LICENSE_RC:-0}"
fi
{
  seen "$@"
  printf 'db=%s\n' "${OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY-}"
  printf 'database=%s\n' "$([[ -f $OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY/osv-scalibr/Maven/all.zip ]] && echo present || echo absent)"
} >>"$SCAN_LOG"
[[ -f ${*: -1} ]] || exit 127
cp "${REPORT_FILE:-$REPORT_CLEAN}" "$report"
exit "${SCAN_RC:-0}"
SCANNER
chmod +x "$scanner"
# fixtures: the database (a zip with one entry), an SBOM of the default effective POM's project with one dependency, osv-scanner's
# report for it without and with a finding (scored 7.5, above the default threshold 0)
export DB_ZIP=$work/db.zip SBOM_DEFAULT=$work/sbom.json REPORT_CLEAN=$work/report-clean.json REPORT_FINDING=$work/report-finding.json
export REPORT_MIT=$work/report-mit.json REPORT_OFFENDER=$work/report-offender.json
python3 -I - "$work" <<'PY'
import json, sys, zipfile
w = sys.argv[1]
with zipfile.ZipFile(f"{w}/db.zip", "w") as z:
    z.writestr("GHSA-aaaa-bbbb-cccc.json", "{}")
json.dump({"bomFormat": "CycloneDX", "metadata": {"component": {"group": "my.app", "name": "my-app", "version": "1", "purl": "pkg:maven/my.app/my-app@1?type=pom"}},
           "components": [{"type": "library", "group": "lib", "name": "x", "version": "1.0", "purl": "pkg:maven/lib/x@1.0?type=jar"}]}, open(f"{w}/sbom.json", "w"))
package = {"package": {"name": "lib:x", "version": "1.0", "ecosystem": "Maven", "purl": "pkg:maven/lib/x@1.0?type=jar"}}
for name, extra in (("clean", {}), ("finding", {"vulnerabilities": [{"id": "GHSA-aaaa-bbbb-cccc", "aliases": ["CVE-2026-1"]}],
                    "groups": [{"ids": ["GHSA-aaaa-bbbb-cccc"], "aliases": ["GHSA-aaaa-bbbb-cccc", "CVE-2026-1"], "max_severity": "7.5"}]})):
    json.dump({"results": [{"source": {"path": "bom.json", "type": "sbom"}, "packages": [{**package, **extra}]}]}, open(f"{w}/report-{name}.json", "w"))
for name, package, version, extra in (("mit", "isarray", "2.0.5", {"licenses": ["MIT"]}),
                                      ("offender", "highcharts", "12.0.0", {"licenses": ["non-standard"], "license_violations": ["non-standard"]})):
    json.dump({"results": [{"packages": [{"package": {"name": package, "version": version, "ecosystem": "npm"}, **extra}]}]}, open(f"{w}/report-{name}.json", "w"))
PY
printf 'not a zip' >"$work/notzip"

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
# stderr in $err, stdout in $out (a file), the fake Maven's log in $log (empty
# when it did not run), the curl stub's in $curl_log and the scanner stub's in $scan_log; every temporary directory
# is made in $work/tmp, which is empty again after a run that cleaned up. $license_log is the scanner stub's log of the
# license scan.
# NVD_API_KEY comes only from the arguments; a PATH=... argument replaces the
# default PATH, which holds the decoy mvn and the curl stub first (the stub
# cases pass their stub's directory before those).
run_audit() {
  local name=$1
  shift
  log=$work/$name.mvn.log
  out=$work/$name.stdout
  curl_log=$work/$name.curl.log
  scan_log=$work/$name.scan.log
  : >"$log"
  : >"$curl_log"
  : >"$scan_log"
  license_log=$scan_log.licenses
  : >"$license_log"
  rm -f "$log.n" "$log".supp*
  rm -rf "$work/tmp"
  mkdir "$work/tmp"
  rc=0
  err=$(cd "$work/$name" && env -u NVD_API_KEY -u FRONTEND_DIR PATH="$work/bin:$PATH" JAVA_VERSION=25 MVN_LOG="$log" CURL_LOG="$curl_log" SCAN_LOG="$scan_log" TMPDIR="$work/tmp" \
    DEVKIT="$root" PROJECT_ROOT="$work/$name${SUB:+/$SUB}" "$@" "$root/scripts/java/audit.sh" 2>&1 >"$out") || rc=$?
}

refusal='ERROR: .env.build holds the NVD API key, but git does not ignore it; add .env.build to .gitignore.'
log_has() { grep -qxF -- "$1" "$log"; }
maven_not_run() { [[ ! -s $log ]]; }
no_decoy() { ! grep -qxF decoy "$log"; }
# not_project_suppression DIR: both calls name one -DsuppressionFile, that of a file outside DIR
not_project_suppression() { [[ $(grep -c '^-DsuppressionFile=' "$log") == 2 && $(grep '^-DsuppressionFile=' "$log" | sort -u | wc -l) == 1 && $(grep -m1 '^-DsuppressionFile=' "$log") != "-DsuppressionFile=$1/"* ]]; }
not_grep() { ! grep -qF -- "$1" "$2"; }
refused() { [[ $rc == 1 && $err == "$refusal" ]] && maven_not_run; }
tracked_msg='ERROR: git tracks .env.build, which holds the NVD API key; run git rm --cached .env.build, add .env.build to .gitignore, and treat the key as exposed: request a new one.'
refused_tracked() { [[ $rc == 1 && $err == "$tracked_msg" ]] && maven_not_run; }
failed_msg="ERROR: .env.build, which holds the NVD API key, failed or exited when run as shell code; what it wrote to stderr is withheld, as it can quote the key. Write the key as NVD_API_KEY=<key>, with no space around the =, and run nothing there that fails or exits."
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

# 6b: git is led away from the project's work tree, by the variables or its own configuration, and answers that this is
# none, so nothing says whether the project tracks the file
no_work_tree="ERROR: git says this directory is in no work tree, so it cannot say whether it ignores .env.build, which holds the NVD API key; unset GIT_DIR and GIT_WORK_TREE if they name another repository, or set NVD_API_KEY in the environment instead."
new_project elsewhere git
echo 'NVD_API_KEY=from-file' >"$work/elsewhere/.env.build"
echo .env.build >"$work/elsewhere/.gitignore"
git -C "$work/elsewhere" add -f .env.build
git init -q "$work/other"
run_audit elsewhere GIT_DIR="$work/other/.git" GIT_WORK_TREE="$work/other"
check "GIT_WORK_TREE names another work tree: refused, Maven not run" refused_saying "$no_work_tree"
git -C "$work/other" config core.worktree "$work/other"
run_audit elsewhere GIT_DIR="$work/other/.git"
check "GIT_DIR alone names a repository with a work tree of its own, as a submodule's hook does: refused, Maven not run" refused_saying "$no_work_tree"
run_audit elsewhere GIT_INDEX_FILE="$work/other/.git/index"
check "GIT_INDEX_FILE names another repository's index: the tracked file is refused, Maven not run" refused_tracked
git -C "$work/elsewhere" config core.bare true
run_audit elsewhere
check "the project's own core.bare is true: refused, Maven not run" refused_saying "$no_work_tree"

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
check "failing command in .env.build: refused with the fixed message alone, Maven not run" refused_saying "$failed_msg"

# 9a-9d: a malformed line, which bash quotes in its own message: the key is in no output
key=placeholder-key
no_key() { [[ $err != *"$key"* ]] && ! grep -qF -- "$key" "$out"; }
# malformed NAME LABEL LINE: an ignored .env.build holding LINE is refused with the fixed message
malformed() {
  new_project "$1" git
  printf '%s\n' "$3" >"$work/$1/.env.build"
  echo .env.build >"$work/$1/.gitignore"
  run_audit "$1"
  check "$2 in .env.build: refused with the fixed message alone, Maven not run" refused_saying "$failed_msg"
  check "$2 in .env.build: the key is in no output" no_key
}
malformed barekey "the bare key" "$key"
malformed spaceafter "a space after the =" "NVD_API_KEY= $key"
malformed spacesaround "spaces around the =" "NVD_API_KEY = $key"
malformed openquote "an unterminated quote" "NVD_API_KEY=\"$key"

# 9e: a malformed line whose failure the file itself swallows
new_project swallowed git
printf '%s\n' "$key || true" "NVD_API_KEY=$key" >"$work/swallowed/.env.build"
echo .env.build >"$work/swallowed/.gitignore"
run_audit swallowed
check "a swallowed failure in .env.build: exits 0" exited 0
check "a swallowed failure in .env.build: Maven sees the key from the file" log_has "key=$key"
check "a swallowed failure in .env.build: the key is in no output" no_key

# 9f: a file that exits 0 ends in the fixed message, not in a success that audited nothing
new_project exiting git
printf '%s\n' "NVD_API_KEY=$key" 'exit 0' >"$work/exiting/.env.build"
echo .env.build >"$work/exiting/.gitignore"
run_audit exiting
check "exit 0 in .env.build: refused with the fixed message alone, Maven not run" refused_saying "$failed_msg"

# 10: neither a key nor a file
new_project nokey git
run_audit nokey
check "no key and no file: exits 1" exited 1
check "no key and no file: says NVD_API_KEY not set" says_unset
check "no key and no file: Maven not run" maven_not_run

# 11, 12: the goal and the suppression file: dependency-check gets the file OSV's judgement writes, in a temporary directory, the
# project's rules and, for an accepted finding, one more; the project's own file goes to the judge
supp_rule='<suppress><notes>mine</notes><cve>CVE-9999-1</cve></suppress>'
new_project suppressed
printf '<suppressions xmlns="https://jeremylong.github.io/DependencyCheck/dependency-suppression.1.3.xsd">%s</suppressions>\n' "$supp_rule" \
  >"$work/suppressed/dependency-check-suppression.xml"
run_audit suppressed NVD_API_KEY=from-env
check "the goal is aggregate" log_has org.owasp:dependency-check-maven:aggregate
check "the empty-property fallback -DfailBuildOnCVSS=0 is passed" log_has -DfailBuildOnCVSS=0
check "a suppression file at the project root: the argument names another file, not the project's" \
  not_project_suppression "$work/suppressed"
check "a suppression file at the project root: the dependency-check run reads its rules" grep -qF "$supp_rule" "$log.supp2"
check "a suppression file at the project root: no file existed in the first run" test ! -e "$log.supp1"
run_audit env NVD_API_KEY=from-env
check "no suppression file: the goal is in the log" log_has org.owasp:dependency-check-maven:aggregate
check "no suppression file: dependency-check still gets an empty file in its argument" grep -qF '<suppressions' "$log.supp2"
check "no suppression file: it holds no rule" not_grep '<suppress ' "$log.supp2"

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

# 20-26: only a report dependency-check writes during the run counts, under any of its names
says_no_report() { [[ $rc == 1 && $err == *"ERROR: dependency-check wrote no report"* ]]; }
printed_report() { grep -qxF "Dependency-check completed. Report: $1" "$out"; }
new_project noreport
run_audit noreport NVD_API_KEY=from-env MVN_NO_REPORT=1
check "dependency-check writes no report: exits 1, saying so" says_no_report
rm -f "$work/env/target/dependency-check-report."*
touch "$work/env/target/dependency-check-report.html"
run_audit env NVD_API_KEY=from-env MVN_NO_REPORT=1
check "a report left by an earlier run does not count: exits 1, saying so" says_no_report
check "a report left by an earlier run is removed" test ! -e "$work/env/target/dependency-check-report.html"
rm -f "$work/env/target/dependency-check-report."*
run_audit env NVD_API_KEY=from-env MVN_REPORT=json
check "a JSON report counts: exits 0" exited 0
check "a JSON report counts: the line names it" printed_report target/dependency-check-report.json
rm -f "$work/env/target/dependency-check-report."*
run_audit env NVD_API_KEY=from-env MVN_REPORT_FILE=dependency-check-junit.xml
check "a JUnit report counts: exits 0" exited 0
check "a JUnit report counts: the line names it" printed_report target/dependency-check-junit.xml
run_audit env NVD_API_KEY=from-env MVN_NO_REPORT=1
check "a JUnit report left by an earlier run does not count: exits 1, saying so" says_no_report
check "a JUnit report left by an earlier run is removed" test ! -e "$work/env/target/dependency-check-junit.xml"
# The shell options a caller can export change what the globs above match.
new_project globs
run_audit globs NVD_API_KEY=from-env MVN_REPORT=json BASHOPTS=failglob
check "an inherited failglob: a JSON report counts, exits 0" exited 0
check "an inherited failglob: the line names the report" printed_report target/dependency-check-report.json
mkdir -p "$work/globs/target"
touch "$work/globs/target/dependency-check-report.html"
run_audit globs NVD_API_KEY=from-env MVN_NO_REPORT=1 SHELLOPTS=noglob
check "an inherited noglob: a report left by an earlier run does not count: exits 1, saying so" says_no_report
check "an inherited noglob: a report left by an earlier run is removed" \
  test ! -e "$work/globs/target/dependency-check-report.html"

# 27-32: a pnpm-lock.yaml beside a module's pom needs a pnpm that starts
# pnpm_stub NAME EXIT: $work/stubs/NAME/pnpm, which logs its arguments, directory, key and stdin to $PNPM_LOG,
# prints a line to stdout and one to stderr, and exits EXIT
pnpm_stub() {
  mkdir -p "$work/stubs/$1"
  # shellcheck disable=SC2016 # expands when the stub runs
  printf '#!/bin/sh\necho "$* in $PWD, key=${NVD_API_KEY-unset}, stdin=$(cat)" >>"$PNPM_LOG"\necho "pnpm out"\necho "pnpm err" >&2\nexit %s\n' "$2" \
    >"$work/stubs/$1/pnpm"
  chmod +x "$work/stubs/$1/pnpm"
}
pnpm_stub goodpnpm 0
pnpm_stub badpnpm 1
# run_pnpm STUB [ENV=VALUE...]: run_audit on project pnpm with a key, text on stdin and STUB's pnpm first on
# PATH, whose log is in $pnpm_log
pnpm_log=$work/pnpm.log
run_pnpm() {
  local stub=$1
  shift
  : >"$pnpm_log"
  run_audit pnpm NVD_API_KEY=from-env PNPM_LOG="$pnpm_log" PATH="$work/stubs/$stub:$work/bin:$PATH" "$@" <<<text
}
pnpm_ran_once() { [[ $(<"$pnpm_log") == "--help in $work/pnpm, key=unset, stdin=" ]]; }
pnpm_not_run() { [[ ! -s $pnpm_log ]]; }
# refused_pnpm DIR: refused before Maven, naming DIR's lockfile, with what the stub printed
refused_pnpm() {
  refused_saying "ERROR: make audit needs pnpm for $1/pnpm-lock.yaml, but pnpm --help fails. Fix what its output names, or put a pnpm that starts on PATH (the plugin's pathToPnpm does not count). Its output:
pnpm out
pnpm err"
}
new_project pnpm git # a .git at the root must not end the search for modules
mkdir -p "$work/pnpm/api" "$work/pnpm/ui/frontend" "$work/pnpm/target/it" "$work/pnpm/node_modules/x" "$work/pnpm/checkout/.git" "$work/sibling"
for dir in api ui target/it node_modules/x checkout; do cp "$work/pnpm/pom.xml" "$work/pnpm/$dir/"; done
cp "$work/pnpm/pom.xml" "$work/sibling/pom-sibling.xml"
ln -s ../sibling "$work/pnpm/linked"
for dir in ui/frontend target/it node_modules/x checkout; do touch "$work/pnpm/$dir/pnpm-lock.yaml"; done
run_pnpm badpnpm MODULES="api ui"
check "pnpm-lock.yaml only below a module, in target/, node_modules and a nested checkout: exits 0" exited 0
check "pnpm-lock.yaml only below a module, in target/, node_modules and a nested checkout: pnpm is not run" pnpm_not_run
mkdir "$work/stubs/nofind"
printf '#!/bin/sh\nexit 127\n' >"$work/stubs/nofind/find"
chmod +x "$work/stubs/nofind/find"
run_audit pnpm NVD_API_KEY=from-env PATH="$work/stubs/nofind:$work/bin:$PATH"
check "find does not run: refused, Maven not run" \
  refused_saying "ERROR: make audit searches for modules with a pnpm-lock.yaml, but find does not run."
touch "$work/sibling/pnpm-lock.yaml"
run_pnpm badpnpm MODULES="api linked"
check "pnpm-lock.yaml in a linked module outside the root, beside a pom of another name, pnpm fails: refused with its output, Maven not run" \
  refused_pnpm linked
touch "$work/pnpm/ui/pnpm-lock.yaml"
run_pnpm badpnpm MODULES=api 'BASH_FUNC_pnpm%%=() { :; }' # an exported function named pnpm, which must not stand in
check "pnpm-lock.yaml in a module MODULES does not list, pnpm fails: refused with its output, Maven not run" refused_pnpm ./ui
run_pnpm goodpnpm MODULES="api ui"
check "pnpm-lock.yaml in a module, pnpm starts: exits 0" exited 0
check "pnpm-lock.yaml in a module, pnpm starts: it ran once, at the root, without the key or the caller's stdin" pnpm_ran_once
check "pnpm-lock.yaml in a module, pnpm starts: Maven runs, with the key" log_has key=from-env
mv "$work/pnpm/ui/pnpm-lock.yaml" "$work/pnpm/"
run_pnpm badpnpm MODULES="api ui"
check "pnpm-lock.yaml at the root, pnpm fails: refused with its output, Maven not run" refused_pnpm .

# 33-: the effective POM is read and judged before dependency-check runs, and again after it
help=$(help_plugin "$root")
plugin=org.owasp:dependency-check-maven
# call_args GOAL: the log's lines after the first line GOAL ends (the arguments after it) up to the arguments the
# wrapper (scripts/lib/mvn_checked.sh) appends, which begin at the line "-Ddevkit.args.end" in quotes
cdx=org.cyclonedx:cyclonedx-maven-plugin:makeAggregateBom
call_args() { awk -v goal="$1" 'found && /^"-Ddevkit.args.end"$/ {exit} found {print} $0 ~ goal"$" {found = 1}' "$log"; }
line_of() { grep -nxF -- "$1" "$log" | head -n1 | cut -d: -f1; }
helped_first() { local h a; h=$(line_of "$help:effective-pom") a=$(line_of "$plugin:aggregate") && [[ -n $h && -n $a ]] && ((h < a)); }
# forced_args [EXCLUDED]: what both calls get after their goals, from audit.py's SETTINGS and INTERNAL: -DfailBuildOnCVSS=0, each
# setting at its default, each internal key at its value, -Dartifact=, the output and the suppression file (their paths replaced),
# then the SBOM's arguments, -DexcludeArtifactId= with EXCLUDED
forced_args() {
  python3 -I - "$root/scripts/java" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import audit
print("-DfailBuildOnCVSS=0")
for s in audit.SETTINGS:
    print(f"-D{s.prop}={s.default}")
for i in audit.INTERNAL:
    print(f"-D{i.key}={i.value}")
print("-Dartifact=\n-Doutput=\n-DsuppressionFile=")
print("-DoutputFormat=json\n-DoutputName=bom\n-DoutputDirectory=\n-DoutputReactorProjects=false")
print("-Dcyclonedx.skip=false\n-Dcyclonedx.skipAttach=true\n-DexcludeTypes=\n-DexcludeGroupId=")
PY
  echo "-DexcludeArtifactId=${1-}"
}
# args_of GOAL: the arguments after GOAL, the paths of the output, the suppression file and the SBOM's directory replaced
args_of() { call_args "$1" | sed 's|^-Doutput=.*|-Doutput=|; s|^-DsuppressionFile=.*|-DsuppressionFile=|; s|^-DoutputDirectory=.*|-DoutputDirectory=|'; }
forced_after() { [[ $(args_of "$1") == "$(forced_args "${2-}")" ]]; }
# the first call's arguments after the SBOM goal, with the second's after dependency-check's, the paths included
same_arguments() { [[ $(call_args "$cdx") == "$(call_args "$plugin:aggregate")" && -n $(call_args "$cdx") ]]; }
# the first call has the help plugin's goal and the SBOM's, in that order, the second the help plugin's and dependency-check's,
# and no other call has either of the last two
one_run_two_goals() {
  [[ $(grep -c -xF -- "$help:effective-pom" "$log") == 2 && $(grep -c -xF -- "$plugin:aggregate" "$log") == 1 &&
    $(grep -c -xF -- "$cdx" "$log") == 1 &&
    $(grep -B1 -xF -- "$plugin:aggregate" "$log" | head -n1) == "$help:effective-pom" &&
    $(grep -B1 -xF -- "$cdx" "$log" | head -n1) == "$help:effective-pom" ]]
}
same_environment() { [[ $(grep -c -xF 'effective-key=from-env' "$log") == 2 && $(grep -c -xF 'key=from-env' "$log") == 2 ]]; }
# the file of the first call is gone, after its judgement, before the second call writes its own
no_file_between() { [[ $(grep -c -xF 'output-before=no' "$log") == 2 ]]; }
first_run_without_old_report() { [[ $(grep -m1 '^report-before=' "$log") == report-before=no ]]; }
# refused_before_audit TEXT...: exit 1, stderr says each TEXT, and dependency-check did not run
refused_before_audit() {
  local text
  [[ $rc == 1 ]] || return
  for text in "$@"; do [[ $err == *"$text"* ]] || return; done
  [[ $err != *Traceback* ]] && ! log_has "$plugin:aggregate"
}
# refused_after_audit TEXT...: the same, but dependency-check ran, and the run does not say it completed
refused_after_audit() {
  local text
  [[ $rc == 1 ]] || return
  for text in "$@"; do [[ $err == *"$text"* ]] || return; done
  [[ $err != *Traceback* && $(<"$out") != *"Dependency-check completed"* ]] && log_has "$plugin:aggregate"
}
# in_no_output TEXT: TEXT is in neither stderr nor stdout
in_no_output() { [[ $err != *"$1"* ]] && ! grep -qF -- "$1" "$out"; }
ran_audit() { [[ $rc == 0 ]] && log_has "$plugin:aggregate"; }
refused_saying_before_maven() { [[ $rc == 1 && $err == *"ERROR: [[java.audit.skipped]] in devkit.toml entry 2"* ]] && maven_not_run; }
# no_leftover: the directory of the effective POM's output is gone
no_leftover() { local out; out=$(sed -n 's/^output=//p' "$log" | tail -n1); [[ -n $out && ! -e ${out%/*} ]]; }
# pom_file NAME XML: $work/NAME.xml
pom_file() { printf '%s\n' "$2" >"$work/$1.xml"; }
# project G:A [PARENT [BUILD [BODY]]]: a <project> element of the effective POM
project() {
  printf '<project><groupId>%s</groupId><artifactId>%s</artifactId>%s<build>%s</build>%s</project>' \
    "${1%%:*}" "${1#*:}" "${2:+<parent><groupId>${2%%:*}</groupId><artifactId>${2#*:}</artifactId></parent>}" "${3-}" "${4-}"
}
dir=$work/effective
pom_file clean "$(project my.app:my-app)"
new_project effective
run_audit effective NVD_API_KEY=from-env MVN_EFFECTIVE="$work/clean.xml"
check "effective-pom: a clean build passes" exited 0
check "effective-pom: the help plugin's effective-pom runs before dependency-check" helped_first
check "effective-pom: the first call's arguments after its goals are the forced ones, in audit.py's order" forced_after "$cdx"
check "effective-pom: the second call's arguments after the goals are the forced ones, in audit.py's order" forced_after "$plugin:aggregate"
check "effective-pom: both calls have the very same arguments after their goals, the SBOM's and the suppression file among them" same_arguments
check "effective-pom: the help plugin's goal comes first in each call, the SBOM's goal in the first, dependency-check's in the second" one_run_two_goals
check "effective-pom: both calls have the NVD key in their environment" same_environment
check "effective-pom: the first call's file is removed after its judgement, before the second call" no_file_between
check "effective-pom: its temporary directory is gone after a pass" no_leftover
mkdir -p "$dir/target"
touch "$dir/target/dependency-check-report.html"
run_audit effective NVD_API_KEY=from-env
check "an old report is gone before the first Maven call" first_run_without_old_report
pom_file foreign "$(project my.app:foreign)"
run_audit effective NVD_API_KEY=from-env MVN_EFFECTIVE="$work/foreign.xml"
check "an effective POM with a project that is no pom of the build fails before dependency-check runs" \
  refused_before_audit "ERROR: module my.app:foreign matches no pom of the project"
pom_file twins "<projects>$(project my.app:my-app)$(project my.app:my-app)</projects>"
run_audit effective NVD_API_KEY=from-env MVN_EFFECTIVE="$work/twins.xml"
check "two projects of one groupId:artifactId fail before dependency-check runs" \
  refused_before_audit "ERROR: the effective POM holds two projects named my.app:my-app"
root_skip='<plugins><plugin><groupId>org.owasp</groupId><artifactId>dependency-check-maven</artifactId><configuration><skipArtifactType>jar</skipArtifactType><nvdApiKey>sentinel-secret</nvdApiKey></configuration></plugin></plugins>'
pom_file refused "$(project my.app:my-app '' "$root_skip")"
run_audit effective NVD_API_KEY=from-env MVN_EFFECTIVE="$work/refused.xml"
check "a setting of the root fails before dependency-check runs: exit 1, the ERROR line, no aggregate goal" \
  refused_before_audit "ERROR: the root module my.app:my-app sets skipArtifactType"
check "a setting of the root fails: the project's own NVD key is in no output" in_no_output sentinel-secret
check "a setting of the root fails: the temporary directory is gone" no_leftover

# a reactor: the root lists the module, whose pom is on disk
mkdir -p "$dir/mod"
printf '<project><groupId>my.app</groupId><artifactId>mod</artifactId></project>\n' >"$dir/mod/pom.xml"
sed -i 's|</project>|<modules><module>mod</module></modules></project>|' "$dir/pom.xml"
skip_property='<properties><dependency-check.skip>true</dependency-check.skip></properties>'
pom_file skipmod "<projects>$(project my.app:my-app '' '' '<modules><module>mod</module></modules>')$(project my.app:mod my.app:my-app '' "$skip_property")</projects>"
run_audit effective NVD_API_KEY=from-env MVN_EFFECTIVE="$work/skipmod.xml"
check "a skipped module nothing accepts fails before dependency-check runs" \
  refused_before_audit "ERROR: module my.app:mod skips dependency-check"
# the second call's effective POM differs from the first's, as a model that changes with what dependency-check sees would
run_audit effective NVD_API_KEY=from-env MVN_EFFECTIVE="$work/clean.xml" MVN_EFFECTIVE2="$work/skipmod.xml"
check "a second effective POM that skips a module fails after dependency-check ran, saying so, with no completion line" \
  refused_after_audit "ERROR: module my.app:mod skips dependency-check"
check "a second effective POM that fails: the temporary directory is gone" no_leftover

printf '[[java.audit.skipped]]\nmodule = "my.app:mod"\nreason = "test data only"\n' >>"$work/effective/devkit.toml"
run_audit effective NVD_API_KEY=from-env MVN_EFFECTIVE="$work/skipmod.xml"
check "a skipped module an entry accepts passes, and dependency-check runs" ran_audit
check "a skipped module an entry accepts passes: its reason is printed" grep -qF 'my.app:mod: test data only' "$out"
printf '[[java.audit.skipped]]\nmodule = "my.app:mod"\nreason = " "\n' >>"$work/effective/devkit.toml"
run_audit effective NVD_API_KEY=from-env MVN_EFFECTIVE="$work/skipmod.xml"
check "an invalid entry is refused before any Maven run" refused_saying_before_maven

new_project effectivefail
run_audit effectivefail NVD_API_KEY=from-env MVN_EFFECTIVE_FAIL=1
check "a failing effective-pom fails the target with Maven's output visible, dependency-check not run" \
  refused_before_audit "maven could not describe the build" "ERROR: Maven could not write the effective POM"
check "a failing effective-pom: the temporary directory is gone" no_leftover
printf 'not xml' >"$work/garbage.xml"
run_audit effectivefail NVD_API_KEY=from-env MVN_EFFECTIVE="$work/garbage.xml"
check "an effective POM that is not XML fails with an ERROR line, no traceback, dependency-check not run" \
  refused_before_audit "ERROR: devkit cannot read the effective POM"

# OSV: the SBOM the first Maven run wrote is scanned (scripts/java/osv.sh) after the effective POM's judgement and before
# dependency-check; a finding lets dependency-check run and fails the target at the end, a scan that could not be judged stops
# before it with 2
# last_line: the last line of stderr
last_line() { printf '%s\n' "${err##*$'\n'}"; }
# stopped_with_2 TEXT...: exit 2, stderr says each TEXT, and dependency-check did not run
stopped_with_2() {
  local text
  [[ $rc == 2 ]] || return
  for text in "$@"; do [[ $err == *"$text"* ]] || return; done
  [[ $err != *Traceback* && $(<"$out") != *"Dependency-check completed"* ]] && ! log_has "$plugin:aggregate"
}
# no_temp: every temporary directory the run made is gone
no_temp() { [[ -z $(ls -A "$work/tmp") ]]; }
# no_key_in LOG: LOG shows the stub saw no key, and nowhere the key's value
no_key_in() { grep -qx 'key=unset' "$1" && ! grep -qF -- from-env "$1"; }
scanned_once() { [[ $(grep -c '^args=' "$scan_log") == 1 ]]; }
# helpers of the cases below
rc_is() { [[ $rc == "$1" ]]; }
# last_line_is TEXT: the last line of stderr starts with TEXT
last_line_is() { [[ $(last_line) == "$1"* ]]; }
err_has() { [[ $err == *"$1"* ]]; }
# all_in FILE TEXT...: FILE has each TEXT as a fixed string
all_in() {
  local file=$1 text
  shift
  for text in "$@"; do grep -qF -- "$text" "$file" || return; done
}
# count_is N LINE: the log holds LINE exactly N times
count_is() { [[ $(grep -c -xF -- "$2" "$log") == "$1" ]]; }
both_named() { rc_is 3 && last_line_is "ERROR: the OSV check failed too" && err_has "ERROR: dependency-check failed (exit 3"; }
stale_fails() { rc_is 1 && err_has "stale [[java.audit.accepted]] entry" && log_has "$plugin:aggregate"; }
before_download() { rc_is 1 && ! grep -qF all.zip "$curl_log" && [[ ! -s $scan_log ]]; }
toml_ignored() { grep -qx config-size=0 "$scan_log" && ! grep -qF "cwd=$work/osvtoml" "$scan_log"; }
no_database_download() { ! grep -qF all.zip "$curl_log"; }

new_project osv
run_audit osv NVD_API_KEY=from-env
check "osv: a clean scan passes and dependency-check runs" ran_audit
check "osv: it prints the database's Last-Modified" grep -qxF 'OSV database: Maven/all.zip, Last-Modified: Fri, 18 Dec 2026 23:48:30 GMT' "$out"
check "osv: it prints the judgement" grep -qF 'OSV: 1 package matched, no finding' "$out"
check "osv: the scanner ran once, offline, over all packages, on bom.json" \
  grep -qE '^args=scan source --offline --format json --all-packages --output-file [^ ]+/report.json --config [^ ]+/empty.toml -L [^ ]+/bom.json$' "$scan_log"
check "osv: the scanner ran before Maven's second run" grep -qx 'maven-runs=1' "$scan_log"
check "osv: the scanner got the database as a file in its cache directory" grep -qx 'database=present' "$scan_log"
check "osv: the key is in no environment of curl" no_key_in "$curl_log"
check "osv: the key is in no environment of the scanner" no_key_in "$scan_log"
check "osv: the key is in the environment of both Maven runs" same_environment
check "osv: curl downloads the Maven ecosystem's archive over https, with a timeout, a size cap and retries" \
  grep -qE "^args=.*--proto =https .*--connect-timeout 10 --max-time [0-9]+ --max-filesize 500M --retry 3 .*https://osv-vulnerabilities.storage.googleapis.com/Maven/all.zip$" "$curl_log"
check "osv: every temporary directory is gone after a pass" no_temp

# a finding fails, but dependency-check runs; it and OSV fail the target separately
run_audit osv NVD_API_KEY=from-env REPORT_FILE="$REPORT_FINDING" SCAN_RC=1
check "osv: a finding exits 1 and dependency-check still runs" rc_is 1
check "osv: a finding: dependency-check ran" log_has "$plugin:aggregate"
check "osv: a finding: it is named, with its aliases" err_has 'lib:x 1.0: GHSA-aaaa-bbbb-cccc (aliases CVE-2026-1; score 7.5)'
check "osv: a finding: stdout says dependency-check follows" grep -qF 'The OSV check failed (above); dependency-check runs next' "$out"
check "osv: a finding: the report line of dependency-check is printed" grep -qF 'Dependency-check completed.' "$out"
check "osv: a finding: the last line says OSV failed it" last_line_is 'ERROR: make audit fails: the OSV check failed'
check "osv: a finding: dependency-check read the same rules and arguments" same_arguments
check "osv: a finding: every temporary directory is gone" no_temp
run_audit osv NVD_API_KEY=from-env REPORT_FILE="$REPORT_FINDING" SCAN_RC=1 MVN_AGG_FAIL=1
check "osv: a finding and a failing dependency-check: Maven's status, both sources named, OSV's last" \
  both_named
run_audit osv NVD_API_KEY=from-env MVN_AGG_FAIL=1
check "osv: a failing dependency-check alone keeps failing, the last line naming it" last_line_is "ERROR: dependency-check failed (exit 3"

# accepted: passes; dependency-check gets the project's rules and one for the finding, in the file both runs name
new_project osvaccepted
printf '[[java.audit.accepted]]\npackage = "lib:x"\nid = "CVE-2026-1"\nreason = "not reachable"\n' >>"$work/osvaccepted/devkit.toml"
printf '<suppressions xmlns="https://jeremylong.github.io/DependencyCheck/dependency-suppression.1.3.xsd">%s</suppressions>\n' "$supp_rule" \
  >"$work/osvaccepted/dependency-check-suppression.xml"
run_audit osvaccepted NVD_API_KEY=from-env REPORT_FILE="$REPORT_FINDING" SCAN_RC=1
check "osv: an accepted finding passes, and dependency-check runs" ran_audit
check "osv: an accepted finding: its reason is printed" grep -qF 'not reachable' "$out"
check "osv: an accepted finding: dependency-check reads the file OUT, which holds a rule for each id of it" \
  all_in "$log.supp2" "<cve>CVE-2026-1</cve>" "<vulnerabilityName>GHSA-aaaa-bbbb-cccc</vulnerabilityName>" "pkg:maven/lib/x@1.0"
check "osv: an accepted finding: OUT holds the project's rule too" grep -qF "$supp_rule" "$log.supp2"
check "osv: an accepted finding: OUT does not exist in the first run" test ! -e "$log.supp1"
check "osv: an accepted finding: both runs name one file" not_project_suppression "$work/osvaccepted"
check "osv: an accepted finding: the scanner got no config of the project's" grep -qx 'config-size=0' "$scan_log"
run_audit osvaccepted NVD_API_KEY=from-env
check "osv: a stale accepted entry fails, saying so, after dependency-check ran" \
  stale_fails

# a scan that could not be judged stops with 2 before dependency-check
new_project osvstop
run_audit osvstop NVD_API_KEY=from-env CURL_FAIL=1
check "osv: a failing download stops with 2 before dependency-check" stopped_with_2 "cannot download the OSV database" "dependency-check was not run"
check "osv: a failing download: the scanner did not run" test ! -s "$scan_log"
check "osv: a failing download: every temporary directory is gone" no_temp
check "osv: a failing download: the last line says what it was" grep -qF 'dependency-check was not run' <<<"$(last_line)"
run_audit osvstop NVD_API_KEY=from-env CURL_ZIP="$work/notzip"
check "osv: a damaged database stops with 2 before dependency-check" stopped_with_2 "the OSV database is no zip archive"
check "osv: a damaged database: the scanner did not run" test ! -s "$scan_log"
run_audit osvstop NVD_API_KEY=from-env SCAN_RC=127
check "osv: a scanner that exits 127 stops with 2 before dependency-check" stopped_with_2 "osv-scanner failed (exit 127"
run_audit osvstop NVD_API_KEY=from-env SCAN_RC=3
check "osv: a scanner that exits 3 stops with 2 before dependency-check" stopped_with_2 "osv-scanner failed (exit 3"
run_audit osvstop NVD_API_KEY=from-env MVN_NO_SBOM=1
check "osv: a missing SBOM stops with 2 before dependency-check" stopped_with_2 "dependency-check was not run"
check "osv: a missing SBOM: the scanner was asked for it, and no report was judged" grep -qE '^args=.* -L [^ ]+/bom.json$' "$scan_log"
check "osv: a missing SBOM: every temporary directory is gone" no_temp
mv "$scanner" "$scanner.away"
mv "${scanner%/*}" "${scanner%/*}.away"
run_audit osvstop NVD_API_KEY=from-env CURL_FAIL=1
mv "${scanner%/*}.away" "${scanner%/*}"
mv "$scanner.away" "$scanner"
check "osv: a scanner that cannot be installed stops with 2 before dependency-check" stopped_with_2 "cannot install osv-scanner"
check "osv: a scanner that cannot be installed: no database was fetched" no_database_download

# the effective POM's refusal comes before any OSV download
pom_file refused2 "$(project my.app:my-app '' "$root_skip")"
run_audit osvstop NVD_API_KEY=from-env MVN_EFFECTIVE="$work/refused2.xml"
check "osv: a refusal of the effective POM comes before any download or scan" before_download

# an osv-scanner.toml in the project has no say: the scanner runs elsewhere, with an empty config of devkit's
new_project osvtoml
printf '[[PackageOverrides]]\nname = "x"\nignore = true\n' >"$work/osvtoml/osv-scanner.toml"
run_audit osvtoml NVD_API_KEY=from-env REPORT_FILE="$REPORT_FINDING" SCAN_RC=1
check "osv: an osv-scanner.toml in the project has no effect: the finding fails" rc_is 1
check "osv: an osv-scanner.toml in the project has no effect: the scanner's config is empty and its directory not the project's" \
  toml_ignored
not_elsewhere() { ! grep -qx db=/elsewhere "$scan_log" && grep -qx database=present "$scan_log"; }
# an OSV_ variable of the environment does not reach the scanner, which gets its own database directory
run_audit osvtoml NVD_API_KEY=from-env OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY=/elsewhere REPORT_FILE="$REPORT_CLEAN"
check "osv: an OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY of the caller is replaced" not_elsewhere

# the narrowing -D of cyclonedx-maven-plugin's properties in MAVEN_ARGS are overridden by the arguments both runs get
new_project osvnarrow
run_audit osvnarrow NVD_API_KEY=from-env
check "osv: without an accepted module, -DexcludeArtifactId= is empty in both runs" count_is 2 -DexcludeArtifactId=
printf '[[java.audit.skipped]]\nmodule = "my.app:mod"\nreason = "test data only"\n' >>"$work/osvnarrow/devkit.toml"
pom_file narrowmod "<projects>$(project my.app:my-app '' '' '<modules><module>mod</module></modules>')$(project my.app:mod my.app:my-app '' "$skip_property")</projects>"
mkdir -p "$work/osvnarrow/mod"
printf '<project><groupId>my.app</groupId><artifactId>mod</artifactId></project>\n' >"$work/osvnarrow/mod/pom.xml"
sed -i 's|</project>|<modules><module>mod</module></modules></project>|' "$work/osvnarrow/pom.xml"
run_audit osvnarrow NVD_API_KEY=from-env MVN_EFFECTIVE="$work/narrowmod.xml"
check "osv: an accepted skipped module's artifactId is excluded from the SBOM in both runs" count_is 2 -DexcludeArtifactId=mod

# a -DsuppressionFile of the project would be replaced by the forced one: refused before Maven, naming where it is
supp_msg() { [[ $rc == 1 && $err == "ERROR: -DsuppressionFile in $1 no longer has an effect: make audit passes its own suppression file. To fix: move that file's rules to dependency-check-suppression.xml at the root, and remove the argument." ]] && maven_not_run; }
new_project suppargs
run_audit suppargs NVD_API_KEY=from-env MAVEN_ARGS="-B -DsuppressionFile=x.xml"
check "-DsuppressionFile in MAVEN_ARGS: refused naming MAVEN_ARGS, Maven not run" supp_msg MAVEN_ARGS
run_audit suppargs NVD_API_KEY=from-env MAVEN_ARGS="-DsuppressionFile -B"
check "a bare -DsuppressionFile in MAVEN_ARGS: refused naming MAVEN_ARGS, Maven not run" supp_msg MAVEN_ARGS
run_audit suppargs NVD_API_KEY=from-env MAVEN_ARGS="-DsuppressionFiles=x.xml"
check "-DsuppressionFiles in MAVEN_ARGS is another parameter: exits 0" exited 0
mkdir "$work/suppargs/.mvn"
printf -- '-B\n-DsuppressionFile=x.xml\n' >"$work/suppargs/.mvn/maven.config"
run_audit suppargs NVD_API_KEY=from-env
check "-DsuppressionFile in .mvn/maven.config: refused naming it, Maven not run" supp_msg .mvn/maven.config
run_audit suppargs NVD_API_KEY=from-env MAVEN_ARGS=-DsuppressionFile=y.xml
check "-DsuppressionFile in both: refused naming both, Maven not run" supp_msg "MAVEN_ARGS and .mvn/maven.config"
printf -- '-B\r\n-DsuppressionFile=x.xml\r\n' >"$work/suppargs/.mvn/maven.config"
run_audit suppargs NVD_API_KEY=from-env
check "-DsuppressionFile on a CRLF line of .mvn/maven.config: refused naming it, Maven not run" supp_msg .mvn/maven.config
rm "$work/suppargs/.mvn/maven.config"
run_audit suppargs NVD_API_KEY=from-env MAVEN_ARGS=$'-B\t-DsuppressionFile=x.xml\n-e'
check "-DsuppressionFile between a tab and a newline in MAVEN_ARGS: refused naming MAVEN_ARGS, Maven not run" supp_msg MAVEN_ARGS
printf -- '-B\n# -DsuppressionFile=x.xml\n-Dfoo=a -DsuppressionFile=b\n' >"$work/suppargs/.mvn/maven.config"
run_audit suppargs NVD_API_KEY=from-env
check "a commented-out -DsuppressionFile, and one inside another argument's line, in .mvn/maven.config: Maven reads neither, exits 0" exited 0

# the frontend's npm licenses (scripts/java/frontend_licenses.sh), where FRONTEND_DIR is set: before the first Maven run; a
# failure lets OSV and dependency-check run and fails the target at the end
offender_line='ERROR: highcharts 12.0.0: license non-standard (no SPDX id), not allowed in devkit.toml'
licenses_failed='ERROR: make audit fails: the frontend license check failed (above, before Maven ran).'
# license_args: the license scan's one command line, with what allowlist prints for the project
license_args() {
  local allowed
  allowed=$(cd "$work/lic" && python3 -I "$root/scripts/java/frontend_licenses.py" allowlist) && [[ $allowed == *,Python-2.0 ]] &&
    grep -qxF "args=scan source --licenses=$allowed --x-disable-plugins vulnmatch/osvdev --format json --all-packages --config empty.toml --output-file report.json -L $1" "$license_log"
}
# in_private_directory: the license scan ran once, in a directory of its own, which the run made and removed
in_private_directory() { [[ $(grep -c '^args=' "$license_log") == 1 ]] && grep -q "^cwd=$work/tmp/" "$license_log" && no_temp; }
license_not_run() { [[ ! -s $license_log ]]; }
# failed_at_end: exit 1, dependency-check ran and completed, the last line says the license check failed
failed_at_end() { rc_is 1 && log_has "$plugin:aggregate" && grep -qF 'Dependency-check completed.' "$out" && [[ $(last_line) == "$licenses_failed" ]]; }

new_project lic
printf '[frontend.licenses]\nallowed = ["Python-2.0"]\n' >>"$work/lic/devkit.toml"
echo 'package-lock of lic' >"$work/lic/package-lock.json"
run_audit lic NVD_API_KEY=from-env FRONTEND_DIR=.
check "licenses: a clean check passes and dependency-check runs" ran_audit
check "licenses: it prints the judgement, naming the lockfile" \
  grep -qxF 'Frontend licenses: 1 package of ./package-lock.json, none outside the allowed licenses.' "$out"
check "licenses: the scanner's arguments, with the project's allowed license" license_args package-lock.json
check "licenses: without a pnpm-lock.yaml it reads package-lock.json" grep -qxF 'lockfile=package-lock of lic' "$license_log"
check "licenses: the scanner ran before Maven" grep -qx 'maven-runs=0' "$license_log"
check "licenses: the scanner's config is empty" grep -qx 'config-size=0' "$license_log"
check "licenses: the key is in no environment of the scanner" no_key_in "$license_log"
check "licenses: the scanner ran in a temporary directory, which is gone" in_private_directory
echo 'pnpm-lock of lic' >"$work/lic/pnpm-lock.yaml"
run_audit lic NVD_API_KEY=from-env FRONTEND_DIR=. PATH="$work/stubs/goodpnpm:$work/bin:$PATH" PNPM_LOG="$pnpm_log"
check "licenses: a pnpm-lock.yaml beside package-lock.json is the one read" grep -qxF 'lockfile=pnpm-lock of lic' "$license_log"
check "licenses: the pnpm-lock.yaml is the -L argument" license_args pnpm-lock.yaml
rm "$work/lic/pnpm-lock.yaml"
run_audit lic NVD_API_KEY=from-env
check "licenses: without FRONTEND_DIR dependency-check runs" ran_audit
check "licenses: without FRONTEND_DIR no license scan" license_not_run

run_audit lic NVD_API_KEY=from-env FRONTEND_DIR=. LICENSE_REPORT="$REPORT_OFFENDER" LICENSE_RC=1
check "licenses: an offender fails the target after dependency-check ran, the last line saying so" failed_at_end
check "licenses: an offender is named" err_has "$offender_line"
check "licenses: an offender alone: OSV is not said to have failed" not_grep 'OSV check failed' <(printf '%s\n' "$err")
run_audit lic NVD_API_KEY=from-env FRONTEND_DIR=. LICENSE_RC=127
check "licenses: a scanner that exits 127, with a clean report, fails the target after dependency-check ran" failed_at_end
check "licenses: a scanner that exits 127 is said so" err_has "osv-scanner failed (exit 127"
both_failed() { rc_is 1 && log_has "$plugin:aggregate" && [[ $err == *"ERROR: make audit fails: the OSV check failed"*$'\n'"$licenses_failed" ]]; }
run_audit lic NVD_API_KEY=from-env FRONTEND_DIR=. LICENSE_REPORT="$REPORT_OFFENDER" LICENSE_RC=1 REPORT_FILE="$REPORT_FINDING" SCAN_RC=1
check "licenses: an offender and an OSV finding: both named at the end" both_failed
run_audit lic NVD_API_KEY=from-env FRONTEND_DIR=. LICENSE_RC=127 REPORT_FILE="$REPORT_FINDING" SCAN_RC=1
check "licenses: a scanner that exits 127 and an OSV finding: both named at the end" both_failed
# the other ways the target ends name the license failure too
run_audit lic NVD_API_KEY=from-env FRONTEND_DIR=. LICENSE_RC=127 SCAN_RC=127
check "licenses: an OSV scan that stops the target names the license failure too" stopped_with_2 "dependency-check was not run" "$licenses_failed"
run_audit lic NVD_API_KEY=from-env FRONTEND_DIR=. LICENSE_RC=127 MVN_AGG_FAIL=1
dc_and_licenses_named() { rc_is 3 && err_has "ERROR: dependency-check failed (exit 3" && [[ $(last_line) == "$licenses_failed" ]]; }
check "licenses: a failing dependency-check keeps its status and names the license failure too" dc_and_licenses_named

run_audit lic NVD_API_KEY=from-env FRONTEND_DIR=nowhere
check "licenses: a FRONTEND_DIR that is no directory fails the target after dependency-check ran" failed_at_end
check "licenses: a FRONTEND_DIR that is no directory is said so" err_has "FRONTEND_DIR names no directory this user can enter"
mkdir "$work/lic/bare"
run_audit lic NVD_API_KEY=from-env FRONTEND_DIR=bare
check "licenses: no lockfile passes" ran_audit
check "licenses: no lockfile is said so" \
  grep -qxF 'Frontend licenses: bare has no pnpm-lock.yaml or package-lock.json, so the licenses of its npm packages are not checked.' "$out"
check "licenses: no lockfile: no license scan" license_not_run
mkdir "$work/lic/-a:b,c"
echo 'lockfile of an odd directory' >"$work/lic/-a:b,c/pnpm-lock.yaml"
run_audit lic NVD_API_KEY=from-env FRONTEND_DIR=-a:b,c
check "licenses: a directory with a leading dash, a colon and a comma: its lockfile is read" \
  grep -qxF 'lockfile=lockfile of an odd directory' "$license_log"
check "licenses: a directory with a leading dash, a colon and a comma: the scanner gets the bare name" license_args pnpm-lock.yaml

printf '[frontend.licenses]\nallowed = ["Python-2.0"]\n[[frontend.licenses.accepted]]\npackage = "a"\nlicense = "UNKNOWN"\nreason = "r"\n' \
  >>"$work/lic/devkit.toml.accepted"
cp "$work/lic/devkit.toml" "$work/lic/devkit.toml.saved"
printf '[devkit]\nversion = "v%s"\n' "$version" | cat - "$work/lic/devkit.toml.accepted" >"$work/lic/devkit.toml"
run_audit lic NVD_API_KEY=from-env FRONTEND_DIR=bare
check "licenses: accepted entries without a lockfile fail the target after dependency-check ran" failed_at_end
check "licenses: accepted entries without a lockfile are said so" err_has "accepts 1 package license, but bare has no pnpm-lock.yaml"
cp "$work/lic/devkit.toml.saved" "$work/lic/devkit.toml"

run_audit lic NVD_API_KEY=from-env FRONTEND_DIR=. MVN_EFFECTIVE_FAIL=1 LICENSE_RC=127
maven_failed_and_licenses_named() {
  rc_is 1 && err_has "ERROR: Maven could not write the effective POM" && ! log_has "$plugin:aggregate" && [[ $(last_line) == "$licenses_failed" ]]
}
check "licenses: a failing first Maven run names the license failure last" maven_failed_and_licenses_named

run_audit lic NVD_API_KEY=from-env FRONTEND_DIR=. OSV_SCANNER_OFFLINE=true
offline_unset() { grep -qx offline=unset "$license_log" && grep -qx offline=unset "$scan_log"; }
check "licenses: an OSV_SCANNER_OFFLINE of the caller reaches neither scan" offline_unset

# an interrupt during the scanner's download: audit.sh in a process group of its own, which the curl stub signals
own_group='import os, signal, sys; signal.signal(signal.SIGINT, signal.SIG_DFL); os.setsid(); os.execv(sys.argv[1], sys.argv[1:])'
mv "${scanner%/*}" "${scanner%/*}.away"
run_audit lic NVD_API_KEY=from-env FRONTEND_DIR=. CURL_INT=1 python3 -c "$own_group"
rm -rf "${scanner%/*}"
mv "${scanner%/*}.away" "${scanner%/*}"
interrupted() { rc_is 1 && grep -qF osv-scanner/releases/ "$curl_log" && maven_not_run && no_temp; }
check "licenses: an interrupt during the license step's download ends the target before Maven" interrupted

not_set='Frontend licenses: FRONTEND_DIR is not set, so the licenses of the npm packages in the modules'\'' pnpm-lock.yaml are not checked.'
run_pnpm goodpnpm
check "licenses: without FRONTEND_DIR, a module's pnpm-lock.yaml is said to be unchecked" grep -qxF "$not_set" "$out"
check "licenses: without FRONTEND_DIR, a module's pnpm-lock.yaml: dependency-check runs" ran_audit
run_audit env NVD_API_KEY=from-env
check "licenses: without FRONTEND_DIR and without a pnpm-lock.yaml nothing is said of licenses" not_grep 'Frontend licenses' "$out"

# the script's own statuses: 1 where the project has to act, 2 where the check was not made
# run_licenses [ENV=VALUE...] DIR: frontend_licenses.sh DIR in project lic; leaves $rc and $err
run_licenses() {
  license_log=$work/direct.licenses
  : >"$license_log"
  rm -rf "$work/tmp"
  mkdir "$work/tmp"
  rc=0
  err=$(cd "$work/lic" && env "${@:1:$#-1}" DEVKIT="$root" PATH="$work/bin:$PATH" MVN_LOG="$work/direct.mvn" SCAN_LOG="$work/direct" \
    TMPDIR="$work/tmp" "$root/scripts/java/frontend_licenses.sh" "${!#}" 2>&1 >/dev/null) || rc=$?
}
run_licenses NVD_API_KEY=from-env .
check "licenses script: a clean check exits 0" rc_is 0
check "licenses script: the scanner does not see the key" no_key_in "$license_log"
run_licenses LICENSE_REPORT="$REPORT_OFFENDER" LICENSE_RC=1 .
check "licenses script: an offender exits 1" rc_is 1
run_licenses LICENSE_RC=127 .
check "licenses script: a scanner that exits 127 exits 2" rc_is 2
check "licenses script: a scanner that exits 127: every temporary directory is gone" no_temp
run_licenses nowhere
check "licenses script: no directory exits 1" rc_is 1
mkdir "$work/lic/dangling"
ln -s nothing "$work/lic/dangling/pnpm-lock.yaml"
run_licenses dangling
check "licenses script: a pnpm-lock.yaml that links to nothing exits 2" rc_is 2
echo 'a package-lock' >"$work/lic/dangling/package-lock.json"
run_licenses dangling
check "licenses script: a pnpm-lock.yaml that links to nothing beside a package-lock.json exits 2" rc_is 2
check "licenses script: a pnpm-lock.yaml that links to nothing: the package-lock.json is not scanned instead" license_not_run
if [[ $(id -u) != 0 ]]; then # root enters a directory whatever its mode
  mkdir "$work/lic/closed"
  chmod a-x "$work/lic/closed"
  run_licenses closed
  chmod u+x "$work/lic/closed"
  check "licenses script: a directory that cannot be entered exits 1" rc_is 1
fi
mkdir "$work/lic/notafile" "$work/lic/notafile/pnpm-lock.yaml"
run_licenses notafile
check "licenses script: a lockfile that cannot be copied exits 2" rc_is 2
check "licenses script: a lockfile that cannot be copied: every temporary directory is gone" no_temp
mv "${scanner%/*}" "${scanner%/*}.away"
run_licenses CURL_FAIL=1 .
mv "${scanner%/*}.away" "${scanner%/*}"
check "licenses script: a scanner that cannot be installed exits 2" rc_is 2
printf '[frontend.licenses]\nallowed = "MIT"\n' >"$work/lic/devkit.toml"
mv "${scanner%/*}" "${scanner%/*}.away"
run_licenses CURL_FAIL=1 .
mv "${scanner%/*}.away" "${scanner%/*}"
check "licenses script: an invalid [frontend.licenses] exits 1, before the scanner's download" rc_is 1
check "licenses script: an invalid [frontend.licenses]: no scan" license_not_run

[[ $fails == 0 ]]
