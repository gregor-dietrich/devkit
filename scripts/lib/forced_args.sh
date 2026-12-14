#!/bin/bash

# Sourced by the Java targets that run Maven's gates (lint.sh, test.sh, coverage.sh). Defines the -D
# arguments they pass after MAVEN_ARGS:
#   DEVKIT_FORCED_LINT  what make lint forces
#   DEVKIT_FORCED_TEST  what make test and make coverage force
# The command line beats MAVEN_ARGS and .mvn/maven.config (scripts/lib/mvn_checked.sh) and, in Maven,
# a pom property. maven.multiModuleProjectDirectory is forced to the project directory, the
# directory each script runs in: every configuration file the parent reads sits under it, devkit's
# in .devkit/java/config and the project's own at its root, so none of those routes points the gates
# at another copy. Each name forced empty below has no default
# (unset), so an empty value restores it, and none of those routes narrows a gate with it. A
# parameter with a non-empty default is pinned in java/parent/pom.xml instead, because an empty -D
# blanks it (an empty checkstyle.includes checks no file). These names never belong here, because
# empty they break the build, warn or weaken the gate: surefire's and failsafe's includesFile,
# excludesFile, systemPropertiesFile (empty emits a warning; pinned to empty-list.txt),
# suiteXmlFiles (fail closed while the test classpath has no TestNG; empty warns deprecated),
# skipAfterFailureCount, timeout and exitTimeout (empty fails int conversion; failsafe's timeout is
# pinned to 0 instead); license.licenseMergesFile, .licenseMergesUrl, .artifactFiltersUrl (empty
# fails with URI is not absolute), .overrideFile, .overrideUrl, .missingFile, .includedScopes,
# .excludedArtifacts and .includedTypes; maven.compiler.proc (empty passes an invalid -proc: flag);
# and jacoco.output (empty is no enum constant) and jacoco.dumpOnExit (empty reads false, so no
# execution data is dumped and the coverage check fails) (docs/contract.md, Parent POM).
# maven.compiler.debuglevel has no default either, but is pinned to lines,vars,source in the
# parent and not forced: a stale target/ keeps what a bare call or make install compiled with it.
# Conversely, never pin spotbugs.userPrefs to empty-list.txt: an empty .prefs resets SpotBugs to
# Medium/rank 15 and silently drops Low findings, so it stays forced empty here.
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
    -Dpmd.excludeFromFailureFile= -DspotlessFiles=
)

DEVKIT_FORCED_TEST=(
    -DskipTests=false -Dmaven.test.skip.exec=false "${DEVKIT_FORCED_LINT[@]}"
    -Dtest= -Dit.test= -Dgroups= -DexcludedGroups=
    # A -D of maven.test.additionalClasspath beats a module's own <additionalClasspathElements>, so this empty one
    # discards that setting too (docs/contract.md, Parent POM).
    -Djvm= -Dmaven.test.additionalClasspath=
    -Dsurefire.excludes= -Dsurefire.includes= -Dfailsafe.excludes= -Dfailsafe.includes=
    -Dsurefire.excludeJUnit5Engines= -Dfailsafe.excludeJUnit5Engines=
    -Dsurefire.includeJUnit5Engines= -Dfailsafe.includeJUnit5Engines=
    -Dlicense.includedGroups= -Dlicense.includedArtifacts= -Dlicense.excludedTypes=
    -Dlicense.missingLicensesFileArtifact=
    # Surefire and failsafe append any value but true to the forked test JVM's command line, so a
    # -D there reaches JUnit Platform past promoteUserPropertiesToSystemProperties=false.
    -Dmaven.surefire.debug= -Dmaven.failsafe.debug=
    # A value names variables the forked test JVM drops, which switches off a test enabled on one.
    -Dsurefire.excludedEnvironmentVariables= -Dfailsafe.excludedEnvironmentVariables=
)
