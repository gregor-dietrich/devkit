#!/bin/bash

set -euo pipefail

cd "$PROJECT_ROOT"

# NVD API key: environment first, else .env.build (kept out of .env, which docker-compose hands to
# the app container). The file holds the key and one `git add -A` would commit it, so where git
# answers for this directory the file is read only when git ignores it, and a tracked file never is;
# where git reports no repository it is read unchecked; where git cannot answer (dubious ownership,
# no git) it is not read. Every CR goes first (a CRLF file's blank line would run a carriage return
# as a command); the rest runs as shell code, so `export`, quotes and comments behave as in any
# shell file.
# check_env_build: exit 1, saying why, unless .env.build may be read. git's answer is its stdout
# alone (GIT_TRACE writes to stderr on success too); its message is asked for only once it failed,
# in English, as the text is matched, and its first line names the reason.
check_env_build() {
    local inside why
    inside=$(git rev-parse --is-inside-work-tree 2>/dev/null) || {
        why=$(LC_ALL=C git rev-parse --is-inside-work-tree 2>&1 >/dev/null) || :
        [[ $why == *"not a git repository"* ]] && return 0
        echo "ERROR: git cannot say whether it ignores .env.build, which holds the NVD API key (${why%%$'\n'*}); set NVD_API_KEY in the environment instead." >&2
        exit 1
    }
    # false: inside a .git directory or a bare repository, with no work tree to commit the file from.
    [[ $inside != false ]] || return 0
    if git ls-files --error-unmatch -- .env.build >/dev/null 2>&1; then
        echo "ERROR: git tracks .env.build, which holds the NVD API key; run git rm --cached .env.build, add .env.build to .gitignore, and treat the key as exposed: request a new one." >&2
        exit 1
    fi
    git check-ignore -q .env.build || {
        echo "ERROR: .env.build holds the NVD API key, but git does not ignore it; add .env.build to .gitignore." >&2
        exit 1
    }
}
if [[ -z "${NVD_API_KEY:-}" && -f .env.build ]]; then
    check_env_build
    env_build=$(LC_ALL=C tr -d '\r' <.env.build)
    # bash quotes a malformed line, the key included, in its own message, so nothing the file writes to
    # stderr gets through. A trap, not `eval ... || ...`, which would turn set -e off inside the file;
    # on a copy of stderr, as bash keeps eval's redirection in the trap after a syntax error or an
    # unset variable.
    exec 9>&2
    trap 'echo "ERROR: .env.build, which holds the NVD API key, failed or exited when run as shell code; what it wrote to stderr is withheld, as it can quote the key. Write the key as NVD_API_KEY=<key>, with no space around the =, and run nothing there that fails or exits." >&9; exit 1' EXIT
    eval "$env_build" 2>/dev/null
    trap - EXIT
    exec 9>&-
fi
NVD_API_KEY=${NVD_API_KEY:-}
NVD_API_KEY=${NVD_API_KEY%$'\r'}
export NVD_API_KEY
# dependency-check rejects an empty key ("Invalid API Key, length of 0"), so fail before Maven starts.
[[ -n "$NVD_API_KEY" ]] || {
    echo "ERROR: NVD_API_KEY not set (environment or .env.build); request one at https://nvd.nist.gov/developers/request-an-api-key" >&2
    exit 1
}

# The project's suppressions, when it keeps any: the parent names no file, since the plugin fails on a
# named file that does not exist.
suppression=()
[[ ! -f dependency-check-suppression.xml ]] || suppression=("-DsuppressionFile=$PWD/dependency-check-suppression.xml")

# dependency-check audits a module's pnpm-lock.yaml through pnpm, which it first tries with `pnpm --help`
# in this directory. When that exits non-zero it only logs a warning and leaves every lockfile unchecked,
# so the run would pass: the same command runs here first, when a module has the file. The search takes
# every pom*.xml outside node_modules, target/ and nested checkouts, as MODULES need not list every
# module, and the MODULES directories, which can lie outside the root. A directory find cannot read is no
# error: Maven, run by the same user, reads no module there either. A find that does not run is one.
# env runs the pnpm on PATH, never a shell function, and keeps the key out of what is printed here. stdin
# is /dev/null, as a pnpm that corepack provides can ask there before it downloads.
# shellcheck disable=SC2016,SC2086 # expands in the sh; one argument per module
pom=$(find -H . ${MODULES:-} -mindepth 1 \
    \( -name node_modules -o -name target -o -name .git -o -type d -exec test -e '{}/.git' \; \) -prune \
    -o -name 'pom*.xml' -exec sh -c '[ -f "${1%/*}/pnpm-lock.yaml" ]' _ {} \; -print) || (($? < 126)) || {
    echo "ERROR: make audit searches for modules with a pnpm-lock.yaml, but find does not run." >&2
    exit 1
}
if [[ -n $pom ]]; then
    pom=${pom%%$'\n'*}
    pnpm_out=$(env -u NVD_API_KEY pnpm --help 2>&1 </dev/null) || {
        printf 'ERROR: make audit needs pnpm for %s, but pnpm --help fails. Fix what its output names, or put a pnpm that starts on PATH (the plugin'\''s pathToPnpm does not count). Its output:\n%s\n' \
            "${pom%/*}/pnpm-lock.yaml" "$pnpm_out" >&2
        exit 1
    }
fi

# shellcheck source=SCRIPTDIR/../lib/get_maven.sh
. "$DEVKIT/scripts/lib/get_maven.sh"

echo "Running OWASP dependency-check..."

# Only a report this run writes counts (below): one left by an earlier run goes first. dependency-check
# names its reports dependency-check-report.<ext> (HTML, XML, JSON, CSV, SARIF) and, for the JENKINS,
# JUNIT and GITLAB formats, dependency-check-jenkins.html, dependency-check-junit.xml and
# dependency-check-gitlab.json. An inherited BASHOPTS or SHELLOPTS must not change what these globs
# match.
shopt -u nullglob failglob
set +f
rm -f target/dependency-check-report.* target/dependency-check-jenkins.html target/dependency-check-junit.xml \
    target/dependency-check-gitlab.json

# aggregate, not check: one run and one report over every module, none skipped behind a module that
# fails, and no sibling module to install first. -DfailBuildOnCVSS=0 is the plugin's own fallback
# for an empty value: an emptied dependency-check.failBuildOnCVSS would otherwise fall back to the
# plugin's default of 11, which fails on nothing. A value the project sets still wins.
"${MVN_CMD}" org.owasp:dependency-check-maven:aggregate -DfailBuildOnCVSS=0 ${suppression[@]+"${suppression[@]}"}

# dependency-check.skip, a <skip> in the root pom, an outputDirectory elsewhere or a report template
# (none of the names above) leaves no report here: that is no audit, so it fails rather than print a
# report path that does not exist.
reports=(target/dependency-check-report.* target/dependency-check-jenkins.html target/dependency-check-junit.xml
    target/dependency-check-gitlab.json)
found=()
for report in "${reports[@]}"; do
    [[ ! -e $report ]] || found+=("$report")
done
((${#found[@]})) || {
    echo "ERROR: dependency-check wrote no report under target/ (dependency-check-report.*, dependency-check-jenkins.html, dependency-check-junit.xml or dependency-check-gitlab.json); is dependency-check.skip or <skip> set, its outputDirectory (odc.outputDirectory) moved, or a report template used?" >&2
    exit 1
}
echo "Dependency-check completed. Report: ${found[*]}"
