#!/bin/bash

# Sourced by the Java targets that run Maven's gates (lint.sh, test.sh, coverage.sh). Defines the -D
# arguments they pass after MAVEN_ARGS:
#   DEVKIT_FORCED_LINT  what make lint forces, and make test on the call after its tests
#   DEVKIT_FORCED_TEST  what make test and make coverage force
# The command line beats MAVEN_ARGS and .mvn/maven.config (scripts/lib/mvn_checked.sh) and, in Maven,
# a pom property. maven.multiModuleProjectDirectory is forced to the project directory, the
# directory each script runs in: every configuration file the parent reads sits under it, devkit's
# in .devkit/java/config and the project's own at its root, so none of those routes points the gates
# at another copy. Each name forced empty below has no default (unset), so an empty value restores
# it, and none of those routes narrows a gate with it; the two excludedEnvironmentVariables are
# forced to a list (the comment beside them), and ratchetFrom to NONE, Spotless' word for no
# ratchet: with a git ref it checks only the files that differ from it, so a format break that ref
# holds passes. Spotless reads that name though its descriptor declares no property for it, so
# tests/gate_properties.txt has no row, and the -D beats a pom's own <ratchetFrom>; empty breaks the
# build. scripts/java/format.sh forces it too. A parameter with a non-empty default is pinned in
# java/parent/pom.xml alone, because an empty -D blanks it (an empty checkstyle.includes checks no
# file).
# The names forced empty are pinned there too, as empty elements, which binds a bare mvn and an IDE.
# The -D covers what those pins cannot: a module that inherits no devkit parent, and a module's own
# list with combine.self="merge", which brings the plugin's ${property} back. pins_forced in
# tests/run.sh holds the two lists equal. Pinned only: maven.compiler.proc and license.includedTypes
# (below), and maven.test.dependency.excludes, no value of which is known to hide a red test. Forced
# only, as a developer passes them to a bare mvn on purpose: test, it.test, groups, excludedGroups
# and the two debug properties; the four JUnit engine lists, as a pin would let a module's own
# nested lists apply under the targets and leave an engine's tests out; and ratchetFrom, whose -D
# would beat a pin too (above). spotlessFiles is pinned in the execution spotless-check alone, for
# spotless:apply.
# These names never belong here, because empty they break the build, warn or weaken the gate:
# surefire's and failsafe's includesFile, excludesFile and systemPropertiesFile (empty emits a
# warning; pinned to empty-list.txt), suiteXmlFiles (fail closed while the test classpath has no
# TestNG; empty warns deprecated), skipAfterFailureCount, timeout and exitTimeout (empty fails int
# conversion; both plugins' forkedProcessTimeoutInSeconds are pinned to 0); license.licenseMergesFile,
# .licenseMergesUrl, .artifactFiltersUrl (empty fails with URI is not absolute), .overrideFile,
# .overrideUrl, .missingFile, .includedScopes, .excludedArtifacts and .includedTypes;
# maven.compiler.proc (empty passes an invalid -proc: flag);
# and jacoco.output (empty is no enum constant) and jacoco.dumpOnExit (empty reads false, so no
# execution data is dumped and the coverage check fails) (docs/contract.md, Parent POM).
# maven.compiler.debuglevel has no default either, but is pinned to lines,vars,source in the
# parent and not forced: a stale target/ keeps what a bare call or make install compiled with it.
# Conversely, never pin spotbugs.userPrefs to empty-list.txt: an empty .prefs resets SpotBugs to
# Medium/rank 15 and silently drops Low findings.
# A bare mvn or an IDE does not pass them; only the targets do.

# shellcheck disable=SC2034 # read by the scripts that source this file
DEVKIT_FORCED_LINT=(
    -Dmaven.test.skip=false -Dmaven.multiModuleProjectDirectory="$PWD"
    -Dcheckstyle.excludes= -Dcheckstyle.violation.ignore= -Dcheckstyle.suppressions.location=
    -Dcheckstyle.resourceExcludes=
    -Dspotbugs.onlyAnalyze= -Dspotbugs.visitors= -Dspotbugs.omitVisitors= -Dspotbugs.chooseVisitors=
    -Dspotbugs.includeFilterFile= -Dspotbugs.includeFilterFiles= -Dspotbugs.excludeFilterFiles=
    -Dspotbugs.excludeBugsFile= -Dspotbugs.excludeBugsFiles= -Dspotbugs.userPrefs=
    -Dspotbugs.jvmArgs= -Dspotbugs.pluginList=
    -Dpmd.excludeFromFailureFile= -DspotlessFiles= -DratchetFrom=NONE
)

# the variables a JVM reads options from (scripts/lib/mvn_checked.sh's jvm_vars)
jvm_option_vars=JAVA_TOOL_OPTIONS,JDK_JAVA_OPTIONS,_JAVA_OPTIONS,OPENJ9_JAVA_OPTIONS,IBM_JAVA_OPTIONS

DEVKIT_FORCED_TEST=(
    -DskipTests=false -Dmaven.test.skip.exec=false "${DEVKIT_FORCED_LINT[@]}"
    -Dtest= -Dit.test= -Dgroups= -DexcludedGroups=
    -Djvm= -Dmaven.test.additionalClasspath=
    -Dsurefire.excludes= -Dsurefire.includes= -Dfailsafe.excludes= -Dfailsafe.includes=
    -Dsurefire.excludeJUnit5Engines= -Dfailsafe.excludeJUnit5Engines=
    -Dsurefire.includeJUnit5Engines= -Dfailsafe.includeJUnit5Engines=
    -Dlicense.includedGroups= -Dlicense.includedArtifacts= -Dlicense.excludedTypes=
    -Dlicense.missingLicensesFileArtifact=
    # Surefire and failsafe append any value but true to the forked test JVM's command line, so a
    # -D there reaches JUnit Platform past promoteUserPropertiesToSystemProperties=false.
    -Dmaven.surefire.debug= -Dmaven.failsafe.debug=
    # The forked test JVM inherits the JVM options variables and reads options from them, so a -D there
    # reaches JUnit Platform past the parent's pins (#414). These properties name variables the fork
    # drops; a name any route adds would switch off a test enabled on that variable, so the list is
    # forced, as the parent pins it. A module's own value written as one string replaces it.
    "-Dsurefire.excludedEnvironmentVariables=$jvm_option_vars" "-Dfailsafe.excludedEnvironmentVariables=$jvm_option_vars"
)
