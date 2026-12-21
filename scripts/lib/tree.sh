#!/bin/bash

# Sourced by devkit's own Makefile, scripts and tests, and by scripts/java/lint.sh and scripts/java/audit.sh for one plugin version.

# listed SRC DEST: copy to DEST what git lists in SRC, tracked or untracked but not ignored
listed() {
  mkdir "$2"
  git -C "$1" ls-files -z --cached --others --exclude-standard |
    while IFS= read -r -d '' f; do
      [[ ! -e $1/$f ]] || printf '%s\0' "$f" # skip deleted tracked files
    done | tar -C "$1" --null -T - -cf - | tar -C "$2" -xf -
}

# parent_version ROOT: the literal <version> of the parent POM of the devkit tree at ROOT
parent_version() {
  python3 -I -c 'import sys, xml.etree.ElementTree as ET
version = ET.parse(sys.argv[1]).getroot().findtext("{http://maven.apache.org/POM/4.0.0}version")
sys.exit("java/parent/pom.xml declares no <version>") if not version else print(version.strip())' \
    "$1/java/parent/pom.xml"
}

# parent_property NAME [POM]: the value of POM's (default: $root's parent) property NAME, when on one line.
parent_property() { sed -n "s|^ *<$1>\\(.*\\)</$1>.*|\\1|p" "${2:-$root/java/parent/pom.xml}"; }

# frontend_plugins ROOT: the plugins check_frontend_deps.py of the devkit tree at ROOT runs through
# MVN_CMD (HELP_EVALUATE, DEPENDENCY_GET), as groupId:artifactId:version, one per line; dependency_plugin and
# help_plugin take the dependency plugin's and the help plugin's from it
frontend_plugins() {
  sed -nE 's/^(HELP_EVALUATE|DEPENDENCY_GET) = "([^:"]*:[^:"]*:[^:"]*):[^:"]*"$/\2/p' \
    "$1/scripts/java/check_frontend_deps.py"
}

# pinned_plugin NAME ROOT: the plugin NAME (its artifactId) of frontend_plugins ROOT, as groupId:artifactId:version; prints
# one ERROR line and fails unless there is exactly one, in that form
pinned_plugin() {
  local plugin
  plugin=$(frontend_plugins "$2" | grep ":$1:" || true)
  [[ $plugin =~ ^[A-Za-z0-9_.-]+:$1:[0-9][0-9A-Za-z.-]*$ ]] || {
    echo "ERROR: check_frontend_deps.py does not pin exactly one $1." >&2
    return 1
  }
  echo "$plugin"
}

# dependency_plugin ROOT, help_plugin ROOT: the maven-dependency-plugin and the maven-help-plugin of frontend_plugins ROOT
dependency_plugin() { pinned_plugin maven-dependency-plugin "$1"; }
help_plugin() { pinned_plugin maven-help-plugin "$1"; }

# maven_version ROOT: the Maven version scripts/lib/pinned_maven.sh of the devkit tree at ROOT pins
maven_version() { sed -n 's/^version=//p' "$1/scripts/lib/pinned_maven.sh"; }

# maven_pin ROOT: the line of java/checksums/checksums.sha256 for the Maven distribution that
# scripts/lib/pinned_maven.sh of the devkit tree at ROOT pins; fails if it pins none
maven_pin() {
  local v s
  v=$(maven_version "$1") s=$(sed -n 's/^sha256=//p' "$1/scripts/lib/pinned_maven.sh")
  [[ -n $v && -n $s ]] || return 1
  echo "$s  org/apache/maven/apache-maven/$v/apache-maven-$v-bin.tar.gz"
}

# native_gaps FILE: the per-platform natives FILE (a trusted checksums file) lacks, as
# groupId:artifactId:version, one per line, sorted. A per-platform native is an artifact whose id
# ends in one of PLATFORMS (Linux and macOS, x86-64 and arm64: the platforms scripts/secrets.sh
# pins gitleaks for, spelled as brotli4j's per-platform artifactIds); a build resolves only its own
# platform's, through a profile its OS activates. For every group, id prefix and version FILE lists
# one of, every platform's .jar and .pom is required. Fails, naming them, on a path that holds one
# of WORDS (an operating system or architecture, in any case, after no letter or digit and before
# no letter) but is no such native, and on a FILE that lists no such native at all.
native_gaps() {
  python3 -I -c 'import re, sys
PLATFORMS = ("linux-x86_64", "linux-aarch64", "osx-x86_64", "osx-aarch64")
WORDS = ("linux", "linux32", "linux64", "osx", "osx64", "mac", "macos", "macosx", "darwin", "windows", "win", "win32", "win64", "freebsd", "openbsd", "netbsd", "solaris", "sunos", "aix", "amd64", "x86_64", "x86-64", "aarch64", "aarch_64", "arm64", "ppc64le", "s390x", "riscv64", "x86", "x64", "i386", "i686", "arm", "armv7", "armhf", "armel", "ppc64", "sparcv9", "ios")
seg = "[A-Za-z0-9_.-]+"
platforms = "|".join(re.escape(p) for p in PLATFORMS)
native = re.compile("(?P<g>" + seg + "(?:/" + seg + ")*)/(?P<p>[A-Za-z0-9_.-]*-)(?P<x>" + platforms + ")/(?P<v>" + seg + r")/(?P=p)(?P=x)-(?P=v)\.(?:jar|pom)")
platform_word = re.compile("(?<![a-z0-9])(?:" + "|".join(re.escape(w) for w in WORDS) + ")(?![a-z])", re.I)
with open(sys.argv[1]) as f:
    paths = {line.split("  ", 1)[1] for line in f.read().splitlines() if "  " in line}
families, stray = set(), []
for path in sorted(paths):
    match = native.fullmatch(path)
    if match:
        families.add((match["g"], match["p"], match["v"]))
    elif platform_word.search(path):
        stray.append(path)
for path in stray:
    print(path + " names an operating system or architecture but is no per-platform native of a platform devkit supports: record on a platform devkit supports, or teach native_gaps (scripts/lib/tree.sh) this shape", file=sys.stderr)
if stray:
    sys.exit(1)
if not families:
    sys.exit("the checksums file lists no per-platform native: record on a platform devkit supports, or, if the closure no longer has one, drop native_gaps (scripts/lib/tree.sh) and its checks")
gaps = set()
for g, p, v in families:
    for x in PLATFORMS:
        base = g + "/" + p + x + "/" + v + "/" + p + x + "-" + v
        if base + ".jar" not in paths or base + ".pom" not in paths:
            gaps.add(g.replace("/", ".") + ":" + p + x + ":" + v)
print("\n".join(sorted(gaps)), end="\n" if gaps else "")' "$1"
}

# clean_env: unset what the caller's environment could use to steer a build, a git call or the JVM
# (MAVEN_SKIP_RC, which leaves out ~/.mavenrc and /etc/mavenrc, is for the caller to export)
clean_env() {
  # shellcheck disable=SC2046 # one argument per variable name
  unset $(git rev-parse --local-env-vars) ONLY PROJECT_ROOT REVISION JUNIT_DIR COVERAGE_FLOOR MODULES SSH_AUTH_SOCK \
    MAVEN_ARGS MAVEN_OPTS MAVEN_DEBUG_OPTS JDK_ALTERNATE_VM MAVEN_BASEDIR MAVEN_CONFIG JAVA_TOOL_OPTIONS JDK_JAVA_OPTIONS _JAVA_OPTIONS \
    OPENJ9_JAVA_OPTIONS IBM_JAVA_OPTIONS PYTEST_ADDOPTS PYTEST_PLUGINS COVERAGE_RCFILE COVERAGE_FORCE_CONFIG PYTHONOPTIMIZE
}
