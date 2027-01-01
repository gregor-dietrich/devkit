#!/bin/bash

# Prints the path of the Maven launcher every devkit Java target runs, installing it first when the
# tools cache lacks it. Neither mvn on PATH nor ./mvnw is used: a distribution-packaged Maven that
# reports the same version is not the same bits, and the resolver that enforces java/checksums is
# part of it. The distribution is downloaded once into the tools cache, and its tarball is checked
# against the sha256 below before anything unpacks it. DEVKIT_MAVEN_MIRROR (a list of https:// URLs)
# replaces the default list as the sources, tried in turn; the pin and the cache path stay.
#
# Bumping: download apache-maven-<version>-bin.tar.gz with its .sha512 and .asc from Maven
# Central; verify the .asc against https://downloads.apache.org/maven/KEYS and the .sha512; record
# the tarball's sha256 here; run `make maven-checksums`, as the default lifecycle plugins a Maven
# binds change with it; review the variables its bin/mvn reads and, in a diff against the previous
# release's bin/mvn, how it reads the ones launcher_inputs lists as screened, and the Java-side
# facts launcher_inputs' harmless list and comment rest on (MAVEN_CONFIG, env.MAVEN_REPO_CENTRAL),
# then raise `reviewed=` in tests/run.sh's launcher_inputs. Review scripts/lib/mvn_checked.sh
# against the new release: its split of MAVEN_ARGS, its base directory lookup and its reading and
# expansion of .mvn/jvm.config (concat_lines and unquoted $MAVEN_OPTS and $MAVEN_DEBUG_OPTS) against
# bin/mvn, the facts
# that screen relies on (bin/m2.conf's property-driven load lines, `set maven.conf default
# ${maven.home}/conf` and `load ${maven.conf}/logging`, and any other ${property} in a load line;
# MavenCli reading maven.ext.class.path; bin/mvn's own -classpath and -D words coming after
# $MAVEN_OPTS on its exec line, which overrides a jvm.config -cp, and which does not hold for
# _JAVA_OPTIONS, which java applies after the command line), its
# reading of .mvn/maven.config against MavenCli.cli (scripts/gate.sh's ambient_settings reads the
# same lines for -s and -gs, and lists Maven's other long options that start with s), and its refused spellings (refused_name,
# scan_word's spellings of --, check_define's of -D, and tests/run.sh's acting_spellings,
# inert_spellings and preload_conformance) against CLIManager.parse, both in maven-embedder; then
# raise `reviewed=` in tests/run.sh's launcher_reviewed.
set -euo pipefail

version=3.10.3
sha256=b1700e1b386c37af31b844749c33b478b7074646af6bd7f399eede47538176a1

# Relative to this file, not $DEVKIT: maven_checksums.sh and the tests run it without DEVKIT.
# shellcheck source=SCRIPTDIR/fetch.sh
. "$(dirname "${BASH_SOURCE[0]}")/fetch.sh"

die() {
  echo "ERROR: pinned Maven: $*" >&2
  exit 1
}

tools=${XDG_CACHE_HOME:-$HOME/.cache}/devkit/tools
case $tools in /*) ;; *) die "tools cache $tools is not an absolute path" ;; esac
dir=$tools/maven-$version launcher=$dir/apache-maven-$version/bin/mvn
# The list DEVKIT_MAVEN_MIRROR defaults to (docs/contract.md, Parent POM). DEFAULT_MIRRORS in
# scripts/java/version_check.py holds the same list, which tests/version_check_test.sh checks by
# reading this line, so it stays on one line.
default_mirrors=(https://maven.vptr.de/central https://maven-central.storage-download.googleapis.com/maven2 https://repo.maven.apache.org/maven2)
# The URLs are printed (below and in fetch_sealed's errors), so no secret belongs anywhere in them:
# an @ anywhere is refused, as is any entry but https://HOST[/PATH] without a query, fragment,
# whitespace or control character. Checked on every call, so a bad value is caught while the cache
# is warm too; empty or blank means the default list.
[[ ${DEVKIT_MAVEN_MIRROR-} != *@* ]] || die "DEVKIT_MAVEN_MIRROR names a user or password (user@ or user:password@), which devkit would print; use a mirror that needs none"
read -rd '' -a mirrors <<<"${DEVKIT_MAVEN_MIRROR-}" || :
((${#mirrors[@]})) || mirrors=("${default_mirrors[@]}")
for mirror in "${mirrors[@]}"; do
  [[ $mirror =~ ^https://[^/@?#[:space:][:cntrl:]]+(/[^?#[:space:][:cntrl:]]*)?$ ]] ||
    die "each entry of DEVKIT_MAVEN_MIRROR must be an https:// base URL with a host and no query, fragment, whitespace or control character"
done
if [[ ! -e $launcher ]]; then
  [[ ! -e $dir && ! -L $dir ]] || die "$dir has no Maven launcher; remove it (chmod -R u+w '$dir'; rm -rf '$dir') and retry"
  urls=()
  for mirror in "${mirrors[@]}"; do
    urls+=("${mirror%/}/org/apache/maven/apache-maven/$version/apache-maven-$version-bin.tar.gz")
  done
  echo "Downloading Maven $version from ${urls[0]} ..." >&2
  fetch_sealed "pinned Maven" "${urls[*]}" "$sha256" "$dir" "apache-maven-$version" || exit 1
fi
echo "$launcher"
