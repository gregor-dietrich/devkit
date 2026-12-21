#!/bin/bash

# devkit's own `make maven-checksums`, which no consumer target runs: regenerate
# java/checksums/checksums.sha256, the SHA-256 of every artifact the Maven plugin closure of
# devkit's parent POMs (PARENTS in scripts/java/parent_check.py) resolves (scripts/lib/mvn_checked.sh verifies a build
# against it). Each java-* fixture of tests/fixtures is copied, .devkit linked to this tree,
# and put through the Maven goals of lint, test, coverage, install and format against a fresh,
# empty local repository (no read-through), with the resolver recording what it resolves; so is the
# dependency-check plugin's help goal, which resolves its closure without an NVD key, and so is the
# CycloneDX plugin's makeAggregateBom, which make audit runs and which has no help goal (its SBOM
# goes to a scratch directory), and so are the help and dependency plugins check_frontend_deps.py
# pins (read from it), and so is the Vaadin parent's vaadin-maven-plugin (its version read from
# java/vaadin/pom.xml), which only the production profile declares and no fixture target runs.
# Then, once, record.mk's byname target resolves by name, through check_frontend_deps.py's pinned dependency:get, the two Vaadin jars it
# reads and verifies (vaadin-core-internal and vaadin-dev-bundle at the Vaadin parent's
# vaadin.version), which otherwise reach the file only through other artifacts' dependencies, and
# every per-platform native the recording lacks for a platform devkit supports (native_gaps of
# scripts/lib/tree.sh): a build resolves only its own platform's, through a profile its OS
# activates, so the file would otherwise cover the recording machine's alone. A recorded path that
# names an operating system or architecture in a word native_gaps lists but is no such native fails
# the run, and so does a recording without any such native. The result replaces
# the file, sorted by path, and nothing else stays behind; one path recorded with two hashes
# fails the run, and so does a path the committed file lists with another hash (a release path on
# Central never changes: delete that line from the file to accept the new bytes, then re-run).
# The recording runs under the Maven scripts/lib/pinned_maven.sh pins, whose default lifecycle
# plugins it records, and the file also lists that distribution's own checksum, so that a Maven
# bump without a re-record fails tests/run.sh shell. Needs JDK 25, curl, tar, sha256sum or shasum,
# python3 3.11 or later, git, a machine on a platform devkit supports (Linux or macOS, x86-64 or
# arm64) and a direct route to Maven Central:
# no ~/.m2/settings.xml, mirror or proxy setting is read by the recording, since a build would
# record whatever bytes such a setting served, so a network that reaches Central only through a
# proxy cannot record. The one exception is the distribution itself: it is fetched before
# clean_env, so it may come through DEVKIT_MAVEN_MIRROR's list (devkit's default list when it is
# unset) or a curl proxy, and is checked against the pin either way.
# The run also fails when the spotless-lib-extra it resolved embeds no lockfile for the parent's
# eclipse-formatter.version, since Spotless would then provision the formatter from P2, unchecked
# (scripts/java/formatter_lockfile.py).
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=SCRIPTDIR/lib/python.sh
. "$root/scripts/lib/python.sh"
# shellcheck source=SCRIPTDIR/lib/tree.sh
. "$root/scripts/lib/tree.sh"
python3_floor
real=$("$root/scripts/lib/pinned_maven.sh")
tmp=$(mktemp -d)
trap 'rm -rf -- "${tmp:?}"' EXIT
trap 'exit 1' HUP INT TERM

version=$(parent_version "$root")

# The plugins check_frontend_deps.py runs through MVN_CMD, as groupId:artifactId:version.
frontend=$(frontend_plugins "$root")
(($(wc -l <<<"$frontend") == 2)) || {
    echo "ERROR: check_frontend_deps.py does not pin exactly HELP_EVALUATE and DEPENDENCY_GET." >&2
    exit 1
}

# The vaadin-maven-plugin of the Vaadin parent's production profile, as groupId:artifactId:version: its
# help goal resolves the plugin and its dependencies without a frontend build.
vaadin=com.vaadin:vaadin-maven-plugin:$(parent_property vaadin.version "$root/java/vaadin/pom.xml")
[[ $vaadin =~ ^com\.vaadin:vaadin-maven-plugin:[0-9][0-9A-Za-z.-]*$ ]] || {
    echo "ERROR: java/vaadin/pom.xml declares no vaadin.version on one line." >&2
    exit 1
}
# The two Vaadin jars check_frontend_deps.py reads, at the version the check above validated.
jars="com.vaadin:vaadin-core-internal:${vaadin##*:} com.vaadin:vaadin-dev-bundle:${vaadin##*:}"

# The dependency:get goal of the plugin check_frontend_deps.py pins, which record.mk's byname
# target runs.
get=$(dependency_plugin "$root"):get

# No user or system settings (profile repositories, proxy) steer what is recorded, and the global
# settings mirror every repository to Central over https, so that is the only place a transitive
# POM's <repository> can resolve from (an empty global settings would drop Maven's http blocker).
printf '%s\n' '<settings xmlns="http://maven.apache.org/SETTINGS/1.2.0"/>' >"$tmp/settings.xml"
printf '%s\n' '<settings xmlns="http://maven.apache.org/SETTINGS/1.2.0"><mirrors><mirror>' \
    '<id>central</id><mirrorOf>*</mirrorOf><url>https://repo.maven.apache.org/maven2</url>' \
    '</mirror></mirrors></settings>' >"$tmp/global-settings.xml"

# get_maven.sh picks this mvn as the pinned one: it stands at the launcher's place in a throwaway
# tools cache. Every Maven call of the targets below goes through mvn_checked.sh (MVN_CMD), which
# puts its verify keys after the call's own arguments; this mvn appends its own after that whole
# list, and of two equal keys the last wins. So only what differs from them is set here: the file
# is recorded into $tmp/basedir, from a local repository that reads through to nothing.
shim=$tmp/cache/${real#"${XDG_CACHE_HOME:-$HOME/.cache}/"}
mkdir -p "${shim%/*}" "$tmp/basedir"
printf '%s\n' '#!/bin/bash' \
    "exec $(printf %q "$real") \"\$@\" \\" \
    "    -s $(printf %q "$tmp/settings.xml") -gs $(printf %q "$tmp/global-settings.xml") --strict-checksums \\" \
    "    -Dmaven.repo.local=$(printf %q "$tmp/repo") \\" \
    "    -Daether.trustedChecksumsSource.summaryFile.basedir=$(printf %q "$tmp/basedir") \\" \
    "    -Daether.artifactResolver.postProcessor.trustedChecksums.record=true" >"$shim"
chmod +x "$shim"

# The Maven goals of the java targets, without the repository gates (lint-repo, format-md), and
# byname's gets. The fixture's Makefile exports the profile the scripts read; the help and get goals
# run through the same wrapper, MVN_LAUNCHER being the recording mvn, as get_maven.sh picks it for
# the targets.
cat >"$tmp/record.mk" <<'MK'
record:
	@set -e; for t in lint test coverage install format; do "$(DEVKIT)/scripts/java/$$t.sh"; done; \
		for p in org.owasp:dependency-check-maven $(FRONTEND) $(VAADIN); do \
			"$(DEVKIT)/scripts/lib/mvn_checked.sh" -B -q -N "$$p:help"; done; \
		"$(DEVKIT)/scripts/lib/mvn_checked.sh" -B -q -N org.cyclonedx:cyclonedx-maven-plugin:makeAggregateBom -DoutputDirectory="$(SBOM)"

byname:
	@set -e; for a in $(ARTIFACTS); do "$(DEVKIT)/scripts/lib/mvn_checked.sh" -B -q -N $(GET) -Dartifact=$$a -Dtransitive=false; done
MK

# record_make DIR ARG...: make in DIR with record.mk added; DIR's Makefile exports the JAVA_VERSION
# mvn_checked.sh requires.
record_make() {
    env -u MAKEFLAGS -u MFLAGS -u GNUMAKEFLAGS -u MAKELEVEL -u MAKEFILES \
        make --no-print-directory -C "$1" DEVKIT="$root" -f Makefile -f "$tmp/record.mk" "${@:2}"
}

# A clean environment, as tests/run.sh's prepare(): clean_env (scripts/lib/tree.sh) clears git's
# repository variables, devkit's own inputs, the Maven options and the JVM option variables
# (MAVEN_SKIP_RC leaves out ~/.mavenrc and /etc/mavenrc).
clean_env
export MAVEN_SKIP_RC=1 XDG_CACHE_HOME=$tmp/cache MVN_LAUNCHER=$shim

for fixture in "$root"/tests/fixtures/java-*/; do
    name=$(basename "$fixture")
    proj=$tmp/$name
    listed "$fixture" "$proj"
    ln -s "$root" "$proj/.devkit"
    printf '[devkit]\nversion = "v%s"\n' "$version" >"$proj/devkit.toml"
    # The fixture's own devkit.toml, if any, follows the pin (tests/run.sh's setup).
    [[ ! -f $fixture/devkit.toml ]] || printf '\n%s\n' "$(<"$fixture/devkit.toml")" >>"$proj/devkit.toml"
    echo "Recording $name..."
    record_make "$proj" FRONTEND="${frontend//$'\n'/ }" VAADIN="$vaadin" SBOM="$tmp/sbom" record
done

[[ -s $tmp/basedir/checksums.sha256 ]] || {
    echo "ERROR: nothing was recorded; the resolver's keys did not take effect." >&2
    exit 1
}
# The two jars, and the natives the fixture builds did not resolve, by name through the last fixture
# copy ($proj, which stays until the EXIT trap). Each without its dependencies: a get makes its
# artifact the root, whose optional dependencies resolve too (brotli4j's natives inherit an optional
# netty-buffer that no build reaching them through brotli4j resolves); its .pom and parent POMs are
# recorded anyway.
natives=$(native_gaps "$tmp/basedir/checksums.sha256")
record_make "$proj" GET="$get" ARTIFACTS="$jars ${natives//$'\n'/ }" byname
# A file of its own: the resolver ends its file without a line break.
maven_pin "$root" >"$tmp/dist"
# A fixture's own pom (every fixture's groupId is devkit.fixture) changes every release, and
# failIfMissing=false lets it pass unlisted, as the other fixtures' own artifacts do.
LC_ALL=C sort -u "$tmp/basedir/checksums.sha256" "$tmp/dist" | LC_ALL=C sort -s -k2,2 |
    awk '$2 !~ /^devkit\/fixture\//' >"$tmp/sorted"
gaps=$(native_gaps "$tmp/sorted")
[[ -z $gaps ]] || {
    echo "ERROR: the recording still lacks the per-platform natives: ${gaps//$'\n'/, }" >&2
    exit 1
}
conflicts=$(cut -d' ' -f3 "$tmp/sorted" | uniq -d)
[[ -z $conflicts ]] || {
    echo "ERROR: recorded with two different hashes: $conflicts" >&2
    exit 1
}
# The formatter's lockfile, in the spotless-lib-extra the recording resolved: without one, Spotless
# provisions the formatter from P2, outside Maven and so outside the trusted checksums.
python3 -I "$root/scripts/java/formatter_lockfile.py" "$root/java/parent/pom.xml" "$tmp/repo" "$tmp/sorted"
committed=$root/java/checksums/checksums.sha256
# A release path on Central never changes, so a new hash for a listed path is what a poisoned
# recording looks like; the committed file stays as it is.
changed=$([[ ! -f $committed ]] || awk 'FILENAME == ARGV[1] { hash[$2] = $1; next } ($2 in hash) && hash[$2] != $1 { print $2 }' \
    "$committed" "$tmp/sorted")
[[ -z $changed ]] || {
    while IFS= read -r path; do echo "ERROR: $path is recorded with another hash than the committed file lists." >&2; done <<<"$changed"
    echo "If Central really changed them, delete those lines from java/checksums/checksums.sha256, then re-run." >&2
    exit 1
}
mkdir -p "$root/java/checksums"
cat "$tmp/sorted" >"$root/java/checksums/checksums.sha256"
echo "Recorded $(wc -l <"$root/java/checksums/checksums.sha256") checksums in java/checksums/checksums.sha256."
