#!/bin/bash

set -euo pipefail

cd "$PROJECT_ROOT"

# NVD API key: environment first, else .env.build (kept out of .env, which docker-compose hands to
# the app container). The file holds the key and one `git add -A` would commit it, so where git
# answers for this directory the file is read only when git ignores it, and a tracked file never is;
# where git reports no repository it is read unchecked; where git cannot answer (dubious ownership,
# no git) or says the directory is in no work tree it is not read. Every CR goes first (a CRLF
# file's blank line would run a carriage return as a command); the rest runs as shell code, so
# `export`, quotes and comments behave as in any shell file.
# check_env_build: exit 1, saying why, unless .env.build may be read. git's answer is its stdout
# alone (GIT_TRACE writes to stderr on success too); its message is asked for only once it failed,
# in English, as the text is matched, and its first line names the reason.
check_env_build() {
    local inside why
    # A git commit -a hands its hook an index; under another repository's, a file tracked here reads as untracked.
    unset GIT_INDEX_FILE
    inside=$(git rev-parse --is-inside-work-tree 2>/dev/null) || {
        why=$(LC_ALL=C git rev-parse --is-inside-work-tree 2>&1 >/dev/null) || :
        [[ $why == *"not a git repository"* ]] && return 0
        echo "ERROR: git cannot say whether it ignores .env.build, which holds the NVD API key (${why%%$'\n'*}); set NVD_API_KEY in the environment instead." >&2
        exit 1
    }
    # GIT_DIR, GIT_WORK_TREE or the repository's core.worktree or core.bare can lead git away from this directory's work tree.
    [[ $inside == true ]] || {
        echo "ERROR: git says this directory is in no work tree, so it cannot say whether it ignores .env.build, which holds the NVD API key; unset GIT_DIR and GIT_WORK_TREE if they name another repository, or set NVD_API_KEY in the environment instead." >&2
        exit 1
    }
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
# shellcheck source=SCRIPTDIR/../lib/tree.sh
. "$DEVKIT/scripts/lib/tree.sh"

# Only a report this run writes counts (below): one left by an earlier run goes first. dependency-check
# names its reports dependency-check-report.<ext> (HTML, XML, JSON, CSV, SARIF) and, for the JENKINS,
# JUNIT and GITLAB formats, dependency-check-jenkins.html, dependency-check-junit.xml and
# dependency-check-gitlab.json. An inherited BASHOPTS or SHELLOPTS must not change what these globs
# match.
shopt -u nullglob failglob
set +f
rm -f target/dependency-check-report.* target/dependency-check-jenkins.html target/dependency-check-junit.xml \
    target/dependency-check-gitlab.json

# The forced -DsuppressionFile replaces the project's, so the upgrade step (its rules moved to the root file) is gated:
# a word of MAVEN_ARGS, or a line of .mvn/maven.config (Maven's one argument per line, ending at LF or CR; a line
# starting with # is skipped, as Maven skips it).
held=() re=' -DsuppressionFile(=| )' line_re=$'(^|\n)-DsuppressionFile(=[^\n]*)?(\n|$)'
[[ ! " $(tr -s '[:space:]' ' ' <<<"${MAVEN_ARGS:-}") " =~ $re ]] || held+=(MAVEN_ARGS)
[[ ! -r .mvn/maven.config ]] || ! [[ $(tr '\r' '\n' <.mvn/maven.config) =~ $line_re ]] || held+=(.mvn/maven.config)
if ((${#held[@]})); then
    echo "ERROR: -DsuppressionFile in ${held[0]}${held[1]:+ and ${held[1]}} no longer has an effect: make audit passes its own suppression file. To fix: move that file's rules to dependency-check-suppression.xml at the root, and remove the argument." >&2
    exit 1
fi

# A setting or a module can leave dependencies unaudited while dependency-check passes. devkit.toml's entries,
# which accept a module, are checked before Maven starts. Then maven-help-plugin, at the version
# check_frontend_deps.py pins, writes the build's effective POM, which holds the inherited and profile values
# the poms' text misses, and audit.py judges it: the file is the model dependency-check audits only if both
# runs get the same arguments and environment (a profile can be active on an environment variable or a forced
# property), so one array holds them all, and it is the array of the SBOM's run too: OSV scans the SBOM
# cyclonedx-maven-plugin writes in the first run, so a dependency it leaves out is one OSV does not check.
# Its order: -DfailBuildOnCVSS=0 is the plugin's own fallback for an
# empty value (an emptied dependency-check.failBuildOnCVSS would otherwise fall back to the plugin's default of
# 11, which fails on nothing; a value the project sets still wins); then the plugin's defaults for the eight
# settings that can leave dependencies unchecked (audit.py's SETTINGS), and for the keys dependency-check reads
# as system properties past its parameters (audit.py's INTERNAL, with the values of its own
# dependencycheck.properties; analyzer.jar.enabled beats jarAnalyzerEnabled): without them a -D in MAVEN_ARGS
# lists every jar and matches none, or caps a lookup, and the run still passes; they come after
# MAVEN_ARGS, and one in a pom's configuration can override them, which audit.py fails; -Dartifact= keeps one in
# MAVEN_ARGS from making the help plugin describe another artifact; the output file; the suppression file, which
# audit.py judge writes in the first run's OSV step, so it does not exist yet then (its name is what the
# lists share); and the SBOM's: the one bom.json in a private directory (osv-scanner reads that name only),
# no module attached or left out except those devkit.toml accepts
# (the plugin matches excludeArtifactId by artifactId alone, audit.py judge refuses a clash), and
# -Dcyclonedx.skip=false, which the plugin reads from the system properties past the parent's literal. The effective
# POM holds a project's own <nvdApiKey> if it sets one: it goes right after its last judgement, and its directory on
# exit (this trap comes after .env.build's, which clears its own).
python3 -I "$DEVKIT/scripts/java/audit.py" check-config
help=$(help_plugin "$DEVKIT")
tmp=$(mktemp -d)
# A failed license check lets OSV and dependency-check run and fails the target however it ends, which the EXIT trap
# says last. An interrupt ends the run, also where the step it hit exits with a status of its own.
licenses=0
trap 'rm -rf -- "$tmp"; ((licenses == 0)) || echo "ERROR: make audit fails: the frontend license check failed (above, before Maven ran)." >&2' EXIT
trap 'exit 1' HUP INT TERM
effective=$tmp/effective-pom.xml sbom=$tmp/sbom/bom.json suppressions=$tmp/dependency-check-suppression.xml
excluded=$(python3 -I "$DEVKIT/scripts/java/audit.py" excluded)
forced=(-DfailBuildOnCVSS=0 -DfailOnError=true -DskipRuntimeScope=false -DskipProvidedScope=false -DskipSystemScope=false
    -DskipArtifactType= -DjarAnalyzerEnabled=true -Dodc.dependencies.scan=true -Dodc.excludes=
    -Danalyzer.jar.enabled=true -Danalyzer.nvdcve.enabled=true -Danalyzer.cpe.enabled=true -Dcve.cpe.startswith.filter=cpe:2.3:a: -Decosystem.skip.cpeanalyzer=npm
    -Dodc.ecosystem.maxquerylimit.default=100 -Dodc.ecosystem.maxquerylimit.java=100 -Dartifact= -Doutput="$effective"
    -DsuppressionFile="$suppressions"
    -DoutputFormat=json -DoutputName=bom -DoutputDirectory="${sbom%/*}" -DoutputReactorProjects=false
    -Dcyclonedx.skip=false -Dcyclonedx.skipAttach=true -DexcludeTypes= -DexcludeGroupId= -DexcludeArtifactId="$excluded")
# The frontend's npm licenses come first: they need no Maven run.
if [[ -n ${FRONTEND_DIR:-} ]]; then
    "$DEVKIT/scripts/java/frontend_licenses.sh" "$FRONTEND_DIR" || licenses=$?
elif [[ -n $pom ]]; then
    echo "Frontend licenses: FRONTEND_DIR is not set, so the licenses of the npm packages in the modules' pnpm-lock.yaml are not checked."
fi
# The first run judges before the long analysis, so a refusal costs seconds, and writes the SBOM in the same Maven
# run, so both goals see one model. check-poms comes before OSV, whose downloads a refused build never reaches.
# The second runs the help plugin and dependency-check in one Maven run, so both goals see one model, and judges
# the file that run wrote: that judgement is the one that counts, and the first only comes sooner. It prints nothing
# on success; the first has said it.
"${MVN_CMD}" -q "$help:effective-pom" org.cyclonedx:cyclonedx-maven-plugin:makeAggregateBom "${forced[@]}" || {
    echo "ERROR: Maven could not write the effective POM and the SBOM that make audit judges; see its output above." >&2
    exit 1
}
python3 -I "$DEVKIT/scripts/java/audit.py" check-poms "$effective"

# OSV runs before dependency-check: its judgement writes the suppressions dependency-check reads. 1 (findings) lets
# dependency-check run, so one run lists both sources' findings, and fails the target at the end; anything but 0 or 1
# is that scan not judged, which stops here.
osv=0
"$DEVKIT/scripts/java/osv.sh" "$effective" "$sbom" "$suppressions" || osv=$?
rm -f "$effective"
case $osv in
    0) ;;
    1) echo "The OSV check failed (above); dependency-check runs next, and make audit fails whatever it reports." ;;
    *)
        echo "ERROR: make audit could not judge the OSV scan of the build's dependencies (above); dependency-check was not run." >&2
        exit 2
        ;;
esac

echo "Running OWASP dependency-check..."

# aggregate, not check: one run and one report over every module, none skipped behind a module that
# fails, and no sibling module to install first.
dc=0
"${MVN_CMD}" "$help:effective-pom" org.owasp:dependency-check-maven:aggregate "${forced[@]}" || dc=$?
((dc == 0)) || {
    echo "ERROR: dependency-check failed (exit $dc; Maven's output above)." >&2
    ((osv == 0)) || echo "ERROR: the OSV check failed too (above, before dependency-check ran)." >&2
    exit "$dc"
}
python3 -I "$DEVKIT/scripts/java/audit.py" check-poms "$effective" >/dev/null
rm -f "$effective"

# A -Ddependency-check.skip, an outputDirectory elsewhere or a report template (none of the names above)
# leaves no report here: that is no audit, so it fails rather than print a report path that does not exist. A
# <skip> in the root pom does not get here: audit.py fails it above.
reports=(target/dependency-check-report.* target/dependency-check-jenkins.html target/dependency-check-junit.xml
    target/dependency-check-gitlab.json)
found=()
for report in "${reports[@]}"; do
    [[ ! -e $report ]] || found+=("$report")
done
((${#found[@]})) || {
    echo "ERROR: dependency-check wrote no report under target/ (dependency-check-report.*, dependency-check-jenkins.html, dependency-check-junit.xml or dependency-check-gitlab.json); is dependency-check.skip set, its outputDirectory (odc.outputDirectory) moved, or a report template used?" >&2
    exit 1
}
echo "Dependency-check completed. Report: ${found[*]}"
((osv == 0)) || echo "ERROR: make audit fails: the OSV check failed (above, before dependency-check ran)." >&2
((osv == 0 && licenses == 0)) || exit 1
