#!/bin/bash

# The Maven every devkit target runs (MVN_CMD, set by get_maven.sh): the pinned launcher
# get_maven.sh exports (MVN_LAUNCHER) with Maven resolver's trusted checksums on, so that a plugin,
# plugin dependency or annotation processor listed in java/checksums/checksums.sha256 fails the
# build when the bytes differ. The keys sit last on the command line, after the call's own
# arguments: of two equal keys the last wins, and the command line beats MAVEN_ARGS and
# .mvn/maven.config, so none of those can override them. Nor can they take the keys out of the
# options: a token in double quotes right before the keys ends any argument that starts with a
# double quote but does not end with one, which Maven 3.10.2 would otherwise join every later word
# into, and a -- (after which Maven takes every word for a goal) among the call's arguments or the
# words of MAVEN_ARGS (split on whitespace alone, quotes stripped) is refused. failIfMissing=false
# lets what the file does not list (the project's own artifacts) through. record=false keeps a
# record=true of MAVEN_ARGS, .mvn/maven.config or the call's arguments from writing what the build
# resolves instead of verifying it. originAware=false keys the file by path, not by repository id,
# so a mirror cannot bypass it. The basedir is absolute: a relative one resolves against the local
# repository. A missing or empty file fails the build, which it would otherwise verify nothing
# against. scripts/maven_checksums.sh records the file with the same keys plus record=true.
# -Ddevkit.jdk.range=[N,N+1) makes the parent's enforcer execution require the JDK major
# JAVA_VERSION (the project Makefile's) names; it too sits last, which beats the POM's default,
# MAVEN_ARGS and the call's arguments. The two logger keys raise maven-compiler-plugin's and
# maven-pmd-plugin's loggers to WARN: -q keeps ERROR only, and only a per-logger key survives it, so
# javac's warnings (under -Werror the reason a build fails) and the PMD and CPD findings the parent
# prints (printFailingErrors) show with file and line. They go on every call that does not ask for
# debug output, so a non-quiet call also sees those two loggers at WARN, and a project's own setting
# of the same keys in MAVEN_ARGS or .mvn/maven.config is overridden; they go before the call's own
# arguments, which may thus set them. Under -X or --debug (one of the call's arguments, or a word of
# MAVEN_ARGS split on whitespace alone: Maven 3.10.2's launcher also groups quoted words and strips
# the quotes, which this does not) they are left out, so the debug output is complete.
set -euo pipefail

source=${BASH_SOURCE[0]}
dir=$(cd "$(dirname "$source")/../../java/checksums" && pwd)
[[ -s $dir/checksums.sha256 ]] || {
    echo "ERROR: $dir/checksums.sha256 is missing or empty; builds would verify nothing." >&2
    exit 1
}
[[ ${JAVA_VERSION:-} =~ ^[1-9][0-9]*$ ]] || {
    echo "ERROR: JAVA_VERSION in the project Makefile must be a JDK major version such as 25, got '${JAVA_VERSION:-}'." >&2
    exit 1
}
loggers=(
    -Dorg.slf4j.simpleLogger.log.org.apache.maven.plugin.compiler=warn
    -Dorg.slf4j.simpleLogger.log.org.apache.maven.plugins.pmd=warn
)
set -f # MAVEN_ARGS is split below, not globbed
# shellcheck disable=SC2086 # MAVEN_ARGS is split on whitespace; the launcher's quote handling is not followed
for word in ${MAVEN_ARGS:-} "$@"; do
    case $word in -X | --debug) loggers=() ;; esac
    [[ ${word//[\"\']/} != -- ]] || {
        echo "ERROR: mvn_checked.sh refuses --, after which Maven would take its checksum keys for goals." >&2
        exit 1
    }
done
exec "${MVN_LAUNCHER:?run through get_maven.sh}" \
    ${loggers[@]+"${loggers[@]}"} \
    "$@" \
    '"-Ddevkit.args.end"' \
    -Daether.trustedChecksumsSource.summaryFile=true \
    -Daether.trustedChecksumsSource.summaryFile.basedir="$dir" \
    -Daether.trustedChecksumsSource.summaryFile.originAware=false \
    -Daether.artifactResolver.postProcessor.trustedChecksums=true \
    -Daether.artifactResolver.postProcessor.trustedChecksums.checksumAlgorithms=SHA-256 \
    -Daether.artifactResolver.postProcessor.trustedChecksums.failIfMissing=false \
    -Daether.artifactResolver.postProcessor.trustedChecksums.record=false \
    -Daether.artifactResolver.postProcessor.trustedChecksums.scope=all \
    "-Ddevkit.jdk.range=[$JAVA_VERSION,$((JAVA_VERSION + 1)))"
