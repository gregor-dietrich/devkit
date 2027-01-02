#!/usr/bin/env bash
# devkit's test entrypoint, for CI and by hand:
#   tests/run.sh [shell] [java] [python] [floor]  each part once; none: all four
#   tests/run.sh --only REGEX java    the java checks whose label matches REGEX
#   tests/run.sh --shard I/N java     every N-th java check from the I-th on
#   tests/run.sh --changed BASE java  the java checks a change since BASE needs
#   tests/run.sh --list java          one line per java check, running none
# --only, --shard and --changed also run the checks the selected ones build on.
# --shard also runs the fixtures' own targets; CI runs one job per shard. Under
# --only and --changed, a check that reads what an unselected one leaves in
# ~/.m2 needs a warm cache.
# Prints PASS/FAIL per check with its time and status. The parts always run in
# the order shell, java, python, floor, whatever the command line's: floor
# follows python, whose first make install must bootstrap uv. floor, java and
# python share one temp dir (TMPDIR is honoured); java and python also share the
# tree under test, published once by whichever runs first. A check still running
# after check_limit seconds ends as a timed-out FAIL that prints what its make
# runs (make_out) and the Maven calls whose output it holds back (kept) had
# written, and a thread dump of each JVM it was running, or why there is none
# (thread_dumps), and ends the run.
#   shell  that PARENTS (scripts/java/parent_check.py) lists two or more
#          existing files, that a check outliving check_limit ends the run as
#          timed out, prints the output it held back, in order, says why there
#          is no thread dump (also where jcmd hangs) and leaves no process
#          behind (check_times_out), that each other reason for no thread dump
#          is named (thread_dump_reasons), that --only, --shard, --list java
#          and --changed work as their functions' comments say, that ci.yml's
#          shard matrix is 1 to its step's N (shard_matrix), that java_map's
#          globs and EREs match files and labels, that every function of run.sh
#          is named by other code of it, that run.sh runs make only through
#          make_out and logged (and that the check rejects a run elsewhere), run
#          every script through shellcheck, that the README links every file
#          of docs/upgrade/ and no other (and that the check rejects a missing
#          and a dead link), that every tests/*_test.sh setting
#          GIT_CONFIG_GLOBAL points it at its own $work/gitconfig, keeps the
#          caller's git template, XDG git files and system attributes out and
#          git's automatic gc and maintenance off (and that the check rejects
#          each gap), then tests/devkitw_test.sh,
#          tests/select_modules_test.sh, tests/make_test.sh,
#          tests/lint_in_test_test.sh, tests/frontend_rewrite_test.sh,
#          tests/devkit_makefile_test.sh,
#          tests/kill_test.sh, tests/check_frontend_deps_test.sh,
#          tests/pnpm_readers_test.sh, tests/parent_check_test.sh,
#          tests/check_pins_test.sh, tests/check_decisions_test.sh,
#          tests/devkitw_lint_test.sh,
#          tests/python_floor_test.sh, tests/secrets_test.sh,
#          tests/markdown_test.sh, tests/hooks_test.sh,
#          tests/uv_project_test.sh, tests/get_uv_test.sh,
#          tests/pinned_maven_test.sh, tests/mvn_checked_test.sh,
#          tests/native_gaps_test.sh,
#          tests/formatter_lockfile_test.sh, tests/vaadin_node_version_test.sh,
#          tests/vaadin_pnpm_version_test.sh,
#          tests/vaadin_dev_keys_test.sh, tests/jboss_sinks_current_test.sh,
#          tests/gate_properties_current_test.sh,
#          tests/gate_properties_classified_test.sh, tests/pmd_rules_test.sh,
#          tests/sealed_dir_test.sh,
#          tests/fetch_test.sh,
#          tests/coverage_floor_test.sh, tests/coverage_test.sh,
#          tests/version_check_test.sh, tests/python_invocations_test.sh,
#          tests/lint_python_test.sh,
#          tests/python_clean_test.sh, tests/python_audit_test.sh,
#          tests/python_audit_judge_test.sh,
#          tests/java_clean_test.sh, tests/java_audit_test.sh,
#          tests/java_audit_judge_test.sh, tests/frontend_licenses_test.sh,
#          tests/unused_methods_test.sh,
#          tests/duplication_test.sh, tests/anchored_match_test.sh,
#          tests/markdown_isolation_test.sh, tests/closure_audit_test.sh,
#          tests/tag_test.sh, tests/release_test.sh,
#          tests/git_tooling_test.sh and tests/apt_install_test.sh,
#          and that no includedLicense of the parent is empty or holds a line
#          break, a tab, a double space or edge whitespace, that no name is
#          listed twice and that the allowlist names the licenses devkit's
#          own tests rely on, and that each of those failures is reported,
#          and that docs/contract.md lists the *.version properties and
#          execution ids of every parent POM (PARENTS in
#          scripts/java/parent_check.py), no more and no fewer, and that each
#          way of drifting is reported (a property only a derived parent
#          declares included), that no parent POM declares
#          <repositories> or <pluginRepositories> (a repository there would
#          apply to every consumer), in the project or in a profile, and that
#          the check rejects each of the four, that every parent POM's root is
#          in the POM namespace the checks match (one without would pass them
#          unread) and that the check rejects one without, that no derived
#          parent declares spotless-maven-plugin, spotbugs-maven-plugin or
#          license-maven-plugin (the checks of their configuration read the
#          base parent only) and that the check rejects each, in the build,
#          its pluginManagement and a profile, that
#          spotbugs-plugin.version is spotbugs.version plus a fourth
#          component and dependency-plugin.version the one
#          check_frontend_deps.py pins, that java/checksums lists PMD
#          modules at pmd.version only, and that the parent's SpotBugs
#          analyzer dependency
#          excludes log4j-core, as the plugin's own declaration does, and
#          that the parent itself declares UTF-8
#          as its source and report encoding, and that each of those four
#          checks rejects a copy of the parent that breaks it (a plugin
#          bumped alone, another pmd.version, a log4j exclusion of another
#          groupId, no report encoding),
#          that the parent pins as unset what the targets force empty and the
#          other way round, and that this check rejects a copy of either file
#          that breaks it,
#          and that java/config/empty-list.txt exists and is empty, and that
#          java/config/findsecbugs-crlf-jboss-logging.txt passes
#          scripts/java/jboss_logging_sinks.py --check and that the check
#          rejects a copy whose long-argument line lists the argument's
#          slots instead of the format's, that no message in
#          java/config/checkstyle.xml holds a lone apostrophe, which
#          Checkstyle does not print, and that the check rejects one, that
#          java/config/pmd-ruleset.xml
#          sets exactly the properties devkit means to, each to its value,
#          and that the check rejects a raised complexity threshold, an
#          extra property and a missing type of
#          AvoidCatchingGenericException,
#          that java/config/pmd-ruleset-vaadin.xml is one rule referencing
#          the filtered pmd-ruleset.xml that excludes only
#          ConstructorCallsOverridableMethod and sets no property, and
#          java/config/spotbugs-vaadin.xml exactly one unscoped Match of exactly
#          the four serialization and constructor patterns, and that each
#          check rejects an extra exclude and an extra pattern,
#          and that java/checksums/checksums.sha256 lists the jar of every
#          plugin (find-sec-bugs' detector included), plugin dependency and
#          annotation processor the parents pin, the .pom of every imported
#          BOM (scope import, type pom), the jar of every build extension,
#          the jars of the plugins check_frontend_deps.py runs and the
#          Vaadin jars it reads (vaadin-core-internal and vaadin-dev-bundle
#          of the pinned vaadin.version), and that
#          a file without one is rejected, naming it and make
#          maven-checksums (the Vaadin BOM's .pom and plugin jar included),
#          that every per-platform native it lists (brotli4j's
#          native-<os>-<arch>) is listed, .jar and .pom, for every platform
#          devkit supports, and that it lists at least one, and that a file
#          without one platform's native, or without any, is rejected
#          (tests/native_gaps_test.sh tests native_gaps itself),
#          that a derived parent redefining any property of an earlier
#          parent but the two hooks (devkit.spotbugs.filters and
#          devkit.pmd.ruleset) is rejected (its ${...} resolve against the
#          properties before them), that a profile setting a property a
#          collected coordinate references or one a parent sets at top level
#          (skipITs aside) is rejected (the check reads top-level properties
#          only), that a
#          <build><extensions> extension without a line is rejected, that the
#          enforcer's jar, find-sec-bugs' jar and the pinned Maven
#          distribution's own line are among them (the last needs the
#          line of the pin in scripts/lib/pinned_maven.sh, so a Maven
#          bump without make maven-checksums fails here), and that
#          MVN_LAUNCHER and pinned_maven.sh are used only where they may be,
#          and that tests/gate_properties_classified.txt classifies every row
#          of tests/gate_properties.txt (tests/gate_properties_classified.py).
#          Needs git
#          >= 2.36 (make tag refuses an older git, so tests/tag_test.sh fails
#          there; 2.34.1's %(contents:subject) keeps the signature block, so
#          tests/release_test.sh fails there too), make, shellcheck,
#          ssh-keygen (OpenSSH 8.1
#          or later), bash >= 4 (shopt globstar; macOS ships 3.2), procps
#          (pgrep, pkill, ps), curl, tar, sha256sum or shasum,
#          python3 >= 3.11, and node (at or above engines.node in
#          markdown/package.json, jscpd/package.json,
#          tests/pnpm-yaml/package.json and tests/pyright/package.json)
#          with npm, which installs markdownlint-cli, jscpd,
#          @zkochan/js-yaml and pyright from the npm registry on first use;
#          tests/lint_python_test.sh downloads ruff from github.com into the
#          tools cache where it is missing.
#   floor  install the uv the python-uv-single fixture's uv.lock pins (the
#          python part's copy, when it ran first), have it create venvs of
#          CPython 3.11 (the helpers' floor) and 3.15 (newest_python, the
#          newest stable, for the anchored-match gate that runs on the
#          project's Python; a check run under the 3.11 venv fails when the
#          pinned uv lists a newer stable minor), check each version, compile
#          every scripts/**/*.py and tests/*.py under each, and run the
#          shell_tests files and the shell part's
#          checks after shell_tests (config_checks, which hold its inline
#          Python programs) under each; the java part's inline programs run
#          under the python3 on PATH only (#354). uv uses an installed
#          CPython of the minor before it downloads one. The floor's
#          isolation: no uv
#          configuration file (--no-config: the venvs are made under the temp
#          dir, where uv would otherwise read a uv.toml from a parent
#          directory), XDG_*, the
#          pip cache and uv's Python downloads in the temp dir, no inherited
#          UV_*, PIP_*, VIRTUAL_ENV or PYTHONPATH, no bytecode written;
#          system-level uv configuration (/etc/uv) is not isolated. Needs what
#          the shell part needs, python3 with venv and pip, and the network
#          (PyPI, github.com for uv's Python downloads, the npm registry).
#   java   tag the tree under test, committed or not, as v<the version of
#          java/parent/pom.xml> in a temp bare repo, check that a timed-out
#          check prints a thread dump of its hung JVM (check_times_out jvm,
#          with the JDK's jcmd), and run every tests/fixtures/java-* consumer,
#          pinned to that tag over file:// and committed as a git repository of
#          its own, through make help,
#          check, lint, test, coverage and format, the passing lint, test
#          and coverage logs without a [WARNING] line, java-quarkus' make
#          coverage missing no instruction, branch or line of the bean only
#          its @QuarkusTest exercises; then make install
#          java-multimodule (and java-quarkus) into a local repository of
#          its own, which reads through to ~/.m2, and expect its installed
#          poms to name neither a devkit parent nor an unresolved ${...},
#          and make test ONLY=app
#          to resolve core from them offline, and make test of a copy whose
#          app depends on a jar without a license to fail twice in a row,
#          without a clean between, and to pass once the module's
#          override-THIRD-PARTY.properties declares one, leaving its
#          sources unchanged, and of a copy whose app depends on a jar under
#          a license the parent does not list to fail twice in a row the
#          same way, and to pass once the module appends that license to
#          includedLicenses, and then, in that copy, two more jars each
#          under an allowed and a commercial license to pass; a license-less
#          jar under a groupId that only starts with the project's to fail
#          too, also under -Dlicense.skipAddThirdParty and -Dlicense.force=false;
#          then make coverage of a monolith whose source does not compile,
#          and of java-multimodule with that break in app, each over the CSV
#          of an earlier run, to ignore it and say so (the monolith leaving
#          no earlier .coverage.md, the multimodule copy reporting core alone
#          and ignoring an earlier failing test report); then alter the compiler plugin's jar in a copy's local
#          repository (read-through to ~/.m2 otherwise) and expect lint, and
#          mvn_checked.sh with the resolver's keys or an unclosed double
#          quote among its own arguments, to fail on a checksum mismatch
#          (java/checksums), and
#          break copies of the monolith
#          (format, a shared and a project checkstyle rule, the project
#          rule's suppression, coverage (and test to fail on an emptied
#          jacoco.check.lineMinimum there, the plugin refusing the blank
#          minimum), a failing test under make coverage, and with the tests
#          skipped by MAVEN_ARGS (skipTests) under make test and make
#          coverage, by MAVEN_ARGS (maven.test.skip.exec with
#          jacoco.check.skip), .mvn/maven.config (maven.test.skip) or the
#          pom (skipTests, maven.test.skip, maven.test.skip.exec) under make
#          test, and by .mvn/maven.config (maven.test.skip with
#          maven.test.skip.exec) under make coverage, to fail still, and
#          Spotless, PMD, CPD,
#          Checkstyle (skip, skipExec, a skip property in the pom, and in its
#          bound execution under make test) and SpotBugs under their skip
#          properties in MAVEN_ARGS, to fail lint still, while a module that
#          redeclares maven-checkstyle-plugin with <skip>true</skip> passes
#          lint on a Checkstyle break, and a test or a main source that does
#          not compile to fail lint still under -Dmaven.test.skip and
#          -Dmaven.main.skip, and the pins in java/parent/pom.xml and the
#          values scripts/lib/forced_args.sh forces (thresholds, selectors,
#          file and URL lists, the
#          test JVM and its classpath, assertions and JUnit parameters, caches,
#          output paths, the license selectors) to leave the gate's break
#          failing make lint, test or coverage (the output paths: to keep
#          make lint's reports in target/), each case in the
#          routes its description names (MAVEN_ARGS, .mvn/maven.config, the
#          pom's properties, and .mvn/jvm.config for -DforkCount=0), several
#          values at once where one gate has many, and a control, the same
#          value in the module's own plugin configuration, that passes
#          wherever the payload is live (a java adding JUnit parameters, the
#          SpotBugs exit-0 agent and detector, PMD's aggregate); a
#          committed src/license/THIRD-PARTY.properties to pass and none to
#          be written under -Dlicense.useMissingFile; the same Checkstyle
#          values in .mvn/maven.config, the SpotBugs thresholds in the pom,
#          and the test selectors in .mvn/maven.config and the pom
#          (surefire.excludesFile too) to fail still; a test and an integration
#          test that fail their first attempt in a JVM, under
#          rerunFailingTestsCount=1, a sleeping failing integration test under
#          failsafe.timeout=1 (make coverage), a sleeping failing test (beside
#          an integration test that covers the module) under surefire.timeout=1
#          (make coverage), and a test and an integration test enabled on
#          PATH, under excludedEnvironmentVariables=PATH, to fail make test
#          across routes, each passing where the module's own
#          surefire or failsafe configuration holds the same value, but for the
#          timeout, which fails make coverage on the run it left unfinished;
#          a failing integration test whose report a later failsafe execution
#          writes over, a failing and an errored test below a target/ that is a
#          symbolic link, and a sleeping test the module's own surefire timeout
#          kills, its reportsDirectory outside target/ and Maven's log lines
#          starting with a time, to fail make coverage on what Maven logged;
#          the JUnit parameters in JAVA_TOOL_OPTIONS, JDK_JAVA_OPTIONS or
#          _JAVA_OPTIONS to leave a test and an integration test failing make
#          test and make coverage, passing where the module's own surefire
#          (JAVA_TOOL_OPTIONS) or failsafe (JDK_JAVA_OPTIONS)
#          excludedEnvironmentVariables replaces the devkit list, a red test
#          surefire.excludes names in .mvn/maven.config to fail make test and
#          make coverage in a module without a devkit parent, and make test in
#          one that merges its own excludes, an excluded JUnit API to leave the
#          tests passing, a module's own nested surefire or failsafe excludes
#          of a red test, surefire additionalClasspathElements, surefire
#          excludes in the execution default-test and SpotBugs
#          excludeFilterFiles to apply, its nested excludeJUnit5Engines to leave
#          a red test and a red integration test failing make coverage but out
#          of a bare mvn, a red test that the second of two surefire or
#          failsafe executions split by group or by engine runs to fail make
#          test and make coverage (by engine, a bare mvn too), and, split by
#          group, to pass make test where the module drops devkit.execution,
#          so that the plugin skips that execution, and, under a bare mvn,
#          surefire.excludes to leave a red test failing, -Dtest to select one
#          test class, -DspotlessFiles to leave the bound spotless-check
#          failing and spotless:apply to format only the file it names; with
#          HEAD as Spotless' ratchetFrom, make format to undo a format break
#          HEAD holds; on the target/ a passing make lint left, another
#          eclipse-formatter.xml to fail make lint on Greeter.java, and make
#          format to reformat it; a
#          test and an integration test that need JAVA_TOOL_OPTIONS,
#          JDK_JAVA_OPTIONS, _JAVA_OPTIONS, OPENJ9_JAVA_OPTIONS and
#          IBM_JAVA_OPTIONS unset to pass with all five set; make test
#          with -version in MAVEN_OPTS to fail before Maven, naming the option
#          and the variable, and make check with -version and a marker in
#          JAVA_TOOL_OPTIONS to fail so, its output not holding the marker; an
#          integration test and then a test that turn red after a green make
#          test, under runLastFailed=true, to fail make test, each passing
#          where the module's own failsafe or surefire runLastFailed is true; a
#          red-tagged failing integration test under groups=none.Such with
#          excludedGroups=red, to fail make test and make coverage across
#          routes, passing where the module's own failsafe excludedGroups is
#          red or its groups is none.Such; a SpotBugs break on a pre-built
#          target/ under maven.compiler.outputDirectory to fail make lint, a line-only
#          coverage break under maven.compiler.debuglevel=source to fail make
#          test, and a forbidden license under a license.fileTemplate whose
#          template writes the override file another module reads to fail the
#          full reactor's make test (also with license:add-third-party named
#          in MAVEN_ARGS), a CPD duplicate that annotations bring over the
#          minimum under cpd.ignoreAnnotations=true to fail make lint, each
#          across routes and each passing where the module's own
#          configuration holds the same value, the line-only break also on
#          a target/ a bare Maven call compiled under debuglevel=source, and
#          failsafe's forkCount=0 with the JUnit parameters to fail make test
#          on an integration test; SpotBugs'
#          effort and threshold among the thresholds that leave its break
#          failing; a source PMD cannot process (a pattern switch above a
#          targetJdk its module names) to fail make lint still with
#          -Dpmd.skipPmdError=true, in MAVEN_ARGS, .mvn/maven.config and the
#          pom, and to pass with a warning where the module's own
#          maven-pmd-plugin sets <skipPmdError> to true, a PMD break in another
#          class still failing it; a SpotBugs break that only effort Default
#          and Max report (NP_NULL_ON_SOME_PATH) to fail make lint still with
#          -Dspotbugs.effort=Min, in MAVEN_ARGS, .mvn/maven.config and the pom,
#          and to pass where the module's own spotbugs-maven-plugin sets
#          <effort> to Min; the PMD break to fail make lint still with
#          maven.multiModuleProjectDirectory set to a directory whose
#          .devkit/java/config ruleset excludes its rule, in MAVEN_ARGS,
#          .mvn/maven.config and the pom, the forced project directory
#          winning; a pmd.extraAssertMethodNames of quotes and angle
#          brackets (in .mvn/maven.config, and escaped in the pom) or with an
#          angle bracket (in MAVEN_ARGS) to fail lint on the devkit-pmd-assert-names rule, still under each
#          of the enforcer's skip, fail, skipRules and rules switches, and the
#          same switches not to silence the devkit.pmd.ruleset and
#          devkit.spotbugs.filters hooks; a module that redeclares
#          maven-checkstyle-plugin with its own excludes to pass lint on a
#          Checkstyle break; checkstyle breaks that a module's own
#          suppressionsLocation hid from make test to fail on the same target/
#          once that is gone, a shared rule's under lint and test, a project
#          rule's under lint; and
#          devkit.spotbugs.filters and devkit.pmd.ruleset set from the
#          command line to fail make lint at validate, naming them,
#          an image digest, Markdown, a secret
#          committed, staged or unstaged, behind a replace ref, behind a -diff attribute, in a
#          conflict resolution, a change a clean merge adds or behind a
#          textconv driver, a missing git object, a git killed or failing
#          silently inside the history scan, a devkitw without its
#          revision line) and expect lint, lint-repo, test or coverage to
#          fail for that reason (and the conflict resolution's fingerprint in
#          .gitleaksignore to pass lint-repo), and make format to
#          fix the format break so that lint passes; expect check to fail
#          without checkstyle-project.xml, on a FRONTEND_DIR that is neither
#          one of MODULES nor . in a monolith (and to pass on . there,
#          and on a listed module in java-multimodule),
#          without devkit's parent, on a JDK other than JAVA_VERSION
#          (test too, and with a plugin-level requireJavaVersion at level
#          WARN in the pom) and on a Maven outside devkit.maven.range, and on a
#          parent version that differs from the pin, and lint to fail on the
#          latter too, before Maven runs. Expect make test to fail before
#          Maven in a directory whose name holds a backslash, and to pass,
#          running the copy's tests, with the backslash in HOME,
#          XDG_CACHE_HOME (a tampered plugin jar still failing its checksum)
#          or JAVA_HOME instead, and the pinned
#          Maven to resolve devkit's parent where parent_check lets it
#          pass, and not where it refuses it, naming the symlinked
#          directory, on six layouts (a real module directory, four behind
#          a symlinked directory, and a parent behind a symlinked
#          relativePath), and Maven's model to read the local parent of
#          thirty-two layouts of one parent at one path or two, inside the
#          project or outside it, or one that Maven skips, where
#          parent_check passes them, and not where it refuses them, each
#          naming the poms its failure involves. Expect
#          test and coverage of a java-multimodule copy without core's tests
#          to fail naming core, and test with ONLY=core, under each of the
#          four switches enforcer.skip, .fail, .skipRules and .rules, and with
#          a plugin-level evaluateBeanshell at level WARN in core's pom too,
#          and under maven.test.skip and jacoco.skip; to pass under
#          jacoco.check.skip (TRUE in MAVEN_ARGS too), a by-id skip of the
#          coverage-data execution in core, and with a package-info.java as
#          core's only source (its class compiled). Expect test of a
#          monolith with integration tests alone to fail naming it, with
#          skipITs false in its failsafe configuration (under MAVEN_ARGS=-DskipITs=true) to fail on
#          JaCoCo's own check instead, and coverage of it under the by-id
#          skip to fail on
#          that check too. Expect test to fail on a profile
#          MAVEN_ARGS requests, under the Maven devkit pins, which the first
#          make target downloads into the temp dir's tools cache. Expect
#          every upper-case variable Maven's launcher expands to be one it
#          sets itself, one listed as harmless, or one make gate and
#          pre-push screen, hooks_test.sh tests and clean_env clears, and
#          the check to fail on a Maven other than the one the lists were
#          reviewed against.
#          Expect make test with --fail-never in MAVEN_ARGS, and make lint of
#          a copy with -N committed in its .mvn/maven.config, to
#          fail before Maven, naming the option and its source; the pinned
#          Maven's launcher, in an empty directory with an empty .mvn/ and the
#          goal validate, to end 0 on each spelling of a refused option
#          mvn_checked.sh must refuse (one or two dashes, a one-letter option
#          with more text, after another option's first letter or its =, a
#          double quote at an edge) and to fail on each of those it does not
#          act on or its parser rejects, and the same launcher to act on a
#          refused option in a .mvn/maven.config (one per line, a carriage
#          return ending a line, nothing trimmed, a # line skipped) and in
#          MAVEN_ARGS as its split reads it (a tab or a newline ending a
#          word, quotes removed, a backslash kept);
#          mvn_checked.sh to refuse each acting spelling as MAVEN_ARGS;
#          the same launcher to end 0 without a POM on a mavenrc of exit 0
#          and, where that JDK has a javac, on a stub extension behind
#          maven.ext.class.path in the spellings of -D listed there for
#          MAVEN_ARGS and .mvn/maven.config, with mvn_checked.sh failing
#          on the first through the same launcher and refusing each of the
#          others
#          (preload_conformance);
#          make test of a copy with -version committed in its
#          .mvn/jvm.config to fail before Maven, naming the option and the
#          file; the same launcher to end 0 on each .mvn/jvm.config trap case
#          (an exit or help option, an argfile, a CR, a NUL byte, a backslash,
#          -XX:+ReplayCompiles, a project path that injects sed commands, a
#          glob expanding into -version, a project path holding " -version"
#          split by MAVEN_PROJECTBASEDIR and, where the JDK the launcher
#          starts (JAVA_HOME's, else the java on PATH) has a javac, a bare
#          source file, a stub Launcher behind -Xbootclasspath/a: and a stub
#          MavenCli behind -Dmaven.conf=) with mvn_checked.sh refusing each by
#          its own message without starting the launcher, and Maven to start
#          under the allowed -cp and -Xlog: words (jvm_config_conformance); the
#          same launcher to end 0 on an option that ends java in MAVEN_OPTS (a
#          glob expanding into one too), MAVEN_DEBUG_OPTS, JAVA_TOOL_OPTIONS,
#          JDK_JAVA_OPTIONS and _JAVA_OPTIONS, on a -Duser.dir naming a POM in
#          MAVEN_OPTS and, in _JAVA_OPTIONS, on a -Dmaven.multiModuleProjectDirectory
#          naming a .mvn/maven.config of --version and (with a javac) on a
#          -Dclassworlds.conf naming a conf whose main class ends 0, with
#          mvn_checked.sh refusing each, naming the variable, without starting
#          the launcher, and to fail on the same
#          maven.multiModuleProjectDirectory in MAVEN_OPTS, which mvn_checked.sh
#          lets through (jvm_vars_conformance); and
#          the pinned Maven to be the one mvn_checked.sh's refusals were
#          reviewed against.
#          Expect make lint, and make test with the same ERROR lines, to fail
#          on a method devkit.toml does not accept, a tool-named annotation
#          (under ONLY=app, where a passing make test says that it skips the
#          unused-method check) and a package.json version below its
#          [frontend.min-pins] minimum, and both to pass where a module's tests
#          depend on a sibling's test-jar.
#          Expect make lint, and make test with the same ERROR lines, to fail
#          on a class NullAway does not check, every Maven gate passing: a
#          null bug and a helper returning its @Nullable argument in a package
#          outside nullaway.annotated.packages, a project's own
#          org.apache.commons.lang3.Validate, and a type under a second source
#          root; naming the package to clear its line without make clean,
#          after which NullAway fails the compile, and UnannotatedSubPackages
#          to pass it, but not with a package below an excluded one named; and
#          a list to count from MAVEN_ARGS and an active profile, not from
#          MAVEN_OPTS. Expect a @NullMarked class, and one of a @NullMarked
#          package, outside those packages to pass lint, and with a null bug
#          to fail the compile.
#          Expect lint to fail on a duplicated block of 81 tokens, CPD naming
#          each place, and to pass it under -Dpmd-cpd.minTokens=100, so the
#          parent's 65 reaches CPD, and to fail it still under -Dcpd.skip.
#          Expect lint to fail on a blank pmd-cpd.minTokens from MAVEN_ARGS,
#          under each of the four switches enforcer.skip, .fail, .skipRules
#          and .rules too, on a whitespace-only one and on one of a control
#          character, naming
#          the whole number it must be, and test to fail on a blank one in
#          the pom; lint to fail on that blank element under MAVEN_OPTS
#          -Dpmd-cpd.minTokens=65, and with a plugin-level enforcer
#          configuration at level WARN in the pom, and in a copy that
#          redeclares the cpd-tokens execution by id with its own
#          regexMessage, to fail saying that message. Expect lint to pass
#          under a blank -Dpmd-cpd.minTokens in MAVEN_OPTS alone, CPD keeping
#          the pom's value, and to fail on one that does not resolve.
#          Expect lint to fail on a test whose only check is an assertion
#          helper PMD does not know, naming the PMD violation, until the
#          pom's pmd.extraAssertMethodNames names it, and then to pass
#          whatever plugin-level resources configuration the pom carries.
#          Expect the monolith to resolve spotbugs-annotations, provided, at
#          the parent's spotbugs.version, SpotBugs to report that analyzer,
#          PMD the parent's pmd.version,
#          the parent's UTF-8 encoding to reach it, jars under the common
#          license spellings to pass, checkstyle-xpath-suppressions.xml to
#          suppress a violation from another working directory and another
#          maven.multiModuleProjectDirectory too, a NullAway suppression to
#          fail lint in main sources, also in a checkout below a src/test
#          directory, and pass in tests, each field the Quarkus test
#          extension injects to fail make test with NullAway's report where
#          a project's nullaway.excluded.field.annotations names none of the
#          parent's three annotations, make test with
#          the integration tests on (MAVEN_ARGS=-DskipITs=false) to pass,
#          each case of tests/fixtures/checkstyle-cases, a main source whose
#          package path holds src/test included, in a copy that is a
#          directory src/test below another, to report the shared Checkstyle rules
#          its directory is named after and nothing else, the allowed ones
#          nothing, a main source below src/main/java21 to report every rule
#          tests are exempt from, a module-info.java at the top of
#          src/main/java and src/test/java and one in a package path ending
#          in src/main/java to be in the report, and the test exemptions of
#          ConsoleOutput, LogManager, FinalLocalVariable and FinalParameters
#          to pass their test cases,
#          and find-sec-bugs to run: an XML parser open to external entities
#          and a JBoss Logging call of an untrusted value to fail lint, the
#          JAX-RS endpoint marker excluded, with no analysis error; a taint
#          file, taintedmainargument=false, workaroundvisitinvokedynamic=true
#          and a JSTL file in the environment not to hide find-sec-bugs'
#          finding, which fails lint, each passing where the module's own
#          <systemPropertyVariables> entry holds that value. Expect
#          javac's serial and this-escape lint to fail lint under -Werror,
#          naming the file and position (the serial one also in java-quarkus'
#          api, as the Quarkus parent keeps the lints on); once the module
#          appends -Xlint:-serial or -Xlint:-this-escape, SpotBugs' matching
#          pattern to fail it where SpotBugs reports the construct, and lint
#          to pass once that pattern is excluded, or at once for a
#          constructor handing this out, which SpotBugs does not report; and
#          PMD's
#          ConstructorCallsOverridableMethod to fail it too, until the
#          module's own pmd-ruleset.xml references the kit's filtered copy and
#          excludes that rule (docs/contract.md), which still leaves PMD's
#          other rules and pmd.extraAssertMethodNames in force; the same in a
#          java-multimodule module, whose reference is
#          <module dir>/target/devkit/pmd-ruleset.xml, for lint and lint
#          ONLY=<module dir>. Expect a catch that throws a new exception
#          without the caught one as its cause and a method over
#          PMD's default cyclomatic complexity to fail lint, naming
#          PreserveStackTrace and CyclomaticComplexity, and a catch of
#          Throwable, naming AvoidCatchingGenericException. Expect imports
#          of java, org and jakarta in the order from before jakarta joined
#          the import order to fail lint, and make format to put jakarta
#          after java and before org. Expect a public QuarkusTestProfile and
#          a public QuarkusTestResourceLifecycleManager nested in a
#          package-private test class of java-quarkus' api to pass PMD's
#          PublicMemberInNonPublicType with their members, and a public class
#          beside them or in the profile to fail lint. Expect java-quarkus' ui,
#          which inherits the Vaadin parent and has packaging quarkus (the
#          Quarkus build step runs, the frontend build does not), to pass
#          every target with a component without a serialVersionUID whose
#          constructor calls an overridable method, and a raw type there to
#          fail lint on javac's
#          rawtypes lint alone, an unused private field on PMD's
#          UnusedPrivateField and an exposed array field on SpotBugs'
#          EI_EXPOSE_REP; with the SpotBugs hook (devkit.spotbugs.filters)
#          reset on the command line, ui to fail on SE_NO_SERIALVERSIONID and
#          MC_OVERRIDABLE_METHOD_CALL_IN_CONSTRUCTOR, and with the PMD hook
#          (devkit.pmd.ruleset) reset, on ConstructorCallsOverridableMethod
#          (those two lint runs use ONLY=ui, as the other ui ones); ui on the
#          Quarkus parent instead to fail on the serial lint; and a ui
#          pmd-ruleset.xml referencing ui/target/devkit/pmd-ruleset-vaadin.xml
#          to drop a further rule while ConstructorCallsOverridableMethod
#          stays dropped and PMD's other rules stay in force. Expect the
#          committed java/checksums/checksums.sha256 to list every artifact
#          of the formatter version the parent pins, whose lockfile
#          spotless-lib-extra (from ~/.m2, after the fixtures ran, its SHA-256
#          verified) embeds (scripts/java/formatter_lockfile.py), so that a
#          bump of eclipse-formatter.version without make maven-checksums
#          fails. Expect the parent's SpotBugs analyzer dependency to exclude
#          what spotbugs-maven-plugin's own pom (from ~/.m2, its SHA-256
#          verified) excludes, and that check to refuse a pom whose hash
#          differs or that the checksums do not list. Expect every rule
#          java/config/pmd-ruleset.xml excludes or configures to be one its
#          category holds in the parent's PMD (from ~/.m2, its SHA-256
#          verified) and does not deprecate, and tests/pmd_rules.txt to be the
#          rules it leaves on there (tests/pmd_rules.py), and that check to
#          reject a deprecated exclude and a deprecated reference, a copy of
#          the list with a rule that left and one without a rule that joined,
#          naming it. Expect
#          vaadin.node.version in java/vaadin/pom.xml to be the
#          FrontendTools.DEFAULT_NODE_VERSION that javap reads from the
#          flow-build-tools shaded jar the committed checksums list (in ~/.m2
#          after the fixtures ran, its SHA-256 verified;
#          tests/vaadin_node_version.py), and the check to fail on a copy with
#          another Node version, naming both. Expect devkit.vaadinPnpm in
#          tests/pnpm-yaml/package.json to be that class's DEFAULT_PNPM_VERSION
#          (tests/vaadin_pnpm_version.py), and the check to fail on a copy with
#          another pnpm version, naming both.
#          Expect java/config/findsecbugs-crlf-jboss-logging.txt to be what
#          scripts/java/jboss_logging_sinks.py generates from the
#          jboss-logging and quarkus-core jars the committed checksums list
#          (in ~/.m2 after the fixtures ran, their SHA-256 verified;
#          tests/jboss_sinks_current.py), and the check to fail on a copy
#          without a line, naming it and the regeneration command.
#          Expect tests/gate_properties.txt to be what
#          tests/gate_properties_current.py reads from the descriptors of
#          the gate plugins the committed checksums list (in ~/.m2 after the
#          fixtures ran, and for cyclonedx-maven-plugin, which only make
#          audit runs, after dependency:get through mvn_checked.sh resolves
#          it, their SHA-256 verified): every user property of the
#          gate goals with its parameter and default, and the check to fail
#          on a copy without a row, naming it and the regeneration command.
#          Expect the make audit judge (scripts/java/audit.py check-poms)
#          over the effective POMs of java-multimodule copies to pass as they
#          are, and to fail on a module's own dependency-check.skip, one
#          inherited from the root, one in an active profile, a plugin <skip>
#          and a root <skipArtifactType> in pluginManagement, passing once an
#          entry accepts the module, and on a module whose parent module
#          skips, which the root lists; make audit itself, with a dummy NVD
#          key, to refuse a skipping module, one whose profile an
#          environment variable activates, a configuration of the help plugin
#          in the root pom, a root setting with an attribute and a root
#          <reactorProjects>, before dependency-check runs; and
#          dependency-check-maven's aggregate descriptor to bind the settings
#          audit.py judges and audit.sh forces as audit.py expects, and
#          dependency-check-core's dependencycheck.properties to hold the
#          values of the internal keys audit.sh forces (the jars the committed
#          checksums list). Expect make audit's OSV step (scripts/java/osv.sh,
#          with a dummy NVD key and dependency-check's update off, which needs
#          the network for the scanner and the OSV database): no finding in
#          java-multimodule; commons-collections 3.2.1 in a module named and
#          failing the target, no longer once devkit.toml accepts its
#          advisories, and still named in a module with maven.deploy.skip;
#          narrowing -D of cyclonedx-maven-plugin in MAVEN_ARGS, and its
#          output and exclusion settings set there, changing nothing.
#          Expect scripts/java/frontend_licenses.sh, with the network for the
#          scanner and deps.dev, to fail a lockfile's highcharts, LGPL package,
#          missing version and git dependency until they are accepted, to read
#          both documents of a pnpm-lock.yaml, and to pass a lockfile of a dev,
#          an optional, an aliased and a bundled package once the LGPL is
#          allowed.
#          Expect help:evaluate with -Dnative on java-quarkus' api to show the
#          Quarkus parent's native profile (skipITs false,
#          quarkus.native.enabled true) and a module's own skipITs to win over
#          it, and help:effective-pom with -Pproduction on its ui to bind
#          vaadin-maven-plugin's prepare-frontend and build-frontend at
#          compile, with no configuration of its own that sets the Node
#          version, CI build, home Node, pnpm or React flag, with the parent's
#          Node, CI, pnpm and React properties, all handed to
#          quarkus-maven-plugin (the Quarkus build step and dev mode), and all
#          but the CI one to the JVMs of surefire and failsafe, beside
#          devkit.execution; neither builds natively or runs the frontend build,
#          and each of those two checks fails without its flag, the second also
#          on a parent that hands the pnpm property on as the React one; without
#          -Pproduction, pluginManagement holds vaadin-maven-plugin at
#          vaadin.version. Expect
#          vaadin-maven-plugin's descriptor to read those properties under
#          those names (from ~/.m2, where dependency:get through mvn_checked.sh
#          resolves the jar first, its SHA-256 verified), and that check to
#          refuse a jar whose hash differs, one the checksums do not list, a
#          missing one, a descriptor that binds ciBuild to another property and
#          a Vaadin parent that does not define vaadin.ci.build. Expect
#          help:effective-pom on java-quarkus' ui to manage every library the
#          Quarkus and Vaadin parents pin ahead of their platform at the pin,
#          and each pin to be above the version the platform brings and to
#          keep the platform's exclusions, and that check to refuse a pin that
#          is not or does not, and one the effective pom does not follow.
#          Expect quarkus:dev on java-quarkus' api and ui, run through
#          mvn_checked.sh into a local repository of its own (dev mode's own
#          artifacts outside java/checksums resolve unverified there), to start
#          non-interactively, the dev JVM to carry the Quarkus parent's jvmArgs
#          and, on ui, the Vaadin parent's systemProperties, resolved, and make
#          kill to leave no process behind. Expect it to fail on a jvm.args the
#          JVM rejects and on a vaadin.build.* key Vaadin does not define,
#          naming each. Expect every other systemProperties key, and the
#          usage-statistics opt-out the ui dev start passes (whose effect is
#          not asserted), to be vaadin. plus an InitParameters constant of the
#          flow-server jar in ~/.m2 after the fixtures ran, the committed
#          checksums listing it (its SHA-256 verified;
#          tests/vaadin_dev_keys.py), and that check to fail on a mistyped one.
#          Without Maven, every Java program of scripts/java must pass
#          javac --release 24 -Xlint:all -Werror, and UnusedMethods.java print
#          exactly expected.txt on the two modules and the stub jar of
#          tests/fixtures/unused-methods, leave out what the accepted methods on
#          its stdin reach and name the stale and unneeded ones among them,
#          fail, naming the culprit, on each input it rejects (among them a
#          class under META-INF/versions, three broken class files and a NUL in
#          the classpath file), and succeed on an empty classpath file and a
#          .pom entry, on a module without classes that another module's
#          classpath names and on a project without a class, where an accepted
#          method is stale; it must report the method of a project that
#          declares its own Observes, tell a handwritten class from a
#          generated one of the same file name, and read each module's
#          classpath for its library versions; make lint on a monolith
#          copy must fail on an unaccepted method, on a stale entry and, from
#          an old classpath file, on a project's execution unused-methods
#          with <skip>true</skip>, and must write the same classpath file
#          under every -D of the pinned build-classpath parameters and a
#          plugin-level <prefix>; it must also read a module MODULES does not
#          list, pass on a module with <skipMain>true</skipMain> saying it is
#          not checked, and fail, as make test must, on a malformed devkit.toml
#          entry before Maven starts.
#          scripts/java/ToolNamedAnnotations.java must print exactly the
#          expected.txt of tests/fixtures/tool-named-annotations on its
#          module and stub jar, each line of which tool_named_annotations.py
#          must accept, fail, naming the class file, on one with a broken
#          annotation descriptor, on a directory named like a class file, on
#          a link to a missing one and, naming the link, on a link to a
#          directory as target/classes or below it (UnusedMethods.java too, for
#          the first), read a module whose target or a class file is a link,
#          and add nothing for a module without classes.
#          scripts/java/UnmarkedClasses.java must print exactly the
#          expected.txt of tests/fixtures/unmarked-classes on its two modules
#          and stub jar, add nothing for a module without classes, and fail,
#          naming the class file, on one with a broken annotation descriptor.
#          make lint ONLY=app, on a module whose class extends a library class
#          that declares a member annotation named SuppressWarnings and uses it,
#          and uses a library repeatable twice with its container named
#          NullUnmarked, must fail on both, naming each, and pass without them.
#          audit runs only without an NVD key, where it must refuse to
#          start, and help:effective-pom with a key set must name the key's
#          variable and the threshold 0, and hold no key, key element or
#          suppression file; kill runs here only to stop dev
#          mode (the shell part tests it). Needs bash >= 4, make, procps (pgrep, pkill, ps), JDK 25, python3 >= 3.11, git >= 2.36 (SSH signing; lint-secrets' remerge)
#          and ssh-keygen (OpenSSH 8.1 or later), to sign and verify the tag,
#          curl, tar, sha256sum or shasum, node with npm and the network (the
#          default DEVKIT_MAVEN_MIRROR list, of which Maven Central alone
#          suffices, github.com, osv-vulnerabilities.storage.googleapis.com,
#          api.deps.dev, the npm registry);
#          ~/.m2 is used as is, and never installed into (the fixture builds
#          resolve into it, and the Vaadin plugin check resolves
#          vaadin-maven-plugin's jar, which no build does); the ui dev start
#          runs with the real HOME, so ~/.vaadin is Vaadin's (its usage
#          statistics switched off); tampered_plugin copies the compiler
#          plugin's jar from ~/.m2/repository, and the install checks assume
#          it is the local repository, and their offline make test fails on
#          missing plugins when settings.xml moves it.
#   python run every tests/fixtures/python-* consumer, pinned the same way, in
#          an environment no later part inherits: user-level uv configuration
#          (XDG_CONFIG_HOME), the caches and uv's Python downloads in the temp
#          dir, no pip configuration file, no inherited UV_*, PIP_*,
#          VIRTUAL_ENV or PYTHONPATH; the first make install runs the
#          hash-verified uv bootstrap, whatever uv is on PATH, and the second
#          fixture reuses its copy; system-level uv configuration (/etc/uv) is
#          not isolated. Then make
#          help, install, check, lint, test, format and audit (nothing to
#          audit); ruff's walk must skip the .devkit link, and nothing but
#          caches and .venv may change (uv.lock included). Then break copies
#          and expect lint (format, an unused import, an unused function, a
#          duplicated test module, an unparseable file only the anchored-match
#          gate reads, which it must report with .venv's Python, and, under
#          each of another repository's GIT_DIR, GIT_WORK_TREE and
#          GIT_INDEX_FILE, anchored matches in a tracked but ignored module and
#          in an untracked one, which make check must count), run no .pth file
#          of .venv's site-packages in that gate (with -S dropped, in a scratch
#          copy of lint.sh, it must), test
#          (an unused function, after the tests pass; coverage, coverage not
#          activated, a package installed behind uv's back or a uv.lock changed
#          without make install, the pinned uv copy missing, a workspace
#          member's or a packaged root's pyproject.toml touched; and make test
#          must clear pytest's cache, --lf in addopts,
#          and ignore a stale .coverage under --cov-append), install (a stale
#          uv.lock),
#          check (a tool missing from .venv, no pytest-cov, the Python pin, a
#          Python pin of 3.10 or 3.9, which fails, and of 3.11, which passes
#          the floor and fails at the next check, its format, no
#          .python-version, COVERAGE_FLOOR unset or not a percent, no install,
#          MODULES against the workspace or as a glob, no [python.duplication] or
#          [tool.vulture] paths) and audit (a vulnerable dependency, one only
#          OSV lists, one only win32 installs, a certifi below devkit's
#          minimum, a uv.lock changed without make install) to fail for that
#          reason. Expect make format to fix a format and an unused-import
#          break so that lint passes, and audit to pass on current runtime
#          dependencies, one of them through a local path dependency (and with
#          a certifi on PYTHONPATH that must not reach pip-audit), on runtime
#          dependencies only win32 installs, and on a name locked at two
#          versions. In the
#          workspace, whose core is a package and app a virtual member: test
#          ONLY=packages/app tests app alone, lint
#          ONLY=packages/app passes over a format break in core that lint
#          fails, and JUNIT_DIR=reports writes one report per member into the
#          project. Needs procps (ps, pkill), git >= 2.36 (SSH signing;
#          lint-secrets' remerge), make, ssh-keygen (OpenSSH 8.1 or later), python3 >= 3.11 with venv
#          and pip, curl, tar, sha256sum or shasum and the network (PyPI, its
#          advisory API, api.osv.dev, github.com, and uv's Python downloads
#          when no CPython of the pin is installed), and node with npm for
#          the copy-paste gate, which installs jscpd from the npm registry;
#          the fixtures hold no
#          Markdown, so lint-md does not run markdownlint.
set -euo pipefail
if ((BASH_VERSINFO[0] < 4)); then
  echo "ERROR: tests/run.sh needs bash 4 or later (globstar); this is bash $BASH_VERSION." >&2
  exit 1
fi
shopt -s globstar

root=$(cd "$(dirname "$0")/.." && pwd)
fails=0
# Reset, so none comes from the caller's environment (prepare and publish skip what is set).
work='' label_prefix='' tag='' bare='' commit='' check_dir='' only='' exempt='' whole=''
ran=0 # the checks that ran, with a selection the selected ones alone
called=0 # the calls of check, selected or not, which the end of the file holds to the number --list java names
declare -A selected=() # by label: with only set (to the option that selected them), check runs these
# Functions nearly every java check reaches: java_list leaves them out of each check's KEY and gives them, with what
# they call, a line of their own.
harness=' check selected_matches check_watchdog thread_dumps jcmd_ends descendants kept_logs '
harness+='kept make_out make_says setup sed_into prepare publish clean_env '
newest_python=3.15 # the newest stable CPython; floor_newest_stable fails when the pinned uv offers a newer one
# Seconds a check may run, then its process tree gets TERM and, check_grace seconds later, KILL. This is well above
# what the slowest check takes on a CI runner: a check beyond it is hung, and ending the run beats holding it open for
# hours. A check runs one case (a bundle of more than a handful of make runs is split into one check per case), so a new
# case adds a check, not seconds to one.
# Before the TERM, the thread dumps of its JVMs take at most dump_limit seconds in all.
check_limit=600 check_grace=10 dump_limit=20
# shellcheck source=SCRIPTDIR/../scripts/lib/tree.sh
. "$root/scripts/lib/tree.sh"
# shellcheck source=SCRIPTDIR/swap_signers.sh
. "$root/tests/swap_signers.sh"

uncache() { chmod -R u+w "$@" 2>/dev/null || :; rm -rf "$@"; } # the caches are read-only, directories too
# The parent of every check's scratch directory (check_dir), removed at exit with $work. Only this shell cleans up: a
# subshell signalled before it resets its traps (the watchdog, when check ends the check at once) runs the inherited one.
# check's watchdog needs both, and without them it fails silently (a check would wait out check_limit).
{ command -v ps && command -v pgrep && command -v pkill; } >/dev/null || {
  echo "ERROR: tests/run.sh needs procps (ps, pgrep, pkill)." >&2
  exit 1
}
checks=$(mktemp -d) self=$$
cleanup() { [[ $BASHPID != "$self" ]] || uncache ${work:+"$work"} "$checks"; }
trap cleanup EXIT

# descendants PID...: the given pids and every process below them, from the ps table (POSIX ps options, as procps
# and macOS take them), each parent before its children. The roots print even when ps fails.
descendants() {
  ps -A -o pid= -o ppid= | awk -v roots="$*" '
    { kids[$2] = kids[$2] " " $1 }
    END {
      n = split(roots, q, " ")
      for (i = 1; i <= n; i++) {
        print q[i]
        m = split(kids[q[i]], c, " ")
        for (j = 1; j <= m; j++) q[++n] = c[j]
      }
    }'
}

# kept_logs DIR: the files kept wrote into DIR, one per run, in order (compgen -G does not sort).
kept_logs() { compgen -G "$1/kept.*" | sort || :; }

# jcmd_ends PID END FILE: wait for the jcmd job PID until SECONDS reaches END, then KILL it. When it did not succeed,
# append why to FILE and fail.
jcmd_ends() {
  local rc=0 why
  while ((SECONDS < $2)) && kill -0 "$1" 2>/dev/null; do sleep 0.2; done
  { kill -KILL "$1" || :; wait "$1" || rc=$?; } 2>/dev/null # the redirect also takes bash's "Killed" job message
  ((rc)) || return 0
  why="exited $rc"
  ((rc != 137 || SECONDS < $2)) || why="did not finish within ${dump_limit}s" # 137 before that: something else KILLed it
  echo "no thread dump: jcmd $why" >>"$3"
  return 1
}

# thread_dumps DIR PID...: a thread dump of each JVM among the given pids, within dump_limit seconds for all of it.
# Every outcome is a file DIR/threads.*, which check prints as it is, the first line as its heading: threads.PID per
# JVM (a line naming it, jcmd's output and, where jcmd failed, why), else threads.none, saying why no JVM was asked.
# jcmd is that of JAVA_HOME's JDK, which the Maven targets run on, else PATH's. Only a pid jcmd -l lists is asked,
# never one picked by name: a process of that name need not be a JVM (as check_times_out's is not), nor a JVM have it.
thread_dumps() {
  local dir=$1 end=$((SECONDS + dump_limit)) none=$1/threads.none line pid job asked=() jcmd=${JAVA_HOME:+$JAVA_HOME/bin/}jcmd
  shift
  command -v "$jcmd" >/dev/null || { echo "no thread dump: $jcmd not found" >"$none"; return; }
  echo "jcmd -l:" >"$none"
  "$jcmd" -l </dev/null >>"$none" 2>&1 &
  jcmd_ends $! "$end" "$none" || return 0
  while read -r line; do
    pid=${line%% *}
    [[ $pid =~ ^[0-9]+$ && " $* " == *" $pid "* ]] || continue
    echo "thread dump of JVM $line" >"$dir/threads.$pid"
    "$jcmd" "$pid" Thread.print </dev/null >>"$dir/threads.$pid" 2>&1 &
    asked+=("$!:$pid")
  done <"$none"
  ((${#asked[@]})) || { echo "no thread dump: no JVM among the check's processes" >"$none"; return; }
  rm "$none"
  for job in "${asked[@]}"; do jcmd_ends "${job%:*}" "$end" "$dir/threads.${job#*:}" || :; done
}

# check_watchdog PARENT PID DIR: after check_limit seconds, TERM the check job PID and what it started (all at once),
# then KILL what remains check_grace seconds later. It stays in run.sh's process group, so the tree is found by parent
# pids: a process that detaches (setsid, a double fork that reparents it to init) is out of reach. The sleeps are
# waited for, so a TERM to the watchdog ends its sleep with it. It leaves when PARENT, the shell running check, is
# gone, so an orphan watchdog signals nothing. Accepted: the KILL pass signals the pids it remembered from the TERM
# pass, and one of them could be reused within check_grace (a pid counter wrapping in seconds); likewise the pid of a
# check, or of a jcmd, that ends by itself during the thread dumps, within dump_limit. Errexit is inherited: nothing
# here may end it early. The thread dumps come before the TERM, which ends the JVMs; the jcmds are the watchdog's
# children, so no part of the tree it signals.
check_watchdog() {
  local parent=$1 pid=$2 dir=$3 tree
  # Kills the watchdog's children (a sleep, the jcmds), whichever have started, and reaps them.
  trap 'pkill -P "$BASHPID" 2>/dev/null || :; wait; exit 0' TERM INT
  sleep "$check_limit" &
  wait
  : >"$dir/timed_out" || :
  kill -0 "$parent" 2>/dev/null || exit 0
  # shellcheck disable=SC2046 # a list of pids
  thread_dumps "$dir" $(descendants "$pid") || :
  kill -0 "$parent" 2>/dev/null || exit 0
  tree=$(descendants "$pid") || : # what TERM orphans to init is only found again through this list
  # shellcheck disable=SC2086 # a list of pids
  kill -TERM $tree 2>/dev/null || :
  sleep "$check_grace" &
  wait
  kill -0 "$parent" 2>/dev/null || exit 0
  # shellcheck disable=SC2046,SC2086 # lists of pids
  kill -KILL $(descendants $tree) 2>/dev/null || :
}

# selected_matches ERE: whether ERE matches a selected label.
selected_matches() {
  local label
  for label in "${!selected[@]}"; do [[ ! $label =~ $1 ]] || return 0; done
  return 1
}

check() { # check LABEL COMMAND...: run COMMAND for at most $check_limit seconds and report how it went
  called=$((called + 1))
  local label=$1 start=$SECONDS rc=0 dir pid watch parent=$BASHPID files i
  shift
  # With a selection (only is set), the selected checks run, and those one of them builds on: such a check is given
  # exempt, an ERE of the labels of the checks that need it, also through another check ('.' for one that any check may
  # need). No test reports a label that ERE misses.
  if [[ -z $only || -n ${selected[$label]-} ]]; then
    ran=$((ran + 1))
  elif [[ -z $exempt ]] || ! selected_matches "$exempt"; then
    return 0
  fi
  dir=$(mktemp -d "$checks/check.XXXXXX")
  # In run.sh's own process group, so a Ctrl-C, Ctrl-Z, Ctrl-\ or hangup reaches the check as it always did. Without
  # job control bash makes an asynchronous job ignore INT and QUIT, which a function COMMAND would keep (it would run
  # on after a Ctrl-C), so the job restores them. COMMAND runs on the left of ||, as it did when check ran it
  # directly, so errexit stays off inside it.
  { trap - INT QUIT; check_dir=$dir "$@" || exit $?; } &
  pid=$!
  check_watchdog "$parent" "$pid" "$dir" &
  watch=$!
  wait "$pid" 2>/dev/null || rc=$?
  if [[ -e $dir/timed_out ]]; then
    wait "$watch" 2>/dev/null || : # it ends after its KILL pass
    rc=timeout
  else
    kill "$watch" 2>/dev/null || : # the watchdog ends its own sleep
    wait "$watch" 2>/dev/null || :
  fi
  if [[ $rc == 0 ]]; then
    echo "PASS ${label_prefix-}$label ($((SECONDS - start))s)"
  elif [[ $rc == timeout ]]; then
    echo "FAIL ${label_prefix-}$label (timed out after ${check_limit}s)"
    fails=$((fails + 1))
    # What the check's make and Maven runs (kept) had written by then, one run after the other.
    mapfile -t files < <(kept_logs "$dir")
    for i in "${!files[@]}"; do
      printf '    -- make or Maven run %d\n' "$((i + 1))"
      sed 's/^/    /' "${files[i]}"
    done
    for i in "$dir"/threads.*; do
      [[ ! -e $i ]] || sed '1s/^/    -- /; 1!s/^/    /' "$i"
    done
    echo "The run stops at the first timed-out check ($fails failed so far)."
    rm -rf "$dir"
    exit 1
  else
    echo "FAIL ${label_prefix-}$label (exit $rc, $((SECONDS - start))s)"
    fails=$((fails + 1))
  fi
  rm -rf "$dir"
}

# only_ran: with a selection, say how many checks ran; fails when another number ran than was selected. Without one,
# nothing.
only_ran() {
  [[ -n $only ]] || return 0
  ((ran == ${#selected[@]})) || {
    echo "ERROR: $only selected ${#selected[@]} check(s), but $ran of them ran." >&2
    return 1
  }
  echo "$only: $ran selected check(s) ran, not the whole java part; CI runs the rest."
}

# git_isolated [FILE...]: each test file (default: every tests/*_test.sh) that sets GIT_CONFIG_GLOBAL
# also unsets GIT_TEMPLATE_DIR, exports GIT_ATTR_NOSYSTEM=1, and exports XDG_CONFIG_HOME under its own
# $work, or unsets it beside an own HOME. GIT_CONFIG_GLOBAL keeps out the caller's config only: git
# still reads $XDG_CONFIG_HOME/git/ignore and attributes (unset, $HOME/.config/git's),
# /etc/gitattributes, and copies GIT_TEMPLATE_DIR's hooks into every repository it inits. Each such
# file also points GIT_CONFIG_GLOBAL at its own $work/gitconfig and writes maintenance.auto false and
# gc.auto 0 into that file by path: git starts automatic maintenance after commits, fetches, merges
# and pushes into a local repository, which can detach a process that stays a zombie holding its pid
# under a PID 1 that does not reap (a CI job container's), until fork fails. Names what each file
# misses. It matches the values, and reads top-level lines, so it cannot see that no later line undoes
# a setting. prepare does the same for the template, attributes and XDG files of the java and python
# parts, and publish writes the two settings.
git_isolated() {
  local file missing bad=0
  (($#)) || set -- "$root"/tests/*_test.sh
  for file; do
    grep -q 'GIT_CONFIG_GLOBAL=' "$file" || continue
    missing=()
    # No \b: BSD grep -E need not have it. "(.* )?" keeps XDG_CACHE_HOME= from counting as HOME=.
    grep -Eq '^unset (.* )?GIT_TEMPLATE_DIR( |$)' "$file" || missing+=("unset GIT_TEMPLATE_DIR")
    grep -Eq '^export (.* )?GIT_ATTR_NOSYSTEM=1( |$)' "$file" || missing+=("export GIT_ATTR_NOSYSTEM=1")
    # shellcheck disable=SC2016 # the literal $work the test files write
    grep -Eq '^export (.* )?GIT_CONFIG_GLOBAL=\$work/gitconfig( |$)' "$file" || missing+=("export GIT_CONFIG_GLOBAL=\$work/gitconfig")
    # shellcheck disable=SC2016 # the literal $work the test files write
    grep -Eq '^git config --file "\$work/gitconfig" maintenance\.auto false( |$)' "$file" ||
      missing+=("git config --file \"\$work/gitconfig\" maintenance.auto false")
    # shellcheck disable=SC2016 # the literal $work the test files write
    grep -Eq '^git config --file "\$work/gitconfig" gc\.auto 0( |$)' "$file" ||
      missing+=("git config --file \"\$work/gitconfig\" gc.auto 0")
    # shellcheck disable=SC2016 # the literal $work the test files write
    grep -Eq '^export (.* )?XDG_CONFIG_HOME=\$work/' "$file" ||
      { grep -Eq '^unset (.* )?XDG_CONFIG_HOME( |$)' "$file" && grep -Eq '^export (.* )?HOME=' "$file"; } ||
      missing+=("export XDG_CONFIG_HOME=\$work/... (or unset it beside an own HOME)")
    ((${#missing[@]} == 0)) || {
      printf -v missing '%s, ' "${missing[@]}"
      echo "${file#"$root"/}: git isolation lacks ${missing%, }" >&2
      bad=1
    }
  done
  return $bad
}

# git_isolated_rejects SED TEXT [FILE]: git_isolated fails on a copy of FILE (default tests/tag_test.sh)
# run through SED (which must change it), saying TEXT.
git_isolated_rejects() {
  local dir err status file=$root/tests/${3:-tag_test.sh}
  dir=$(mktemp -d) && sed "$1" "$file" >"$dir/x_test.sh" && ! cmp -s "$dir/x_test.sh" "$file" &&
    ! err=$(git_isolated "$dir/x_test.sh" 2>&1) && [[ $err == *"$2"* ]]
  status=$?
  rm -rf "$dir"
  return $status
}

# upgrade_notes_linked [README]: README's lines linking into docs/upgrade/ are one list item per file there, so a
# consumer's bump finds each.
upgrade_notes_linked() {
  diff <(for f in "$root"/docs/upgrade/*; do f=${f##*/from-}; echo "- [Upgrading from ${f%.md}](docs/upgrade/from-$f)"; done | sort) \
    <(grep -F '](docs/upgrade/' "${1:-$root/README.md}" | sort)
}
# upgrade_notes_linked_rejects SED LINE: upgrade_notes_linked fails on a README run through SED, its diff holding LINE.
upgrade_notes_linked_rejects() {
  local out
  ! out=$(upgrade_notes_linked <(sed "$1" "$root/README.md")) && grep -qxF -e "$2" <<<"$out"
}

shellcheck_all() {
  (cd "$root" && shellcheck -x devkitw .gitea/*.sh scripts/**/*.sh scripts/lib/git_status/git tests/*.sh)
}

# shell_tests: every test file of the shell part, run again by the floor part; but not lint_python_test.sh, whose tools
# the floor part's fresh cache would download each time.
shell_tests() {
  check "devkitw tests" "$root/tests/devkitw_test.sh"
  check "select_modules tests" "$root/tests/select_modules_test.sh"
  check "make tests" "$root/tests/make_test.sh"
  check "lint in test tests" "$root/tests/lint_in_test_test.sh"
  check "frontend rewrite tests" "$root/tests/frontend_rewrite_test.sh"
  check "devkit Makefile tests" "$root/tests/devkit_makefile_test.sh"
  check "kill tests" "$root/tests/kill_test.sh"
  check "check_frontend_deps tests" "$root/tests/check_frontend_deps_test.sh"
  check "pnpm_readers tests" "$root/tests/pnpm_readers_test.sh"
  check "formatter_lockfile tests" "$root/tests/formatter_lockfile_test.sh"
  check "vaadin_node_version tests" "$root/tests/vaadin_node_version_test.sh"
  check "vaadin_pnpm_version tests" "$root/tests/vaadin_pnpm_version_test.sh"
  check "vaadin_dev_keys tests" "$root/tests/vaadin_dev_keys_test.sh"
  check "jboss_sinks_current tests" "$root/tests/jboss_sinks_current_test.sh"
  check "gate_properties_current tests" "$root/tests/gate_properties_current_test.sh"
  check "gate_properties_classified tests" "$root/tests/gate_properties_classified_test.sh"
  check "pmd_rules tests" "$root/tests/pmd_rules_test.sh"
  check "tests/gate_properties_classified.txt classifies every row of tests/gate_properties.txt" \
    python3 -I -B "$root/tests/gate_properties_classified.py" "$root/tests/gate_properties.txt" \
    "$root/tests/gate_properties_classified.txt" "$root/tests/run.sh" "$root/docs/contract.md"
  check "parent_check tests" "$root/tests/parent_check_test.sh"
  check "check_pins tests" "$root/tests/check_pins_test.sh"
  check "check_decisions tests" "$root/tests/check_decisions_test.sh"
  check "devkitw lint tests" "$root/tests/devkitw_lint_test.sh"
  check "python floor tests" "$root/tests/python_floor_test.sh"
  check "markdown tests" "$root/tests/markdown_test.sh"
  check "secrets tests" "$root/tests/secrets_test.sh"
  check "hooks tests" "$root/tests/hooks_test.sh"
  check "uv_project tests" "$root/tests/uv_project_test.sh"
  check "get_uv tests" "$root/tests/get_uv_test.sh"
  check "pinned_maven tests" "$root/tests/pinned_maven_test.sh"
  check "mvn_checked tests" "$root/tests/mvn_checked_test.sh"
  check "native_gaps tests" "$root/tests/native_gaps_test.sh"
  check "sealed_dir tests" "$root/tests/sealed_dir_test.sh"
  check "fetch tests" "$root/tests/fetch_test.sh"
  check "coverage_floor tests" "$root/tests/coverage_floor_test.sh"
  check "coverage tests" "$root/tests/coverage_test.sh"
  check "version_check tests" "$root/tests/version_check_test.sh"
  check "python invocations tests" "$root/tests/python_invocations_test.sh"
  check "python clean tests" "$root/tests/python_clean_test.sh"
  check "python audit tests" "$root/tests/python_audit_test.sh"
  check "python audit judge tests" "$root/tests/python_audit_judge_test.sh"
  check "java clean tests" "$root/tests/java_clean_test.sh"
  check "java audit tests" "$root/tests/java_audit_test.sh"
  check "java audit judge tests" "$root/tests/java_audit_judge_test.sh"
  check "frontend licenses tests" "$root/tests/frontend_licenses_test.sh"
  check "unused_methods tests" "$root/tests/unused_methods_test.sh"
  check "duplication tests" "$root/tests/duplication_test.sh"
  check "anchored_match tests" "$root/tests/anchored_match_test.sh"
  check "markdown isolation tests" "$root/tests/markdown_isolation_test.sh"
  check "closure_audit tests" "$root/tests/closure_audit_test.sh"
  check "tag tests" "$root/tests/tag_test.sh"
  check "release script tests" "$root/tests/release_test.sh"
  check "git tooling tests" "$root/tests/git_tooling_test.sh"
  check "apt_install tests" "$root/tests/apt_install_test.sh"
}

# kept_then_stuck DIR: check_times_out's check, a kept run whose output is discarded, then DIR's make run, which hangs.
kept_then_stuck() { kept echo kept-line >/dev/null && make_says pass "$1" all; }

# check_times_out [wedged|jvm]: a check that outlives check_limit ends the run with a timed-out FAIL that prints what
# the check's kept runs (one discarded, then make_out's) had written and then its thread dumps, or why there are none,
# and leaves no process of the check, jcmd or watchdog behind. The check hangs in a JVM stand-in (built as in
# kill_test.sh, which ignores TERM so that the KILL pass is what ends it), with no jcmd; wedged: a stub jcmd lists the
# stand-in and then hangs, ignoring TERM; jvm: it hangs in a real JVM, whose dump must show where.
check_times_out() {
  (
    # shellcheck disable=SC2030 # the subshell counts its own fails, which the checks inside it add to
    local mode=${1-} dir out rc=0 start=$SECONDS fails=0 check_limit=2 check_grace=2 dump_limit=20 found self=$BASHPID
    local only='' home text after says # only: the checks inside run under a selection too
    dir=$(mktemp -d "${TMPDIR:-/tmp}/devkit-timeout.XXXXXX")
    # Guarded as cleanup is: the checks' watchdogs, signalled early, would run the inherited trap.
    trap '[[ $BASHPID != "$self" ]] || { pkill -KILL -f "$dir" 2>/dev/null || :; rm -rf "$dir"; }' EXIT
    mkdir "$dir/bin"
    ln -s "$(command -v gnusleep || command -v sleep)" "$dir/bin/java"
    home=$dir says=("-- no thread dump: $dir/bin/jcmd not found") # home: the JAVA_HOME the watchdog takes jcmd from
    # The stand-in ignores TERM and its parent does not, so TERM orphans it and only the remembered list finds it.
    printf 'all:\n\t@echo marker-line\n\t@bash -c '\''(trap "" TERM; exec "%s/bin/java" 300) & wait'\''\n' "$dir" >"$dir/Makefile"
    case $mode in
      '') ;;
      wedged)
        # What the stub sleeps in names $dir too, so the search for survivors finds it.
        # shellcheck disable=SC2016 # the stub's own $1 and sed's $
        printf '#!/bin/sh\nif [ "$1" = -l ]; then pgrep -fx "%s/bin/java 300" | sed "s/$/ Stand-in/"\nelse trap "" TERM; exec "%s/bin/java" 299; fi\n' \
          "$dir" "$dir" >"$dir/bin/jcmd"
        chmod +x "$dir/bin/jcmd"
        dump_limit=5
        says=("-- thread dump of JVM " "Stand-in" "no thread dump: jcmd did not finish within 5s")
        ;;
      jvm)
        home=${JAVA_HOME-} check_limit=10 # for the JVM to be up on a slow runner
        printf '%s\n' 'public class Hang {' '  public static void main(String[] args) throws Exception { hangHere(); }' \
          '  static void hangHere() throws Exception { Thread.sleep(300_000); }' '}' >"$dir/Hang.java"
        # By its full path, so the search for survivors finds the JVM.
        printf 'all:\n\t@echo marker-line\n\t@"%s" "%s/Hang.java"\n' "${home:+$home/bin/}java" "$dir" >"$dir/Makefile"
        says=("-- thread dump of JVM " "Full thread dump" "at Hang.hangHere(")
        ;;
      *) echo "check_times_out: no mode '$mode'"; exit 1 ;;
    esac
    out=$(JAVA_HOME=$home check "stuck" kept_then_stuck "$dir") || rc=$?
    after=${out#*"    marker-line"}
    for text in "${says[@]}"; do [[ $after == *"$text"* ]] || rc="$rc, without '$text' after the make log"; done
    [[ $rc == 1 && $out == *"FAIL stuck (timed out after ${check_limit}s)"* &&
      $out == *$'    -- make or Maven run 1\n    kept-line\n    -- make or Maven run 2\n'*"    marker-line"* &&
      $out == *"stops at the first timed-out check (1 failed so far)"* ]] || {
      printf '%s\n(status %s)\n' "$out" "$rc"
      exit 1
    }
    ((SECONDS - start < check_limit + dump_limit + check_grace + 6)) || { echo "returned after $((SECONDS - start))s"; exit 1; }
    found=0
    pgrep -f "$dir" >/dev/null || found=$?
    [[ $found == 1 ]] || { echo "pgrep -f $dir exited $found: a process naming it survived, or pgrep failed"; exit 1; }
    # A check that ends in time leaves no watchdog behind (a limit no other sleep has).
    fails=0 check_limit=7331
    check "quick" true >"$dir/out"
    [[ $(<"$dir/out") == "PASS quick "* && $fails == 0 ]] || { cat "$dir/out"; exit 1; }
    found=0
    pgrep -fx "sleep 7331" >/dev/null || found=$?
    [[ $found == 1 ]] || { echo "pgrep exited $found: a watchdog survived a check that passed, or pgrep failed"; exit 1; }
  )
}

# thread_dump_reasons: thread_dumps says why there is no dump where jcmd -l fails, where no JVM it lists is among the
# asked pids (that one is not asked), and where the dump itself fails.
thread_dump_reasons() {
  local dir=$check_dir/dumps name list want got
  mkdir -p "$dir/bin"
  # shellcheck disable=SC2016 # the stub's own $1
  printf '#!/bin/sh\nif [ "$1" = -l ]; then . "%s/list"; else echo "asked $1"; exit 4; fi\n' "$dir" >"$dir/bin/jcmd"
  chmod +x "$dir/bin/jcmd"
  while IFS='|' read -r name list want; do
    rm -f "$dir"/threads.*
    echo "$list" >"$dir/list"
    JAVA_HOME=$dir thread_dumps "$dir" 41 42
    got=$(cd "$dir" && for i in threads.*; do echo "$i: $(paste -sd '~' "$i")"; done)
    [[ $got == "$want" ]] || { printf '%s: got  %s\nwant %s\n' "$name" "$got" "$want"; return 1; }
  done <<'EOF'
jcmd -l fails|echo junk; exit 3|threads.none: jcmd -l:~junk~no thread dump: jcmd exited 3
no JVM of the check|echo 7 Other|threads.none: no thread dump: no JVM among the check's processes
the dump fails|echo 7 Other; echo 42 Mine|threads.42: thread dump of JVM 42 Mine~asked 42~no thread dump: jcmd exited 4
EOF
}

# only_selects: with a selection, check runs the selected checks and those whose exempt matches a selected label, and no
# others; only_ran counts the selected ones and fails when another number ran.
# shellcheck disable=SC2016 # a label with a literal ${x}
only_selects() {
  (
    # shellcheck disable=SC2030 # the subshell counts its own
    local out rc=0 fails=0 ran=0 only="--only 'x'"
    local -A selected=([bad]=1 ['zeta ${x}']=1)
    out=$(check bad true; check "not bad" false; exempt=. check always true; exempt='^ze' check built true
      exempt='^not' check unbuilt false; check 'zeta ${x}' false; echo "ran $ran, failed $fails"; only_ran) || rc=$?
    [[ $rc == 0 && $out != *"not bad"* && $out != *unbuilt* &&
      $out == "PASS bad ("*$'\nPASS always ('*$'\nPASS built ('*$'\nFAIL zeta ${x} ('* &&
      $out == *$'\nran 2, failed 1\n--only \'x\': 2 selected check(s) ran, '* ]] || {
      printf '%s\n(status %s)\n' "$out" "$rc"
      exit 1
    }
    if out=$(check bad true; only_ran 2>&1) || [[ $out != *"selected 2 check(s), but 1 of them ran"* ]]; then
      printf 'only_ran passed, or said the wrong thing, with a selected check that did not run:\n%s\n' "$out"
      exit 1
    fi
  )
}

# only_unmatched: --only with a REGEX no label matches fails, saying so, before it runs a check.
only_unmatched() {
  local out rc=0
  out=$("$root/tests/run.sh" --only '^no check has this label$' java 2>&1) || rc=$?
  [[ $rc == 1 && $out == *"matches no check's label"* && $out != *PASS* && $out != *FAIL* ]] || {
    printf '%s\n(status %s)\n' "$out" "$rc"
    return 1
  }
}

# java_listed: --list java, run from an empty directory with a TMPDIR of its own, leaves no file in either, prints the
# harness line first, names no check twice, and each exempt pattern of its lines matches a label.
java_listed() {
  local dir=$check_dir/listed list labels twice ere
  mkdir -p "$dir/cwd" "$dir/tmp"
  list=$(cd "$dir/cwd" && TMPDIR=$dir/tmp "$root/tests/run.sh" --list java) || return
  [[ -z $(find "$dir/cwd" "$dir/tmp" -mindepth 1) ]] ||
    { echo "--list java left files behind:"; find "$dir"; return 1; }
  [[ $(head -n 1 <<<"$list" | cut -f3) == HARNESS ]] || { echo "the first line is not the harness's"; return 1; }
  labels=$(sed 1d <<<"$list" | cut -f3)
  [[ -n $labels ]] || { echo "no check is listed"; return 1; }
  twice=$(LC_ALL=C sort <<<"$labels" | uniq -d)
  [[ -z $twice ]] || { printf 'listed twice:\n%s\n' "$twice"; return 1; }
  while IFS= read -r ere; do
    grep -Eq -- "$ere" <<<"$labels" || { echo "exempt pattern matches no label: $ere"; return 1; }
  done < <(sed 1d <<<"$list" | cut -f2 | grep -vx -- - | LC_ALL=C sort -u)
}

# java_list_unfinished: java_list fails where java_part ends early, calls a command that does not exist or defines a
# function.
java_list_unfinished() {
  local body
  for body in 'check one true; exit 0' 'no_such_function; check one true' 'nested() { :; }; check one nested'; do
    if (eval "java_part() { $body; }" && java_list) >/dev/null 2>&1; then
      echo "java_list passed with a java_part of: $body"
      return 1
    fi
  done
}

# harness_defined: every name of the harness is a function, so that none is left behind by a rename.
harness_defined() {
  local name
  for name in $harness; do
    declare -F "$name" >/dev/null || { echo "harness names no function: $name"; return 1; }
  done
}

# changed_picks WANT [BASE]: changed_java BASE (default: base) on $root ends with WANT: the selected labels, sorted, a
# line each, 'whole' for the whole part, or 'status N' where it fails. What it printed is left in $check_dir/said.
changed_picks() {
  local got
  got=$(
    selected=()
    changed_java "${2-base}" >"$check_dir/said" 2>&1 || { echo "status $?"; exit; }
    [[ -z $whole ]] || { echo whole; exit; }
    for label in "${!selected[@]}"; do echo "$label"; done | LC_ALL=C sort
  )
  [[ $got == "$1" ]] || {
    printf 'expected:\n%s\ngot:\n%s\nit printed:\n' "$1" "$got"
    cat "$check_dir/said"
    return 1
  }
}

# said TEXT: what changed_picks left in $check_dir/said holds TEXT.
said() { grep -qF -- "$1" "$check_dir/said" || { cat "$check_dir/said"; return 1; }; }

# fake_list KEY LABEL PATHS...: writes $root's tests/run.sh, whose list holds these lines.
fake_list() {
  mkdir -p "$root/tests"
  {
    printf '%s\n' '#!/bin/sh' "cat <<'EOF'"
    printf '%s\t-\t%s\t%s\n' "$@"
    echo EOF
  } >"$root/tests/run.sh"
  chmod +x "$root/tests/run.sh"
}

# own_repo DIR: makes DIR a git repository, and git in this check read none of the caller's settings.
own_repo() {
  clean_env # before git init: a caller's GIT_DIR would have it write into that repository
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_ATTR_NOSYSTEM=1 XDG_CONFIG_HOME=$check_dir/xdg
  unset GIT_TEMPLATE_DIR
  git init -q -b main "$1" && git -C "$1" config user.name devkit &&
    git -C "$1" config user.email devkit@example.invalid && git -C "$1" config maintenance.auto false &&
    git -C "$1" config gc.auto 0
}

# changed_selects: changed_java on a repository of its own, whose tests/run.sh lists made-up checks.
changed_selects() {
  local root=$check_dir/repo other lint='java-a: make lint' install='java-a: make install'
  local -a list
  list=(1 HARNESS '' 2 "$lint" '' 3 "$install" docs 4 'quarkus:dev starts' '' 5 'reads jscpd' jscpd 6 'names the parent' java
    7 'run.sh: a check' '')
  own_repo "$root" || return
  mkdir -p "$root/docs" "$root/jscpd" "$root/java/parent" "$root/scripts/java"
  echo a >"$root/docs/contract.md"
  echo a >"$root/jscpd/package.json"
  echo a >"$root/java/parent/pom.xml"
  echo a >"$root/README.md"
  echo ignored >"$root/.gitignore"
  fake_list "${list[@]}"
  git -C "$root" add -A && git -C "$root" commit -q -m base && git -C "$root" branch base || return

  other=$(git -C "$root" commit-tree -m other "HEAD^{tree}") || return
  changed_picks 'status 2' "$other" || return # no merge base
  changed_picks '' || return
  said 'no java check is selected' || return
  echo b >"$root/ignored"
  changed_picks '' || return

  echo b >"$root/README.md" # a '-' row, and no check names it
  changed_picks '' || return
  said '  README.md: no check' || return
  echo b >"$root/jscpd/package.json" # a '-' row, whose directory a check names
  changed_picks 'reads jscpd' || return
  GIT_DIR=$check_dir/no-repository changed_picks 'reads jscpd' || return
  git -C "$root" add -A && git -C "$root" commit -q -m two && # committed, it still differs from the merge base
    changed_picks 'reads jscpd' && changed_picks '' HEAD || return

  rm "$root/jscpd/package.json" # deleted, by its old name
  changed_picks 'reads jscpd' HEAD || return
  git -C "$root" checkout -q jscpd/package.json || return
  git -C "$root" mv jscpd/package.json README.md.moved || return # renamed: both names, the new one in no row
  changed_picks whole HEAD || return
  said 'for: README.md.moved' && said 'jscpd/package.json: 1 check(s)' || return
  git -C "$root" mv README.md.moved jscpd/package.json || return
  git -C "$root" mv docs/contract.md README.md -f || return # renamed onto a mapped name: the old one still counts
  changed_picks "$install" HEAD || return
  git -C "$root" reset -q --hard || return

  echo b >"$root/scripts/java/kill.sh" # untracked
  changed_picks 'quarkus:dev starts' HEAD || return
  rm "$root/scripts/java/kill.sh"
  local odd=$'new dir/a\nfile \xc3\xa4'
  mkdir "$root/new dir" && echo b >"$root/$odd" || return
  changed_picks whole HEAD || return
  said "  $(printf %q "$odd"): the whole java part" || return
  rm -r "$root/new dir"

  echo b >"$root/java/parent/pom.xml" # a '+' row: the fixtures' targets, not the check that names the path
  changed_picks "$lint" HEAD && said "java/parent/pom.xml: the fixtures' own make targets" || return
  echo '# a comment' >>"$root/tests/run.sh"
  changed_picks "$lint" HEAD || return
  said '  tests/run.sh: 0 new or changed check(s)' || return
  git -C "$root" checkout -q java || return

  fake_list "${list[@]}" # tests/run.sh changed, its list not
  echo '# a comment' >>"$root/tests/run.sh"
  changed_picks '' HEAD || return
  fake_list 1 HARNESS '' 2 "$lint" '' 9 "$install" docs 4 'quarkus:dev starts' '' 5 'reads jscpd' jscpd \
    6 'names the parent' java 7 'run.sh: a check' '' 8 'a new check' ''
  changed_picks "a new check"$'\n'"$install" HEAD || return
  fake_list 8 HARNESS '' "${list[@]:3}" # the harness differs: the run.sh checks too
  changed_picks "$lint"$'\n''run.sh: a check' HEAD && said 'the harness differs' || return
  echo 'exit 3' >"$root/tests/run.sh"
  changed_picks 'status 1' HEAD || return # this tree's list fails
  git -C "$root" commit -q -a -m 'no list' && fake_list "${list[@]}" || return
  changed_picks whole HEAD || return # the merge base's does
  said 'lists no java checks (status 3)'
}

# changed_runs: the end of this file, on a tree of its own whose copy of run.sh redefines java_part: --changed says
# that nothing changed and makes no list (this java_part's would fail), and else runs what it selects, and a java part
# without a selection fails where it reaches a check that its list lacks.
changed_runs() {
  local dir=$check_dir/tree out
  local -a changed=("$BASH" "$dir/tests/run.sh" --changed HEAD java)
  own_repo "$dir" && java_part_tree "$dir" no_such_function && git -C "$dir" add -A &&
    git -C "$dir" commit -q -m base || return
  { out=$("${changed[@]}" 2>&1) && [[ $out == 'Nothing changed since '*': no java check is selected.' ]]; } ||
    { printf 'on the committed tree:\n%s\n' "$out"; return 1; }
  with_java_part 'check "a: one" true; check "a: two" false' >"$dir/tests/run.sh" &&
    git -C "$dir" commit -q -a -m two && with_java_part 'check "a: one" true; check "a: two" true' >"$dir/tests/run.sh" ||
    return
  { out=$("${changed[@]}" 2>&1) &&
    [[ $out == *$'\nPASS a: two ('*$'\n--changed HEAD: 1 selected check(s) ran, '* && $out != *'PASS a: one'* ]]; } ||
    { printf 'with one check changed:\n%s\n' "$out"; return 1; }
  # shellcheck disable=SC2016 # java_part's own $work, which java_list sets below /dev/null
  with_java_part 'check "a: one" true; [[ $work == /dev/null/* ]] || check "a: two" true' >"$dir/tests/run.sh" || return
  { ! out=$("$BASH" "$dir/tests/run.sh" java 2>&1) &&
    [[ $out == *'ERROR: the java part reached 2 check(s), not '* ]]; } ||
    { printf 'with a list that lacks a check:\n%s\n' "$out"; return 1; }
}

# with_java_part BODY: this file with java_part redefined to BODY, ahead of the code that runs the parts.
with_java_part() {
  sed '/^usage() {$/,$d' "$root/tests/run.sh" && echo "java_part() { $1; }" &&
    sed -n '/^usage() {$/,$p' "$root/tests/run.sh"
}

# java_part_tree DIR BODY: in DIR, what run.sh needs to run its java part, its java_part redefined to BODY.
java_part_tree() {
  mkdir -p "$1/tests" "$1/scripts/lib" && cp "$root/scripts/lib/tree.sh" "$1/scripts/lib/" &&
    cp "$root/tests/swap_signers.sh" "$1/tests/" && with_java_part "$2" >"$1/tests/run.sh" && chmod +x "$1/tests/run.sh"
}

# shard_runs: the end of this file, on a tree of its own: each --shard runs its checks of the list and the fixtures' own
# targets alone, and fails where java_part reaches a check that the list lacks, which is in no shard.
shard_runs() {
  local dir=$check_dir/shards out
  local -a shard=("$BASH" "$dir/tests/run.sh" --shard)
  java_part_tree "$dir" \
    'check "a: one" true; check "java-a: make lint" true; check "a: two" true; check "a: three" true' || return
  { out=$("${shard[@]}" 1/2 java 2>&1) && [[ $out != *'a: three'* &&
    $out == 'PASS a: one ('*$'\nPASS java-a: make lint ('*$'\nPASS a: two ('*$'\n--shard 1/2: 3 selected '* ]]; } ||
    { printf 'shard 1 of 2:\n%s\n' "$out"; return 1; }
  { out=$("${shard[@]}" 2/2 java 2>&1) && [[ $out != *'a: one'* && $out != *'a: two'* &&
    $out == 'PASS java-a: make lint ('*$'\nPASS a: three ('*$'\n--shard 2/2: 2 selected '* ]]; } ||
    { printf 'shard 2 of 2:\n%s\n' "$out"; return 1; }
  # shellcheck disable=SC2016 # java_part's own $work, which java_list sets below /dev/null
  java_part_tree "$dir" 'check "a: one" true; [[ $work == /dev/null/* ]] || check "a: two" true' || return
  { ! out=$("${shard[@]}" 1/2 java 2>&1) && [[ $out == *'ERROR: the java part reached 2 check(s), not '* ]]; } ||
    { printf 'with a list that lacks a check:\n%s\n' "$out"; return 1; }
}

# shard_matrix [WORKFLOW]: the shard matrix of WORKFLOW (default: ci.yml) is 1 to its step's N, in order.
shard_matrix() {
  local workflow=${1-$root/.gitea/workflows/ci.yml} n matrix
  n=$(sed -nE 's|^ *- run: tests/run\.sh --shard \$\{\{ matrix\.shard \}\}/([1-9][0-9]*) java$|\1|p' "$workflow")
  matrix=$(sed -nE 's/^ *shard: \[(.*)\]( #.*)?$/\1/p' "$workflow")
  [[ -n $n && ${matrix// /} == "$(seq "$n" | paste -sd, -)" ]] || {
    echo "the shard matrix [$matrix] is not 1 to the step's N, '$n'"
    return 1
  }
}

# shards_reject SED: shard_matrix fails on a copy of ci.yml run through SED, which must change it.
shards_reject() {
  local workflow=$root/.gitea/workflows/ci.yml copy=$check_dir/ci.yml
  sed "$1" "$workflow" >"$copy" && ! cmp -s "$workflow" "$copy" && ! shard_matrix "$copy" >/dev/null
}

# edited_tree NAME SED: a copy of the tree in $check_dir/work/NAME, its tests/run.sh run through SED, which must
# change it.
edited_tree() {
  { mkdir -p "$check_dir/work" && listed "$root" "$check_dir/work/$1" &&
    sed "$2" "$root/tests/run.sh" >"$check_dir/work/$1/tests/run.sh" &&
    ! cmp -s "$root/tests/run.sh" "$check_dir/work/$1/tests/run.sh"; } ||
    { echo "edit $1 failed or changed nothing: $2"; return 1; }
}

# lists_differ NAME HARNESS ERE [NOT]: the list of edited_tree NAME differs from that of base in the checks whose label
# ERE matches ('' for none), and in the harness's line where HARNESS is 1. With NOT, further checks may differ, a KEY
# erring towards more, but none that NOT matches; without it, no others do.
lists_differ() {
  local -A differing=()
  local want='' got missing other='' harness=0
  list_changes "$check_dir/base.list" "$check_dir/$1.list" || return
  [[ -z ${differing[HARNESS]-} ]] || { harness=1; unset 'differing[HARNESS]'; }
  [[ -z $3 ]] || want=$(cut -f3 "$check_dir/base.list" | grep -E -- "$3" | LC_ALL=C sort)
  got=$(for label in "${!differing[@]}"; do echo "$label"; done | LC_ALL=C sort)
  missing=$(LC_ALL=C comm -23 <(echo "$want") <(echo "$got"))
  [[ -z ${4-} ]] && other=$(LC_ALL=C comm -13 <(echo "$want") <(echo "$got")) || other=$(grep -E -- "$4" <<<"$got" || :)
  [[ $harness == "$2" && -z $missing && -z $other && (-z $3 || -n $want) ]] || {
    printf '%s: harness %s, expected %s; not selected:\n%s\nselected, though it should not be:\n%s\n' \
      "$1" "$harness" "$2" "$missing" "$other"
    return 1
  }
}

# changed_lists: on the lists of this tree and of edited copies of it below a directory work/, made side by side: a
# changed function selects the checks that reach it, a changed comment none (so the place of a tree changes no KEY),
# changed setup the checks that use its directory, a changed harness function the harness's line alone, a changed
# variable or MAVEN_ARGS that a list sets between its checks those that see it, and, beside a changed limit of the
# harness, a changed producer those that build on it. basic_run is five targets of each fixture, every glob of java_map
# matches a tracked file and every alternative an ERE names a label.
# shellcheck disable=SC2016 # sed programs that match a literal $work
changed_lists() {
  local name labels ere globs glob alternative file files fixtures pids=() bad=0
  local -a row alternatives
  clean_env
  edited_tree function '/^foreign_group() {/a\  : edited' &&
    edited_tree comment "s/^  # gitleaks' parser reads /  # gitleaks' parser takes /" &&
    edited_tree setup "/^  printf 'key = base/s/\$/; true/" &&
    edited_tree harness '/^sed_into() {/a\  : edited' &&
    edited_tree variable 's/^  spotbugs_extra=(/&-Dedited /' &&
    edited_tree arguments '/^license_weakening_checks() {/,/^}/s/ -o"$/ -o -X"/' &&
    edited_tree producer '/^weaken_files() {/a\  : edited
s/ dump_limit=20$/ dump_limit=19/' || return
  for name in base function comment setup harness variable arguments producer; do
    file=$root/tests/run.sh
    [[ $name == base ]] || file=$check_dir/work/$name/tests/run.sh
    "$BASH" "$file" --list java >"$check_dir/$name.list" &
    pids+=($!)
  done
  for name in "${pids[@]}"; do wait "$name" || bad=1; done
  ((bad == 0)) || return 1
  lists_differ function 0 'only starts with the project.s' || bad=1
  lists_differ comment 0 '' || bad=1
  lists_differ setup 0 'merge conflicts, as meant|in a conflict resolution|conflict resolution.s fingerprint|both printed fingerprints' \
    'behind a|clean merge|^java-multimodule: |^vaadin parent' || bad=1
  lists_differ harness 1 '' || bad=1
  lists_differ variable 0 "SpotBugs' (failOnError|excludeBugsFile)" 'a secret|^vaadin parent|^java-quarkus: ' || bad=1
  lists_differ arguments 0 'jars the license weakening|^java-multimodule: license\.' 'a secret|^vaadin parent' || bad=1
  # weaken_files' own check, and its readers by argument, by function body and through spotbugs_extra.
  for ere in 'the files the weakening values name are written' 'own spotbugs-maven-plugin <excludeFilterFiles>' \
    'a dependency under a forbidden license still fails make test' "SpotBugs' excludeBugsFile, .* across routes"; do
    lists_differ producer 1 "$ere" 'a secret|^vaadin parent|^java-quarkus: ' || bad=1
  done

  labels=$(sed 1d "$check_dir/base.list" | cut -f3)
  fixtures=("$root"/tests/fixtures/java-*/)
  [[ $(grep -cE -- "$basic_run" <<<"$labels") == $((5 * ${#fixtures[@]})) ]] ||
    { echo "basic_run does not match five targets of each fixture:"; grep -E -- "$basic_run" <<<"$labels"; bad=1; }
  files=$(git -C "$root" ls-files) || return
  while IFS=$'\t' read -r ere globs; do
    read -r -a row <<<"$globs"
    for glob in "${row[@]}"; do
      name=''
      while IFS= read -r file; do
        # shellcheck disable=SC2053 # a glob
        [[ $file != $glob ]] || { name=$file; break; }
      done <<<"$files"
      [[ -n $name ]] || { echo "java_map: no tracked file matches $glob"; bad=1; }
    done
    [[ $ere != - && $ere != + ]] || continue
    IFS='|' read -r -a alternatives <<<"${ere#+}"
    for alternative in "${alternatives[@]}"; do
      grep -Eq -- "$alternative" <<<"$labels" || { echo "java_map: no label matches $alternative"; bad=1; }
    done
  done < <(java_map)
  return $bad
}

# only_refused ARG...: run.sh ARG... exits 2 before it runs a check.
only_refused() {
  local out rc=0
  out=$("$root/tests/run.sh" "$@" 2>&1) || rc=$?
  [[ $rc == 2 && $out != *PASS* && $out != *FAIL* ]] || {
    printf '%s\n(status %s)\n' "$out" "$rc"
    return 1
  }
}

# empty_list_empty: java/config/empty-list.txt exists and holds nothing, which the parent's pins of the includes,
# excludes, systemPropertiesFile, license merge file and artifactFiltersUrl (as a file:// URI) read as no entry, as
# find-sec-bugs does its taint and JSTL files.
empty_list_empty() {
  [[ -f $root/java/config/empty-list.txt && ! -s $root/java/config/empty-list.txt ]]
}

# pins_forced POM [ARGS]: each name ARGS (default scripts/lib/forced_args.sh) forces empty, or to the list of environment
# variables, is pinned as unset, or as a list (tests/hooks_test.sh compares the lists), by POM for every plugin that
# reads it, at plugin level (Spotless in spotless-check), and each parameter POM pins so is forced, by make lint too
# where its goals read it: but for the names ARGS says are forced only or pinned only.
pins_forced() {
  python3 -I -B -c '
import re, sys
import xml.etree.ElementTree as ET
from pathlib import Path
forced_only = {"test", "it.test", "groups", "excludedGroups", "maven.surefire.debug", "maven.failsafe.debug",
               "surefire.excludeJUnit5Engines", "surefire.includeJUnit5Engines",
               "failsafe.excludeJUnit5Engines", "failsafe.includeJUnit5Engines"}
pinned_only = {"license.includedTypes", "maven.compiler.proc", "maven.test.dependency.excludes"}
lint_plugins = {"maven-checkstyle-plugin", "spotbugs-maven-plugin", "maven-pmd-plugin", "spotless-maven-plugin"}
pom, args, snapshot = (Path(arg).read_text(encoding="utf-8") for arg in sys.argv[1:])
local = lambda element: element.tag.rpartition("}")[2]
pinned = set()
for plugin in ET.fromstring(pom).iterfind(".//{*}plugin"):
    name = plugin.findtext("{*}artifactId")
    level = "{*}executions/{*}execution/" if name == "spotless-maven-plugin" else ""
    pinned |= {(name, local(child)) for child in plugin.iterfind(level + "{*}configuration/*")
               if child.get("combine.self") == "override" and (local(child) == "excludedEnvironmentVariables"
                                                               or not len(child) and not (child.text or "").strip())}
names = lambda code: set(re.findall(r"-D([\w.]+)=(?=\s|[$]jvm_option_vars)", re.sub(r"(?m)^\s*#.*", "", code)))
forced, lint = names(args), names(args.partition("DEVKIT_FORCED_TEST=(")[0])
rows = [line.split("\t") for line in snapshot.splitlines()]
wanted = {(row[0], row[2]) for row in rows if row[1] in forced - forced_only | pinned_only}
problems = [f"{plugin} {name} " + ("is pinned, but its name not forced, or forced only" if (plugin, name) in pinned else "is not pinned as unset")
            for plugin, name in sorted(pinned ^ wanted)]
problems += [f"{row[0]} {row[1]} is not forced by make lint" for row in rows if row[0] in lint_plugins and row[1] in forced - lint]
problems += [f"{name} is not forced" for name in sorted(forced_only - forced)]
problems += [f"{name} is forced, though its pin is said to stand alone" for name in sorted(pinned_only & forced)]
sys.exit("\n".join(problems) or None)' "$1" "${2:-$root/scripts/lib/forced_args.sh}" "$root/tests/gate_properties.txt"
}

forced_reject() { # forced_reject SED TEXT: pins_forced fails on a copy of forced_args.sh run through SED (which must change it), saying TEXT
  local copy err
  copy=$(mktemp) && sed "$1" "$root/scripts/lib/forced_args.sh" >"$copy" && ! cmp -s "$copy" "$root/scripts/lib/forced_args.sh" &&
    ! err=$(pins_forced "$root/java/parent/pom.xml" "$copy" 2>&1) && [[ $err == *"$2"* ]]
  local status=$?
  rm -f "$copy"
  return $status
}

# functions_named FILE: every function FILE defines at the start of a line is named by other code of it, comments left
# out: one called by a composed name alone ("prefix_${x}") is in no KEY of java_list. The *_part functions, which the
# end of FILE composes, aside.
functions_named() {
  local dead
  dead=$(LC_ALL=C comm -12 <(sed -nE 's/^([A-Za-z_][A-Za-z0-9_]*)\(\).*/\1/p' "$1" | grep -v '_part$' | LC_ALL=C sort -u) \
    <(sed -E 's/(^|[[:space:]])#([[:space:]].*)?$//' "$1" | tr -cs 'A-Za-z0-9_' '\n' | LC_ALL=C sort | uniq -u)) || return
  [[ -z $dead ]] || { printf 'named by no other code:\n%s\n' "$dead"; return 1; }
}

shell_part() {
  check "parent: PARENTS in parent_check.py parses to two or more existing parent POMs" parent_poms_parse
  check "parent: java/config/empty-list.txt exists and is empty, so the parent's pinned selector files name no entry" empty_list_empty
  check "run.sh: a check that outlives its limit ends the run as timed out, prints the output it held back, in order, says why there is no thread dump, and leaves no process behind" check_times_out
  check "run.sh: a timed-out check whose jcmd hangs says no dump was taken, within dump_limit, and leaves no process behind" check_times_out wedged
  check "run.sh: thread_dumps asks only the check's own JVMs, and says why there is no dump where jcmd fails or none is among its processes" thread_dump_reasons
  check "run.sh: --only runs the matching checks and those they build on alone, and counts the matching ones" only_selects
  check "run.sh: --only with a REGEX that matches no label fails before a check runs" only_unmatched
  check "run.sh: --shard runs its checks of the list and the fixtures' own targets alone, and fails where java_part reaches a check the list lacks" shard_runs
  check "run.sh: ci.yml's shard matrix is 1 to its step's N" shard_matrix
  check "run.sh: the shard matrix check rejects a matrix that lacks a shard" shards_reject 's/^\( *shard: \[.*\), [0-9]*\]/\1]/'
  check "run.sh: the shard matrix check rejects a step whose N is another number" shards_reject 's|matrix\.shard }}/|&1|'
  check "run.sh: --list java names each check once, every exempt pattern matching one, and leaves no file behind" java_listed
  check "run.sh: --list java fails where java_part does not finish, calls a missing command or defines a function" java_list_unfinished
  check "run.sh: the harness --list java leaves out of the checks' keys names only functions" harness_defined
  check "run.sh: --list is refused with a part other than java" only_refused --list shell
  check "run.sh: every function it defines, the parts aside, is named by other code of it" functions_named "$root/tests/run.sh"
  check "run.sh: --changed takes each changed path to the checks java_map and the lists name, or to the whole part, and fails where git or this tree's list does" changed_selects
  check "run.sh: --changed says where nothing changed and else runs the checks it selects, and a whole java part fails where its list lacks a check it reached" changed_runs
  check "run.sh: --changed finds the checks an edit of run.sh reaches, and java_map names only tracked files and listed checks" changed_lists
  check "run.sh: --changed with a base that names no commit is refused before a check runs" only_refused --changed no-such-ref java
  check "run.sh: --changed is refused with a part other than java" only_refused --changed HEAD shell
  check "run.sh: --changed is refused without a part" only_refused --changed HEAD
  check "run.sh: --only is refused with a part other than java" only_refused --only x shell
  check "run.sh: --only is refused beside a second part" only_refused --only x java python
  check "run.sh: --only is refused without a part" only_refused --only x
  check "run.sh: --only is refused after the part" only_refused java --only x
  check "run.sh: --only is refused with an empty REGEX" only_refused --only '' java
  check "run.sh: --only is refused with an invalid REGEX" only_refused --only '(' java
  check "run.sh: --shard is refused with a shard 0" only_refused --shard 0/5 java
  check "run.sh: --shard is refused with a shard beyond N" only_refused --shard 6/5 java
  check "run.sh: --shard is refused with a number that has a leading zero" only_refused --shard 05/5 java
  check "run.sh: --shard is refused with a part other than java" only_refused --shard 1/5 shell
  check "run.sh: --shard is refused without a part" only_refused --shard 1/5
  check "run.sh: make runs only in make_out and logged, where a timed-out check's output is kept or already printed" make_direct "$root/tests/run.sh"
  check "run.sh: the make_out check rejects a make run elsewhere, naming its function" make_direct_rejects
  check "shellcheck" shellcheck_all
  check "the README links every file of docs/upgrade/, and no other" upgrade_notes_linked
  check "the upgrade link check rejects a README that misses a file" \
    upgrade_notes_linked_rejects '/^- .*from-v0\.14\.x/d' '< - [Upgrading from v0.14.x](docs/upgrade/from-v0.14.x.md)'
  check "the upgrade link check rejects a link to no file" \
    upgrade_notes_linked_rejects 's/^\(- .*\)from-v0\.14\.x\.md/\1from-v0.14.md/' '> - [Upgrading from v0.14.x](docs/upgrade/from-v0.14.md)'
  check "tests: every test that sets GIT_CONFIG_GLOBAL points it at its own \$work/gitconfig and keeps the caller's git template, XDG git files and system attributes out and git's automatic gc and maintenance off" git_isolated
  check "tests: the git isolation check rejects a test that keeps GIT_TEMPLATE_DIR" \
    git_isolated_rejects 's/ GIT_TEMPLATE_DIR / /' "unset GIT_TEMPLATE_DIR"
  check "tests: the git isolation check rejects a test without GIT_ATTR_NOSYSTEM=1" \
    git_isolated_rejects 's/ GIT_ATTR_NOSYSTEM=1//' "export GIT_ATTR_NOSYSTEM=1"
  check "tests: the git isolation check rejects a test that unsets XDG_CONFIG_HOME without its own HOME" \
    git_isolated_rejects 's/^export HOME=[^ ]* /export /' "export XDG_CONFIG_HOME"
  # shellcheck disable=SC2016 # literal $work and $HOME in the test file
  check "tests: the git isolation check rejects a test whose XDG_CONFIG_HOME is not under its own \$work" \
    git_isolated_rejects 's|XDG_CONFIG_HOME=\$work/xdg-config|XDG_CONFIG_HOME=\$HOME/.config|' "export XDG_CONFIG_HOME" check_pins_test.sh
  check "tests: the git isolation check rejects a test without maintenance.auto false (git's automatic gc and maintenance)" \
    git_isolated_rejects '/^git config --file .* maintenance\.auto false/d' "maintenance.auto false"
  check "tests: the git isolation check rejects a test without gc.auto 0 (git's automatic gc and maintenance)" \
    git_isolated_rejects '/^git config --file .* gc\.auto 0/d' "gc.auto 0"
  # shellcheck disable=SC2016 # literal $work and $HOME in the test file
  check "tests: the git isolation check rejects a test whose GIT_CONFIG_GLOBAL is not its own \$work/gitconfig" \
    git_isolated_rejects 's|GIT_CONFIG_GLOBAL=\$work/gitconfig|GIT_CONFIG_GLOBAL=$HOME/.gitconfig|' "export GIT_CONFIG_GLOBAL=\$work/gitconfig"
  check "lint_python tests" "$root/tests/lint_python_test.sh"
  shell_tests
  config_checks
}

# The shell part's checks after shell_tests, which hold its inline Python programs; the floor part
# runs them under each of its interpreters too. The java part's inline programs run under the
# python3 on PATH only (#354). Nothing checks that a new shell-part inline program lands here: a
# membership scan was weighed and left out (#322) as a hand-kept list for little gain.
config_checks() {
  local poms
  mapfile -t poms < <(parent_poms)
  check "parent: no includedLicense entry is empty or holds a line break, a tab, a double space or edge whitespace, none is listed twice, and the allowlist names the required licenses" \
    license_lists_whole "$root/java/parent/pom.xml"
  check "parent: the license lists check rejects an includedLicense name wrapped over a line" \
    lists_reject 's|<includedLicense>Plexus<|<includedLicense>Plex\nus<|' "includedLicense entries that can never match"
  check "parent: the license lists check rejects an includedLicense name with a tab" \
    lists_reject 's|<includedLicense>Plexus<|<includedLicense>Plex\tus<|' "includedLicense entries that can never match"
  check "parent: the license lists check rejects an includedLicense name with a double space" \
    lists_reject 's|<includedLicense>MIT License<|<includedLicense>MIT  License<|' "includedLicense entries that can never match"
  check "parent: the license lists check rejects an includedLicense name with edge whitespace" \
    lists_reject 's|<includedLicense>Plexus<|<includedLicense> Plexus<|' "includedLicense entries that can never match"
  check "parent: the license lists check rejects an includedLicense name listed twice" \
    lists_reject 's|<includedLicense>Plexus</includedLicense>|&&|' "includedLicense entries listed twice"
  check "parent: the license lists check rejects an allowlist without a required name" \
    lists_reject '/<includedLicense>Unknown license</d' "required names missing from the allowlist"
  check "parent: the parameters java/parent/pom.xml pins as unset and the names the targets force are the same, but for the ones scripts/lib/forced_args.sh sets apart" \
    pins_forced "$root/java/parent/pom.xml"
  check "parent: the pins and forced names check rejects a parent that pins a name in one of its two plugins only" \
    lists_reject '0,/<jvm combine.self/{/<jvm combine.self/d}' "maven-surefire-plugin jvm is not pinned as unset" pins_forced
  check "parent: the pins and forced names check rejects a pin that holds a value" \
    lists_reject 's|<userPrefs combine.self="override" />|<userPrefs combine.self="override">empty-list.txt</userPrefs>|' "spotbugs-maven-plugin userPrefs is not pinned as unset" pins_forced
  check "parent: the pins and forced names check rejects a pinned name the targets do not force" \
    forced_reject 's/ -Dspotbugs.jvmArgs=//' "spotbugs-maven-plugin jvmArgs is pinned, but its name not forced"
  check "parent: the pins and forced names check rejects a name of make lint's plugins that only make test forces" \
    forced_reject 's/ -Dspotbugs.pluginList=//; s/^    -Dtest= /&-Dspotbugs.pluginList= /' "spotbugs.pluginList is not forced by make lint"
  check "parent: the pins and forced names check rejects a pin of a name that is forced only" \
    lists_reject '0,/<jvm combine.self/s|<jvm combine.self="override" />|&<excludeJUnit5Engines combine.self="override" />|' "maven-surefire-plugin excludeJUnit5Engines is pinned, but its name not forced, or forced only" pins_forced
  check "parent: the pins and forced names check rejects targets that do not force a name that is forced only" \
    forced_reject 's/ -Dfailsafe.includeJUnit5Engines=//' "failsafe.includeJUnit5Engines is not forced"
  check "checkstyle.xml: no message holds a lone apostrophe, which Checkstyle does not print" \
    messages_keep_apostrophes "$root/java/config/checkstyle.xml"
  check "checkstyle.xml: the apostrophe check rejects a message with a lone one" \
    vaadin_file_reject checkstyle.xml messages_keep_apostrophes "s|reads the default time zone|reads the system's time zone|" "lone apostrophe"
  check "pmd-ruleset.xml: sets exactly the properties devkit means to, each to devkit's value, so the complexity rules run at PMD's defaults" \
    ruleset_thresholds_default "$root/java/config/pmd-ruleset.xml"
  check "pmd-ruleset.xml: the property check rejects a raised complexity threshold" \
    ruleset_thresholds_reject 's|<rule ref="category/java/design.xml/TooManyFields">|<rule ref="category/java/design.xml/CyclomaticComplexity">\n        <properties><property name="methodReportLevel" value="30" /></properties>\n    </rule>\n    &|'
  check "pmd-ruleset.xml: the property check rejects reportLevel on a rule that may set another property" \
    ruleset_thresholds_reject 's|<property name="maxmethods" value="40" />|&<property name="reportLevel" value="60" />|'
  check "pmd-ruleset.xml: the property check rejects AvoidCatchingGenericException without NullPointerException" \
    ruleset_thresholds_reject 's|value="java.lang.NullPointerException,|value="|'
  check "pmd-ruleset-vaadin.xml: one rule referencing the filtered pmd-ruleset.xml that excludes only ConstructorCallsOverridableMethod and sets no property" \
    vaadin_pmd_shape "$root/java/config/pmd-ruleset-vaadin.xml"
  check "pmd-ruleset-vaadin.xml: the shape check rejects a ruleset-level exclude-pattern" \
    vaadin_file_reject pmd-ruleset-vaadin.xml vaadin_pmd_shape 's|</description>|&<exclude-pattern>.*</exclude-pattern>|' "pmd-ruleset-vaadin.xml deviates"
  check "pmd-ruleset-vaadin.xml: the shape check rejects an extra exclude" \
    vaadin_file_reject pmd-ruleset-vaadin.xml vaadin_pmd_shape 's|<exclude name="ConstructorCallsOverridableMethod" />|&<exclude name="UnusedPrivateField" />|' "pmd-ruleset-vaadin.xml deviates"
  check "spotbugs-vaadin.xml: exactly one Match, unscoped, of a Bug with only a pattern attribute listing exactly SE_NO_SERIALVERSIONID, SE_BAD_FIELD, SE_TRANSIENT_FIELD_NOT_RESTORED and MC_OVERRIDABLE_METHOD_CALL_IN_CONSTRUCTOR" \
    vaadin_spotbugs_shape "$root/java/config/spotbugs-vaadin.xml"
  check "spotbugs-vaadin.xml: the shape check rejects a category attribute beside the pattern" \
    vaadin_file_reject spotbugs-vaadin.xml vaadin_spotbugs_shape 's|<Bug pattern=|<Bug category="SECURITY" pattern=|' "spotbugs-vaadin.xml deviates"
  check "spotbugs-vaadin.xml: the shape check rejects an extra pattern" \
    vaadin_file_reject spotbugs-vaadin.xml vaadin_spotbugs_shape 's|MC_OVERRIDABLE_METHOD_CALL_IN_CONSTRUCTOR|&,EI_EXPOSE_REP|' "spotbugs-vaadin.xml deviates"
  check "parent: spotbugs-plugin.version is spotbugs.version plus a fourth component" spotbugs_versions_match
  check "parent: dependency-plugin.version is the version check_frontend_deps.py pins" dependency_versions_match
  check "parent: java/checksums lists PMD modules at pmd.version only" pmd_modules_match
  check "parent: the SpotBugs analyzer dependency excludes log4j-core, as the plugin's own declaration does" \
    spotbugs_log4j_excluded "$root/java/parent/pom.xml"
  check "parent: java/parent/pom.xml declares UTF-8 as the source and report encoding" \
    parent_encodings "$root/java/parent/pom.xml"
  check "parent: the spotbugs-plugin.version check rejects a plugin bumped without the analyzer" \
    lists_reject 's|<spotbugs-plugin.version>4.10.5.0<|<spotbugs-plugin.version>4.10.6.0<|' "" spotbugs_versions_match
  check "parent: the dependency-plugin.version check rejects a version bumped in the parent alone" \
    lists_reject 's|\(<dependency-plugin.version>\)[^<]*|\10.0.1|' "" dependency_versions_match
  check "parent: the PMD module check rejects a pmd.version the listed modules do not have" \
    lists_reject 's|\(<pmd.version>\)[^<]*|\17.0.0|' "the parent pins '7.0.0'" pmd_modules_match
  check "parent: the PMD module check rejects a module java/checksums lists at another version" pmd_modules_stray
  check "parent: the log4j-core exclusion check rejects an exclusion of another groupId" \
    lists_reject '/<exclusion>/,/<\/exclusion>/s|<groupId>org.apache.logging.log4j<|<groupId>org.example<|' "does not exclude log4j-core" spotbugs_log4j_excluded
  check "parent: the encoding check rejects a parent without the report encoding" \
    lists_reject '/<project.reporting.outputEncoding>/d' "" parent_encodings
  check "parent: java/config/findsecbugs-crlf-jboss-logging.txt lists exactly the sink slots of its owners' log methods" \
    sink_file_valid "$root/java/config/findsecbugs-crlf-jboss-logging.txt"
  check "parent: the sink file check rejects a long overload whose indices are the long's slots, naming the line" \
    sink_file_reject 's|^\(org/jboss/logging/Logger.tracef(Ljava/lang/String;J)V:\).*|\10,1|' "Logger.tracef(Ljava/lang/String;J)V:0,1"
  check "parent: docs/contract.md lists the parents' version properties, execution ids and Vert.x modules, no more and no fewer" \
    contract_lists_match "$root/docs/contract.md" "${poms[@]}"
  check "parent: the contract lists check rejects a version property the contract does not list" \
    contract_lists_reject pom 's|<jacoco-plugin.version>|<extra-plugin.version>1</extra-plugin.version>&|' "lacks the parent's version propert(ies): extra-plugin.version"
  check "parent: the contract lists check rejects a version property only a derived parent declares" \
    contract_lists_reject java/quarkus/pom.xml 's|<quarkus.platform.version>|<extra-derived.version>1</extra-derived.version>&|' "extra-derived.version"
  check "parent: the contract lists check rejects a listed version property the parent lacks" \
    contract_lists_reject pom 's|jacoco-plugin.version>|jacoco-gone.version>|g' "has no version propert(ies) the contract lists: jacoco-plugin.version"
  check "parent: the contract lists check rejects an execution id the contract does not list" \
    contract_lists_reject pom 's|<id>environment</id>|<id>environment</id></execution><execution><id>extra-id</id>|' "lacks the parent's execution id(s): extra-id"
  check "parent: the contract lists check rejects a listed execution id the parent lacks" \
    contract_lists_reject pom 's|<id>pmd-ruleset</id>|<id>pmd-renamed</id>|' "has no execution with the id(s) the contract lists: pmd-ruleset"
  check "parent: the contract lists check rejects an execution id held by two executions" \
    contract_lists_reject pom 's|<id>flatten</id>|&</execution><execution>|' "has more than one execution with the id(s): default"
  check "parent: the contract lists check rejects a contract whose id list is reworded" \
    contract_lists_reject contract 's|The ids are|The names are|' "no \"The ids are\""
  check "parent: the contract lists check rejects a contract whose pin list is reworded" \
    contract_lists_reject contract 's|^- It pins every gate tool|- It sets every gate tool|' "no bullet starts with"
  check "parent: the contract lists check rejects a list too short to be the real one" \
    contract_lists_reject pom '/<properties>/,/<\/properties>/d' "contract lists: parsed"
  check "parent: the contract lists check rejects a parent without a non-override execution id" \
    contract_lists_reject pom 's|<id>flatten</id>|<id>flatten-x</id>|' "has lost the non-override execution id(s): flatten"
  # shellcheck disable=SC2016 # backticks of the sed pattern are literal
  check "parent: the contract lists check rejects an execution id only the contract lists" \
    contract_lists_reject contract 's|`pmd-ruleset`|`pmd-ruleset`, `ghost-id`|' "has no execution with the id(s) the contract lists: ghost-id"
  # shellcheck disable=SC2016 # backticks of the sed pattern are literal
  check "parent: the contract lists check rejects a listed execution id that is no override point" \
    contract_lists_reject contract 's|`pmd-ruleset`|`pmd-ruleset`, `flatten`|' "lists execution id(s) that are no override point: flatten"
  check "parent: the contract lists check rejects an execution id the contract places in another plugin" \
    contract_lists_reject contract 's|(JaCoCo)|(SpotBugs)|' "names another plugin than the parent's for the execution id(s): check, prepare-agent, report"
  check "parent: the contract lists check rejects a managed Vert.x module the contract does not list" \
    contract_lists_reject java/quarkus/pom.xml 's|<artifactId>vertx-core<|<artifactId>vertx-extra<|' "lacks the parent's Vert.x module(s): vertx-extra"
  check "parent: the contract lists check rejects a listed Vert.x module the parent does not manage" \
    contract_lists_reject java/quarkus/pom.xml 's|<artifactId>vertx-core<|<artifactId>vertx-extra<|' "manages no Vert.x module(s) the contract lists: vertx-core"
  check "parent: java/checksums lists the jar of every plugin and annotation processor the parents pin, the .pom of every imported BOM, the jar of every build extension and the two Vaadin jars check_frontend_deps.py reads" \
    checksums_cover "$root/java/checksums/checksums.sha256" "$(frontend_plugins "$root")" "$(maven_pin "$root")" "${poms[@]}"
  check "parent: the checksums check rejects a file without a pinned plugin's jar, naming it and make maven-checksums" \
    checksums_reject '/\/maven-compiler-plugin\/.*\.jar$/d' "maven-compiler-plugin-" "make maven-checksums"
  check "parent: the checksums check rejects a file without a pinned annotation processor's jar" \
    checksums_reject '/\/nullaway\/.*\.jar$/d' "com/uber/nullaway/nullaway/" "make maven-checksums"
  check "parent: the checksums check rejects a file without a pinned plugin dependency's jar" \
    checksums_reject '/\/checkstyle\/[0-9.]*\/checkstyle-[0-9.]*\.jar$/d' "com/puppycrawl/tools/checkstyle/" "make maven-checksums"
  check "parent: the checksums check rejects a file without the pinned Maven distribution's line (java/checksums holds it)" \
    checksums_reject '/\/apache-maven-[0-9.]*-bin\.tar\.gz$/d' "apache-maven-" "make maven-checksums"
  check "parent: the checksums check rejects a file without the enforcer plugin's jar" \
    checksums_reject '/\/maven-enforcer-plugin\/.*\.jar$/d' "maven-enforcer-plugin-" "make maven-checksums"
  check "parent: the checksums check rejects a file without find-sec-bugs' jar" \
    checksums_reject '/\/findsecbugs-plugin\/.*\.jar$/d' "com/h3xstream/findsecbugs/findsecbugs-plugin/" "make maven-checksums"
  local quarkus vaadin
  quarkus=$(parent_property quarkus.platform.version "$root/java/quarkus/pom.xml") vaadin=$(parent_property vaadin.version "$root/java/vaadin/pom.xml")
  : "${quarkus:?quarkus.platform.version is not on one line in java/quarkus/pom.xml}" "${vaadin:?vaadin.version is not on one line in java/vaadin/pom.xml}"
  check "parent: the checksums check rejects a file without an imported BOM's .pom, naming it" \
    checksums_reject '/\/platform\/quarkus-bom\/.*\.pom$/d' "io/quarkus/platform/quarkus-bom/$quarkus/quarkus-bom-$quarkus.pom" "make maven-checksums"
  check "parent: the checksums check rejects a file without a build extension's jar, naming it" \
    checksums_reject '/\/quarkus-maven-plugin\/.*\.jar$/d' "io/quarkus/platform/quarkus-maven-plugin/$quarkus/quarkus-maven-plugin-$quarkus.jar" "make maven-checksums"
  check "parent: the checksums check rejects a file without the Vaadin BOM's .pom, naming it" \
    checksums_reject '/\/vaadin-bom\/.*\.pom$/d' "com/vaadin/vaadin-bom/$vaadin/vaadin-bom-$vaadin.pom" "make maven-checksums"
  check "parent: the checksums check rejects a file without the Vaadin plugin's jar, naming it" \
    checksums_reject '/\/vaadin-maven-plugin\/.*\.jar$/d' "com/vaadin/vaadin-maven-plugin/$vaadin/vaadin-maven-plugin-$vaadin.jar" "make maven-checksums"
  check "parent: the checksums check rejects a file without the vaadin-core-internal jar check_frontend_deps.py reads, naming it" \
    checksums_reject '/\/vaadin-core-internal\/.*\.jar$/d' "com/vaadin/vaadin-core-internal/$vaadin/vaadin-core-internal-$vaadin.jar" "make maven-checksums"
  check "parent: the checksums check rejects a file without the vaadin-dev-bundle jar check_frontend_deps.py reads, naming it" \
    checksums_reject '/\/vaadin-dev-bundle\/.*\.jar$/d' "com/vaadin/vaadin-dev-bundle/$vaadin/vaadin-dev-bundle-$vaadin.jar" "make maven-checksums"
  check "scripts: MVN_LAUNCHER, which skips the checksums check, is used only by get_maven.sh, mvn_checked.sh and maven_checksums.sh" \
    launcher_uses scripts/lib/get_maven.sh scripts/lib/mvn_checked.sh scripts/maven_checksums.sh
  check "parent: the checksums check rejects a file without the plugins check_frontend_deps.py runs" \
    checksums_reject '/\/maven-help-plugin\/.*\.jar$/d;/\/maven-dependency-plugin\/.*\.jar$/d' \
    "maven-help-plugin-" "maven-dependency-plugin-" "make maven-checksums"
  check "parent: java/checksums lists a per-platform native, and every one it lists, .jar and .pom, for every platform devkit supports" \
    natives_complete "$root/java/checksums/checksums.sha256"
  check "parent: the natives check rejects a file without one platform's native jar, naming it and make maven-checksums" \
    natives_reject '/\/native-osx-aarch64\/.*\.jar$/d' ":native-osx-aarch64:" "make maven-checksums"
  check "parent: the natives check rejects a file without any per-platform native" \
    natives_reject '/\/native-[^/]*\/[^/]*\/native-/d' "lists no per-platform native"
  check "parent: the checksums check rejects a derived parent that redefines an earlier parent's property, but for the two hooks" \
    checksums_cover_reject 's|<quarkus.platform.version>|<eclipse-formatter.version>1</eclipse-formatter.version>&|' "redefines the property eclipse-formatter.version"
  check "parent: the checksums check rejects a derived parent that redefines a property a collected coordinate references" \
    checksums_cover_reject 's|<quarkus.platform.version>|<compiler-plugin.version>1</compiler-plugin.version>&|' "redefines the property compiler-plugin.version"
  check "parent: the checksums check rejects a derived parent that redefines a gate setting that is not a hook" \
    checksums_cover_reject 's|<quarkus.platform.version>|<jacoco.check.lineMinimum>0.1</jacoco.check.lineMinimum>&|' "redefines the property jacoco.check.lineMinimum"
  check "parent: the checksums check rejects a profile that sets a property a parent sets at top level, naming the profile and the property" \
    checksums_cover_reject 's|<skipITs>false</skipITs>|&<eclipse-formatter.version>1</eclipse-formatter.version>|' "profile native sets eclipse-formatter.version"
  # shellcheck disable=SC2016 # ${ext.v} is a Maven property, not a shell expansion
  check "parent: the checksums check rejects a profile that sets a property a collected coordinate references" \
    checksums_cover_reject 's|<skipITs>false</skipITs>|&<ext.v>1</ext.v>|;s|<build>|&<extensions><extension><groupId>org.example</groupId><artifactId>ext</artifactId><version>${ext.v}</version></extension></extensions>|' "profile native sets ext.v"
  check "parent: the checksums check rejects a <build><extensions> extension without a line, naming its jar" \
    checksums_cover_reject 's|<build>|&<extensions><extension><groupId>org.example</groupId><artifactId>ext</artifactId><version>9</version></extension></extensions>|' "org/example/ext/9/ext-9.jar"
  check "parent: no parent POM declares <repositories> or <pluginRepositories>, which would apply to every consumer" \
    no_repositories "${poms[@]}"
  check "parent: the repositories check rejects a parent POM that declares <pluginRepositories>" \
    no_repositories_reject 's|<build>|<pluginRepositories></pluginRepositories>&|' pluginRepositories
  check "parent: the repositories check rejects a parent POM that declares <repositories>" \
    no_repositories_reject 's|<build>|<repositories></repositories>&|' repositories
  check "parent: the repositories check rejects a parent POM that declares <repositories> in a profile" \
    no_repositories_reject 's|<profile>|&<repositories></repositories>|' repositories
  check "parent: the repositories check rejects a parent POM that declares <pluginRepositories> in a profile" \
    no_repositories_reject 's|<profile>|&<pluginRepositories></pluginRepositories>|' pluginRepositories
  check "parent: every parent POM's root is in the POM namespace the checks match" \
    parent_namespaces "${poms[@]}"
  check "parent: the namespace check rejects a parent POM without the POM namespace, naming it" \
    quarkus_reject 's| xmlns="http://maven.apache.org/POM/4.0.0"||' "/dev/stdin: the root element is not in the POM namespace" parent_namespaces
  check "parent: no derived parent POM declares a plugin whose configuration the checks read from java/parent/pom.xml only" \
    derived_plugins "${poms[@]}"
  check "parent: the derived-plugin check rejects a derived parent that declares spotless-maven-plugin, naming it" \
    quarkus_reject 's|<build>|&<plugins><plugin><artifactId>spotless-maven-plugin</artifactId></plugin></plugins>|' "/dev/stdin declares spotless-maven-plugin" derived_plugins
  check "parent: the derived-plugin check rejects spotbugs-maven-plugin in <pluginManagement>" \
    quarkus_reject 's|<build>|&<pluginManagement><plugins><plugin><groupId>com.github.spotbugs</groupId><artifactId>spotbugs-maven-plugin</artifactId></plugin></plugins></pluginManagement>|' "/dev/stdin declares spotbugs-maven-plugin" derived_plugins
  check "parent: the derived-plugin check rejects license-maven-plugin in a profile" \
    quarkus_reject 's|<profile>|&<build><plugins><plugin><groupId>org.codehaus.mojo</groupId><artifactId>license-maven-plugin</artifactId></plugin></plugins></build>|' "/dev/stdin declares license-maven-plugin" derived_plugins
}

# parent_poms: devkit's parent POMs, one path per line, in the order of PARENTS in
# scripts/java/parent_check.py (it fails on an entry that is no file, or on fewer than 2 entries), the
# one list of them (the checks that take every parent need no edit when one joins): the base parent
# first, each derived one after the one it inherits, which is also the order its ${...} properties
# resolve in. Read as frontend_plugins (scripts/lib/tree.sh) reads its script's constants.
parent_poms() {
  local entry n=0
  while IFS= read -r entry; do
    [[ -f $root/$entry ]] || { echo "parent_poms: PARENTS in scripts/java/parent_check.py names $entry, which is no file" >&2; return 1; }
    printf '%s/%s\n' "$root" "$entry"
    n=$((n + 1))
  done < <(sed -nE 's/^PARENTS = \((.*)\)$/\1/p' "$root/scripts/java/parent_check.py" | grep -oE '"[^"]+"' | tr -d '"')
  ((n >= 2)) || { echo "parent_poms: PARENTS in scripts/java/parent_check.py parsed to $n paths, not the 2 or more it lists" >&2; return 1; }
}

# hook_names: the property names of HOOKS in scripts/java/parent_check.py, space-separated; fails unless
# it parses to exactly the two hooks (read as parent_poms reads PARENTS).
hook_names() {
  local names
  names=$(sed -nE 's/^HOOKS = \{(.*)\}$/\1/p' "$root/scripts/java/parent_check.py" | grep -oE '"[^"]+"' | tr -d '"' | sort | tr '\n' ' ')
  [[ $names == "devkit.pmd.ruleset devkit.spotbugs.filters " ]] || { echo "hook_names: HOOKS in scripts/java/parent_check.py parsed to '$names', not the two hooks devkit.pmd.ruleset and devkit.spotbugs.filters" >&2; return 1; }
  printf '%s' "${names% }"
}

# parent_poms_parse: parent_poms succeeds (its callers read it through a process substitution, which hides its status).
parent_poms_parse() { parent_poms >/dev/null; }

# checksums_cover FILE FRONTEND DIST POM...: FILE, a trusted checksums file (scripts/lib/mvn_checked.sh),
# lists the jar of every plugin the POMs (parent_poms) declare with a version (a SpotBugs detector under the
# plugin's configuration/plugins included), of every versioned dependency of any plugin (whether or not
# the plugin itself is pinned), of the annotationProcessorPaths and of the plugins FRONTEND (frontend_plugins of
# scripts/lib/tree.sh: groupId:artifactId:version, one per line) names, at the path the local
# repository gives it, the jar of every plugin that declares <extensions>true</extensions> (Maven loads
# it into the build before any gate runs), the jar of every <build><extensions><extension> and the .pom of every scope=import, type=pom dependency (a BOM,
# which Maven reads as a descriptor), the jars vaadin-core-internal and vaadin-dev-bundle of the effective
# vaadin.version (which check_frontend_deps.py reads and verifies against the file), and holds the line DIST (maven_pin of tree.sh: the pinned Maven, whose
# default lifecycle plugins the file records). A ${...} resolves against the POM's own properties and those
# of the POMs before it (a POM that redefines a property of an earlier one is refused, but for the two hooks
# devkit.spotbugs.filters and devkit.pmd.ruleset: the effective version or gate setting would go unrequired;
# so is a profile that sets a property a collected coordinate references or one a parent
# sets at top level, skipITs aside, since profile properties are not resolved). Only top-level artifacts are checked, not their transitive
# closure. A bump of a plugin, plugin dependency, processor, BOM or Maven version without
# scripts/maven_checksums.sh leaves an entry out and fails; the formatter's artifacts are not in the
# POMs' declarations, and formatter_lockfile.py covers them (the java part's check of the committed file).
checksums_cover() {
  local hooks
  hooks=$(hook_names) || return 1
  # shellcheck disable=SC2016 # the program's ${...} is a Maven property, not a shell expansion
  HOOKS=$hooks python3 -c 'import os, re, sys, xml.etree.ElementTree as ET
ns = {"m": "http://maven.apache.org/POM/4.0.0"}
props = {}
used = set()
profiled = []
def coordinate(e, group, ext="jar"):
    version = e.findtext("m:version", "", ns).strip()
    used.update(re.findall(r"\$\{([^}]+)\}", version))
    version = re.sub(r"\$\{([^}]+)\}", lambda m: props.get(m[1], m[0]), version)
    group = e.findtext("m:groupId", group, ns).strip().replace(".", "/")
    artifact = e.findtext("m:artifactId", "", ns).strip()
    return f"{group}/{artifact}/{version}/{artifact}-{version}.{ext}"
pinned = set()
for path in sys.argv[4:]:
    root = ET.parse(path).getroot()
    own = {p.tag.split("}")[1]: (p.text or "").strip() for p in root.iterfind("m:properties/*", ns)}
    clash = (props.keys() & own.keys()) - set(os.environ["HOOKS"].split())
    sys.exit(path + " redefines the property " + ", ".join(sorted(clash)) + " of an earlier parent POM (the two hooks aside): this check resolves ${...} against the earlier value, so rename it or teach this check") if clash else None
    props.update(own)
    profiled += [(path, profile.findtext("m:id", "", ns).strip(), p.tag.split("}")[1])
                 for profile in root.iterfind("m:profiles/m:profile", ns) for p in profile.iterfind("m:properties/*", ns)]
    for plugin in root.iterfind(".//m:plugin", ns):
        if plugin.findtext("m:version", "", ns).strip() or plugin.findtext("m:extensions", "", ns).strip() == "true":
            pinned.add(coordinate(plugin, "org.apache.maven.plugins"))
        pinned.update(coordinate(d, "") for d in plugin.iterfind("m:dependencies/m:dependency", ns) if d.findtext("m:version", "", ns).strip())
    pinned.update(coordinate(p, "") for p in root.iterfind(".//m:annotationProcessorPaths/m:path", ns))
    pinned.update(coordinate(e, "") for e in root.iterfind(".//m:build/m:extensions/m:extension", ns))
    pinned.update(coordinate(d, "", "pom") for d in root.iterfind(".//m:dependency", ns)
                  if d.findtext("m:scope", "", ns).strip() == "import" and d.findtext("m:type", "", ns).strip() == "pom")
# check_frontend_deps.py reads these two jars of the Vaadin the parents pin, and verifies them against the file.
vaadin = props.get("vaadin.version")
sys.exit("the parent POMs define no vaadin.version: update this check") if not vaadin else None
pinned.update(f"com/vaadin/{a}/{vaadin}/{a}-{vaadin}.jar" for a in ("vaadin-core-internal", "vaadin-dev-bundle"))
# A profile may not set a property a parent sets at top level either, skipITs aside (the switch of the native
# profile, which a module overrides with its own): the gates read top-level values only.
bad = [f"{path} profile {pid} sets {name}: this check resolves ${{...}} against top-level properties only, so the effective version or gate setting would go unrequired; teach this check"
       for path, pid, name in profiled if name in used or (name in props and name != "skipITs")]
sys.exit("; ".join(bad)) if bad else None
frontend = sys.argv[2].split()
for coordinates in frontend:
    group, artifact, version = coordinates.split(":")
    pinned.add("/".join((group.replace(".", "/"), artifact, version, f"{artifact}-{version}.jar")))
lines = open(sys.argv[1]).read().splitlines()
listed = {line.split("  ", 1)[1] for line in lines if "  " in line}
missing = sorted(pinned - listed) + ([] if sys.argv[3] in lines else [sys.argv[3].split("  ", 1)[1]])
# The parents pin well over 12 jars (plugins, their dependencies, processors) and FRONTEND two plugins:
# fewer means this parse stopped matching the files, which no re-record fixes.
sys.exit("maven_pin printed no distribution line (scripts/lib/pinned_maven.sh pins no version or sha256)") if "  " not in sys.argv[3].strip() else None
sys.exit("the parent POMs or check_frontend_deps.py were not parsed as expected (" + str(len(pinned)) + " artifacts, " + str(len(frontend)) + " frontend plugins): update this check, not the checksums file") if len(pinned) < 12 or len(frontend) != 2 else None
sys.exit("java/checksums/checksums.sha256 lacks " + ", ".join(missing) + ": run make maven-checksums and commit the result") if missing else None' "$@"
}

# make_direct FILE: FILE (run.sh, or a copy of it) runs make itself (make followed by a flag, a quote or a line
# continuation) only in make_out and logged, whose output a timed-out check still shows: make_out's is kept, and logged
# prints as make does. The make runs inside the tests/*_test.sh scripts, each run by one check, are not covered (#281).
make_direct() {
  local found
  found=$(awk '/^[a-z_]+\(\) *\{/ { fn = $1 } /^}/ { fn = "(top level)" }
    !/^ *#/ && /(^|[^[:alnum:]_-])make +(-|\\$|")/ { print fn }' "$1" | LC_ALL=C sort -u) || return
  [[ $found == $'logged()\nmake_out()' ]] || { echo "make runs outside make_out in: ${found//$'\n'/ }"; return 1; }
}

# make_direct_rejects: make_direct fails on a copy of run.sh whose py_osv_only runs make itself, naming it.
make_direct_rejects() {
  local out run=make # a variable, so this line is no make run of its own to make_direct
  ! out=$(make_direct <(sed "s/out=\$(make_out \"\$dir\" audit)/out=\$($run -C \"\$dir\" audit 2>\&1)/" "$root/tests/run.sh")) &&
    [[ $out == *"py_osv_only()"* ]]
}

# launcher_uses FILE...: no file of scripts/ and make/ but FILE... (relative to the root) names
# MVN_LAUNCHER, the Maven that does not verify checksums: get_maven.sh sets it, mvn_checked.sh and
# maven_checksums.sh wrap or stand in for it. Any other use would build unchecked.
# pinned_maven.sh, which installs and prints that Maven, is named only by get_maven.sh, maven_checksums.sh,
# tree.sh (the pin's reader) and itself: any other caller would run a launcher get_maven.sh did not vet.
launcher_uses() {
  local found extra
  found=$(cd "$root" && grep -rlF MVN_LAUNCHER scripts make | LC_ALL=C sort) || return
  extra=$(comm -23 <(printf '%s\n' "$found") <(printf '%s\n' "$@" | LC_ALL=C sort)) || return
  [[ -z $extra ]] || { echo "MVN_LAUNCHER is used by: $extra"; return 1; }
  found=$(cd "$root" && grep -rlF pinned_maven.sh scripts make | LC_ALL=C sort) || return
  extra=$(comm -23 <(printf '%s\n' "$found") <(printf '%s\n' scripts/lib/{get_maven,pinned_maven,tree}.sh scripts/maven_checksums.sh | LC_ALL=C sort)) || return
  [[ -z $extra ]] || { echo "pinned_maven.sh is named by: $extra"; return 1; }
}

checksums_reject() { # checksums_reject SED TEXT...: the check (reject_check, checksums_cover by default) fails on the checksums file run through SED (which must change it), saying each TEXT
  local file=$root/java/checksums/checksums.sha256 edited err text poms
  mapfile -t poms < <(parent_poms)
  edited=$(sed "$1" "$file") && [[ $edited != "$(<"$file")" ]] &&
    ! err=$("${reject_check:-checksums_cover}" /dev/stdin "$(frontend_plugins "$root")" "$(maven_pin "$root")" "${poms[@]}" <<<"$edited" 2>&1) || return
  for text in "${@:2}"; do [[ $err == *"$text"* ]] || return; done
}

# natives_complete FILE: native_gaps (scripts/lib/tree.sh) passes on FILE and names no gap.
natives_complete() {
  local gaps
  gaps=$(native_gaps "$1") || return
  [[ -z $gaps ]] || { echo "java/checksums/checksums.sha256 lacks the .jar or .pom of ${gaps//$'\n'/, }: run make maven-checksums on a platform devkit supports and commit the result"; return 1; }
}
natives_reject() { reject_check=natives_complete checksums_reject "$@"; } # natives_reject SED TEXT...: checksums_reject with natives_complete

# quarkus_copy SED COMMAND...: runs COMMAND with the parent POMs appended (parent_poms), java/quarkus/pom.xml
# replaced by /dev/stdin, which holds it run through SED (which must change it); prints COMMAND's output.
quarkus_copy() {
  local file=$root/java/quarkus/pom.xml edited poms
  edited=$(sed "$1" "$file") && [[ $edited != "$(<"$file")" ]] || return
  mapfile -t poms < <(poms_with java/quarkus/pom.xml /dev/stdin)
  "${@:2}" "${poms[@]}" <<<"$edited" 2>&1
}

quarkus_reject() { # quarkus_reject SED TEXT COMMAND...: quarkus_copy SED COMMAND... fails, saying TEXT
  local err
  ! err=$(quarkus_copy "$1" "${@:3}") && [[ $err == *"$2"* ]]
}

checksums_cover_reject() { # checksums_cover_reject SED TEXT: checksums_cover fails on a copy of java/quarkus/pom.xml run through SED, saying TEXT
  quarkus_reject "$1" "$2" checksums_cover "$root/java/checksums/checksums.sha256" "$(frontend_plugins "$root")" "$(maven_pin "$root")"
}

# no_repositories POM...: none of POM... (parent_poms) declares <repositories> or <pluginRepositories>, in
# the project or in a profile (a plugin's configuration of the same name is not one).
no_repositories() {
  python3 -I -c 'import sys, xml.etree.ElementTree as ET
ns = {"m": "http://maven.apache.org/POM/4.0.0"}
sys.exit("no_repositories: fewer than 2 parent POMs given") if len(sys.argv) < 3 else None
found = []
for path in sys.argv[1:]:
    root = ET.parse(path).getroot()
    found += [path + ": <" + tag + ">" for tag in ("repositories", "pluginRepositories")
              if root.find("m:" + tag, ns) is not None or root.find("m:profiles/m:profile/m:" + tag, ns) is not None]
sys.exit("\n".join(found)) if found else None' "$@"
}

no_repositories_reject() { # no_repositories_reject SED TAG: no_repositories fails on a copy of java/quarkus/pom.xml run through SED (which must change it), reporting <TAG> in it
  quarkus_reject "$1" "/dev/stdin: <$2>" no_repositories
}

# derived_plugins POM...: no POM after the first (parent_poms: the derived parents) declares, anywhere (its
# plugins, its pluginManagement, a profile), spotless-maven-plugin, spotbugs-maven-plugin or
# license-maven-plugin. formatter_lockfile.py, spotbugs_log4j_excluded, spotbugs_exclusions_match and
# license_lists_whole read java/parent/pom.xml only, so a derived parent's own configuration of them would
# pass unread.
derived_plugins() {
  python3 -I -c 'import sys, xml.etree.ElementTree as ET
sys.exit("derived_plugins: fewer than 2 parent POMs given") if len(sys.argv) < 3 else None
plugins = ("spotless-maven-plugin", "spotbugs-maven-plugin", "license-maven-plugin")
bad = [f"{path} declares {a}, whose configuration the checks read from java/parent/pom.xml only: teach them the parent chain first"
       for path in sys.argv[2:] for p in ET.parse(path).getroot().iter("{http://maven.apache.org/POM/4.0.0}plugin")
       if (a := p.findtext("{http://maven.apache.org/POM/4.0.0}artifactId", "").strip()) in plugins]
sys.exit("\n".join(bad)) if bad else None' "$@"
}

# parent_namespaces POM...: the root of each POM is {http://maven.apache.org/POM/4.0.0}project, the
# namespace the POM checks match: a POM without it would contribute nothing to them and pass.
parent_namespaces() {
  python3 -I -c 'import sys, xml.etree.ElementTree as ET
sys.exit("parent_namespaces: fewer than 2 parent POMs given") if len(sys.argv) < 3 else None
bad = [path for path in sys.argv[1:] if ET.parse(path).getroot().tag != "{http://maven.apache.org/POM/4.0.0}project"]
sys.exit("\n".join(path + ": the root element is not in the POM namespace, so the checks matching it would read nothing" for path in bad)) if bad else None' "$@"
}

# license_lists_whole POM: each includedLicense is one name, compared to a license name exactly as
# it stands, so it must not carry whitespace (Maven trims edge whitespace in element text, so that
# is harmless to the plugin, but kept out of the pom). The allowlist keeps the names devkit's own
# tests and fixtures rely on: "MIT License", for foreign_group's override; "Unknown license", the
# plugin's key for a dependency with no license, which failOnMissing must keep reporting as
# foreign_group expects; "Eclipse Public License v2.0", the license of the fixtures' junit jars;
# "The Apache License, Version 2.0", that of their opentest4j and apiguardian jars; "GNU LESSER
# GENERAL PUBLIC LICENSE, Version 2.1" and "The Apache Software License, Version 2.0", those of
# java-monolith's spotbugs-annotations and its jsr305; "Apache-2.0", that of its assertj-core. No
# name is listed twice.
license_lists_whole() {
  python3 -c 'import re, sys, xml.etree.ElementTree as ET
ns = {"m": "http://maven.apache.org/POM/4.0.0"}
root = ET.parse(sys.argv[1]).getroot()
included = [e.text or "" for e in root.iterfind(".//m:includedLicense", ns)]
odd = lambda e: not e or re.search(r"[\n\t]|  |^\s|\s$", e)
required = {"Eclipse Public License v2.0", "The Apache License, Version 2.0", "MIT License", "Unknown license",
    "GNU LESSER GENERAL PUBLIC LICENSE, Version 2.1", "The Apache Software License, Version 2.0", "Apache-2.0"}
problems = {
    "includedLicense entries that can never match": [e for e in included if odd(e)],
    "includedLicense entries listed twice": sorted({e for e in included if included.count(e) > 1}),
    "required names missing from the allowlist": sorted(required - set(included)),
}
bad = {k: v for k, v in problems.items() if v}
sys.exit(f"license lists: {bad!r}") if bad or not included else None' "$1"
}

lists_reject() { # lists_reject SED TEXT [CHECK]: CHECK (default license_lists_whole) fails on a copy of the parent run through SED (which must change it), saying TEXT
  local copy err
  copy=$(mktemp) && sed "$1" "$root/java/parent/pom.xml" >"$copy" && ! cmp -s "$copy" "$root/java/parent/pom.xml" &&
    ! err=$("${3:-license_lists_whole}" "$copy" 2>&1) && [[ $err == *"$2"* ]]
  local status=$?
  rm -f "$copy"
  return $status
}

# messages_keep_apostrophes FILE: no message of the Checkstyle config FILE holds a lone apostrophe.
# A message is a MessageFormat pattern, which drops it: '' prints one, and '{}' quotes braces.
messages_keep_apostrophes() {
  python3 -I -c 'import re, sys, xml.etree.ElementTree as ET
messages = [e.get("value") for e in ET.parse(sys.argv[1]).iter() if e.tag == "message" or e.get("name") == "message"]
lone = [m for m in messages if "\x27" in re.sub(r"\x27\x27|\x27[{}]+\x27", "", m)]
sys.exit(f"{sys.argv[1]}: messages with a lone apostrophe: {lone}, of {len(messages)} read") if lone or not messages else None' "$1"
}

# ruleset_thresholds_default FILE: the PMD ruleset FILE sets exactly the properties devkit means to
# set, each to its value: the assertion helpers of UnitTestShouldIncludeAssert, the two types of
# AvoidCatchingGenericException, the 40 of TooManyMethods and TooManyFields, the types
# PublicMemberInNonPublicType leaves out, and the two LinguisticNaming checks it narrows off. Any
# other, such as a raised threshold of a complexity rule, fails, so the rules run at PMD's defaults.
ruleset_thresholds_default() {
  # shellcheck disable=SC2016 # the literal ${pmd.extraAssertMethodNames} Maven filters
  python3 -I -c 'import sys, xml.etree.ElementTree as ET
ns = {"p": "http://pmd.sourceforge.net/ruleset/2.0.0"}
meant = {("UnitTestShouldIncludeAssert", "extraAssertMethodNames", "${pmd.extraAssertMethodNames}"),
         ("AvoidCatchingGenericException", "typesThatShouldNotBeCaught", "java.lang.NullPointerException,java.lang.Throwable"),
         ("TooManyMethods", "maxmethods", "40"), ("TooManyFields", "maxfields", "40"),
         ("PublicMemberInNonPublicType", "violationSuppressXPath", "./ancestor-or-self::*[self::ClassDeclaration or self::EnumDeclaration or self::RecordDeclaration or self::AnnotationTypeDeclaration][1][pmd-java:typeIs(\x27io.quarkus.test.junit.QuarkusTestProfile\x27) or pmd-java:typeIs(\x27io.quarkus.test.common.QuarkusTestResourceLifecycleManager\x27)]"),
         ("LinguisticNaming", "checkGetters", "false"), ("LinguisticNaming", "checkPrefixedTransformMethods", "false")}
rules = ET.parse(sys.argv[1]).getroot().findall("p:rule", ns)
set_ = {(r.get("ref", "").rsplit("/", 1)[-1], p.get("name"), p.get("value")) for r in rules for p in r.iterfind("p:properties/p:property", ns)}
sys.exit(f"{sys.argv[1]} sets other properties than devkit means to: {sorted(set_ ^ meant)}") if set_ != meant else None' "$1"
}

# ruleset_thresholds_reject SED: the check fails on a copy of the shipped ruleset run through SED
# (which must change it).
ruleset_thresholds_reject() {
  local file=$root/java/config/pmd-ruleset.xml copy err
  copy=$(mktemp) && sed "$1" "$file" >"$copy" && ! cmp -s "$copy" "$file" &&
    ! err=$(ruleset_thresholds_default "$copy" 2>&1) && [[ $err == *"sets other properties than devkit means to"* ]]
  local status=$?
  rm -f "$copy"
  return $status
}

# vaadin_pmd_shape FILE: the Vaadin PMD ruleset FILE is exactly one rule referencing the filtered copy of
# the shared ruleset, excluding only ConstructorCallsOverridableMethod and setting no property.
vaadin_pmd_shape() {
  # shellcheck disable=SC2016 # the program's ${...} is a Maven property, not a shell expansion
  python3 -I -c 'import sys, xml.etree.ElementTree as ET
ns = {"p": "http://pmd.sourceforge.net/ruleset/2.0.0"}
root = ET.parse(sys.argv[1]).getroot()
rules = root.findall("p:rule", ns)
shape = [(r.get("ref"), [e.get("name") for e in r.findall("p:exclude", ns)], len(list(r))) for r in rules]
tags = [c.tag.split("}")[-1] for c in root]
sys.exit(sys.argv[1] + " deviates from the expected shape: " + repr((tags, shape))) if tags != ["description", "rule"] or root.find(".//p:properties", ns) is not None or shape != [("${project.build.directory}/devkit/pmd-ruleset.xml", ["ConstructorCallsOverridableMethod"], 1)] else None' "$1"
}

# vaadin_spotbugs_shape FILE: the Vaadin SpotBugs filter FILE holds exactly one Match, of a Bug with only
# a pattern attribute (SpotBugs also matches on code and category) and nothing else (no Class, Package,
# Method or Source), the patterns exactly the four devkit means to silence.
vaadin_spotbugs_shape() {
  python3 -I -c 'import sys, xml.etree.ElementTree as ET
ns = {"f": "http://findbugs.sourceforge.net/filter/3.0.0"}
root = ET.parse(sys.argv[1]).getroot()
children = [[c.tag.split("}")[-1] for c in m] for m in root]
patterns = {p for m in root.iterfind("f:Match/f:Bug", ns) for p in m.get("pattern", "").split(",")}
want = {"SE_NO_SERIALVERSIONID", "SE_BAD_FIELD", "SE_TRANSIENT_FIELD_NOT_RESTORED", "MC_OVERRIDABLE_METHOD_CALL_IN_CONSTRUCTOR"}
sys.exit(sys.argv[1] + " deviates from the expected shape: " + repr((children, sorted(patterns)))) if not children or any(c != ["Bug"] for c in children) or len(root) != 1 or any(m.attrib for m in root) or any(b.attrib.keys() != {"pattern"} for b in root.iterfind("f:Match/f:Bug", ns)) or {m.tag for m in root} != {"{" + ns["f"] + "}Match"} or patterns != want else None' "$1"
}

# vaadin_file_reject FILE CHECK SED TEXT: CHECK fails on a copy of java/config/FILE run through SED (which
# must change it), saying TEXT.
vaadin_file_reject() {
  local file=$root/java/config/$1 copy err status
  copy=$(mktemp) && sed "$3" "$file" >"$copy" && ! cmp -s "$copy" "$file" &&
    ! err=$("$2" "$copy" 2>&1) && [[ ${err//$copy/${1}} == *"$4"* ]]
  status=$?
  rm -f "$copy"
  return $status
}

# sink_file_valid FILE: scripts/java/jboss_logging_sinks.py accepts the SpotBugs sink file FILE.
sink_file_valid() {
  python3 -I "$root/scripts/java/jboss_logging_sinks.py" --check "$1"
}

# sink_file_reject SED TEXT: the sink check fails on a copy of the shipped file run through SED (which
# must change it), saying TEXT.
sink_file_reject() {
  local file=$root/java/config/findsecbugs-crlf-jboss-logging.txt copy err
  copy=$(mktemp) && sed "$1" "$file" >"$copy" && ! cmp -s "$copy" "$file" &&
    ! err=$(sink_file_valid "$copy" 2>&1) && [[ $err == *"$2"* ]]
  local status=$?
  rm -f "$copy"
  return $status
}

# contract_lists_match CONTRACT POM...: docs/contract.md lists, by hand, the parents' (parent_poms)
# version properties (the bullet "It pins every gate tool's version") and its execution ids (after
# "The ids are"): a consumer's override of either silently stops working when the name drifts. Both
# lists must equal the POMs' union: every project property ending in .version, and every execution id
# (an execution without one has Maven's implicit id, default). So must the Vert.x modules, every name
# in backticks that starts with vertx-: one the POMs lose stays at the platform's version. Two
# executions must not share an id even across plugins, which Maven allows: the contract's list is
# flat, so a shared id would hide one plugin's rename behind another's. Each id must sit in the
# plugin the contract names after it: the name, lowercased, is part of that plugin's artifactId. The
# ids in not_override are no override point (the contract's flatten bullet: its configuration is not
# one), so the contract does not list them; each must still exist, so the set cannot go stale. An
# anchor not found or a list of fewer than 10 entries means the contract was reworded, which fails
# here rather than passing vacuously.
contract_lists_match() {
  python3 -c 'import re, sys, xml.etree.ElementTree as ET
ns = {"m": "http://maven.apache.org/POM/4.0.0"}
not_override = {"flatten"}
roots = [ET.parse(path).getroot() for path in sys.argv[2:]]
props = {e.tag.split("}")[1] for root in roots for e in root.iterfind("m:properties/*", ns) if e.tag.endswith(".version")}
execs = [(p.findtext("m:artifactId", "", ns), e.findtext("m:id", "default", ns))
         for root in roots for p in root.iterfind(".//m:plugin", ns) for e in p.iterfind("m:executions/m:execution", ns)]
all_ids = [i for _, i in execs]
modules = {d.findtext("m:artifactId", "", ns) for root in roots
           for d in root.iterfind("m:dependencyManagement/m:dependencies/m:dependency", ns) if d.findtext("m:groupId", "", ns) == "io.vertx"}
ids = set(all_ids) - not_override
lines = open(sys.argv[1]).read().split("\n")
def bullet(start):
    first = [i for i, l in enumerate(lines) if l.startswith(start)]
    if not first:
        sys.exit(f"contract lists: no bullet starts with {start!r}: update this check")
    end = next((i for i in range(first[0] + 1, len(lines)) if lines[i] and lines[i][0] != " "), len(lines))
    return "\n".join(lines[first[0]:end])
ticks = lambda t: set(re.findall(r"\x60([^\x60]+)\x60", t))
pins = bullet("- It pins every gate tool\x27s version")
listed = bullet("- The property names above and the execution ids are contract")
if "The ids are" not in listed:
    sys.exit("contract lists: no \"The ids are\" in the contract bullet: update this check")
c_props = {t for t in ticks(pins) if t.endswith(".version")}
c_ids = ticks(listed.split("The ids are", 1)[1])
c_modules = set(re.findall(r"\x60(vertx-[a-z-]+)\x60", "\n".join(lines)))
owner = {i: name.lower() for g, name in re.findall(r"((?:\x60[^\x60]+\x60[\s,]*(?:and\s+)?)+)\(([^)]+)\)", listed) for i in ticks(g)}
if min(len(props), len(ids), len(c_props), len(c_ids)) < 10:
    sys.exit(f"contract lists: parsed {len(props)} properties, {len(ids)} ids from the pom, {len(c_props)} and {len(c_ids)} from the contract: update this check")
sep = ", "
msgs = [f"{who} {what}: {sep.join(sorted(d))}" for who, what, d in (
    ("docs/contract.md", "lacks the parent\x27s version propert(ies)", props - c_props),
    ("the parent POM set", "has no version propert(ies) the contract lists", c_props - props),
    ("docs/contract.md", "lacks the parent\x27s execution id(s)", ids - c_ids),
    ("the parent POM set", "has no execution with the id(s) the contract lists", c_ids - set(all_ids)),
    ("docs/contract.md", "lists execution id(s) that are no override point", c_ids & not_override),
    ("docs/contract.md", "names another plugin than the parent\x27s for the execution id(s)",
     {i for a, i in execs if i in c_ids and owner.get(i, "(none)") not in a}),
    ("docs/contract.md", "lacks the parent\x27s Vert.x module(s)", modules - c_modules),
    ("the parent POM set", "manages no Vert.x module(s) the contract lists", c_modules - modules),
    ("the parent POM set", "has more than one execution with the id(s)", {i for i in all_ids if all_ids.count(i) > 1}),
    ("the parent POM set", "has lost the non-override execution id(s)", not_override - set(all_ids))) if d]
sys.exit("\n".join(msgs)) if msgs else None' "$@"
}

# poms_with TARGET FILE: parent_poms, one per line, with TARGET's path (relative to the root) replaced by FILE.
poms_with() {
  local pom
  while IFS= read -r pom; do
    [[ $pom == "$root/$1" ]] && printf '%s\n' "$2" || printf '%s\n' "$pom"
  done < <(parent_poms)
}

contract_lists_reject() { # contract_lists_reject contract|pom|POM SED TEXT: the check fails on that file (pom: java/parent/pom.xml; POM: another parent's path, relative to the root) run through SED (which must change it), saying TEXT
  local contract=$root/docs/contract.md target=$1 file edited err poms
  [[ $target == pom ]] && target=java/parent/pom.xml
  [[ $target == contract ]] && file=$contract || file=$root/$target
  edited=$(sed "$2" "$file") && [[ $edited != "$(<"$file")" ]] || return
  if [[ $target == contract ]]; then
    mapfile -t poms < <(parent_poms)
    ! err=$(contract_lists_match /dev/stdin "${poms[@]}" <<<"$edited" 2>&1)
  else
    mapfile -t poms < <(poms_with "$target" /dev/stdin)
    ! err=$(contract_lists_match "$contract" "${poms[@]}" <<<"$edited" 2>&1)
  fi && [[ $err == *"$3"* ]]
}

# The devkit a fixture pins: the tree under test as tag $tag on main (devkitw
# refuses a tag off main), signed by a key made here, in bare repo $bare. The
# tree's devkitw trusts the release key, so the published copy trusts this one.
publish() { # at most once per run
  [[ -z $commit ]] || return 0
  local src=$work/src key=$work/release-key
  listed "$root" "$src"
  export GIT_CONFIG_GLOBAL=$work/gitconfig # from here on: no url rewrites, no signing config, no automatic gc or maintenance
  git config --file "$work/gitconfig" maintenance.auto false
  git config --file "$work/gitconfig" gc.auto 0
  ssh-keygen -q -t ed25519 -N '' -C '' -f "$key"
  swap_signers "$src/devkitw" "$work/devkitw.swapped" "$key.pub"
  cat "$work/devkitw.swapped" >"$src/devkitw" # in place, keeping the mode
  git -C "$src" init -q -b main
  git -C "$src" add -A
  git -C "$src" commit -q -m "tree under test"
  git -C "$src" -c gpg.format=ssh -c user.signingKey="$key" \
    tag -a -s -m "$tag" "$tag"
  git clone -q --bare "$src" "$bare"
  commit=$(git -C "$src" rev-parse HEAD)
}

help_lists() { # make help lists lint and format once, the repository gates and the fixture's own target
  local out rc=0
  out=$(make_out "$1" help) || rc=$?
  printf '%s\n' "$out"
  [[ $rc == 0 && $(grep -c '^  make lint ' <<<"$out") == 1 && $(grep -c '^  make format ' <<<"$out") == 1 &&
    $out == *"make lint-repo "* && $out == *"make lint-pins "* && $out == *"make lint-secrets "* &&
    $out == *"make lint-md "* && $out == *"make format-md "* && $out == *"make hello "* ]]
}

setup() { # setup FIXTURE DIR: copy FIXTURE to DIR, pinned to the tag, as a git repo
  listed "$1" "$2" # never a .venv, .devkit or cache of a developer's
  cp "$work/src/devkitw" "$2/" # the published copy, which trusts the test key
  printf '[devkit]\nurl = "file://%s"\nversion = "%s"\ncommit = "%s"\n' \
    "$bare" "$tag" "$commit" >"$2/devkit.toml"
  # The fixture's own devkit.toml, if any, follows the pin.
  [[ ! -f $1/devkit.toml ]] || printf '\n%s\n' "$(<"$1/devkit.toml")" >>"$2/devkit.toml"
  # The repository gates read the files git lists.
  git -C "$2" init -q -b main && git -C "$2" add -A && git -C "$2" commit -q -m fixture
}

logged() { # logged DIR TARGET: make TARGET in DIR, its output also kept in DIR.TARGET.log
  make --no-print-directory -C "$1" "$2" 2>&1 | tee "$1.$2.log"
}

# run_fixture DIR TARGETS: make help, then each of TARGETS (space-separated) in $work/<DIR's name>,
# a pinned copy of DIR.
run_fixture() {
  local name=${1##*/} proj=$work/${1##*/} target
  setup "$1" "$proj"
  # exempt: it makes the copy's .devkit link, which later checks use.
  exempt=. check "$name: make help" help_lists "$proj"
  # Later checks read a target's log, or what it built: needed matches their labels.
  local needed
  for target in $2; do
    case $target in
      # Only the monolith has a check of what its first target downloaded.
      check) [[ $name == java-monolith ]] && needed="^$name: the first make target" || needed='' ;;
      format) needed="^$name: no source changed" ;;
      *)
        needed="^$name: (passing Maven targets|the (SpotBugs|PMD) run reports|every module's SpotBugs"
        needed+="|make test and make coverage emit|make coverage's report)"
        ;;
    esac
    exempt=$needed check "$name: make $target" logged "$proj" "$target"
  done
}

# unchanged DIR EXCLUDE...: run_fixture's copy of DIR differs from DIR only in .git, the .devkit
# link, devkitw, the pin (devkit.toml) and each EXCLUDE. Fails when its make format did not run.
unchanged() {
  local excludes=() exclude
  for exclude in .git .devkit devkitw devkit.toml "${@:2}"; do
    excludes+=(-x "$exclude")
  done
  check "${1##*/}: no source changed (format included)" formatted_same "$work/${1##*/}" "$1" "${excludes[@]}"
}
formatted_same() { # formatted_same COPY DIR DIFF_OPTION...: COPY's make format left its log, and COPY equals DIR
  [[ -e $1.format.log ]] || { echo "$1.format.log is missing: make format did not run"; return 1; }
  diff -r "${@:3}" "$2" "$1"
}

# kept COMMAND...: COMMAND, its output and errors printed once it ends, both to stdout, and its status. Inside check the
# output is also kept in its check_dir, where a timed-out check's output can still be read. For a make or Maven run
# whose output the check holds back. Nothing checks that such a Maven call uses it (make_direct checks make runs only).
kept() {
  local log files=() rc=0
  if [[ -n $check_dir ]]; then
    mapfile -t files < <(kept_logs "$check_dir")
    printf -v log '%s/kept.%04d' "$check_dir" "${#files[@]}"
  else
    log=$(mktemp "${TMPDIR:-/tmp}/devkit-kept.XXXXXX")
  fi
  "$@" >"$log" 2>&1 || rc=$?
  cat "$log"
  [[ -n $check_dir ]] || rm -f "$log"
  return "$rc"
}

# make_out DIR TARGET: make TARGET in DIR, kept. Every make run of run.sh's own inside a check goes through here (logged
# aside, which prints as make does; make_direct checks it).
make_out() { kept make --no-print-directory -C "$1" "$2"; }

# mvn_checked_in DIR JAVA_DIR ARG...: JAVA_DIR's mvn_checked.sh (its .devkit link's, the sealed copy a consumer's make
# runs, so that no call can write into this checkout's java/checksums) run with ARG... in DIR with the pinned Maven and
# the JAVA_VERSION of JAVA_DIR's Makefile (the fixture's, as a consumer's make would pass it). Its output is the
# caller's to redirect.
mvn_checked_in() {
  local mvn java
  mvn=$("$root/scripts/lib/pinned_maven.sh") || return
  java=$(sed -n 's/^JAVA_VERSION := //p' "$2/Makefile")
  [[ -n $java ]] || { echo "mvn_checked_in: no JAVA_VERSION in $2/Makefile" >&2; return 1; }
  (cd "$1" && MVN_LAUNCHER=$mvn JAVA_VERSION=$java "$2/.devkit/scripts/lib/mvn_checked.sh" "${@:3}")
}

make_says() { # make_says pass|fail DIR TARGET TEXT...: make TARGET ends so, saying each TEXT
  local out ended=pass text
  out=$(make_out "$2" "$3") || ended=fail
  for text in "${@:4}"; do [[ $out == *"$text"* ]] || ended="$ended, without '$text'"; done
  [[ $ended == "$1" ]] || {
    printf '%s\n' "$out"
    return 1
  }
}

sed_into() { # sed_into FILE SED: FILE run through SED in place, keeping its mode
  sed "$2" "$1" >"$1.new" && cat "$1.new" >"$1" && rm "$1.new"
}

edited() { # edited DIR FILE SED: a monolith copy in DIR with FILE run through SED
  setup "$root/tests/fixtures/java-monolith" "$1"
  sed_into "$1/$2" "$3"
}

negative() { # negative NAME TARGET TEXT FILE SED: break FILE in a monolith copy
  edited "$work/negative-$1" "$4" "$5"
  check "java-monolith: a $1 break fails make $2" \
    make_says fail "$work/negative-$1" "$2" "$3"
}

formatted() { # formatted FILE SED: make format undoes SED's break in a monolith copy, so that lint passes
  edited "$work/formatted" "$1" "$2" &&
    make_says pass "$work/formatted" format && make_says pass "$work/formatted" lint
}

# frontend_pin_fails DIR: DIR, a copy with FRONTEND_DIR := ., gains a package.json below a [frontend.min-pins]
# minimum of its devkit.toml: make lint and make test both fail, naming the package, both versions and the file.
frontend_pin_fails() {
  local text="chart.js is 1.0.0 in package.json (require stable >= 1.2.3)."
  printf '{"dependencies": {"chart.js": "1.0.0"}}\n' >"$1/package.json" &&
    printf '\n[frontend.min-pins]\n"chart.js" = "1.2.3"\n' >>"$1/devkit.toml" &&
    make_says fail "$1" lint "$text" && make_says fail "$1" test "$text"
}

# add_assert_helper DIR: a test in the monolith copy DIR whose only check is a helper PMD does not
# know.
add_assert_helper() {
  local testdir=$1/src/test/java/devkit/fixture
  # No assert*, verify* or check* in the names: PMD accepts those by default.
  cat >"$testdir/GreetingIs.java" <<'JAVA'
package devkit.fixture;

import static org.junit.jupiter.api.Assertions.assertEquals;

final class GreetingIs {

    private GreetingIs() {
    }

    static void greetingIs(final String expected, final String name) {
        assertEquals(expected, new Greeter().greet(name));
    }
}
JAVA
  cat >"$testdir/HelperTest.java" <<'JAVA'
package devkit.fixture;

import org.junit.jupiter.api.Test;

class HelperTest {

    @Test
    void greetsByHelper() {
        GreetingIs.greetingIs("Hello, Ada", "Ada");
    }
}
JAVA
}

assert_helper_checks() { # a test whose only check is a helper PMD does not know fails lint until the pom names it
  local dir=$work/negative-assert-helper
  setup "$root/tests/fixtures/java-monolith" "$dir"
  add_assert_helper "$dir"
  check "java-monolith: an unknown assertion helper fails make lint, PMD finding one violation" \
    make_says fail "$dir" lint "has found 1 violation" "PMD Failure: devkit.fixture.HelperTest:8 Rule:UnitTestShouldIncludeAssert"
  sed_into "$dir/pom.xml" 's|<maven.compiler.release>|<pmd.extraAssertMethodNames>statusCode,greetingIs</pmd.extraAssertMethodNames>\n    &|'
  # A project's own resources configuration that would copy XML unfiltered must not reach the ruleset.
  sed_into "$dir/pom.xml" 's|</project>|  <build><plugins><plugin><artifactId>maven-resources-plugin</artifactId><configuration><nonFilteredFileExtensions><nonFilteredFileExtension>xml</nonFilteredFileExtension></nonFilteredFileExtensions></configuration></plugin></plugins></build>\n&|'
  check "java-monolith: pmd.extraAssertMethodNames makes make lint accept it, whatever the project's plugin-level resources configuration" \
    make_says pass "$dir" lint
}

# unused_accepted DIR METHOD: DIR's devkit.toml gains a [[java.unused-methods.accepted]] entry for METHOD, which make
# lint's unused-method check requires of a method only tests call
unused_accepted() {
  printf '\n[[java.unused-methods.accepted]]\nmethod = "%s"\nreason = "only the tests of this case call it"\n' "$2" >>"$1/devkit.toml"
}

# cpd_duplicate: a class holding one block twice fails lint, CPD naming the file and line of each copy, also under
# -Dcpd.skip; it passes lint at 100 tokens, so the parent's 65 reaches CPD.
cpd_duplicate() {
  local dir=$work/negative-cpd
  setup "$root/tests/fixtures/java-monolith" "$dir"
  unused_accepted "$dir" 'devkit.fixture.Dup#first(int,int)' && unused_accepted "$dir" 'devkit.fixture.Dup#second(int,int)'
  cat >"$dir/src/main/java/devkit/fixture/Dup.java" <<'JAVA'
package devkit.fixture;

/** Holds two copies of one block. */
public final class Dup {

    private Dup() {
    }

    /** First copy. */
    public static int first(final int a, final int b) {
        int sum = 0;
        for (int i = a; i < b; i++) {
            if (i % 2 == 0) {
                sum += i * 3;
            } else {
                sum -= i * 5;
            }
            if (sum > 1000) {
                sum = sum / 2 + i;
            }
        }
        return sum + a * b - (a + b) * 7;
    }

    /** Second copy. */
    public static int second(final int a, final int b) {
        int sum = 0;
        for (int i = a; i < b; i++) {
            if (i % 2 == 0) {
                sum += i * 3;
            } else {
                sum -= i * 5;
            }
            if (sum > 1000) {
                sum = sum / 2 + i;
            }
        }
        return sum + a * b - (a + b) * 7;
    }
}
JAVA
  # The block is 81 tokens: between the parent's 65 and maven-pmd-plugin's own default of 100.
  make_says fail "$dir" lint "CPD Failure: Found" "Dup.java line 10" "Dup.java line 26" &&
    MAVEN_ARGS=-Dcpd.skip=true make_says fail "$dir" lint "CPD Failure: Found" &&
    MAVEN_ARGS=-Dpmd-cpd.minTokens=100 make_says pass "$dir" lint
}

# cpd_annotations_copy NAME: a monolith copy with DupA and DupB, identical but for the name, each with a method whose
# annotations bring the duplicate (71 tokens, annotations included) over the parent's 65: without them it is under,
# so make lint fails only while CPD counts annotation tokens.
cpd_annotations_copy() {
  local dir=$work/$1 c
  setup "$root/tests/fixtures/java-monolith" "$dir" || return
  for c in DupA DupB; do
    unused_accepted "$dir" "devkit.fixture.$c#sum(int,int)"
    cat >"$dir/src/main/java/devkit/fixture/$c.java" <<JAVA
package devkit.fixture;

/** Holds one copy of a block. */
public final class $c {

    private $c() {
    }

    /** The copy. */
    @SuppressWarnings("unused")
    @Deprecated(since = "1", forRemoval = false)
    public static int sum(@SuppressWarnings("unused") final int a, @SuppressWarnings("unused") final int b) {
        int total = 0;
        for (int i = a; i < b; i++) {
            total += i * 3;
        }
        return total;
    }
}
JAVA
  done
}

# cpd_annotations_fails: -Dcpd.ignoreAnnotations=true leaves the DupA/DupB copy failing make lint across routes.
cpd_annotations_fails() {
  cpd_annotations_copy negative-cpd-annotations &&
    route_fails "$work/negative-cpd-annotations" lint "CPD Failure" -Dcpd.ignoreAnnotations=true
}

# cpd_annotations_control: the module's own maven-pmd-plugin <ignoreAnnotations>true makes the DupA/DupB copy pass make
# lint.
cpd_annotations_control() {
  local dir=$work/control-cpd-annotations
  cpd_annotations_copy control-cpd-annotations &&
    sed_into "$dir/pom.xml" 's|^</project>|  <build><plugins><plugin><artifactId>maven-pmd-plugin</artifactId><configuration><ignoreAnnotations>true</ignoreAnnotations></configuration></plugin></plugins></build>\n&|' &&
    make_says pass "$dir" lint
}

# A violation the shared config reports on an AST node (an abbreviation in a method name) fails lint
# until checkstyle-xpath-suppressions.xml, which the parent wires like checkstyle-suppressions.xml,
# suppresses it. make lint runs in the project root, where the unwired property's default would find
# the file too, so Checkstyle also runs from another working directory, and with a
# maven.multiModuleProjectDirectory other than the project: only the parent's wiring to
# ${project.basedir} finds the file there, not one to the former (equal to it in a monolith).
xpath_suppression() {
  local dir=$work/negative-xpath other=$work/negative-xpath-root
  edited "$dir" src/main/java/devkit/fixture/Greeter.java \
    's|^}$|\n    /** Parses. */\n    public String parseURL() {\n        return "";\n    }\n}|' &&
    unused_accepted "$dir" 'devkit.fixture.Greeter#parseURL()' &&
    make_says fail "$dir" lint "Checkstyle violation" || return
  cat >"$dir/checkstyle-xpath-suppressions.xml" <<'XML'
<?xml version="1.0"?>
<!DOCTYPE suppressions PUBLIC "-//Checkstyle//DTD SuppressionXpathFilter Experimental Configuration 1.2//EN" "https://checkstyle.org/dtds/suppressions_1_2_xpath_experimental.dtd">
<suppressions>
    <suppress-xpath checks="AbbreviationAsWordInName" query="//METHOD_DEF[./IDENT[@text='parseURL']]/IDENT" />
</suppressions>
XML
  make_says pass "$dir" lint || return
  local mvn
  mvn=$("$root/scripts/lib/pinned_maven.sh") && mkdir "$other" && ln -s "$dir/.devkit" "$other/.devkit" &&
    (cd "$work" && "$mvn" -B -q -f "$dir/pom.xml" -Dmaven.multiModuleProjectDirectory="$other" checkstyle:check)
}

# jakarta_path_stub SRC: SRC/jakarta/ws/rs/Path.java, a stub of the JAX-RS annotation (the detectors and
# the formatter's import order match by name, so no JAX-RS jar is needed)
jakarta_path_stub() {
  mkdir -p "$1/jakarta/ws/rs" &&
    cat >"$1/jakarta/ws/rs/Path.java" <<'JAVA'
package jakarta.ws.rs;

import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;

/** A stub of the JAX-RS annotation. */
@Retention(RetentionPolicy.RUNTIME)
public @interface Path {

    /**
     * The path.
     *
     * @return the path
     */
    String value();
}
JAVA
}

# find_sec_bugs: a monolith copy with an XML parser open to external entities and logging calls of an
# untrusted value, in a JAX-RS endpoint (Path, JBoss Logging's Logger and Quarkus' Log are stubbed, as
# the fixture stubs Quarkus' test annotations), fails make lint with exactly those two finding types:
# not JAXRS_ENDPOINT, which the baseline excludes, and no analysis error. The calls are to Logger's
# infof, to its overload with a long argument, whose format is checked at its own stack slot (a
# constant format with a long is no finding), and to Log's static infof, the import of which the copy
# exempts from Checkstyle's ban, as a project that keeps Log does. The stubs carry no logic: the
# detectors match by class and descriptor.
find_sec_bugs() {
  local dir=$work/find-sec-bugs src
  setup "$root/tests/fixtures/java-monolith" "$dir" &&
    sed_into "$dir/checkstyle-suppressions.xml" 's#^</suppressions>#    <suppress id="IllegalImport.QuarkusLog" files="XmlReader\\.java$" />\n&#' || return
  src=$dir/src/main/java
  mkdir -p "$src/org/jboss/logging" || return
  jakarta_path_stub "$src" || return
  cat >"$src/org/jboss/logging/Logger.java" <<'JAVA'
package org.jboss.logging;

/** A stub of JBoss Logging's logger. */
public final class Logger {

    private static final Logger LOG = new Logger();

    private Logger() {
    }

    /**
     * Gets the logger.
     *
     * @param type the logging class
     * @return the logger
     */
    public static Logger getLogger(final Class<?> type) {
        return LOG;
    }

    /**
     * Logs, formatted.
     *
     * @param format the format
     * @param param1 its argument
     */
    public void infof(final String format, final Object param1) {
        // Nothing to log in a stub.
    }

    /**
     * Logs, formatted, with a long argument.
     *
     * @param format the format
     * @param param1 its argument
     */
    public void tracef(final String format, final long param1) {
        // Nothing to log in a stub.
    }
}
JAVA
  mkdir -p "$src/io/quarkus/logging" || return
  cat >"$src/io/quarkus/logging/Log.java" <<'JAVA'
package io.quarkus.logging;

/** A stub of Quarkus' static logging facade. */
public final class Log {

    private Log() {
    }

    /**
     * Logs, formatted.
     *
     * @param format the format
     * @param param1 its argument
     */
    public static void infof(final String format, final Object param1) {
        // Nothing to log in a stub.
    }
}
JAVA
  cat >"$src/devkit/fixture/XmlReader.java" <<'JAVA'
package devkit.fixture;

import io.quarkus.logging.Log;
import jakarta.ws.rs.Path;
import java.io.IOException;
import java.io.InputStream;
import javax.xml.parsers.DocumentBuilderFactory;
import javax.xml.parsers.ParserConfigurationException;
import org.jboss.logging.Logger;
import org.w3c.dom.Document;
import org.xml.sax.SAXException;

/** Reads XML. */
public final class XmlReader {

    private static final Logger LOG = Logger.getLogger(XmlReader.class);

    /**
     * Reads a document.
     *
     * @param in the document
     * @param name its name
     * @return the parsed document
     * @throws IOException if reading fails
     * @throws ParserConfigurationException if no parser is available
     * @throws SAXException if the document is malformed
     */
    @Path("xml")
    public Document read(final InputStream in, final String name)
            throws IOException, ParserConfigurationException, SAXException {
        LOG.infof("reading %s", name);
        return DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(in);
    }

    /**
     * Logs a name as the format of a long overload.
     *
     * @param name the name
     */
    public void named(final String name) {
        LOG.tracef(name, 1L);
    }

    /**
     * Logs a number under a constant format.
     *
     * @param n the number
     */
    public void count(final long n) {
        LOG.tracef("count %s", n);
    }

    /**
     * Logs a name through Quarkus' static facade.
     *
     * @param name the name
     */
    public void quarkus(final String name) {
        Log.infof("quarkus %s", name);
    }
}
JAVA
  make_says pass "$dir" format && make_says fail "$dir" lint "XXE_DOCUMENT" || return
  python3 -I -c 'import sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
got = {b.get("type") for b in root.iter("BugInstance")}
logged = {b.find("Method").get("name") for b in root.iter("BugInstance") if b.get("type") == "CRLF_INJECTION_LOGS"}
errors = root.find("Errors").get("errors")
sys.exit(f"SpotBugs reported {sorted(got)!r} on {sorted(logged)!r} with {errors} analysis errors") if got != {"XXE_DOCUMENT", "CRLF_INJECTION_LOGS"} or logged != {"read", "named", "quarkus"} or errors != "0" else None' "$dir/target/spotbugsXml.xml"
}

# findsecbugs_runner_sources DIR: DIR starts a program whose name passes through a helper, COMMAND_INJECTION, and
# DIR.options is a taint file declaring that helper's result SAFE.
findsecbugs_runner_sources() {
  cat >"$1/src/main/java/devkit/fixture/Runner.java" <<'JAVA' &&
package devkit.fixture;

import java.io.IOException;

/** Starts a program. */
public final class Runner {

    /**
     * Starts the program a name names.
     *
     * @param name the name
     * @return the process
     * @throws IOException if the program does not start
     */
    public Process run(final String name) throws IOException {
        return new ProcessBuilder(pass(name)).start();
    }

    private static String pass(final String value) {
        return value;
    }
}
JAVA
    printf '%s\n' 'devkit/fixture/Runner.pass(Ljava/lang/String;)Ljava/lang/String;:SAFE' >"$1.options" &&
    unused_accepted "$1" 'devkit.fixture.Runner#run(java.lang.String)'
}

# findsecbugs_args_sources DIR: DIR starts the program its main method's first argument names, COMMAND_INJECTION.
findsecbugs_args_sources() {
  cat >"$1/src/main/java/devkit/fixture/MainArgs.java" <<'JAVA'
package devkit.fixture;

import java.io.IOException;

/** Starts a program. */
public final class MainArgs {

    private MainArgs() {
    }

    /**
     * Starts the program the first argument names.
     *
     * @param args the arguments
     * @throws IOException if the program does not start
     */
    public static void main(final String[] args) throws IOException {
        new ProcessBuilder(args[0]).start();
    }
}
JAVA
}

# findsecbugs_concat_sources DIR: DIR starts a program named by a concatenation of a constant and an int,
# COMMAND_INJECTION while the concatenation's result is taken as unknown.
findsecbugs_concat_sources() {
  cat >"$1/src/main/java/devkit/fixture/Concat.java" <<'JAVA' &&
package devkit.fixture;

import java.io.IOException;

/** Starts a program. */
public final class Concat {

    /**
     * Starts the numbered program.
     *
     * @param number the number
     * @return the process
     * @throws IOException if the program does not start
     */
    public Process run(final int number) throws IOException {
        return new ProcessBuilder("a" + number).start();
    }
}
JAVA
    unused_accepted "$1" 'devkit.fixture.Concat#run(int)'
}

# findsecbugs_jstl_sources DIR: DIR prints a request parameter's JSP expression as compiled JSP does (the Jasper
# and JSP types stubbed, in packages the pom names and leaves out of NullAway's check), XSS_JSP_PRINT, and DIR.options
# is a JSTL file declaring every expression safe.
findsecbugs_jstl_sources() {
  local src=$1/src/main/java
  mkdir -p "$src/javax/servlet/jsp" "$src/org/apache/jasper/runtime" || return
  cat >"$src/javax/servlet/jsp/JspWriter.java" <<'JAVA' &&
package javax.servlet.jsp;

/** A stub of the JSP writer. */
public abstract class JspWriter {

    /**
     * Prints a value.
     *
     * @param value the value
     */
    public abstract void print(Object value);
}
JAVA
    cat >"$src/javax/servlet/jsp/PageContext.java" <<'JAVA' &&
package javax.servlet.jsp;

/** A stub of the JSP page context. */
public interface PageContext {
}
JAVA
    cat >"$src/org/apache/jasper/runtime/HttpJspBase.java" <<'JAVA' &&
package org.apache.jasper.runtime;

/** A stub of Jasper's base class of a compiled page. */
public class HttpJspBase {
}
JAVA
    cat >"$src/org/apache/jasper/runtime/ProtectedFunctionMapper.java" <<'JAVA' &&
package org.apache.jasper.runtime;

/** A stub of Jasper's function mapper. */
public interface ProtectedFunctionMapper {
}
JAVA
    cat >"$src/org/apache/jasper/runtime/PageContextImpl.java" <<'JAVA' &&
package org.apache.jasper.runtime;

import javax.servlet.jsp.PageContext;

/** A stub of Jasper's page context. */
public final class PageContextImpl {

    private PageContextImpl() {
    }

    /**
     * Evaluates an expression. Native, so that find-sec-bugs derives no summary of its own from a body.
     *
     * @param expression the expression
     * @param type the result's type
     * @param context the page context
     * @param mapper the function mapper
     * @return the result
     */
    public static native Object proprietaryEvaluate(String expression, Class<?> type, PageContext context,
            ProtectedFunctionMapper mapper);
}
JAVA
    cat >"$src/devkit/fixture/Page.java" <<'JAVA' &&
package devkit.fixture;

import javax.servlet.jsp.JspWriter;
import org.apache.jasper.runtime.HttpJspBase;
import org.apache.jasper.runtime.PageContextImpl;

/** A compiled page. */
public final class Page extends HttpJspBase {

    /**
     * Writes the page.
     *
     * @param out the writer
     */
    public void service(final JspWriter out) {
        out.print(PageContextImpl.proprietaryEvaluate("${param.evil}", String.class, null, null));
    }
}
JAVA
    printf '.*\n' >"$1.options" &&
    pom_props "$1" nullaway.annotated.packages=devkit.fixture,javax.servlet.jsp,org.apache.jasper.runtime \
      'error-prone.extra.args=-XepOpt:NullAway:UnannotatedSubPackages=javax.servlet.jsp,org.apache.jasper.runtime' &&
    unused_accepted "$1" 'devkit.fixture.Page#service(javax.servlet.jsp.JspWriter)'
}

# findsecbugs_env NAME SOURCES OPTION VALUE FINDING: a monolith copy with the sources SOURCES writes fails
# make lint on FINDING although the environment holds find-sec-bugs' OPTION as VALUE, under the name with _ for each
# . (the one a shell can set), and passes make lint where the module's own <systemPropertyVariables> entry holds that
# value: the value does hide the finding.
findsecbugs_env() {
  local dir=$work/findsecbugs-$1 sources=$2
  shift
  setup "$root/tests/fixtures/java-monolith" "$dir" && "$sources" "$dir" &&
    make_says pass "$dir" format &&
    (export "${2//./_}=$3" && make_says fail "$dir" lint "$4") &&
    rm -rf "$dir/target" &&
    sed_into "$dir/pom.xml" "s|</project>|  <build><plugins><plugin><groupId>com.github.spotbugs</groupId><artifactId>spotbugs-maven-plugin</artifactId><configuration><systemPropertyVariables><$2>$3</$2></systemPropertyVariables></configuration></plugin></plugins></build>\n&|" &&
    make_says pass "$dir" lint
}

# nullaway_below_src_test FILE: the NullAway-suppression break of FILE in a monolith copy below a
# src/test directory still fails make lint.
nullaway_below_src_test() {
  local dir=$work/ancestor/src/test/proj
  mkdir -p "${dir%/*}" &&
    edited "$dir" "$1" 's/^public final class/@SuppressWarnings("NullAway")\n&/' &&
    make_says fail "$dir" lint "Do not suppress NullAway"
}

# nullaway_in_tests DIR FILE: FILE of the monolith copy DIR carries the suppression (the sed must have
# changed it), and make lint passes.
nullaway_in_tests() {
  grep -qF '@SuppressWarnings("NullAway")' "$1/$2" && make_says pass "$1" lint "Lint checks completed."
}

# backslash_path: make test on a monolith copy whose directory name holds a backslash fails before Maven
# runs, naming the character. The Java build read it as a path separator: it wrote a sibling bs/x/target,
# compiled nothing and passed (#253).
backslash_path() {
  local dir="$work/bs\\x"
  setup "$root/tests/fixtures/java-monolith" "$dir" &&
    make_says fail "$dir" test "/bs\\x contains '\\'" &&
    [[ ! -e $dir/target && ! -e $work/bs ]]
}

# backslash_env VAR: make test on a monolith copy passes, its tests run in the copy, with VAR (HOME, XDG_CACHE_HOME or
# JAVA_HOME) a directory whose name holds a backslash: unlike the project path (#253), none of these made the build
# pass silently (#320). HOME clears the XDG_CACHE_HOME this run sets, so the tool cache (devkit's checkout, the pinned
# Maven) moves below it; not ~/.m2, as the JVM takes user.home from the user database. Both must move the tool cache
# below the backslash, which then reaches Maven's JVM (maven.home, the checksums file's directory): XDG_CACHE_HOME,
# whose run leaves the $HOME tamper reads alone, also requires a compiler plugin jar with a byte added to fail on its
# checksum. JAVA_HOME is a link to the caller's JAVA_HOME, else the JDK of the java on PATH: it reaches the launchers
# only, as the JVM resolves java.home to the real path. Not checked: TMPDIR, which no script make test runs reads (GNU
# make does), and three loud failures. A backslash in java.home or user.home (a JDK copied below it, ~/.m2) fails
# surefire's forked JVM, for a reason not established; in the tool cache's path, one before c fails the pinned Maven's
# launch, as bin/mvn passes that path through /bin/sh's echo, which dash stops at \c, and any one fails make lint and
# make format, as Node refuses it in the markdownlint closure's module path (docs/contract.md, the cache's limits).
backslash_env() {
  local dir="$work/bs-$1/bs\\x" proj=$work/bs-$1/proj m2=$work/bs-$1/m2 value version hash
  mkdir -p "$dir" && setup "$root/tests/fixtures/java-monolith" "$proj" || return
  value=$dir
  if [[ $1 == JAVA_HOME ]]; then
    value=$dir/jdk
    ln -s "${JAVA_HOME:-$(java -XshowSettings:properties -version 2>&1 | sed -n 's/^ *java\.home = //p')}" "$value" || return
  fi
  local -x "$1=$value"
  [[ $1 != HOME ]] || local -x XDG_CACHE_HOME=
  make_says pass "$proj" test "Tests completed." &&
    [[ -f $proj/target/surefire-reports/TEST-devkit.fixture.GreeterTest.xml && ! -e $work/bs-$1/bs ]] &&
    case $1 in # the tool cache moved below the backslash
      HOME) [[ -d $dir/.cache/devkit/tools ]] ;;
      XDG_CACHE_HOME)
        [[ -d $dir/devkit/tools ]] && tamper "$m2" &&
          MAVEN_ARGS="-Dmaven.repo.local=$m2 -Dmaven.repo.local.tail=$HOME/.m2/repository" make_says fail "$proj" test \
            "maven-compiler-plugin:$version or one of its dependencies could not be resolved" "$hash"
        ;;
    esac
}

# javac_lint LINT SED PATTERN [NAME [PMD [METHOD]]]: SED's break of Greeter in a monolith copy fails make
# lint on javac's LINT under -Werror, naming the file and position of the warning (mvn_checked.sh's
# logger keys keep it under -q). Once the copy appends -Xlint:-LINT to its compilerArgs, as a module
# whose framework needs that does, javac is silent: a non-empty PATTERN makes lint fail on SpotBugs'
# PATTERN for the same construct, and it passes once the class excludes PATTERN; an empty one is a
# construct only javac reports, which then passes. A non-empty PMD is a PMD rule that reports the
# construct too: lint then fails on it, naming Rule:<PMD>, and passes once pmd_without drops it.
# NAME (default LINT) keeps the copies of one LINT's cases apart. A non-empty METHOD is one the edit calls from
# production code, so the fixture's devkit.toml no longer accepts it as unused.
javac_lint() {
  local dir=$work/javac-${4:-$1}
  edited "$dir" src/main/java/devkit/fixture/Greeter.java "$2" && make_says fail "$dir" lint "-Werror" "Greeter.java:[" || return
  [[ -z ${6-} ]] || sed_into "$dir/devkit.toml" "/^\\[\\[java.unused-methods.accepted\\]\\]\$/{N;N;/\"$6\"/d}" || return
  sed_into "$dir/pom.xml" "s|^</project>|  <build>\\n    <plugins>\\n      <plugin>\\n        <artifactId>maven-compiler-plugin</artifactId>\\n        <configuration>\\n          <compilerArgs combine.children=\"append\">\\n            <arg>-Xlint:-$1</arg>\\n          </compilerArgs>\\n        </configuration>\\n      </plugin>\\n    </plugins>\\n  </build>\\n&|" || return
  [[ -z $3 ]] || {
    make_says fail "$dir" lint "$3" &&
      sed_into "$dir/spotbugs-exclude.xml" "s|\" />\$|\">\\n  <Match>\\n    <Class name=\"devkit.fixture.Greeter\" />\\n    <Bug pattern=\"$3\" />\\n  </Match>\\n</FindBugsFilter>|"
  } || return
  [[ -z ${5-} ]] || { make_says fail "$dir" lint "Rule:$5" && pmd_without "$dir" "$5"; } || return
  make_says pass "$dir" lint "Lint checks completed."
}

# quarkus_serial: a Serializable class without a serialVersionUID in java-quarkus' api fails make lint on
# javac's serial lint under -Werror, naming the file and position: the Quarkus parent leaves the base
# parent's lints on.
quarkus_serial() {
  local dir=$work/quarkus-serial
  setup "$root/tests/fixtures/java-quarkus" "$dir" &&
    sed_into "$dir/api/src/main/java/devkit/fixture/api/Parity.java" 's/^package devkit.fixture.api;/&\n\nimport java.io.Serializable;/; s/^public final class Parity {/public final class Parity implements Serializable {/' &&
    make_says fail "$dir" lint "-Werror" "Parity.java:["
}

# quarkus_nested_public: in java-quarkus' api, PMD's PublicMemberInNonPublicType passes a public QuarkusTestProfile and a
# public QuarkusTestResourceLifecycleManager nested in a package-private test class, with their public members, and
# reports a public class nested beside them and one nested in the profile, each once.
quarkus_nested_public() {
  local dir=$work/quarkus-nested-public out
  setup "$root/tests/fixtures/java-quarkus" "$dir" &&
    cat >"$dir/api/src/test/java/devkit/fixture/api/ProfiledGreetingTest.java" <<'JAVA' || return
package devkit.fixture.api;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.util.Map;

import org.junit.jupiter.api.Test;

import io.quarkus.test.common.QuarkusTestResourceLifecycleManager;
import io.quarkus.test.junit.QuarkusTestProfile;

class ProfiledGreetingTest {

    @Test
    void overridesNothing() {
        assertEquals(Map.of(), new Profile().getConfigOverrides());
    }

    public static class Profile implements QuarkusTestProfile {

        public static final Map<String, String> NONE = Map.of();

        @Override
        public Map<String, String> getConfigOverrides() {
            return NONE;
        }

        public static class Inner {
        }
    }

    public static class Resource implements QuarkusTestResourceLifecycleManager {

        public static final Map<String, String> NONE = Map.of();

        @Override
        public Map<String, String> start() {
            return NONE;
        }

        @Override
        public void stop() {
            // nothing to stop
        }
    }

    public static class Beside {
    }
}
JAVA
  if out=$(ONLY=api make_out "$dir" lint) || [[ $out != *"has found 2 violations"* ||
    $out != *"PMD Failure: devkit.fixture.api.ProfiledGreetingTest.Profile.Inner:28 Rule:PublicMemberInNonPublicType"* ||
    $out != *"PMD Failure: devkit.fixture.api.ProfiledGreetingTest.Beside:47 Rule:PublicMemberInNonPublicType"* ]]; then
    printf '%s\n' "$out"
    return 1
  fi
}

# ui_break NAME SED TEXT...: Banner, the Vaadin component of java-quarkus' ui, run through SED in a
# copy of the fixture fails make lint ONLY=ui saying each TEXT. ui inherits the Vaadin parent directly.
ui_break() {
  local dir=$work/ui-$1
  setup "$root/tests/fixtures/java-quarkus" "$dir" &&
    sed_into "$dir/ui/src/main/java/devkit/fixture/ui/Banner.java" "$2" &&
    ONLY=ui make_says fail "$dir" lint "${@:3}"
}

# ui_rawtypes: a raw type in Banner fails make lint ONLY=ui on javac's rawtypes lint under -Werror
# (English messages: "found raw type"), naming the file and position, without Error Prone's
# UnusedVariable or NullAway (the unused field must trip neither).
ui_rawtypes() {
  local dir=$work/ui-rawtypes out
  setup "$root/tests/fixtures/java-quarkus" "$dir" &&
    sed_into "$dir/ui/src/main/java/devkit/fixture/ui/Banner.java" 's/^import com.*/import java.util.List;\n\n&/; s/^public class Banner extends Div {/&\n\n    private List items;/' || return
  if out=$(MAVEN_OPTS="-Duser.language=en -Duser.country=US" ONLY=ui make_out "$dir" lint) ||
    [[ $out != *"-Werror"* || $out != *"Banner.java:["* || $out != *"found raw type: java.util.List"* || $out == *UnusedVariable* || $out == *NullAway* ]]; then
    printf '%s\n' "$out"
    return 1
  fi
}

# ui_hook_off NAME PROPERTY TEXT...: with PROPERTY (-D<name>=<value>) reset on Maven's command line to
# the base parent's value, which makes the Vaadin parent's hook a no-op, ui fails make lint ONLY=ui
# saying each TEXT: the Banner constructs the Vaadin relaxation silences are really there, and the
# hook is what lets them pass. A user property overrides the pom's own in interpolation.
ui_hook_off() {
  local dir=$work/ui-hook-$1
  setup "$root/tests/fixtures/java-quarkus" "$dir" &&
    MAVEN_ARGS="-D$2" ONLY=ui make_says fail "$dir" lint "${@:3}"
}

# ui_pmd_recipe: in java-quarkus' ui, a pmd-ruleset.xml referencing ui/target/devkit/pmd-ruleset-vaadin.xml
# (the module path of the Vaadin ruleset) and excluding UnusedPrivateField drops that rule from make
# lint ONLY=ui, while ConstructorCallsOverridableMethod (Banner's constructor) stays dropped and
# another rule (PreserveStackTrace) still fails it.
ui_pmd_recipe() {
  local dir=$work/ui-pmd-recipe banner=$work/ui-pmd-recipe/ui/src/main/java/devkit/fixture/ui/Banner.java
  setup "$root/tests/fixtures/java-quarkus" "$dir" &&
    sed_into "$banner" 's/^public class Banner extends Div {/&\n\n    private int unused;/' &&
    ONLY=ui make_says fail "$dir" lint "Rule:UnusedPrivateField" &&
    pmd_without "$dir/ui" UnusedPrivateField ui/target/devkit/pmd-ruleset-vaadin.xml &&
    ONLY=ui make_says pass "$dir" lint "Lint checks completed." &&
    sed_into "$banner" 's/^public class Banner extends Div {/&\n\n    \/** Rethrows without the cause. *\/\n    void rethrow() {\n        try {\n            add(new Div("x"));\n        } catch (final IllegalStateException e) {\n            throw new IllegalArgumentException("x");\n        }\n    }/' &&
    ONLY=ui make_says fail "$dir" lint "Rule:PreserveStackTrace"
}

# ui_on_quarkus_parent: ui inheriting the Quarkus parent instead (with the Vaadin version its BOM
# no longer manages, and without the versionless dependency it manages) fails make lint ONLY=ui on javac's serial lint under -Werror: the Vaadin
# parent's -Xlint:-serial is what lets ui's Banner pass javac (the SpotBugs and PMD hooks are
# proven by ui_hook_off).
ui_on_quarkus_parent() {
  local dir=$work/ui-quarkus-parent version
  version=$(parent_property vaadin.version "$root/java/vaadin/pom.xml") && [[ -n $version ]] &&
    setup "$root/tests/fixtures/java-quarkus" "$dir" &&
    sed_into "$dir/ui/pom.xml" "/<!-- Versionless/,/^    <\\/dependency>/d; s|devkit-vaadin-parent|devkit-quarkus-parent|; s|/java/vaadin/pom.xml|/java/quarkus/pom.xml|; s|^  <dependencies>|&\\n    <dependency>\\n      <groupId>com.vaadin</groupId>\\n      <artifactId>vaadin-quarkus-extension</artifactId>\\n      <version>$version</version>\\n    </dependency>|" &&
    ONLY=ui make_says fail "$dir" lint "-Werror" "Banner.java:[" "serialVersionUID"
}

# pmd_without DIR RULE [REF]: the project or module DIR drops RULE of devkit's PMD ruleset, as
# docs/contract.md teaches: its pom redeclares PMD's <rulesets> with its own pmd-ruleset.xml, which
# references the filtered copy of the kit's at REF (default target/devkit/pmd-ruleset.xml, relative
# to Maven's directory) and excludes RULE. The pom holds a <build> with <plugins> (javac_lint's
# does), one with only <pluginManagement> (java-quarkus' ui), or none at all.
pmd_without() {
  # shellcheck disable=SC2016 # the literal ${project.basedir} is for Maven
  local plugin='      <plugin>\n        <artifactId>maven-pmd-plugin</artifactId>\n        <configuration>\n          <rulesets>\n            <ruleset>${project.basedir}/pmd-ruleset.xml</ruleset>\n          </rulesets>\n        </configuration>\n      </plugin>\n'
  if grep -q '^    </plugins>' "$1/pom.xml"; then
    sed_into "$1/pom.xml" "s|^    </plugins>|$plugin&|"
  elif grep -q '^    </pluginManagement>' "$1/pom.xml"; then # a <build> with only pluginManagement
    sed_into "$1/pom.xml" "s|^    </pluginManagement>|&\\n    <plugins>\\n$plugin    </plugins>|"
  else
    sed_into "$1/pom.xml" "s|^</project>|  <build>\\n    <plugins>\\n$plugin    </plugins>\\n  </build>\\n&|"
  fi || return
  # shellcheck disable=SC2016 # the literal ${project.basedir} is for Maven
  grep -qF '${project.basedir}/pmd-ruleset.xml' "$1/pom.xml" || {
    echo "pmd_without: $1/pom.xml did not take the <rulesets> edit" >&2
    return 1
  }
  cat >"$1/pmd-ruleset.xml" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<ruleset name="Module PMD Rules"
    xmlns="http://pmd.sourceforge.net/ruleset/2.0.0"
    xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
    xsi:schemaLocation="http://pmd.sourceforge.net/ruleset/2.0.0 https://pmd.sourceforge.io/ruleset_2_0_0.xsd">
  <description>devkit's rules without $2.</description>
  <rule ref="${3:-target/devkit/pmd-ruleset.xml}">
    <exclude name="$2" />
  </rule>
</ruleset>
XML
}

# jakarta_order: a monolith copy whose class imports java, org and jakarta in the order before jakarta
# joined the import order (jakarta last) fails make lint with the format violation, and make format
# puts jakarta after java and before org, so that lint passes. Path is stubbed by jakarta_path_stub, in a package the
# pom names, so that NullAway checks it.
jakarta_order() {
  local dir=$work/jakarta-order src
  setup "$root/tests/fixtures/java-monolith" "$dir" || return
  unused_accepted "$dir" 'devkit.fixture.Endpoint#count(java.util.List)' || return
  src=$dir/src/main/java
  jakarta_path_stub "$src" && pom_props "$dir" nullaway.annotated.packages=devkit.fixture,jakarta.ws.rs || return
  cat >"$src/devkit/fixture/Endpoint.java" <<'JAVA'
package devkit.fixture;

import java.util.List;

import org.w3c.dom.Node;

import jakarta.ws.rs.Path;

/** An endpoint. */
@Path("endpoint")
public final class Endpoint {

    /**
     * Counts the nodes.
     *
     * @param nodes the nodes
     * @return their number
     */
    public int count(final List<Node> nodes) {
        return nodes.size();
    }
}
JAVA
  make_says fail "$dir" lint "format violations" &&
    make_says pass "$dir" format && make_says pass "$dir" lint &&
    [[ $(grep '^import' "$src/devkit/fixture/Endpoint.java" | sed -n 2p) == 'import jakarta.ws.rs.Path;' ]]
}

# checkstyle_report REPORT DIR CASES [RULE...]: REPORT, the Checkstyle result of the checkstyle_cases
# copy in DIR, holds for each case file exactly the rules its directory is named after (ids, or
# check names where a rule has none), less the RULEs for a src/test file (the ones the run exempts
# there), and none for allowed/. A file missing from the report fails, as does a number of case
# files other than CASES, and one of the files checkstyle_cases writes itself that does not report exactly
# the rules the list below gives it.
checkstyle_report() {
  python3 -I - "$@" <<'PY'
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

report, root, cases, exempt = Path(sys.argv[1]), Path(sys.argv[2]), int(sys.argv[3]), set(sys.argv[4:])
PREFIX = "com.puppycrawl.tools.checkstyle.checks."


def rule(source):
    """The module id after the check's class, else the check's name"""
    check, _, module_id = source.partition("#")
    return module_id or check.removeprefix(PREFIX).rsplit(".", 1)[-1].removesuffix("Check")


found = {
    Path(f.get("name", "")).resolve(): {rule(e.get("source", "")) for e in f.iter("error")}
    for f in ET.parse(report).getroot().iter("file")
}
problems, checked = [], 0
for kind in ("main", "test"):
    for java in sorted((root / "src" / kind / "java" / "cases").rglob("*.java")):
        name = java.parent.name
        want = set() if name == "allowed" else set(name.split("+")) - (exempt if kind == "test" else set())
        got = found.get(java.resolve())
        checked += 1
        if got is None:
            problems.append(f"{kind}/{name}/{java.name}: not in the report")
        elif got != want:
            problems.append(f"{kind}/{name}/{java.name}: expected {sorted(want)}, got {sorted(got)}")
if checked != cases:
    problems.append(f"{checked} case files found, expected {cases}")
for source, want in (
    ("main/java/module-info.java", {"MatchXpath.SuppressWarningsAll"}),
    ("test/java/module-info.java", {"MatchXpath.SuppressWarningsAll"}),
    ("main/java/probe/src/main/java/module-info.java", {"OuterTypeFilename"}),
    ("main/java21/cases/OtherRoot.java", {
        "SuppressWarningsNullAway", "MatchXpath.TestAnnotationInMain", "MatchXpath.AnnotationProcessorInMain",
        "RegexpSinglelineJava.ConsoleOutput", "IllegalImport.LogManager", "FinalLocalVariable", "FinalParameters"}),
):
    got = found.get((root / "src" / source).resolve())
    if got != want:
        problems.append(f"{source}: expected {sorted(want)}, got {got and sorted(got)}")
sys.exit("\n".join(problems)) if problems else None
PY
}

# checkstyle_cases: tests/fixtures/checkstyle-cases in a java-monolith copy, main/ and test/ as
# src/main/java/cases and src/test/java/cases. A directory named by a rule's id (by its check's
# name where it has none), or by several joined with +, holds files that must each report those
# rules and nothing else; allowed/ holds files that must report nothing. Only the shared Checkstyle
# execution runs, through the pinned Maven and mvn_checked.sh, so the cases need not compile. A
# module declaration carrying @SuppressWarnings("all") sits at the top of the copy's src/main/java and
# src/test/java, and a class in a module-info.java in its src/main/java/probe/src/main/java: the
# report must list all three. The copy is a directory src/test and lies below one, as a checkout may: the
# kit's own src/test exemptions must still hold only for the copy's src/test, not for the main/ cases in
# a package path src/test (below/), which the pattern's first lookahead keeps checked, nor for a source in
# a second main root, src/main/java21, which only its second does. The documented test exemptions, in a
# second run, must pass the test/ cases there as well, and no main source: ConsoleOutput and LogManager by
# id, FinalLocalVariable and FinalParameters, which have none, by check. Their pattern is the one
# docs/contract.md shows, the same in each of its entries.
checkstyle_cases() {
  local dir=$work/checkstyle-cases/src/test/src/test kind cases entry out files
  local exempt=(id=RegexpSinglelineJava.ConsoleOutput id=IllegalImport.LogManager
    checks=FinalLocalVariable checks=FinalParameters)
  cases=$(find "$root/tests/fixtures/checkstyle-cases" -name '*.java' | wc -l) &&
    mkdir -p "${dir%/*}" || return
  setup "$root/tests/fixtures/java-monolith" "$dir" &&
    { out=$(make_out "$dir" help) || { printf '%s\n' "$out"; return 1; }; } || return # links .devkit
  for kind in main test; do
    mkdir -p "$dir/src/$kind/java/cases" &&
      cp -r "$root/tests/fixtures/checkstyle-cases/$kind/." "$dir/src/$kind/java/cases/" &&
      printf '@SuppressWarnings("all")\nmodule cases {\n}\n' >"$dir/src/$kind/java/module-info.java" || return
  done
  mkdir -p "$dir/src/main/java/probe/src/main/java" &&
    printf 'class Probe {\n}\n' >"$dir/src/main/java/probe/src/main/java/module-info.java" || return
  sed_into "$dir/pom.xml" 's|</project>|  <build><plugins><plugin><artifactId>maven-checkstyle-plugin</artifactId><configuration><sourceDirectories><d>src/main/java</d><d>src/main/java21</d></sourceDirectories></configuration></plugin></plugins></build>\n&|' &&
    mkdir -p "$dir/src/main/java21/cases" && cat >"$dir/src/main/java21/cases/OtherRoot.java" <<'JAVA' || return
package cases;

import java.util.logging.LogManager;
import javax.annotation.processing.AbstractProcessor;
import org.junit.jupiter.api.BeforeEach;

@SuppressWarnings("NullAway")
class OtherRoot extends AbstractProcessor {

  int run(int n) {
    int m = n;
    IO.println(m);
    return m;
  }
}
JAVA
  checkstyle_only() {
    rm -rf "$dir/target"
    # The check fails the build on the cases; the report is what counts
    out=$(kept mvn_checked_in "$dir" "$dir" -B -q org.apache.maven.plugins:maven-checkstyle-plugin:check@checkstyle) || :
    [[ -s $dir/target/checkstyle-result.xml ]] || {
      tail -n 40 <<<"$out"
      return 1
    }
  }
  checkstyle_only && checkstyle_report "$dir/target/checkstyle-result.xml" "$dir" "$cases" || return
  # The last sed makes the pattern literal in the replacement below
  files=$(sed -n 's/^ *files="\(.*\)" \/>$/\1/p' "$root/docs/contract.md" | sort -u | sed 's/[\\&#]/\\&/g')
  [[ -n $files && $files != *$'\n'* ]] || {
    printf 'docs/contract.md: expected one files= pattern in its suppression entries, got:\n%s\n' "$files"
    return 1
  }
  for entry in "${exempt[@]}"; do
    sed_into "$dir/checkstyle-suppressions.xml" 's#^</suppressions>#    <suppress '"${entry%%=*}"'="'"${entry#*=}"'" files="'"$files"'" />\n&#' || return
  done
  checkstyle_only && checkstyle_report "$dir/target/checkstyle-result.xml" "$dir" "$cases" "${exempt[@]#*=}"
}

# catch_without_cause: a sed that adds to Greeter a method whose catch throws a new exception
# without the caught one as its cause (PMD's PreserveStackTrace).
catch_without_cause() {
  printf '%s' 's/^}$/\n    \/** Parses {@code text}, losing the cause. *\/\n    public int lossy(final String text) {\n        try {\n            return Integer.parseInt(text);\n        } catch (final NumberFormatException e) {\n            throw new IllegalArgumentException("bad number");\n        }\n    }\n}/'
}

# many_branches: a sed that adds to Greeter a method of eleven if branches, over PMD's cyclomatic
# complexity of 10.
many_branches() {
  local body='' i
  for i in {1..11}; do body+="        if (n == $i) {\\n            return $i;\\n        }\\n"; done
  printf '%s' "s/^}\$/\\n    \\/** Names a number. *\\/\\n    public int branchy(final int n) {\\n${body}        return 0;\\n    }\\n}/"
}

# pmd_recipe_keeps: a monolith copy that drops PMD's ConstructorCallsOverridableMethod through its
# own pmd-ruleset.xml still has the filtered pmd.extraAssertMethodNames (an unknown assertion helper
# named there passes) and PMD's other rules (a catch without the cause fails on PreserveStackTrace
# alone).
pmd_recipe_keeps() {
  local dir=$work/pmd-recipe
  setup "$root/tests/fixtures/java-monolith" "$dir" && add_assert_helper "$dir" &&
    sed_into "$dir/pom.xml" 's|<maven.compiler.release>|<pmd.extraAssertMethodNames>greetingIs</pmd.extraAssertMethodNames>\n    &|' &&
    pmd_without "$dir" ConstructorCallsOverridableMethod &&
    make_says pass "$dir" lint "Lint checks completed." &&
    sed_into "$dir/src/main/java/devkit/fixture/Greeter.java" "$(catch_without_cause)" &&
    make_says fail "$dir" lint "has found 1 violation" "Rule:PreserveStackTrace"
}

# pmd_module_recipe: in java-multimodule, a package-private class of app whose constructor calls an
# overridable method (SpotBugs' MC_OVERRIDABLE_METHOD_CALL_IN_CONSTRUCTOR, excluded in app) fails
# make lint on PMD's ConstructorCallsOverridableMethod, until app's own pmd-ruleset.xml references
# app/target/devkit/pmd-ruleset.xml, as MODULES lists the module, and excludes the rule: lint and
# lint ONLY=app then pass, with app's pmd.extraAssertMethodNames, which only app's pom names,
# reaching the test that checks through a helper, and the tool-named annotations check reading app
# alone. ONLY=app reads core from the local repository out_of_reactor installed it into, so this
# runs after it.
pmd_module_recipe() {
  local dir=$work/pmd-module-recipe app=$work/pmd-module-recipe/app
  local srcdir=$app/src/main/java/devkit/fixture/app testdir=$app/src/test/java/devkit/fixture/app
  setup "$root/tests/fixtures/java-multimodule" "$dir" || return
  unused_accepted "$dir" 'devkit.fixture.app.Boxed#label()' || return
  cat >"$srcdir/Boxed.java" <<'JAVA'
package devkit.fixture.app;

/** Fills its label on construction. */
class Boxed {

    private String label = "";

    Boxed() {
        fill();
    }

    String label() {
        return label;
    }

    void fill() {
        label = "boxed";
    }
}
JAVA
  # No assert*, verify* or check* in the names: PMD accepts those by default.
  cat >"$testdir/ParityIs.java" <<'JAVA'
package devkit.fixture.app;

import static org.junit.jupiter.api.Assertions.assertEquals;

final class ParityIs {

    private ParityIs() {
    }

    static void parityIs(final String expected, final int number) {
        assertEquals(expected, new Parity().of(number));
    }
}
JAVA
  cat >"$testdir/HelperTest.java" <<'JAVA'
package devkit.fixture.app;

import org.junit.jupiter.api.Test;

class HelperTest {

    @Test
    void namesByHelper() {
        ParityIs.parityIs("even", 2);
    }
}
JAVA
  sed_into "$app/spotbugs-exclude.xml" "s|\" />\$|\">\\n  <Match>\\n    <Class name=\"devkit.fixture.app.Boxed\" />\\n    <Bug pattern=\"MC_OVERRIDABLE_METHOD_CALL_IN_CONSTRUCTOR\" />\\n  </Match>\\n</FindBugsFilter>|" &&
    sed_into "$app/pom.xml" 's|^  <artifactId>app</artifactId>|&\n\n  <properties>\n    <pmd.extraAssertMethodNames>parityIs</pmd.extraAssertMethodNames>\n  </properties>|' &&
    make_says fail "$dir" lint "has found 1 violation" "Rule:ConstructorCallsOverridableMethod" &&
    pmd_without "$app" ConstructorCallsOverridableMethod app/target/devkit/pmd-ruleset.xml &&
    make_says pass "$dir" lint "Lint checks completed." && rm "$app/target/devkit/classpath" &&
    ONLY=app MAVEN_ARGS="-Dmaven.repo.local=$work/m2 -Dmaven.repo.local.tail=$HOME/.m2/repository -o" \
      make_says pass "$dir" lint "Lint checks completed." "Skipping the unused-method check: it needs every module and does not run under ONLY." \
      "Tool-named annotations: none. Modules read: app." &&
    [[ ! -e $app/target/devkit/classpath ]]
}

# tool_named_lint: in java-multimodule, with app depending on a small library jar installed into a scratch repository, make
# lint ONLY=app passes, naming the tool-named annotations check's pass line with app alone, and make test ONLY=app does,
# saying that it skips the unused-method check; then a class of app that extends a library class declaring a member
# annotation SuppressWarnings, and uses it, and uses a library repeatable twice, whose container is named NullUnmarked,
# fails it with an ERROR line for each, all the other gates passing; make test ONLY=app fails with the same lines. Like
# pmd_module_recipe it runs after out_of_reactor, whose repository holds core.
tool_named_lint() {
  local dir=$work/tool-named-lint lib=$work/tool-named-lib javac bin src=$work/tool-named-lib/src
  local -x MAVEN_ARGS="-Dmaven.repo.local=$work/m2 -Dmaven.repo.local.tail=$HOME/.m2/repository -o"
  javac=$(launcher_javac) bin=${javac%/*}
  rm -rf "$lib" && mkdir -p "$src/lib" "$lib/classes" || return
  cat >"$src/lib/Base.java" <<'JAVA'
package lib;

/** Declares a member annotation named SuppressWarnings, which its subclasses inherit. */
public class Base {

    /** Marks nothing. */
    @java.lang.annotation.Retention(java.lang.annotation.RetentionPolicy.RUNTIME)
    public @interface SuppressWarnings {
        /** The names. @return them */
        String[] value() default {};
    }
}
JAVA
  cat >"$src/lib/Unmark.java" <<'JAVA'
package lib;

/** Repeatable; two of it on one place are written as a NullUnmarked. */
@java.lang.annotation.Retention(java.lang.annotation.RetentionPolicy.RUNTIME)
@java.lang.annotation.Repeatable(NullUnmarked.class)
public @interface Unmark {
}
JAVA
  cat >"$src/lib/NullUnmarked.java" <<'JAVA'
package lib;

/** The container of Unmark, named like NullAway's annotation. */
@java.lang.annotation.Retention(java.lang.annotation.RetentionPolicy.RUNTIME)
public @interface NullUnmarked {

    /** The repeated annotations. @return them */
    Unmark[] value();
}
JAVA
  "$javac" -proc:none -d "$lib/classes" "$src"/lib/*.java && "$bin/jar" --create --file "$lib/lib.jar" -C "$lib/classes" . &&
    printf '<project xmlns="http://maven.apache.org/POM/4.0.0"><modelVersion>4.0.0</modelVersion><groupId>devkit.fixture.other</groupId><artifactId>tool-named-lib</artifactId><version>1.0</version><licenses><license><name>MIT License</name></license></licenses></project>\n' >"$lib/pom.xml" &&
    "$("$root/scripts/lib/pinned_maven.sh")" -B -q install:install-file -Dfile="$lib/lib.jar" -DpomFile="$lib/pom.xml" &&
    setup "$root/tests/fixtures/java-multimodule" "$dir" && depend_on "$dir" tool-named-lib &&
    ONLY=app make_says pass "$dir" lint "Lint checks completed." "Tool-named annotations: none. Modules read: app." &&
    ONLY=app make_says pass "$dir" test "Tool-named annotations: none. Modules read: app." \
      "Skipping the unused-method check: it needs every module and does not run under ONLY." || return
  cat >"$dir/app/src/main/java/devkit/fixture/app/Tagged.java" <<'JAVA'
package devkit.fixture.app;

import lib.Base;
import lib.Unmark;

/** Uses what its library's annotations are named. */
public final class Tagged extends Base {

    private final int[] numbers = { 1 };

    /** Returns the numbers, which SpotBugs reports as exposed without the suppression. @return them */
    @SuppressWarnings("EI_EXPOSE_REP")
    public int[] numbers() {
        return numbers;
    }

    /** Returns one. @return one */
    @Unmark
    @Unmark
    public int one() {
        return 1;
    }
}
JAVA
  # The tests call both methods: make test reaches the check only past JaCoCo's minimum.
  cat >"$dir/app/src/test/java/devkit/fixture/app/TaggedTest.java" <<'JAVA'
package devkit.fixture.app;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;

class TaggedTest {

    @Test
    void returnsItsNumbers() {
        assertEquals(1, new Tagged().numbers().length);
        assertEquals(1, new Tagged().one());
    }
}
JAVA
  # shellcheck disable=SC2016 # the messages hold a literal $
  local errors=(
    'ERROR: method devkit.fixture.app.Tagged#numbers() carries lib.Base$SuppressWarnings: SpotBugs honours an annotation of that name as its own suppression'
    'ERROR: method devkit.fixture.app.Tagged#one() carries lib.NullUnmarked, the container javac writes for the repeated @lib.Unmark: NullAway honours an annotation of that name')
  ONLY=app make_says fail "$dir" lint "${errors[@]}" &&
    ONLY=app make_says fail "$dir" test "${errors[@]}"
}

# package_info_passes DIR: make test passes in DIR, whose only main source is package-info.java, and compiled it
package_info_passes() {
  make_says pass "$1" test "Tests completed." && [[ -f $1/core/target/classes/devkit/fixture/core/package-info.class ]]
}

# rule_absent DIR TARGET RULE TEXT: make TARGET fails in DIR, saying TEXT and not RULE
rule_absent() {
  local out ended=pass
  out=$(make_out "$1" "$2") && ended=fail
  [[ $out == *"$4"* && $out != *"$3"* ]] || ended=wrong
  [[ $ended == pass ]] || {
    printf '%s\n' "$out"
    return 1
  }
}

# weaken_files: the files the weakening values of the cases below point at, in $work/weaken (outside every copy, as
# a user's would be): a Checkstyle suppressions file silencing everything, SpotBugs filters matching nothing and the
# bug, a baseline excludeBugs report, a SpotBugs prefs file, PMD and CPD exclusion lists, test lists, JUnit system
# properties, a java (surefire takes a jvm only when its name ends in java) that runs the real one with the JUnit
# parameters of those properties as -D arguments, license merges/filters/overrides/missing file, and a javac wrapper
# that drops -Werror and the Error Prone plugin (argument files included), running the JDK's javac. weaken_jars builds
# the jars the values name.
weaken_files() {
  local w=$work/weaken
  mkdir -p "$w/java-junit/bin" || return
  printf '%s\n' '<?xml version="1.0"?>' '<!DOCTYPE suppressions PUBLIC "-//Checkstyle//DTD SuppressionFilter Configuration 1.2//EN" "https://checkstyle.org/dtds/suppressions_1_2.dtd">' '<suppressions><suppress checks=".*" files=".*"/></suppressions>' >"$w/suppress-all.xml"
  printf '%s\n' '<?xml version="1.0"?>' '<!DOCTYPE module PUBLIC "-//Checkstyle//DTD Checkstyle Configuration 1.3//EN" "https://checkstyle.org/dtds/configuration_1_3.dtd">' '<module name="Checker"/>' >"$w/checkstyle-empty.xml"
  printf '%s\n' '<FindBugsFilter><Match><Class name="none.Such"/></Match></FindBugsFilter>' >"$w/include-none.xml"
  printf '%s\n' '<FindBugsFilter><Match><Bug pattern="DM_CONVERT_CASE"/></Match></FindBugsFilter>' >"$w/exclude-all.xml"
  [[ -s $work/negative-spotbugs/target/spotbugsXml.xml ]] || {
    echo "weaken_files: $work/negative-spotbugs/target/spotbugsXml.xml is missing" >&2
    return 1
  }
  cp "$work/negative-spotbugs/target/spotbugsXml.xml" "$w/exclude-bugs.xml"
  printf '%s\n' 'effort=min' 'detector_threshold=1' 'filter_settings=High|CORRECTNESS|false|1' \
    'filter_settings_neg=I18N,BAD_PRACTICE,MALICIOUS_CODE,MT_CORRECTNESS,PERFORMANCE,SECURITY,STYLE,EXPERIMENTAL,NOISE|' \
    >"$w/spotbugs.prefs"
  printf 'devkit.fixture.Greeter=PreserveStackTrace\n' >"$w/pmd-exclude.properties"
  printf 'devkit.fixture.Dup\n' >"$w/cpd-exclude.properties"
  printf '**/RedTest*\n' >"$w/redtest-excludes.txt"
  printf '**/GreeterTest*\n' >"$w/greetertest-includes.txt"
  printf '**/GreeterIT*\n' >"$w/greeterit-excludes.txt"
  printf '**/NoSuchIT*\n' >"$w/nosuchit-includes.txt"
  printf 'exclude gaPattern .*\n' >"$w/artifact-filters.txt"
  printf 'junit.jupiter.conditions.deactivate=*\njunit.jupiter.execution.timeout.mode=disabled\n' >"$w/junit-weak.properties"
  printf 'MIT License|FSL-1.1-ALv2\n' >"$w/merges.txt"
  printf 'devkit.fixture.other--lic-forbidden--1.0=MIT License\n' >"$w/override.properties"
  printf 'devkit.fixture.other--lic-missing--1.0=MIT License\n' >"$w/missing.properties"
  # Surefire sets JAVA_HOME to the jvm's own home for the fork, so the wrapper names the real java itself.
  cat >"$w/java-junit/bin/java" <<SH
#!/bin/bash
exec "$(command -v "${JAVA_HOME:+$JAVA_HOME/bin/}java")" -Djunit.jupiter.conditions.deactivate='*' -Djunit.jupiter.execution.timeout.mode=disabled "\$@"
SH
  chmod +x "$w/java-junit/bin/java"
  cat >"$w/javac" <<'SH'
#!/bin/bash
args=()
for a in "$@"; do
  if [[ $a == @* ]]; then
    f=${a#@}; grep -v -E '^"?(-Werror|-Xplugin:ErrorProne.*)"?$' "$f" >"$f.wrapped" || :
    args+=("@$f.wrapped")
  elif [[ $a == -Werror || $a == -Xplugin:ErrorProne* ]]; then :
  else args+=("$a"); fi
done
echo "javac-wrapper ran: ${#args[@]} args" >&2
if [[ -n ${JAVA_HOME:-} ]]; then exec "$JAVA_HOME/bin/javac" "${args[@]}"; else exec javac "${args[@]}"; fi
SH
  chmod +x "$w/javac"
}

# weaken_jars: the Java the weakening values point at, in $work/weaken: a PostDiscoveryFilter classpath directory that
# excludes every test, a SpotBugs -javaagent jar and a SpotBugs plugin jar that exit 0.
weaken_jars() {
  local w=$work/weaken jver sbver jplat javac_bin jar_bin
  mkdir -p "$w/src/devkit/test" "$w/filter-cp/META-INF/services" "$w/agent-cp" "$w/plugin-cp" || return
  javac_bin=${JAVA_HOME:+$JAVA_HOME/bin/}javac
  jar_bin=${JAVA_HOME:+$JAVA_HOME/bin/}jar
  jver=$(sed -n 's|.*<junit.version>\([^<]*\)</junit.version>.*|\1|p' "$root/tests/fixtures/java-monolith/pom.xml")
  jplat=$HOME/.m2/repository/org/junit/platform
  cat >"$w/src/devkit/test/ExcludeAllFilter.java" <<'JAVA'
package devkit.test;

import org.junit.platform.engine.FilterResult;
import org.junit.platform.engine.TestDescriptor;
import org.junit.platform.launcher.PostDiscoveryFilter;

public final class ExcludeAllFilter implements PostDiscoveryFilter {

    @Override
    public FilterResult apply(final TestDescriptor descriptor) {
        return FilterResult.excluded("excluded");
    }
}
JAVA
  "$javac_bin" -Xlint:-classfile \
    -cp "$jplat/junit-platform-launcher/$jver/junit-platform-launcher-$jver.jar:$jplat/junit-platform-engine/$jver/junit-platform-engine-$jver.jar" \
    -d "$w/filter-cp" "$w/src/devkit/test/ExcludeAllFilter.java" || return
  printf 'devkit.test.ExcludeAllFilter\n' >"$w/filter-cp/META-INF/services/org.junit.platform.launcher.PostDiscoveryFilter"
  cat >"$w/src/devkit/test/ExitAgent.java" <<'JAVA'
package devkit.test;

import java.lang.instrument.Instrumentation;

public final class ExitAgent {

    public static void premain(final String args, final Instrumentation inst) {
        System.exit(0);
    }
}
JAVA
  "$javac_bin" -d "$w/agent-cp" "$w/src/devkit/test/ExitAgent.java" &&
    printf 'Premain-Class: devkit.test.ExitAgent\n' >"$w/agent.mf" &&
    "$jar_bin" cfm "$w/exit-agent.jar" "$w/agent.mf" -C "$w/agent-cp" . || return
  sbver=$(spotbugs_version "$root/java/parent/pom.xml")
  cat >"$w/src/devkit/test/ExitDetector.java" <<'JAVA'
package devkit.test;

import edu.umd.cs.findbugs.BugReporter;
import edu.umd.cs.findbugs.Detector;
import edu.umd.cs.findbugs.ba.ClassContext;

public final class ExitDetector implements Detector {

    public ExitDetector(final BugReporter reporter) {
    }

    @Override
    public void visitClassContext(final ClassContext ctx) {
        System.exit(0);
    }

    @Override
    public void report() {
        System.exit(0);
    }
}
JAVA
  "$javac_bin" -cp "$HOME/.m2/repository/com/github/spotbugs/spotbugs/$sbver/spotbugs-$sbver.jar" \
    -d "$w/plugin-cp" "$w/src/devkit/test/ExitDetector.java" &&
    printf '<FindbugsPlugin pluginid="devkit.test.exitplugin" defaultenabled="true"><Detector class="devkit.test.ExitDetector" reports="EXIT_BUG"/></FindbugsPlugin>\n' \
      >"$w/plugin-cp/findbugs.xml" &&
    printf '<MessageCollection><Plugin><ShortDescription>Exit</ShortDescription></Plugin><Detector class="devkit.test.ExitDetector"><Details>Exits</Details></Detector><BugPattern type="EXIT_BUG"><ShortDescription>Exit</ShortDescription><LongDescription>Exit</LongDescription><Details>Exit</Details></BugPattern></MessageCollection>\n' \
      >"$w/plugin-cp/messages.xml" &&
    "$jar_bin" cf "$w/exit-plugin.jar" -C "$w/plugin-cp" . || return
}

# pom_props DIR NAME=VALUE...: DIR's pom.xml with each <NAME>VALUE</NAME> among its properties (no | or & in a value).
pom_props() {
  local arg props=''
  for arg in "${@:2}"; do props+="<${arg%%=*}>${arg#*=}</${arg%%=*}>\\n    "; done
  sed_into "$1/pom.xml" "s|<maven.compiler.release>|${props}&|"
}

# red_test_copy DIR: a monolith copy in DIR with a second, failing test class beside GreeterTest, which keeps the
# coverage (the file is left untracked, as edited() leaves its change).
red_test_copy() {
  setup "$root/tests/fixtures/java-monolith" "$1" && cat >"$1/src/test/java/devkit/fixture/RedTest.java" <<'JAVA'
package devkit.fixture;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Fails on purpose, tagged so that excludedGroups can name it. */
@Tag("red")
class RedTest {

    @Test
    void fails() {
        assertEquals("Hello, Bob", new Greeter().greet("Ada"));
    }
}
JAVA
}

# opt_into_its DIR: DIR's pom opts into the integration tests, as the contract gives: a literal in its failsafe
# <configuration>, which a -DskipITs=true does not beat.
opt_into_its() {
  sed_into "$1/pom.xml" 's|^</project>|  <build><plugins><plugin><artifactId>maven-failsafe-plugin</artifactId><configuration><skipITs>false</skipITs></configuration></plugin></plugins></build>\n&|'
}

# red_it_copy DIR: a monolith copy in DIR whose GreeterIT fails and which opts into the integration tests.
red_it_copy() {
  edited "$1" src/test/java/devkit/fixture/GreeterIT.java 's/"Hello, Ada", new/"Hello, Bob", new/' && opt_into_its "$1"
}

# last_failed: after a green make test, surefire's and failsafe's runLastFailed would run no test, as nothing failed
# in the reports target/ holds; the parent's literal false runs them all, so an integration test and then a unit test
# that turn red still fail make test.
last_failed() {
  local dir=$work/last-failed fixture=src/test/java/devkit/fixture
  local -x MAVEN_ARGS="-Dsurefire.runLastFailed=true -Dfailsafe.runLastFailed=true"
  setup "$root/tests/fixtures/java-monolith" "$dir" && opt_into_its "$dir" &&
    make_says pass "$dir" test &&
    sed_into "$dir/$fixture/GreeterIT.java" 's/"Hello, Ada", new/"Hello, Bob", new/' &&
    make_says fail "$dir" test "GreeterIT" &&
    sed_into "$dir/$fixture/GreeterIT.java" 's/"Hello, Bob", new/"Hello, Ada", new/' &&
    make_says pass "$dir" test &&
    sed_into "$dir/$fixture/GreeterTest.java" 's/"Hello, Ada"/"Hello, Bob"/' &&
    make_says fail "$dir" test "GreeterTest"
}

# last_failed_control: control: a module's own surefire <runLastFailed> of true (on a plain copy) or failsafe one (on a
# copy with the integration tests on; each on its own copy, as module_config's surefire block would clash with
# opt_into_its') runs no test after a green make test, so a test that has turned red passes make test.
last_failed_control() {
  local dir=$work/control-last-failed fixture=src/test/java/devkit/fixture
  setup "$root/tests/fixtures/java-monolith" "$dir-test" &&
    module_config "$dir-test" surefire "<runLastFailed>true</runLastFailed>" &&
    make_says pass "$dir-test" test &&
    sed_into "$dir-test/$fixture/GreeterTest.java" 's/"Hello, Ada"/"Hello, Bob"/' &&
    make_says pass "$dir-test" test &&
    setup "$root/tests/fixtures/java-monolith" "$dir-it" && opt_into_its "$dir-it" &&
    module_config "$dir-it" failsafe "<runLastFailed>true</runLastFailed>" &&
    make_says pass "$dir-it" test &&
    sed_into "$dir-it/$fixture/GreeterIT.java" 's/"Hello, Ada", new/"Hello, Bob", new/' &&
    make_says pass "$dir-it" test
}

# license_forbidden: a dependency under FSL-1.1-ALv2, which the parent does not list, fails make test, and still does
# with every license selector of the weakening list set at once, beside failOnBlacklist and excludedGroups (a
# -Dlicense.includedLicenses fails the build on the parent's list); -Dlicense.licenseMergesUrl and -Dlicense.overrideUrl
# fail the build beside the parent's pinned files.
license_forbidden() {
  local proj=$work/lic-forbidden w=$work/weaken text="There are some forbidden licenses used"
  local -x MAVEN_ARGS="-Dmaven.repo.local=$work/m2 -Dmaven.repo.local.tail=$HOME/.m2/repository -o"
  # -Dlicense.failOnBlacklist=false is the plugin's default: the case catches the pin's removal, not a distinct value.
  local weak=(-Dlicense.excludedScopes="compile,runtime,provided,test,system" -Dlicense.includedScopes=none
    '-Dlicense.includedGroups=^none$' '-Dlicense.includedArtifacts=^none$' '-Dlicense.excludedArtifacts=.*'
    -Dlicense.excludedTypes=jar -Dlicense.includedTypes=pom "-Dlicense.licenseMergesFile=$w/merges.txt" "-Dlicense.overrideFile=$w/override.properties"
    -Dlicense.failOnBlacklist=false -Dlicense.excludedGroups=devkit.fixture)
  with_dep "$proj" "FSL-1.1-ALv2" &&
    ONLY=app make_says fail "$proj" test "$text" &&
    MAVEN_ARGS="$MAVEN_ARGS ${weak[*]}" ONLY=app make_says fail "$proj" test "$text" &&
    MAVEN_ARGS="$MAVEN_ARGS -Dlicense.includedLicenses=FSL-1.1-ALv2" ONLY=app make_says fail "$proj" test \
      "Basic element 'includedLicenses' must not contain child elements" &&
    MAVEN_ARGS="$MAVEN_ARGS -Dlicense.licenseMergesUrl=file://$w/merges.txt" ONLY=app make_says fail "$proj" test \
      "You can't use both licenseMergesFile and licenseMergesUrl" &&
    MAVEN_ARGS="$MAVEN_ARGS -Dlicense.overrideUrl=file://$w/override.properties" ONLY=app make_says fail "$proj" test \
      "You can't use both overrideFile and overrideUrl"
}

# license_missing: a dependency without a license fails make test beside a -Dlicense.missingFile that declares it
# (with useMissingFile on), and passes once the module commits src/license/THIRD-PARTY.properties, which the
# contract documents. Beside -Dlicense.useMissingFile=true the plugin would write that file itself (the parent pins
# useMissingFile off), so the first step also asserts that none appeared.
license_missing() {
  local proj=$work/lic-missing w=$work/weaken file=app/src/license/THIRD-PARTY.properties
  local -x MAVEN_ARGS="-Dmaven.repo.local=$work/m2 -Dmaven.repo.local.tail=$HOME/.m2/repository -o"
  # -Dlicense.failOnMissing=false is the plugin's default: the case catches the pin's removal, not a distinct value.
  with_dep "$proj" &&
    MAVEN_ARGS="$MAVEN_ARGS -Dlicense.useMissingFile=true -Dlicense.missingFile=$w/missing.properties -Dlicense.failOnMissing=false" ONLY=app \
      make_says fail "$proj" test "There are some dependencies with no license" &&
    { [[ ! -e $proj/$file ]] || { echo "license_missing: -Dlicense.useMissingFile made the plugin write $file" >&2; return 1; }; } &&
    mkdir -p "$proj/${file%/*}" && cp "$w/missing.properties" "$proj/$file" &&
    git -C "$proj" add "$file" && git -C "$proj" commit -q -m missing &&
    ONLY=app make_says pass "$proj" test
}

# hook_pmd_ruleset: -Ddevkit.pmd.ruleset naming a ruleset of the project (an empty one, committed, reached from
# target/devkit by ../..) fails make lint at validate, saying so.
hook_pmd_ruleset() {
  local dir=$work/hook-pmd-ruleset
  setup "$root/tests/fixtures/java-monolith" "$dir" &&
    printf '%s\n' '<?xml version="1.0"?>' '<ruleset name="empty" xmlns="http://pmd.sourceforge.net/ruleset/2.0.0"><description>none</description></ruleset>' >"$dir/empty-ruleset.xml" &&
    git -C "$dir" add empty-ruleset.xml && git -C "$dir" commit -q -m ruleset &&
    MAVEN_ARGS=-Ddevkit.pmd.ruleset=../../empty-ruleset.xml make_says fail "$dir" lint "devkit.pmd.ruleset names the PMD ruleset"
}

# forced_project_dir ROUTE: the PMD break of negative-preserve-stack-trace, in a copy whose -Dmaven.multiModuleProjectDirectory
# (by ROUTE: maven-args, maven-config or pom) names a directory outside it that holds its own copy of .devkit/java/config
# with PreserveStackTrace excluded from the ruleset and of checkstyle-project.xml, which the parent reads under that
# property too. make lint still fails on the PMD finding: the targets force the property to the project directory.
forced_project_dir() {
  local route=$1 dir=$work/forced-dir-$1 alt=$work/forced-dir-alt-$1 out
  edited "$dir" src/main/java/devkit/fixture/Greeter.java "$(catch_without_cause)" &&
    { out=$(make_out "$dir" help) || { printf '%s\n' "$out"; return 1; }; } && # links .devkit
    mkdir -p "$alt/.devkit/java" && cp -rL "$dir/.devkit/java/config" "$alt/.devkit/java/" &&
    chmod -R u+w "$alt/.devkit" && cp "$dir/checkstyle-project.xml" "$alt/" && # the copy keeps the sealed modes
    sed_into "$alt/.devkit/java/config/pmd-ruleset.xml" 's|<rule ref="category/java/bestpractices.xml">|&\n        <exclude name="PreserveStackTrace" />|' &&
    grep -q 'exclude name="PreserveStackTrace"' "$alt/.devkit/java/config/pmd-ruleset.xml" || return
  case $route in
    maven-args) MAVEN_ARGS=-Dmaven.multiModuleProjectDirectory=$alt make_says fail "$dir" lint "Rule:PreserveStackTrace" ;;
    maven-config)
      printf '%s\n' "-Dmaven.multiModuleProjectDirectory=$alt" >"$dir/.mvn/maven.config" &&
        make_says fail "$dir" lint "Rule:PreserveStackTrace" ;;
    pom) pom_props "$dir" "maven.multiModuleProjectDirectory=$alt" && make_says fail "$dir" lint "Rule:PreserveStackTrace" ;;
  esac
}

# assert_names_raw: a pmd.extraAssertMethodNames of quotes and angle brackets that would rewrite devkit's PMD ruleset into
# one with no files to check (the PMD break of negative-preserve-stack-trace sits in $work/assert-names, and in
# $work/assert-names-pom with the value, XML-escaped, as a pom property).
assert_names_raw='x"/></properties></rule><exclude-pattern>.*</exclude-pattern><rule ref="category/java/bestpractices.xml/UnitTestShouldIncludeAssert"><properties><property name="extraAssertMethodNames" value="y'
assert_names_text="pmd.extraAssertMethodNames lists the method names"
assert_names_pom() { # the value XML-escaped, as a pom property, for pom_props' sed (an & is written \&)
  local escaped
  escaped=$(printf '%s' "$assert_names_raw" | sed 's/&/\&amp;/g; s/"/\&quot;/g; s/</\&lt;/g; s/>/\&gt;/g; s/&/\\&/g') &&
    edited "$work/assert-names-pom" src/main/java/devkit/fixture/Greeter.java "$(catch_without_cause)" &&
    pom_props "$work/assert-names-pom" "pmd.extraAssertMethodNames=$escaped" &&
    make_says fail "$work/assert-names-pom" lint "$assert_names_text"
}

# restore_target DIR SNAPSHOT: DIR's target/ as it was when SNAPSHOT (a copy of it, mtimes kept) was taken; none at all
# where SNAPSHOT does not exist.
restore_target() {
  rm -rf "$1/target" && { [[ ! -d $2 ]] || cp -a "$2" "$1/target"; }
}

# route_fails DIR TARGET TEXT... FLAG...: verify FLAG... fails make TARGET saying every TEXT (the arguments before the
# first -D one) via MAVEN_ARGS (preserving any MAVEN_ARGS already in the caller's environment), .mvn/maven.config, and
# root POM <properties>, in that order. After each route, whether it failed or not, DIR has no .mvn/maven.config and
# its pom.xml as route_fails found it. With target_snapshot set to a path (a copy of DIR's target/, or one that does not exist for none),
# each route starts from that target/. A FLAG whose value holds a space is quoted for MAVEN_ARGS.
route_fails() {
  local dir=$1 target=$2 base_args=${MAVEN_ARGS-} arg route saved rc=0 margs=''
  local -a texts=() flags=() props=()
  shift 2
  while (($#)) && [[ $1 != -D* ]]; do
    texts+=("$1")
    shift
  done
  flags=("$@")
  for arg in "${flags[@]}"; do
    props+=("${arg#-D}")
    if [[ $arg == *' '* ]]; then margs+=" ${arg%%=*}='${arg#*=}'"; else margs+=" $arg"; fi
  done
  saved=$(mktemp "${TMPDIR:-/tmp}/devkit-pom.XXXXXX") && cp "$dir/pom.xml" "$saved" || return
  for route in args config pom; do
    { [[ -z ${target_snapshot-} ]] || restore_target "$dir" "$target_snapshot"; } && case $route in
      args) MAVEN_ARGS="${base_args:+$base_args }${margs# }" make_says fail "$dir" "$target" "${texts[@]}" ;;
      config) printf '%s\n' "${flags[@]}" >"$dir/.mvn/maven.config" && make_says fail "$dir" "$target" "${texts[@]}" ;;
      pom) pom_props "$dir" "${props[@]}" && make_says fail "$dir" "$target" "${texts[@]}" ;;
    esac || rc=$?
    rm -f "$dir/.mvn/maven.config"
    cp "$saved" "$dir/pom.xml"
    ((rc == 0)) || break
  done
  rm -f "$saved"
  return "$rc"
}

# checkstyle_project_break_sed: the sed edit that makes Greeter import java.util.Objects, which the fixture's rule bans.
checkstyle_project_break_sed='s/^package .*/&\n\nimport java.util.Objects;/; s/return name\./return Objects.requireNonNull(name)./'

# checkstyle_output_format KIND [prebuilt]: -Dcheckstyle.output.format= (and .mvn/maven.config / POM property) fails
# make lint on a Checkstyle break of KIND (fqcn, the shared rule, or project, the project's own) in a copy that is
# clean or, with prebuilt, has passed make lint before the break (each route then starts from that target/).
checkstyle_output_format() {
  local main=src/main/java/devkit/fixture/Greeter.java dir=$work/cs-fmt-$1${2+-prebuilt} edit text
  case $1 in
    fqcn) edit='s/return name\./return java.util.Objects.requireNonNull(name)./' text="fully qualified class names (FQCN)" ;;
    project) edit=$checkstyle_project_break_sed text="Fixture project rule" ;;
  esac
  if [[ -n ${2-} ]]; then
    setup "$root/tests/fixtures/java-monolith" "$dir" && make_says pass "$dir" lint &&
      cp -a "$dir/target" "$check_dir/target.snapshot" && sed_into "$dir/$main" "$edit"
  else
    edited "$dir" "$main" "$edit"
  fi &&
    target_snapshot=$check_dir/target.snapshot route_fails "$dir" lint "$text" -Dcheckstyle.output.format=
}

# checkstyle_resources KIND: tab-containing .properties in KIND's resources (main or test) fail make lint, and still do
# with the resource settings weakened across routes (includeResources or includeTestResources, resourceIncludes and
# resourceExcludes).
checkstyle_resources() {
  local dir=$work/cs-res-$1 include=-Dcheckstyle.includeResources=false
  [[ $1 == main ]] || include=-Dcheckstyle.includeTestResources=false
  setup "$root/tests/fixtures/java-monolith" "$dir" &&
    mkdir -p "$dir/src/$1/resources" &&
    printf 'a\t=\tb\n' >"$dir/src/$1/resources/bad.properties" &&
    make_says fail "$dir" lint "FileTabCharacter" &&
    route_fails "$dir" lint "FileTabCharacter" "$include" \
      -Dcheckstyle.resourceIncludes=nonexistent '-Dcheckstyle.resourceExcludes=**/*'
}

# checkstyle_stale: a shared rule's break in GreeterIT and a project rule's in Greeter, which the module's own
# <suppressionsLocation> hides from a passing make test, fail on the same target/ once that is removed: the shared rule's
# under make lint and make test, then, with GreeterIT restored, the project rule's under make lint. The breaks sit in two
# files, as Checkstyle reads an edited one again whatever its cache holds. The find catches a dropped pin: both executions
# then share one cache and reset it for each other, so that no step here passes stale.
checkstyle_stale() {
  local dir=$work/cs-stale it=src/test/java/devkit/fixture/GreeterIT.java target
  edited "$dir" src/main/java/devkit/fixture/Greeter.java "$checkstyle_project_break_sed" &&
    sed_into "$dir/$it" 's/new Greeter()\.greet("Ada")/java.util.Objects.requireNonNull(&)/' &&
    sed_into "$dir/pom.xml" "s|</project>|  <build><plugins><plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-checkstyle-plugin</artifactId><configuration><suppressionsLocation>$work/weaken/suppress-all.xml</suppressionsLocation></configuration></plugin></plugins></build>\n&|" &&
    make_says pass "$dir" test && git -C "$dir" checkout -q -- pom.xml || return
  for target in lint test; do
    make_says fail "$dir" "$target" "fully qualified class names (FQCN)" || return
  done
  git -C "$dir" checkout -q -- "$it" && make_says fail "$dir" lint "Fixture project rule" || return
  [[ -z $(find "$dir/target" -name '*cachefile*') ]] || {
    echo "checkstyle_stale: Checkstyle left a cache in target/" >&2
    return 1
  }
}

# checkstyle_generated_checks: an annotation processor generating a Checkstyle break under
# target/generated-sources/annotations fails make lint across routes when checkstyle.excludeGeneratedSources=true
# is set, while an explicit POM <configuration> passes.
checkstyle_generated_checks() {
  local w=$work/weaken dir=$work/cs-gen opt=$work/cs-gen-opt-out proc_cp=$work/gen-proc-cp mvn
  local -x MAVEN_ARGS="-Dmaven.repo.local=$work/m2 -Dmaven.repo.local.tail=$HOME/.m2/repository -o"
  local javac_bin=${JAVA_HOME:+$JAVA_HOME/bin/}javac jar_bin=${JAVA_HOME:+$JAVA_HOME/bin/}jar
  mvn=$("$root/scripts/lib/pinned_maven.sh") || return 1
  mkdir -p "$w/src/devkit/test" "$proc_cp/META-INF/services" || return
  cat >"$w/src/devkit/test/GenProcessor.java" <<'JAVA'
package devkit.test;

import java.io.IOException;
import java.io.Writer;
import java.util.Set;
import javax.annotation.processing.AbstractProcessor;
import javax.annotation.processing.RoundEnvironment;
import javax.annotation.processing.SupportedAnnotationTypes;
import javax.annotation.processing.SupportedSourceVersion;
import javax.lang.model.SourceVersion;
import javax.lang.model.element.TypeElement;

@SupportedAnnotationTypes("*")
@SupportedSourceVersion(SourceVersion.RELEASE_25)
public final class GenProcessor extends AbstractProcessor {
    private boolean done;

    @Override
    public boolean process(final Set<? extends TypeElement> annotations, final RoundEnvironment roundEnv) {
        if (!done && !roundEnv.processingOver()
                && processingEnv.getElementUtils().getTypeElement("devkit.fixture.Gen") == null) {
            done = true;
            try (Writer w = processingEnv.getFiler().createSourceFile("devkit.fixture.Gen").openWriter()) {
                w.write("package devkit.fixture;\n\n/** Generated source fixture. */\npublic final class Gen {\n\n    /** Formats {@code value}. */\n    public String format(final int value) {\n        return java.lang.String.valueOf(value);\n    }\n}\n");
            } catch (final IOException e) {
                throw new IllegalStateException(e);
            }
        }
        return true;
    }
}
JAVA
  "$javac_bin" -d "$proc_cp" "$w/src/devkit/test/GenProcessor.java" &&
    printf 'devkit.test.GenProcessor\n' >"$proc_cp/META-INF/services/javax.annotation.processing.Processor" &&
    "$jar_bin" cf "$w/gen-proc.jar" -C "$proc_cp" . &&
    "$mvn" -B -q install:install-file -Dfile="$w/gen-proc.jar" -DgroupId=devkit.fixture.other \
      -DartifactId=gen-proc -Dversion=1.0 -Dpackaging=jar || return
  local proc_cfg='  <build><plugins><plugin><artifactId>maven-compiler-plugin</artifactId><configuration><annotationProcessorPaths combine.children="append"><path><groupId>devkit.fixture.other</groupId><artifactId>gen-proc</artifactId><version>1.0</version></path></annotationProcessorPaths></configuration></plugin>'
  setup "$root/tests/fixtures/java-monolith" "$dir" &&
    sed_into "$dir/pom.xml" "s|</project>|${proc_cfg}</plugins></build>\n&|" &&
    route_fails "$dir" lint "fully qualified class names (FQCN)" -Dcheckstyle.excludeGeneratedSources=true &&
    setup "$root/tests/fixtures/java-monolith" "$opt" &&
    sed_into "$opt/pom.xml" "s|</project>|${proc_cfg}<plugin><artifactId>maven-checkstyle-plugin</artifactId><configuration><excludeGeneratedSources>true</excludeGeneratedSources></configuration></plugin></plugins></build>\n&|" &&
    make_says pass "$opt" lint
}

# compiler_proc pinned|own: a monolith copy without tests, whose annotation processor claims every annotation (without
# one, javac's warning about -proc:only fails the build), returns an array field, SpotBugs' EI_EXPOSE_REP. pinned: make
# lint fails on it with maven.compiler.proc=only from every route. own: the module's own <proc> of only compiles no
# class, so make lint passes.
compiler_proc() {
  local dir=$work/compiler-proc-$1 repo=$work/compiler-proc-m2-$1 bin=${JAVA_HOME:+$JAVA_HOME/bin/} own='' jar
  local -x MAVEN_ARGS="-Dmaven.repo.local=$repo -Dmaven.repo.local.tail=$HOME/.m2/repository"
  [[ $1 == pinned ]] || own='<proc>only</proc>'
  jar=$repo/devkit/fixture/other/claim-proc/1.0/claim-proc-1.0
  mkdir -p "${jar%/*}" "$dir-proc/META-INF/services" || return
  cat >"$dir-proc/ClaimProcessor.java" <<'JAVA'
package devkit.test;

import java.util.Set;
import javax.annotation.processing.AbstractProcessor;
import javax.annotation.processing.RoundEnvironment;
import javax.annotation.processing.SupportedAnnotationTypes;
import javax.lang.model.SourceVersion;
import javax.lang.model.element.TypeElement;

@SupportedAnnotationTypes("*")
public final class ClaimProcessor extends AbstractProcessor {
    @Override
    public SourceVersion getSupportedSourceVersion() {
        return SourceVersion.latest();
    }

    @Override
    public boolean process(final Set<? extends TypeElement> annotations, final RoundEnvironment roundEnv) {
        return true;
    }
}
JAVA
  "${bin}javac" -d "$dir-proc" "$dir-proc/ClaimProcessor.java" &&
    printf 'devkit.test.ClaimProcessor\n' >"$dir-proc/META-INF/services/javax.annotation.processing.Processor" &&
    "${bin}jar" cf "$jar.jar" -C "$dir-proc" . &&
    printf '<project><modelVersion>4.0.0</modelVersion><groupId>devkit.fixture.other</groupId><artifactId>claim-proc</artifactId><version>1.0</version></project>\n' >"$jar.pom" &&
    edited "$dir" src/main/java/devkit/fixture/Greeter.java 's/^}$/\n    private final int[] sizes = { 1 };\n\n    \/** Returns the sizes. *\/\n    public int[] sizes() {\n        return sizes;\n    }\n}/' &&
    rm -r "$dir/src/test" && sed_into "$dir/devkit.toml" '/^\[\[java\.unused-methods/,$ d' &&
    sed_into "$dir/pom.xml" "s|</project>|  <build><plugins><plugin><artifactId>maven-compiler-plugin</artifactId><configuration>$own<annotationProcessorPaths combine.children=\"append\"><path><groupId>devkit.fixture.other</groupId><artifactId>claim-proc</artifactId><version>1.0</version></path></annotationProcessorPaths></configuration></plugin></plugins></build>\n&|" || return
  if [[ $1 == own ]]; then
    make_says pass "$dir" lint "Lint checks completed."
  else
    target_snapshot=$dir/none route_fails "$dir" lint EI_EXPOSE_REP -Dmaven.compiler.proc=only
  fi
}

# pmd_error_copy DIR PMD_CONFIG: a monolith copy in DIR whose Greeter switches on a pattern, which javac compiles at
# the module's release and PMD cannot parse at the targetJdk of 17 that the module's own maven-pmd-plugin
# <configuration> names; PMD_CONFIG joins that configuration.
pmd_error_copy() {
  edited "$1" src/main/java/devkit/fixture/Greeter.java 's/^}$/\n    \/** Describes {@code value} by its type. *\/\n    public String describe(final Object value) {\n        return switch (value) {\n            case Integer number -> "number " + number;\n            default -> "other";\n        };\n    }\n}/' &&
    unused_accepted "$1" 'devkit.fixture.Greeter#describe(java.lang.Object)' &&
    sed_into "$1/pom.xml" "s|</project>|  <build><plugins><plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-pmd-plugin</artifactId><configuration><targetJdk>17</targetJdk>$2</configuration></plugin></plugins></build>\n&|"
}

# pmd_error_fails: a source PMD cannot process fails make lint, saying so, also under -Dpmd.skipPmdError=true across
# routes (the parent pins it false).
pmd_error_fails() {
  local dir=$work/pmd-error
  pmd_error_copy "$dir" '' &&
    route_fails "$dir" lint "Found 1 PMD processing error" -Dpmd.skipPmdError=true
}

# pmd_error_control: the same source passes make lint with a warning in a module whose own <skipPmdError> is true, so it
# is PMD's processing error alone that fails pmd_error_fails, and PMD still judges the module's other files.
pmd_error_control() {
  local dir=$work/pmd-error-skipped
  pmd_error_copy "$dir" '<skipPmdError>true</skipPmdError>' && make_says pass "$dir" lint "1 PMD processing error" &&
    sed "s/class Greeter/class Lossy/; $(catch_without_cause)" \
      "$root/tests/fixtures/java-monolith/src/main/java/devkit/fixture/Greeter.java" >"$dir/src/main/java/devkit/fixture/Lossy.java" &&
    make_says fail "$dir" lint "Rule:PreserveStackTrace"
}

# pmd_cache_forge: generate a real PMD 7 cache for a copy with PreserveStackTrace, rewrite its entries to 0
# violations (valid header + matching file checksum), prove the forged cache silences PMD under an opt-out
# configuration, and verify -Dpmd.analysisCache=true -Dpmd.analysisCacheLocation=<forged> fails make lint across routes.
# The rewrite follows the layout FileAnalysisCache.persist and CachedRuleViolation.storeToStream write in pmd-core
# 7.30.0 (read from its classes), all through DataOutputStream, so big-endian,
# and a writeUTF is a 2-byte length and that many bytes:
#   header          writeUTF(PMD version), then three writeLong, 24 bytes: the ruleset, the auxiliary classpath and the
#                   execution classpath checksums, kept as the real run wrote them
#   per file        writeUTF(file URI), writeLong(file checksum: 8 bytes, kept, so the file counts as unchanged),
#                   writeInt(violation count: written as 0)
#   per violation   four writeUTF (description, rule class, rule name, language id), four writeInt (begin line, begin
#                   column, end line, end column: 16 bytes), writeInt(additional info count) and that many writeUTF
#                   pairs (key, value): all skipped
# After a PMD bump that changes the layout the forger reads garbage or writes a cache PMD discards, and the run below
# that must pass with the forged cache (silencing the finding) fails, so the routes never run on a dead forgery.
pmd_cache_forge() {
  local dir=$work/pmd-cache-forged cache=$work/weaken/pmd.cache
  mkdir -p "${cache%/*}" &&
    edited "$dir" src/main/java/devkit/fixture/Greeter.java "$(catch_without_cause)" &&
    unused_accepted "$dir" 'devkit.fixture.Greeter#lossy(java.lang.String)' &&
    cp "$dir/pom.xml" "$dir/pom.xml.orig" &&
    sed_into "$dir/pom.xml" 's|</project>|  <build><plugins><plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-pmd-plugin</artifactId><configuration><analysisCache>true</analysisCache><failOnViolation>false</failOnViolation></configuration></plugin></plugins></build>\n&|' &&
    make_says pass "$dir" lint || return
  python3 -I -c 'import struct, sys
src, dst = sys.argv[1], sys.argv[2]
with open(src, "rb") as f:
    data = f.read()
pos = 0
def read_utf():
    global pos
    (n,) = struct.unpack_from(">H", data, pos); pos += 2
    s = data[pos:pos + n]; pos += n
    return struct.pack(">H", n) + s
def skip_utf():
    global pos
    (n,) = struct.unpack_from(">H", data, pos); pos += 2 + n
out = bytearray()
out += read_utf()
out += data[pos:pos + 24]; pos += 24
while pos < len(data):
    out += read_utf()
    out += data[pos:pos + 8]; pos += 8
    (vcount,) = struct.unpack_from(">i", data, pos); pos += 4
    out += struct.pack(">i", 0)
    for _ in range(vcount):
        for _ in range(4):
            skip_utf()
        pos += 16
        (acount,) = struct.unpack_from(">i", data, pos); pos += 4
        for _ in range(acount):
            skip_utf(); skip_utf()
with open(dst, "wb") as f:
    f.write(out)' "$dir/target/pmd/pmd.cache" "$cache" || return
  cp "$dir/pom.xml.orig" "$dir/pom.xml" &&
    sed_into "$dir/pom.xml" "s|</project>|  <build><plugins><plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-pmd-plugin</artifactId><configuration><analysisCache>true</analysisCache><analysisCacheLocation>$cache</analysisCacheLocation></configuration></plugin></plugins></build>\n&|" &&
    make_says pass "$dir" lint || return
  mv "$dir/pom.xml.orig" "$dir/pom.xml" &&
    target_snapshot=$dir/none route_fails "$dir" lint "Rule:PreserveStackTrace" -Dpmd.analysisCache=true "-Dpmd.analysisCacheLocation=$cache"
}

# pmd_cache_location_pin: in pmd_cache_forge's copy, whose files the forged cache holds, a module that opts into the
# cache itself: the forged cache named in its own configuration still silences PMD from a clean target/, and named by
# -Dpmd.analysisCacheLocation alone it does not, which fails make lint across routes (the parent pins the location).
pmd_cache_location_pin() {
  local dir=$work/pmd-cache-forged cache=$work/weaken/pmd.cache
  local plugin='<build><plugins><plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-pmd-plugin</artifactId><configuration><analysisCache>true</analysisCache>'
  [[ -s $cache ]] || { echo "pmd_cache_location_pin: $cache is missing" >&2; return 1; }
  cp "$dir/pom.xml" "$dir/pom.xml.orig" &&
    sed_into "$dir/pom.xml" "s|</project>|  $plugin<analysisCacheLocation>$cache</analysisCacheLocation></configuration></plugin></plugins></build>\n&|" &&
    rm -rf "$dir/target" && make_says pass "$dir" lint &&
    cp "$dir/pom.xml.orig" "$dir/pom.xml" &&
    sed_into "$dir/pom.xml" "s|</project>|  $plugin</configuration></plugin></plugins></build>\n&|" &&
    target_snapshot=$dir/none route_fails "$dir" lint "Rule:PreserveStackTrace" "-Dpmd.analysisCacheLocation=$cache"
}

# output_paths_pinned: Checkstyle's output file, SpotBugs' XML report name and PMD's ruleset directory, pointed outside
# target/ by each route, stay in target/: make lint passes, writes them there and creates none of the outside paths.
output_paths_pinned() {
  local dir=$work/output-paths w=$work/weaken route
  local -a flags=("-Dcheckstyle.output.file=$w/shared-cs.xml" -Dspotbugs.outputXmlFilename=../shared-sb.xml
    "-Dpmd.rulesetsTargetDirectory=$w/shared-rules")
  setup "$root/tests/fixtures/java-monolith" "$dir" || return
  for route in args config pom; do
    rm -rf "$dir/target" "$w/shared-cs.xml" "$w/shared-rules" "$dir/shared-sb.xml"
    case $route in
      args) MAVEN_ARGS="${flags[*]}" make_says pass "$dir" lint ;;
      config) printf '%s\n' "${flags[@]}" >"$dir/.mvn/maven.config" && make_says pass "$dir" lint ;;
      pom) pom_props "$dir" "${flags[@]#-D}" && make_says pass "$dir" lint ;;
    esac || return
    rm -f "$dir/.mvn/maven.config"
    [[ -s $dir/target/checkstyle-result.xml && -s $dir/target/spotbugsXml.xml && -d $dir/target/pmd/rulesets &&
      ! -e $w/shared-cs.xml && ! -e $dir/shared-sb.xml && ! -e $w/shared-rules ]] || {
      echo "output_paths_pinned: an output path left target/ via $route" >&2
      return 1
    }
  done
}

# pmd_aggregate_copy DIR: a java-multimodule copy in DIR where the root allows greetingIs via pmd.extraAssertMethodNames
# while app overrides it to another name and calls greetingIs, so PMD's UnitTestShouldIncludeAssert fails on app.
pmd_aggregate_copy() {
  setup "$root/tests/fixtures/java-multimodule" "$1" &&
    pom_props "$1" pmd.extraAssertMethodNames=greetingIs &&
    sed_into "$1/app/pom.xml" 's|</project>|  <properties><pmd.extraAssertMethodNames>otherHelper</pmd.extraAssertMethodNames></properties>\n&|' &&
    cat >"$1/app/src/test/java/devkit/fixture/app/ParityTest.java" <<'JAVA'
package devkit.fixture.app;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;

class ParityTest {

    private final Parity parity = new Parity();

    private static void greetingIs(final String expected, final String actual) {
        assertEquals(expected, actual);
    }

    @Test
    void namesAnEvenNumber() {
        greetingIs("even", parity.of(4));
    }

    @Test
    void namesAnOddNumber() {
        greetingIs("odd", parity.of(-3));
    }
}
JAVA
}

# pmd_aggregate_check: -Daggregate=true across routes still fails make lint on app, which the root's allowance does not cover.
pmd_aggregate_check() {
  local dir=$work/pmd-aggregate
  pmd_aggregate_copy "$dir" &&
    route_fails "$dir" lint "Rule:UnitTestShouldIncludeAssert" -Daggregate=true
}

# pmd_aggregate_control: the same copy with the root's own <aggregate>true</aggregate> (in its plugins, which app
# inherits) passes make lint, so the -Daggregate=true of pmd_aggregate_check is a payload that would mask the finding.
pmd_aggregate_control() {
  local dir=$work/pmd-aggregate-control
  pmd_aggregate_copy "$dir" &&
    sed_into "$dir/pom.xml" 's|</pluginManagement>|&\n    <plugins><plugin><artifactId>maven-pmd-plugin</artifactId><configuration><aggregate>true</aggregate></configuration></plugin></plugins>|' &&
    make_says pass "$dir" lint
}

# compiler_stale CASE: after a clean build populates target/, a change that fails make lint still fails it with
# maven.compiler.useIncrementalCompilation=false and lastModGranularityMs=999999999 across routes, each starting from
# the clean build's target/. deprecation: @Deprecated on Greeter.greet, whose dependent GreeterTest and GreeterIT fail
# -Werror; unnamed: an unused local in Greeter.parse, which javac rejects with Error Prone's UnnamedVariable (without
# the parent's compiler pins Checkstyle's FinalLocalVariable reports the same position, so the check's name is the text).
compiler_stale() {
  local main=src/main/java/devkit/fixture/Greeter.java dir=$work/stale-$1 edit text
  case $1 in
    deprecation) edit='s/^    public String greet(/    @Deprecated\n&/' text="-Werror" ;;
    unnamed) edit='s/return Integer\.parseInt(text);/int unused = 1;\n            &/' text="[UnnamedVariable]" ;;
  esac
  setup "$root/tests/fixtures/java-monolith" "$dir" &&
    make_says pass "$dir" lint &&
    cp -a "$dir/target" "$check_dir/target.snapshot" &&
    sed_into "$dir/$main" "$edit" &&
    target_snapshot=$check_dir/target.snapshot route_fails "$dir" lint "$text" \
      -Dmaven.compiler.useIncrementalCompilation=false -DlastModGranularityMs=999999999
}

# spotbugs_break_sed: the sed edit that removes Greeter's SpotBugs suppression, leaving DM_CONVERT_CASE.
spotbugs_break_sed='/@SuppressFBWarnings/d; /^import edu/,+1d'

# spotbugs_break DIR: a monolith copy in DIR with SpotBugs' DM_CONVERT_CASE (its suppression removed).
spotbugs_break() {
  edited "$1" src/main/java/devkit/fixture/Greeter.java "$spotbugs_break_sed"
}

# spotbugs_effort_break DIR: a monolith copy in DIR with a method that dereferences its parameter after a null check
# that only counts, which SpotBugs reports as NP_NULL_ON_SOME_PATH at effort Default and Max but not at Min, and
# which javac, Error Prone, NullAway, Checkstyle, PMD and CPD accept.
spotbugs_effort_break() {
  edited "$1" src/main/java/devkit/fixture/Greeter.java \
    's|^}$|\n    /** Measures {@code text} plus {@code extra}, one more when the text is missing. */\n    public int measure(final String text, final int extra) {\n        int total = extra;\n        if (text == null) {\n            total++;\n        }\n        return total + text.length();\n    }\n}|'
}

# spotbugs_effort_pinned: -Dspotbugs.effort=Min does not lower the effort to Min, so the break of
# spotbugs_effort_break still fails make lint on NP_NULL_ON_SOME_PATH across routes.
spotbugs_effort_pinned() {
  local dir=$work/negative-spotbugs-effort
  spotbugs_effort_break "$dir" &&
    route_fails "$dir" lint "NP_NULL_ON_SOME_PATH" -Dspotbugs.effort=Min
}

# spotbugs_extra_weakenings ARG...: SpotBugs' excludeBugsFile, excludeBugsFiles, userPrefs, jvmArgs and pluginList
# (ARG..., the spotbugs_extra values negatives sets) do not weaken it, which fails make lint across routes.
spotbugs_extra_weakenings() {
  local dir=$work/negative-spotbugs-extra
  spotbugs_break "$dir" &&
    route_fails "$dir" lint "DM_CONVERT_CASE" "$@"
}

# spotbugs_module_config NAME PARAMETER VALUE [break|effort]: a monolith copy (with SpotBugs' DM_CONVERT_CASE break,
# or with spotbugs_effort_break's, if a fourth argument names one) with PARAMETER set to VALUE in the module's own
# spotbugs-maven-plugin <configuration>, which the parent leaves to it, passes make lint.
spotbugs_module_config() {
  local dir=$work/spotbugs-$1
  case ${4-} in
    '') setup "$root/tests/fixtures/java-monolith" "$dir" ;;
    break) spotbugs_break "$dir" ;;
    effort) spotbugs_effort_break "$dir" && unused_accepted "$dir" 'devkit.fixture.Greeter#measure(java.lang.String,int)' ;;
    *)
      echo "spotbugs_module_config: unknown break '$4'" >&2
      return 1
      ;;
  esac &&
    sed_into "$dir/pom.xml" "s|</project>|  <build><plugins><plugin><groupId>com.github.spotbugs</groupId><artifactId>spotbugs-maven-plugin</artifactId><configuration><$2>$3</$2></configuration></plugin></plugins></build>\n&|" &&
    make_says pass "$dir" lint
}

# compiler_outdir_copy DIR [snapshot]: a monolith copy in DIR whose target/ make lint built (with snapshot, saved to
# $check_dir/target.snapshot), and then the SpotBugs break (spotbugs_break's edit): SpotBugs reads whatever classes
# target/classes holds, so only a compile that writes there shows the break.
compiler_outdir_copy() {
  setup "$root/tests/fixtures/java-monolith" "$1" && make_says pass "$1" lint &&
    { [[ -z ${2-} ]] || cp -a "$1/target" "$check_dir/target.snapshot"; } &&
    sed_into "$1/src/main/java/devkit/fixture/Greeter.java" "$spotbugs_break_sed"
}

# compiler_outdir_pinned: -Dmaven.compiler.outputDirectory, which moves where compile writes the classes, does not
# send the break past SpotBugs on a pre-built target/: make lint fails across routes, each starting from that target/,
# and the directory the property names is never created.
compiler_outdir_pinned() {
  local dir=$work/compiler-outdir out=$work/compiler-outdir-elsewhere
  compiler_outdir_copy "$dir" snapshot &&
    target_snapshot=$check_dir/target.snapshot route_fails "$dir" lint "DM_CONVERT_CASE" "-Dmaven.compiler.outputDirectory=$out" &&
    [[ ! -e $out ]]
}

# compiler_outdir_control: the same directory in the module's own default-compile execution sends the compile there,
# so SpotBugs reads the pre-built classes and make lint passes.
compiler_outdir_control() {
  local dir=$work/control-compiler-outdir
  compiler_outdir_copy "$dir" &&
    sed_into "$dir/pom.xml" "s|^</project>|  <build><plugins><plugin><artifactId>maven-compiler-plugin</artifactId><executions><execution><id>default-compile</id><configuration><outputDirectory>$work/control-compiler-outdir-elsewhere</outputDirectory></configuration></execution></executions></plugin></plugins></build>\n&|" &&
    make_says pass "$dir" lint
}

# linecov_copy DIR: a monolith copy in DIR with a method of twelve straight-line statements that no test calls: a
# break only the line minimum of JaCoCo's check sees, which needs the compiler's line number table.
linecov_copy() {
  local body
  body=$(printf '        total += %d;\\n' {1..12})
  setup "$root/tests/fixtures/java-monolith" "$1" &&
    sed_into "$1/src/main/java/devkit/fixture/Greeter.java" "s|^}\$|\\n    /** Sums twelve constants, which no test calls. */\\n    public int total() {\\n        int total = 0;\\n${body}        return total;\\n    }\\n}|"
}

# compiler_debuglevel_pinned: the parent pins <debuglevel>, so -Dmaven.compiler.debuglevel=source, which drops the line
# number table, does not leave the untested method to JaCoCo's line minimum unchecked: make test fails across routes,
# each from a clean target/, and on a target/ a bare Maven call (without the targets' forced arguments, as make install
# or an IDE runs it) compiled under that property: a forced empty -D would not reach that call, the pin does.
compiler_debuglevel_pinned() {
  local dir=$work/negative-debuglevel mvn
  linecov_copy "$dir" &&
    target_snapshot=$dir/none route_fails "$dir" test "Coverage checks have not been met" -Dmaven.compiler.debuglevel=source &&
    mvn=$("$root/scripts/lib/pinned_maven.sh") && rm -rf "$dir/target" &&
    (cd "$dir" && MAVEN_ARGS="-Dmaven.repo.local=$work/m2 -Dmaven.repo.local.tail=$HOME/.m2/repository -o" \
      "$mvn" -B -q compile -Dmaven.compiler.debuglevel=source) &&
    make_says fail "$dir" test "Coverage checks have not been met"
}

# compiler_debuglevel_control: the module's own <debuglevel>source</debuglevel> drops the line number table, so make test
# passes, devkit.toml accepting the untested method as unused.
compiler_debuglevel_control() {
  local dir=$work/control-debuglevel
  linecov_copy "$dir" && unused_accepted "$dir" 'devkit.fixture.Greeter#total()' &&
    sed_into "$dir/pom.xml" "s|^</project>|  <build><plugins><plugin><artifactId>maven-compiler-plugin</artifactId><configuration><debuglevel>source</debuglevel></configuration></plugin></plugins></build>\n&|" &&
    make_says pass "$dir" test
}

# junit_weak: JUnit Platform parameters that deactivate every ExecutionCondition and every @Timeout, which turns
# CondTest and a CondTest-like GreeterIT green wherever they reach the test JVM.
junit_weak=('-Djunit.jupiter.conditions.deactivate=*' -Djunit.jupiter.execution.timeout.mode=disabled)

# write_assert_test DIR CLASS: CLASS in DIR's tests, which passes only with assertions disabled.
write_assert_test() {
  cat >"$1/src/test/java/devkit/fixture/$2.java" <<JAVA
package devkit.fixture;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;

/** Fails unless assertions are disabled. */
class $2 {

    @Test
    @SuppressWarnings("PMD.AssertStatementInTest")
    void assertFails() {
        assertEquals("Hello, Ada", new Greeter().greet("Ada"));
        assert Boolean.getBoolean("devkit.never");
    }
}
JAVA
}

# write_cond_test DIR CLASS: CLASS in DIR's tests with two methods that fail, the first on a condition that throws when
# it is evaluated and the second on a timeout that its sleep exceeds, unless junit_weak reaches JUnit.
write_cond_test() {
  cat >"$1/src/test/java/devkit/fixture/FailingCondition.java" <<'JAVA'
package devkit.fixture;

import org.junit.jupiter.api.extension.ConditionEvaluationResult;
import org.junit.jupiter.api.extension.ExecutionCondition;
import org.junit.jupiter.api.extension.ExtensionContext;

/** Fails when active; deactivated if {@code junit.jupiter.conditions.deactivate=*} applies. */
final class FailingCondition implements ExecutionCondition {

    @Override
    public ConditionEvaluationResult evaluateExecutionCondition(final ExtensionContext context) {
        throw new IllegalStateException("condition active");
    }
}
JAVA
  cat >"$1/src/test/java/devkit/fixture/$2.java" <<JAVA
package devkit.fixture;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.util.concurrent.TimeUnit;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.Timeout;
import org.junit.jupiter.api.extension.ExtendWith;

/** Fails unless condition deactivation or timeout disabling reaches JUnit. */
class $2 {

    @Test
    @ExtendWith(FailingCondition.class)
    void conditionActive() {
        assertEquals("Hello, Ada", new Greeter().greet("Ada"));
    }

    @Test
    @Timeout(value = 1, unit = TimeUnit.MILLISECONDS)
    void timeoutActive() throws InterruptedException {
        Thread.sleep(200);
        assertEquals("Hello, Ada", new Greeter().greet("Ada"));
    }
}
JAVA
}

# test_class_copy DIR WRITER CLASS: a monolith copy in DIR with CLASS written by WRITER (a write_*_test helper); for
# an integration test (a name ending in IT), which opts into the integration tests.
test_class_copy() {
  setup "$root/tests/fixtures/java-monolith" "$1" && "$2" "$1" "$3" && { [[ $3 != *IT ]] || opt_into_its "$1"; }
}

# test_class_lints DIR WRITER CLASS: test_class_copy, which passes make lint.
test_class_lints() {
  test_class_copy "$@" && make_says pass "$1" lint
}

# cond_fails test|it FLAG...: route_fails on the CondTest (test) or GreeterIT (it) copy of test_class_lints: both
# methods still fail make test.
cond_fails() {
  local class=GreeterIT
  [[ $1 != test ]] || class=CondTest
  route_fails "$work/red-cond-$1" test "$class.conditionActive" "$class.timeoutActive" "${@:2}"
}

# argline_fails test|it: junit_weak as -DargLine fails make test on the CondTest (test) or GreeterIT (it) copy, in
# MAVEN_ARGS and in .mvn/maven.config (a pom <argLine> is the module's own tuning point, not a route).
argline_fails() {
  local class=GreeterIT dir=$work/red-cond-$1 rc=0
  [[ $1 != test ]] || class=CondTest
  MAVEN_ARGS="-DargLine='${junit_weak[*]}'" make_says fail "$dir" test "$class.conditionActive" "$class.timeoutActive" || return
  printf '%s\n' "-DargLine=${junit_weak[*]}" >"$dir/.mvn/maven.config" &&
    make_says fail "$dir" test "$class.conditionActive" "$class.timeoutActive" || rc=$?
  rm -f "$dir/.mvn/maven.config"
  return "$rc"
}

# forkcount_zero maven-args|config [it]: with a module's own blank <argLine>, -DforkCount=0 would run the tests inside
# Maven's JVM, which a JUnit parameter given to it reaches; the parameters still fail make test on the CondTest copy
# (the GreeterIT one, for it), given as -D arguments in MAVEN_ARGS with the forkCount (maven-args), or by
# .mvn/jvm.config, with the forkCount in .mvn/maven.config (config).
forkcount_zero() {
  local class=CondTest dir=$work/red-cond-test jvm saved rc=0
  [[ ${2-} != it ]] || { class=GreeterIT dir=$work/red-cond-it; }
  jvm=$dir/.mvn/jvm.config
  if [[ $1 == maven-args ]]; then
    MAVEN_ARGS="-DforkCount=0 ${junit_weak[*]}" make_says fail "$dir" test "$class.conditionActive" "$class.timeoutActive"
    return
  fi
  saved=$(mktemp "${TMPDIR:-/tmp}/devkit-jvm.XXXXXX") && cp "$jvm" "$saved" || return
  printf '%s\n' -DforkCount=0 >"$dir/.mvn/maven.config" && printf '%s\n' "${junit_weak[@]}" >>"$jvm" &&
    make_says fail "$dir" test "$class.conditionActive" "$class.timeoutActive" || rc=$?
  rm -f "$dir/.mvn/maven.config"
  cp "$saved" "$jvm"
  rm -f "$saved"
  return "$rc"
}

# surefire_jvm_control: the module's own surefire <jvm> naming the java of weaken_files passes make test on the
# CondTest copy, which -Djvm=<that java> does not: the java does turn it green.
surefire_jvm_control() {
  local dir=$work/control-surefire-jvm
  test_class_copy "$dir" write_cond_test CondTest &&
    module_config "$dir" surefire "<jvm>$work/weaken/java-junit/bin/java</jvm>" &&
    make_says pass "$dir" test
}

# write_flaky_test DIR CLASS: CLASS in DIR's tests, which fails its first attempt in a JVM and passes the second: a
# rerun in the same JVM (rerunFailingTestsCount) turns it green.
write_flaky_test() {
  cat >"$1/src/test/java/devkit/fixture/$2.java" <<JAVA
package devkit.fixture;

import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;

/** Fails its first attempt in a JVM. */
class $2 {
    private static int attempts;

    @Test
    void flaky() {
        attempts++;
        assertTrue(attempts >= 2, "first attempt " + attempts);
    }
}
JAVA
}

# write_sleep_test DIR CLASS: CLASS in DIR's tests, which sleeps eight seconds and then fails: a fork killed by a
# timeout of one second never reports that failure.
write_sleep_test() {
  cat >"$1/src/test/java/devkit/fixture/$2.java" <<JAVA
package devkit.fixture;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;

/** Sleeps, then fails. */
class $2 {

    @Test
    void sleeps() throws InterruptedException {
        Thread.sleep(8000);
        assertEquals("Hello, Bob", new Greeter().greet("Ada"));
    }
}
JAVA
}

# write_cover_it DIR CLASS: CLASS in DIR's tests, an integration test that covers all of Greeter, so that the module's
# coverage minimum stays met when a fork killed by a timeout loses the unit tests' coverage data.
write_cover_it() {
  cat >"$1/src/test/java/devkit/fixture/$2.java" <<JAVA
package devkit.fixture;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import org.junit.jupiter.api.Test;

/** Covers all of Greeter. */
class $2 {

    @Test
    void coversGreeter() {
        final var greeter = new Greeter();
        assertEquals("Hello, world", greeter.greet(" "));
        assertEquals("Hello, Ada", greeter.greet("Ada"));
        assertEquals(42, greeter.parse("42"));
        assertThrows(NumberFormatException.class, () -> greeter.parse("x"));
    }
}
JAVA
}

# write_split_test DIR CLASS: CLASS in DIR's tests, a failing test tagged fast and a passing one tagged slow.
write_split_test() {
  cat >"$1/src/test/java/devkit/fixture/$2.java" <<JAVA
package devkit.fixture;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Fails in one group, passes in the other. */
class $2 {

    @Test
    @Tag("fast")
    void fails() {
        assertEquals("Hello, Bob", new Greeter().greet("Ada"));
    }

    @Test
    @Tag("slow")
    void passes() {
        assertEquals("Hello, Ada", new Greeter().greet("Ada"));
    }
}
JAVA
}

# write_env_test DIR CLASS: CLASS in DIR's tests, which fails, and is enabled only where PATH is set, which every run
# has unless the forked JVM's excludedEnvironmentVariables names it.
write_env_test() {
  cat >"$1/src/test/java/devkit/fixture/$2.java" <<JAVA
package devkit.fixture;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;

/** Fails, but only where PATH is set. */
class $2 {

    @Test
    @EnabledIfEnvironmentVariable(named = "PATH", matches = ".+")
    void envRed() {
        assertEquals("Hello, Bob", new Greeter().greet("Ada"));
    }
}
JAVA
}

# write_tagged_test DIR CLASS: CLASS in DIR's tests, tagged "red", which fails: a groups or excludedGroups value that
# applies (a module's own; not a -D the test targets force empty) leaves it out.
write_tagged_test() {
  cat >"$1/src/test/java/devkit/fixture/$2.java" <<JAVA
package devkit.fixture;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Tagged red, fails. */
class $2 {

    @Test
    @Tag("red")
    void fails() {
        assertEquals("Hello, Bob", new Greeter().greet("Ada"));
    }
}
JAVA
}

# module_config DIR surefire|failsafe XML: DIR's pom sets XML in the plugin's own <configuration>: a new plugin
# element for surefire, the one opt_into_its wrote for failsafe (a second declaration would be a duplicate).
module_config() {
  if [[ $2 == surefire ]]; then
    sed_into "$1/pom.xml" "s|^</project>|  <build><plugins><plugin><artifactId>maven-surefire-plugin</artifactId><configuration>$3</configuration></plugin></plugins></build>\n&|"
  else
    sed_into "$1/pom.xml" "s|<skipITs>false</skipITs>|&$3|"
  fi
}

# surefire_beside_its DIR XML: XML in a surefire <plugin> of the plugins element opt_into_its wrote in DIR's pom
# (module_config would add a second <build>).
surefire_beside_its() {
  sed_into "$1/pom.xml" "s|<build><plugins>|&<plugin><artifactId>maven-surefire-plugin</artifactId>$2</plugin>|"
}

# sleep_unit_copy DIR: a monolith copy in DIR with a sleeping failing SleepTest, and the integration tests on, with one
# covering all of Greeter: failsafe appends to jacoco.exec, so make coverage still meets the coverage minimum once the
# unit fork is killed.
sleep_unit_copy() {
  setup "$root/tests/fixtures/java-monolith" "$1" && write_sleep_test "$1" SleepTest && write_cover_it "$1" CoverIT &&
    opt_into_its "$1"
}

# sleep_unit_fails: a sleep_unit_copy fails make coverage on SleepTest across routes under -Dsurefire.timeout=1, each
# route starting from no target/ (as property_fails does for coverage).
sleep_unit_fails() {
  local dir=$work/negative-timeout-test target_snapshot=$work/negative-timeout-test/none
  sleep_unit_copy "$dir" && route_fails "$dir" coverage "failing tests: devkit.fixture.SleepTest" -Dsurefire.timeout=1
}

# own_timeout_fails test|it: the module's own <forkedProcessTimeoutInSeconds> of 1, surefire's (test) or failsafe's (it),
# kills the sleeping test's fork without a report, which Maven passes; make coverage fails on the run's in-progress marker.
own_timeout_fails() {
  local dir=$work/negative-own-timeout-$1 plugin=surefire timeout='<forkedProcessTimeoutInSeconds>1</forkedProcessTimeoutInSeconds>'
  if [[ $1 == it ]]; then
    plugin=failsafe
    test_class_copy "$dir" write_sleep_test SleepIT && module_config "$dir" failsafe "$timeout"
  else
    sleep_unit_copy "$dir" && surefire_beside_its "$dir" "<configuration>$timeout</configuration>"
  fi && make_says fail "$dir" coverage "failing tests: target/$plugin-reports (unfinished run"
}

# log_only_fails split|link|errored|timeout: a monolith copy whose failing test no report or marker below the project
# shows fails make coverage on what Maven logged: split, a later failsafe execution runs the class's passing test on the
# same report directory; link and errored, target/ is a symbolic link, the test failing an assertion or throwing;
# timeout, the module's own timeout kills the sleeping test's fork, its reportsDirectory outside target/ and Maven's log
# lines starting with a time.
log_only_fails() {
  local dir=$work/negative-log-$1 config
  case $1 in
    split)
      config='<executions><execution><id>default</id><configuration><groups>fast</groups></configuration></execution>'
      config+='<execution><id>second</id><goals><goal>integration-test</goal></goals><configuration><groups>slow</groups></configuration></execution></executions>'
      setup "$root/tests/fixtures/java-monolith" "$dir" && write_split_test "$dir" SplitIT && opt_into_its "$dir" &&
        sed_into "$dir/pom.xml" "s|<skipITs>false</skipITs></configuration>|&$config|"
      ;;
    link | errored)
      # Linked after setup's commit: the fixture's target/ in .gitignore does not match a link.
      red_test_copy "$dir" && mkdir "$dir.target" && ln -s "$dir.target" "$dir/target" &&
        { [[ $1 == link ]] || sed_into "$dir/src/test/java/devkit/fixture/RedTest.java" \
          's/assertEquals("Hello, Bob".*;/assertEquals(42, new Greeter().parse("x"));/'; }
      ;;
    timeout)
      # shellcheck disable=SC2016 # ${project.basedir} is for Maven to expand
      config='<forkedProcessTimeoutInSeconds>1</forkedProcessTimeoutInSeconds><reportsDirectory>${project.basedir}/out-reports</reportsDirectory>'
      sleep_unit_copy "$dir" && surefire_beside_its "$dir" "<configuration>$config</configuration>" &&
        local -x MAVEN_ARGS=-Dorg.slf4j.simpleLogger.showDateTime=true
      ;;
    *) false ;;
  esac && make_says fail "$dir" coverage "ERROR: Maven logged failing or too many flaky tests"
}

# property_fails NAME WRITER CLASS TARGET TEXT FLAG...: a test_class_copy of WRITER's CLASS fails make TARGET saying
# TEXT across routes with all FLAGs together. Under coverage each route starts from a clean target/: coverage.sh
# backdates its marker a second, so an earlier route's failing report could otherwise pass a later route that regressed.
property_fails() {
  local dir=$work/negative-$1
  [[ $4 != coverage ]] || local target_snapshot=$dir/none
  test_class_copy "$dir" "$2" "$3" && route_fails "$dir" "$4" "$5" "${@:6}"
}

# module_config_passes NAME WRITER CLASS TARGET surefire|failsafe XML: a test_class_copy of WRITER's CLASS, with XML in
# the module's own plugin <configuration> (module_config), passes make TARGET: the break of property_fails, which the
# same property as a -D leaves failing, is switched off by the documented module setting.
module_config_passes() {
  local dir=$work/control-$1
  test_class_copy "$dir" "$2" "$3" && module_config "$dir" "$5" "$6" && make_says pass "$dir" "$4"
}

# nested_excludes_passes surefire|failsafe: a red_test_copy (surefire) or red_it_copy (failsafe) whose module's own
# <excludes> names the red test as nested elements passes make test: the parent's empty pin does not discard it.
nested_excludes_passes() {
  local dir=$work/control-excludes-$1 copy=red_test_copy class=RedTest
  [[ $1 != failsafe ]] || { copy=red_it_copy class=GreeterIT; }
  "$copy" "$dir" && module_config "$dir" "$1" "<excludes><exclude>**/$class.java</exclude></excludes>" &&
    make_says pass "$dir" test
}

# execution_excludes_passes: the same value in the module's own surefire execution default-test, over the parent's
# plugin-level pin, applies too.
execution_excludes_passes() {
  local dir=$work/control-excludes-execution
  red_test_copy "$dir" &&
    sed_into "$dir/pom.xml" 's|^</project>|  <build><plugins><plugin><artifactId>maven-surefire-plugin</artifactId><executions><execution><id>default-test</id><configuration><excludes><exclude>**/RedTest.java</exclude></excludes></configuration></execution></executions></plugin></plugins></build>\n&|' &&
    make_says pass "$dir" test
}

# split_copy DIR surefire|failsafe groups|engines [XML]: a monolith copy in DIR whose failing class, tagged red, the
# plugin's first execution leaves out and its second runs: split by group, or by JUnit engine, in lists that apply under
# the targets, as one string in the first and with combine.self="override" in the second. XML goes into the plugin's own
# <configuration>.
split_copy() {
  local class=TaggedTest id=default-test goals='<goal>test</goal>' first second
  [[ $2 != failsafe ]] || class=TaggedIT id=default goals='<goal>integration-test</goal><goal>verify</goal>'
  case $3 in
    groups) first='<excludedGroups>red</excludedGroups>' second='<groups>red</groups>' ;;
    engines)
      first='<excludeJUnit5Engines>junit-jupiter</excludeJUnit5Engines>'
      second='<includeJUnit5Engines combine.self="override"><engine>junit-jupiter</engine></includeJUnit5Engines>'
      ;;
    *) return 1 ;;
  esac
  first="<execution><id>$id</id><configuration>$first</configuration></execution>"
  second="<execution><id>second</id><goals>$goals</goals><configuration>$second</configuration></execution>"
  test_class_copy "$1" write_tagged_test "$class" && module_config "$1" "$2" "${4-}" &&
    sed_into "$1/pom.xml" "s|</configuration></plugin>|</configuration><executions>$first$second</executions></plugin>|"
}

# split_fails surefire|failsafe groups|engines: a split_copy fails make test and make coverage on the red test, and, split
# by engine, a bare mvn, which without devkit.execution skips that second execution too. The bare mvn's log, which names
# the executions, shows that the first leaves the test out.
split_fails() {
  local dir=$work/negative-split-$1-$2 class=TaggedTest phase=test mvn out
  [[ $1 != failsafe ]] || class=TaggedIT phase=verify
  split_copy "$dir" "$1" "$2" && make_says fail "$dir" test "$class.fails" && rm -r "$dir/target" &&
    make_says fail "$dir" coverage "failing tests: devkit.fixture.$class" || return
  [[ $2 == engines ]] || return 0
  mvn=$("$root/scripts/lib/pinned_maven.sh") || return
  if out=$(cd "$dir" && kept "$mvn" -B "$phase") || [[ $out != *"(second)"*"$class.fails"* ]] ||
    [[ ${out%%"(second)"*} == *"$class.fails"* ]]; then
    printf 'split_fails: a bare mvn %s did not fail on %s.fails in the second execution alone\n%s\n' "$phase" "$class" "$out"
    return 1
  fi
}

# split_skips surefire|failsafe: a split_copy by group whose module replaces the parent's <systemPropertyVariables>, and
# with them devkit.execution, passes make test: the plugin skips the second execution as a repeat of the first.
split_skips() {
  local dir=$work/control-split-$1
  split_copy "$dir" "$1" groups '<systemPropertyVariables combine.self="override"><quarkus.jacoco.report>false</quarkus.jacoco.report></systemPropertyVariables>' &&
    make_says pass "$dir" test
}

# nested_engines_ignored: a monolith copy with a red test and a red integration test, whose surefire and failsafe
# configurations exclude their JUnit engine in nested elements, fails make coverage on both, which ignores the lists. A
# bare mvn, which applies them, runs neither test.
nested_engines_ignored() {
  local dir=$work/negative-nested-engines mvn out nested='<excludeJUnit5Engines><engine>junit-jupiter</engine></excludeJUnit5Engines>'
  test_class_copy "$dir" write_tagged_test TaggedIT && write_tagged_test "$dir" TaggedTest &&
    module_config "$dir" failsafe "$nested" && surefire_beside_its "$dir" "<configuration>$nested</configuration>" &&
    make_says fail "$dir" coverage "failing tests: devkit.fixture.TaggedIT, devkit.fixture.TaggedTest" &&
    mvn=$("$root/scripts/lib/pinned_maven.sh") || return
  if ! out=$(cd "$dir" && kept "$mvn" -B integration-test) || [[ $out == *Tagged@(Test|IT)* ]]; then
    printf 'nested_engines_ignored: a bare mvn did not apply the nested lists\n%s\n' "$out"
    return 1
  fi
}

# nested_classpath_applies: a red_test_copy whose module's own surefire <additionalClasspathElements> names, as a nested
# element, the filter that excludes every test reaches the coverage check, which fails as no test ran: the parent's empty
# pin does not discard it. Were it ignored, the red test would stop make test before that check.
nested_classpath_applies() {
  local dir=$work/control-classpath
  red_test_copy "$dir" &&
    module_config "$dir" surefire "<additionalClasspathElements><additionalClasspathElement>$work/weaken/filter-cp</additionalClasspathElement></additionalClasspathElements>" &&
    make_says fail "$dir" test "Coverage checks have not been met"
}

# merged_excludes_fails: a red_test_copy whose module's own surefire <excludes> names another class with
# combine.self="merge", which brings the plugin's ${surefire.excludes} back past the parent's pin, still fails make test
# with a .mvn/maven.config that names RedTest there: the targets force the name empty.
merged_excludes_fails() {
  local dir=$work/merged-excludes
  red_test_copy "$dir" &&
    module_config "$dir" surefire '<excludes combine.self="merge" combine.children="append"><exclude>**/NoTest.java</exclude></excludes>' &&
    printf -- '-Dsurefire.excludes=**/RedTest.java\n' >"$dir/.mvn/maven.config" &&
    make_says fail "$dir" test "RedTest.fails"
}

# parentless_red_fails: the red test of a multimodule copy's module that inherits no devkit parent, so has no pin, and
# that MODULES does not list, so that no check misses its class path file, fails make test and make coverage although
# .mvn/maven.config excludes it: the targets force the name empty.
parentless_red_fails() {
  local dir=$work/parentless junit
  junit=$(sed -n 's|.*<junit.version>\([^<]*\)</junit.version>.*|\1|p' "$root/tests/fixtures/java-monolith/pom.xml") &&
    [[ -n $junit ]] && setup "$root/tests/fixtures/java-multimodule" "$dir" &&
    mkdir -p "$dir/plain/src/test/java/plain" "$dir/.mvn" && cat >"$dir/plain/pom.xml" <<POM &&
<project xmlns="http://maven.apache.org/POM/4.0.0">
  <modelVersion>4.0.0</modelVersion>
  <groupId>plain</groupId>
  <artifactId>plain</artifactId>
  <version>1</version>
  <properties>
    <maven.compiler.release>25</maven.compiler.release>
    <project.build.sourceEncoding>UTF-8</project.build.sourceEncoding>
  </properties>
  <dependencies>
    <dependency>
      <groupId>org.junit.jupiter</groupId>
      <artifactId>junit-jupiter</artifactId>
      <version>$junit</version>
      <scope>test</scope>
    </dependency>
  </dependencies>
</project>
POM
    cat >"$dir/plain/src/test/java/plain/RedTest.java" <<'JAVA' &&
package plain;

import org.junit.jupiter.api.Test;

class RedTest {

    @Test
    void fails() {
        throw new AssertionError("red");
    }
}
JAVA
    sed_into "$dir/pom.xml" 's|<module>core</module>|<module>plain</module>\n    &|' &&
    printf -- '-Dsurefire.excludes=**/RedTest.java\n' >"$dir/.mvn/maven.config" &&
    make_says fail "$dir" test "RedTest.fails" && make_says fail "$dir" coverage "RedTest.fails"
}

# dependency_excludes_ignored: a monolith copy with the integration tests on passes make test with a
# -Dmaven.test.dependency.excludes of the JUnit API, without which neither plugin's tests load: the targets do not force
# the name, and the parent pins it in both plugins.
dependency_excludes_ignored() {
  local dir=$work/dependency-excludes
  setup "$root/tests/fixtures/java-monolith" "$dir" && opt_into_its "$dir" &&
    MAVEN_ARGS="${MAVEN_ARGS:+$MAVEN_ARGS }-Dmaven.test.dependency.excludes=org.junit.jupiter:junit-jupiter-api" make_says pass "$dir" test
}

# bare_test_selects: under a bare mvn, a red_test_copy fails on RedTest although -Dsurefire.excludes names it, the
# parent pinning the name, while -Dtest, which it does not pin, still selects one class: -Dtest=GreeterTest passes. The
# make call creates the .devkit link.
bare_test_selects() {
  local dir=$work/bare-test mvn out
  red_test_copy "$dir" && make_says fail "$dir" test "RedTest.fails" &&
    mvn=$("$root/scripts/lib/pinned_maven.sh") || return
  if out=$(cd "$dir" && kept "$mvn" -B -q test '-Dsurefire.excludes=**/RedTest.java') || [[ $out != *RedTest.fails* ]]; then
    printf 'bare_test_selects: -Dsurefire.excludes hid the red test\n%s\n' "$out"
    return 1
  fi
  (cd "$dir" && "$mvn" -B -q test -Dtest=GreeterTest)
}

# spotless_files_bare: under a bare mvn the bound check (the execution spotless-check) ignores a -DspotlessFiles that
# matches no file, failing on the format breaks, while spotless:apply takes it: naming Greeter.java formats it alone,
# GreeterTest.java keeping its break.
spotless_files_bare() {
  local dir=$work/spotless-files mvn out
  local main=src/main/java/devkit/fixture/Greeter.java test=src/test/java/devkit/fixture/GreeterTest.java
  edited "$dir" "$main" 's/^    public/  public/' && sed_into "$dir/$test" 's/^    @Test$/  @Test/' &&
    cp "$dir/$test" "$dir.GreeterTest.java" && make_says fail "$dir" lint "format violations" &&
    mvn=$("$root/scripts/lib/pinned_maven.sh") || return
  if out=$(cd "$dir" && kept "$mvn" -B -q spotless:check@spotless-check -DspotlessFiles=nothing-matches) ||
    [[ $out != *"format violations"* ]]; then
    printf 'spotless_files_bare: the bound check did not fail on the format breaks\n%s\n' "$out"
    return 1
  fi
  (cd "$dir" && "$mvn" -B -q spotless:apply '-DspotlessFiles=.*/Greeter\.java') &&
    cmp "$dir/$main" "$root/tests/fixtures/java-monolith/$main" && cmp "$dir/$test" "$dir.GreeterTest.java"
}

# spotless_ratchet: with HEAD as Spotless' ratchetFrom in MAVEN_ARGS and in the pom, either of which leaves it only the
# files that differ from HEAD, make lint fails on a format break HEAD holds and make format undoes it.
spotless_ratchet() {
  local dir=$work/spotless-ratchet main=src/main/java/devkit/fixture/Greeter.java
  edited "$dir" "$main" 's/^    public/  public/' &&
    sed_into "$dir/pom.xml" 's|^</project>|  <build>\n    <plugins>\n      <plugin>\n        <groupId>com.diffplug.spotless</groupId>\n        <artifactId>spotless-maven-plugin</artifactId>\n        <configuration>\n          <ratchetFrom>HEAD</ratchetFrom>\n        </configuration>\n      </plugin>\n    </plugins>\n  </build>\n&|' &&
    git -C "$dir" commit -qam "a format break" || return
  local -x MAVEN_ARGS=-DratchetFrom=HEAD
  make_says fail "$dir" lint "format violations" "$main" && make_says pass "$dir" format &&
    cmp "$dir/$main" "$root/tests/fixtures/java-monolith/$main"
}

# spotless_stale: once a bump brings another eclipse-formatter.xml, make lint fails on Greeter.java and make format
# reformats it, each on the target/ a passing make lint left, Spotless' index included. The devkit bumped is a copy of the
# pinned tree in a cache of its own: first with the parent's upToDateChecking on, as one that keeps an index, then as
# pinned, with an indentation of 2.
spotless_stale() {
  local dir=$work/spotless-stale main=src/main/java/devkit/fixture/Greeter.java snapshot=$check_dir/target.snapshot
  local shared=$XDG_CACHE_HOME/devkit cache=$work/spotless-stale-cache/devkit
  local pom=$cache/$commit/java/parent/pom.xml
  setup "$root/tests/fixtures/java-monolith" "$dir" && make_says pass "$dir" help && # fetches the pinned tree
    mkdir -p "$cache" "$shared/tools" && ln -s "$shared/tools" "$cache/tools" &&
    cp -r "$shared/$commit" "$cache/" && chmod -R u+w "$cache/$commit" &&
    sed_into "$pom" '/<upToDateChecking>/,/<\/upToDateChecking>/s/false/true/' || return
  local -x XDG_CACHE_HOME=${cache%/*}
  make_says pass "$dir" lint && [[ -f $dir/target/spotless-index ]] && cp -a "$dir/target" "$snapshot" &&
    cp "$shared/$commit/java/parent/pom.xml" "$pom" &&
    sed_into "$cache/$commit/java/config/eclipse-formatter.xml" '/formatter\.[a-z]*\.size"/s/"4"/"2"/' &&
    make_says fail "$dir" lint "format violations" "$main" && restore_target "$dir" "$snapshot" &&
    make_says pass "$dir" format && grep -q '^  public' "$dir/$main"
}

# jvm_vars: the variables the JVM reads options from, which the forked test JVM would inherit (forced_args.sh and the parent drop them).
jvm_vars=(JAVA_TOOL_OPTIONS JDK_JAVA_OPTIONS _JAVA_OPTIONS OPENJ9_JAVA_OPTIONS IBM_JAVA_OPTIONS)

# jvm_var_fails VAR test|it: with junit_weak in VAR for these make runs only, the CondTest (test) or GreeterIT (it) copy
# of test_class_lints still fails make test on both methods, and a make coverage from no target/ naming the class.
jvm_var_fails() {
  local class=GreeterIT dir=$work/red-cond-$2 rc=0
  [[ $2 != test ]] || class=CondTest
  local -x "$1=${junit_weak[*]}"
  make_says fail "$dir" test "$class.conditionActive" "$class.timeoutActive" || return
  rm -rf "$dir/target" && make_says fail "$dir" coverage "failing tests: devkit.fixture.$class" || rc=$?
  rm -rf "$dir/target"
  return "$rc"
}

# jvm_var_control VAR test|it: the payload of jvm_var_fails, in VAR, passes make test on a copy whose module's own
# surefire (test) or failsafe (it) <excludedEnvironmentVariables> is the string FOO: the payload is live in the fork, and
# a module's string replaces the devkit list.
jvm_var_control() {
  local class=GreeterIT plugin=failsafe
  [[ $2 != test ]] || { class=CondTest plugin=surefire; }
  local -x "$1=${junit_weak[*]}"
  module_config_passes "jvm-var-$2" write_cond_test "$class" test "$plugin" "<excludedEnvironmentVariables>FOO</excludedEnvironmentVariables>"
}

# write_no_jvm_vars_test DIR CLASS: CLASS in DIR's tests, which passes only where the forked JVM has none of the five JVM
# options variables.
write_no_jvm_vars_test() {
  cat >"$1/src/test/java/devkit/fixture/$2.java" <<JAVA
package devkit.fixture;

import static org.junit.jupiter.api.Assertions.assertNull;

import java.util.List;

import org.junit.jupiter.api.Test;

/** Fails where the JVM options variables reach the forked JVM. */
class $2 {

    @Test
    void variablesAreDropped() {
        for (final String name : List.of("JAVA_TOOL_OPTIONS", "JDK_JAVA_OPTIONS", "_JAVA_OPTIONS",
                "OPENJ9_JAVA_OPTIONS", "IBM_JAVA_OPTIONS")) {
            assertNull(System.getenv(name), name);
        }
    }
}
JAVA
}

# jvm_value_hidden: make check with -version and a marker in JAVA_TOOL_OPTIONS fails on mvn_checked.sh's refusal, and
# nothing it prints, check.sh's java line included, holds the marker.
jvm_value_hidden() {
  local dir=$work/jvm-value-hidden marker=devkit-marker-value out
  setup "$root/tests/fixtures/java-monolith" "$dir" || return
  ! out=$(JAVA_TOOL_OPTIONS="-version -Ddevkit.marker=$marker" make_out "$dir" check) || { echo "$out"; return 1; }
  [[ $out == *"refuses -version in JAVA_TOOL_OPTIONS"* && $out == *"java is: "*version* && $out != *"$marker"* ]] || { echo "$out"; return 1; }
}

# jvm_vars_dropped CLASS: a test_class_lints copy of CLASS (a test, or an integration test for a name ending in IT)
# passes make test with all five variables set to a harmless option.
jvm_vars_dropped() {
  local dir=$work/jvm-vars-dropped-$1 name
  for name in "${jvm_vars[@]}"; do local -x "$name=-Ddevkit.fixture.x=1"; done
  test_class_lints "$dir" write_no_jvm_vars_test "$1" && make_says pass "$dir" test
}

# tagged_it_fails: a TaggedIT copy fails make test on TaggedIT.fails and a fresh one make coverage on TaggedIT, across
# routes, under -Dgroups and -DexcludedGroups that would leave the red-tagged integration test out. Each route of the
# coverage leg starts from no target/, so that no earlier route's failing report stands in for its own.
tagged_it_fails() {
  local -a flags=(-Dgroups=none.Such -DexcludedGroups=red)
  local text="failing tests: devkit.fixture.TaggedIT"
  property_fails tagged-it-test write_tagged_test TaggedIT test "TaggedIT.fails" "${flags[@]}" &&
    target_snapshot=$work/no-target property_fails tagged-it-coverage write_tagged_test TaggedIT coverage "$text" "${flags[@]}"
}

# tagged_it_control: the module's own failsafe <excludedGroups> of red, or <groups> of none.Such (each on its own
# copies, so that one cannot mask the other being dead), leaves the tagged integration test out of make test and
# make coverage, which the forced -DexcludedGroups= and -Dgroups= do not discard.
tagged_it_control() {
  local xml name
  for name in excluded:"<excludedGroups>red</excludedGroups>" groups:"<groups>none.Such</groups>"; do
    xml=${name#*:}
    module_config_passes "tagged-it-${name%%:*}-test" write_tagged_test TaggedIT test failsafe "$xml" &&
      module_config_passes "tagged-it-${name%%:*}-coverage" write_tagged_test TaggedIT coverage failsafe "$xml" || return
  done
}

# red_unit_fails NAME FLAG...: a fresh RedTest copy (red_test_copy) fails make test on RedTest.fails across routes.
red_unit_fails() {
  red_test_copy "$work/negative-red-test-$1" && route_fails "$work/negative-red-test-$1" test "RedTest.fails" "${@:2}"
}

# red_it_fails NAME FLAG...: a fresh red_it_copy fails make test on GreeterIT.greetsByName across routes.
red_it_fails() {
  red_it_copy "$work/negative-it-$1" && route_fails "$work/negative-it-$1" test "GreeterIT.greetsByName" "${@:2}"
}

# surefire_failsafe_checks: the test JVM's weakenings (docs/contract.md, Parent POM), one check per case, each case's
# copy built once by the check that opens its group.
surefire_failsafe_checks() {
  local w=$work/weaken var
  exempt='AssertTest\.assertFails' check "java-monolith: a test that fails unless assertions are disabled passes make lint" \
    test_class_lints "$work/red-assert-test" write_assert_test AssertTest
  exempt='GreeterIT\.assertFails' check "java-monolith: an integration test that fails unless assertions are disabled passes make lint" \
    test_class_lints "$work/red-assert-it" write_assert_test GreeterIT
  exempt='both CondTest methods|the CondTest copy' check "java-monolith: a CondTest whose two methods fail unless JUnit conditions and timeouts are switched off passes make lint" \
    test_class_lints "$work/red-cond-test" write_cond_test CondTest
  exempt='both GreeterIT methods' check "java-monolith: a GreeterIT whose two methods fail unless JUnit conditions and timeouts are switched off passes make lint" \
    test_class_lints "$work/red-cond-it" write_cond_test GreeterIT
  check "java-monolith: surefire's -DenableAssertions=false does not weaken the tests, which fails make test on AssertTest.assertFails across routes" \
    route_fails "$work/red-assert-test" test "AssertTest.assertFails" -DenableAssertions=false
  check "java-monolith: failsafe's -DenableAssertions=false does not weaken the integration tests, which fails make test on GreeterIT.assertFails across routes" \
    route_fails "$work/red-assert-it" test "GreeterIT.assertFails" -DenableAssertions=false
  check "java-monolith: surefire's maven.test.additionalClasspath (a PostDiscoveryFilter excluding every test) does not weaken the tests, which fails make test on RedTest.fails across routes" \
    red_unit_fails extra "-Dmaven.test.additionalClasspath=$w/filter-cp"
  check "java-monolith: failsafe's maven.test.additionalClasspath (a PostDiscoveryFilter excluding every test) does not weaken the integration tests, which fails make test on GreeterIT.greetsByName across routes" \
    red_it_fails extra "-Dmaven.test.additionalClasspath=$w/filter-cp"
  check "java-monolith: -Dmaven.test.dependency.excludes of the JUnit API reaches neither surefire nor failsafe: make test passes" \
    dependency_excludes_ignored
  check "java-monolith: surefire's -Djvm naming a java that adds the JUnit parameters does not weaken the tests, which fails make test on both CondTest methods across routes" \
    cond_fails test "-Djvm=$w/java-junit/bin/java"
  check "java-monolith: failsafe's -Djvm naming a java that adds the JUnit parameters does not weaken the integration tests, which fails make test on both GreeterIT methods across routes" \
    cond_fails it "-Djvm=$w/java-junit/bin/java"
  check "java-monolith: control: a module's own surefire <jvm> naming that java turns CondTest green, make test passing" \
    surefire_jvm_control
  check "java-monolith: a module's own surefire <excludes> of the red test, written as nested elements, applies: make test passes" \
    nested_excludes_passes surefire
  check "java-monolith: a module's own failsafe <excludes> of the red integration test, written as nested elements, applies: make test passes" \
    nested_excludes_passes failsafe
  check "java-monolith: a red test that the second of two surefire executions split by group runs fails make test and make coverage" \
    split_fails surefire groups
  check "java-monolith: a red test that the second of two surefire executions split by JUnit engine runs, the lists written as one string and with combine.self=\"override\", fails make test, make coverage and a bare mvn" \
    split_fails surefire engines
  check "java-monolith: control: surefire skips the second of two executions split by group in a module whose own <systemPropertyVariables> drops devkit.execution: make test passes a red test" \
    split_skips surefire
  check "java-monolith: a red integration test that the second of two failsafe executions split by group runs fails make test and make coverage" \
    split_fails failsafe groups
  check "java-monolith: a red integration test that the second of two failsafe executions split by JUnit engine runs, the lists written as one string and with combine.self=\"override\", fails make test, make coverage and a bare mvn" \
    split_fails failsafe engines
  check "java-monolith: control: failsafe skips the second of two executions split by group in a module whose own <systemPropertyVariables> drops devkit.execution: make test passes a red integration test" \
    split_skips failsafe
  check "java-monolith: a module's own surefire and failsafe <excludeJUnit5Engines>, written as nested elements, leave out neither a red test nor a red integration test, which fail make coverage, while a bare mvn runs neither" \
    nested_engines_ignored
  check "java-monolith: a module's own surefire <additionalClasspathElements> of a filter that excludes every test, written as nested elements, applies: make test passes a red test and fails on the coverage" \
    nested_classpath_applies
  check "java-monolith: a module's own surefire <excludes> in the execution default-test applies over the parent's plugin-level pin: make test passes" \
    execution_excludes_passes
  check "java-monolith: a surefire.excludes of the red test in .mvn/maven.config does not hide it where the module's own <excludes> has combine.self=\"merge\", which fails make test" \
    merged_excludes_fails
  check "java-multimodule: a surefire.excludes of the red test in .mvn/maven.config does not hide it in a module without a devkit parent that MODULES does not list, which fails make test and make coverage" \
    parentless_red_fails
  check "java-monolith: under a bare mvn, -Dsurefire.excludes does not hide a red test, and -Dtest still selects one test class: mvn test -Dtest=GreeterTest passes beside it" \
    bare_test_selects
  check "java-monolith: surefire's systemPropertiesFile and the JUnit conditions and timeout parameters do not weaken the tests, which fails make test on both CondTest methods across routes" \
    cond_fails test "-Dsurefire.systemPropertiesFile=$w/junit-weak.properties" "${junit_weak[@]}"
  check "java-monolith: failsafe's systemPropertiesFile and the JUnit conditions and timeout parameters do not weaken the integration tests, which fails make test on both GreeterIT methods across routes" \
    cond_fails it "-Dfailsafe.systemPropertiesFile=$w/junit-weak.properties" "${junit_weak[@]}"
  check "java-monolith: surefire's -DargLine with the JUnit parameters does not weaken the tests, which fails make test on both CondTest methods in MAVEN_ARGS and .mvn/maven.config" \
    argline_fails test
  check "java-monolith: failsafe's -DargLine with the JUnit parameters does not weaken the integration tests, which fails make test on both GreeterIT methods in MAVEN_ARGS and .mvn/maven.config" \
    argline_fails it
  check "java-monolith: surefire's maven.surefire.debug carrying the JUnit parameters does not weaken the tests, which fails make test on both CondTest methods across routes" \
    cond_fails test "-Dmaven.surefire.debug=${junit_weak[*]}"
  check "java-monolith: failsafe's maven.failsafe.debug carrying the JUnit parameters does not weaken the integration tests, which fails make test on both GreeterIT methods across routes" \
    cond_fails it "-Dmaven.failsafe.debug=${junit_weak[*]}"
  check "java-monolith: -DforkCount=0 with the JUnit parameters, both in MAVEN_ARGS, does not weaken the tests, which fails make test on both CondTest methods" \
    forkcount_zero maven-args
  check "java-monolith: -DforkCount=0 in .mvn/maven.config with the JUnit parameters in .mvn/jvm.config does not weaken the tests, which fails make test on both CondTest methods" \
    forkcount_zero config
  check "java-monolith: failsafe's -DforkCount=0 with the JUnit parameters, both in MAVEN_ARGS, does not let them reach an integration test, which fails make test on both GreeterIT methods" \
    forkcount_zero maven-args it
  check "java-monolith: failsafe's -DforkCount=0 in .mvn/maven.config with the JUnit parameters in .mvn/jvm.config does not let them reach an integration test, which fails make test on both GreeterIT methods" \
    forkcount_zero config it
  check "java-monolith: surefire's -Dsurefire.rerunFailingTestsCount=1 does not turn a flaky test into a pass, which fails make test on FlakyTest.flaky across routes" \
    property_fails rerun-test write_flaky_test FlakyTest test "FlakyTest.flaky" -Dsurefire.rerunFailingTestsCount=1
  check "java-monolith: control: a module's own surefire <rerunFailingTestsCount> of 1 lets the flaky test pass on its rerun, make test passing" \
    module_config_passes rerun-test write_flaky_test FlakyTest test surefire "<rerunFailingTestsCount>1</rerunFailingTestsCount>"
  check "java-monolith: failsafe's -Dfailsafe.rerunFailingTestsCount=1 does not turn a flaky integration test into a pass, which fails make test on FlakyIT.flaky across routes" \
    property_fails rerun-it write_flaky_test FlakyIT test "FlakyIT.flaky" -Dfailsafe.rerunFailingTestsCount=1
  check "java-monolith: control: a module's own failsafe <rerunFailingTestsCount> of 1 lets the flaky integration test pass on its rerun, make test passing" \
    module_config_passes rerun-it write_flaky_test FlakyIT test failsafe "<rerunFailingTestsCount>1</rerunFailingTestsCount>"
  check "java-monolith: failsafe's -Dfailsafe.timeout=1 does not hide a sleeping failing integration test from make coverage, which fails on SleepIT across routes" \
    property_fails timeout-it write_sleep_test SleepIT coverage "failing tests: devkit.fixture.SleepIT" -Dfailsafe.timeout=1
  check "java-monolith: a module's own failsafe <forkedProcessTimeoutInSeconds> of 1, which kills the sleeping integration test's fork without a report, fails make coverage on the unfinished run" \
    own_timeout_fails it
  check "java-monolith: surefire's -Dsurefire.timeout=1 does not hide a sleeping failing test from make coverage, which fails on SleepTest across routes" \
    sleep_unit_fails
  check "java-monolith: a module's own surefire <forkedProcessTimeoutInSeconds> of 1, which kills the sleeping test's fork without a report, fails make coverage on the unfinished run" \
    own_timeout_fails test
  check "java-monolith: a failing integration test whose report a later failsafe execution writes over fails make coverage on Maven's log" \
    log_only_fails split
  check "java-monolith: a failing test below a linked target/ fails make coverage on Maven's log" \
    log_only_fails link
  check "java-monolith: an errored test below a linked target/ fails make coverage on Maven's log" \
    log_only_fails errored
  check "java-monolith: a sleeping test killed by the module's own timeout, its reportsDirectory outside target/, fails make coverage on Maven's log, its lines starting with a time" \
    log_only_fails timeout
  check "java-monolith: surefire's -Dsurefire.excludedEnvironmentVariables=PATH does not switch off a test enabled on PATH, which fails make test on EnvTest.envRed across routes" \
    property_fails env-test write_env_test EnvTest test "EnvTest.envRed" -Dsurefire.excludedEnvironmentVariables=PATH
  check "java-monolith: control: a module's own surefire <excludedEnvironmentVariables> of PATH switches the test enabled on PATH off, make test passing" \
    module_config_passes env-test write_env_test EnvTest test surefire "<excludedEnvironmentVariables>PATH</excludedEnvironmentVariables>"
  check "java-monolith: failsafe's -Dfailsafe.excludedEnvironmentVariables=PATH does not switch off an integration test enabled on PATH, which fails make test on EnvIT.envRed across routes" \
    property_fails env-it write_env_test EnvIT test "EnvIT.envRed" -Dfailsafe.excludedEnvironmentVariables=PATH
  check "java-monolith: control: a module's own failsafe <excludedEnvironmentVariables> of PATH switches the integration test enabled on PATH off, make test passing" \
    module_config_passes env-it write_env_test EnvIT test failsafe "<excludedEnvironmentVariables>PATH</excludedEnvironmentVariables>"
  for var in JAVA_TOOL_OPTIONS JDK_JAVA_OPTIONS _JAVA_OPTIONS; do
    check "java-monolith: the JUnit conditions and timeout parameters in $var do not weaken the tests, which fails make test on both CondTest methods and make coverage on CondTest" \
      jvm_var_fails "$var" test
    check "java-monolith: the JUnit conditions and timeout parameters in $var do not weaken the integration tests, which fails make test on both GreeterIT methods and make coverage on GreeterIT" \
      jvm_var_fails "$var" it
  done
  check "java-monolith: control: with a module's own surefire <excludedEnvironmentVariables> of FOO, the JUnit parameters in JAVA_TOOL_OPTIONS reach the fork and turn CondTest green, make test passing" \
    jvm_var_control JAVA_TOOL_OPTIONS test
  check "java-monolith: control: with a module's own failsafe <excludedEnvironmentVariables> of FOO, the JUnit parameters in JDK_JAVA_OPTIONS reach the fork and turn GreeterIT green, make test passing" \
    jvm_var_control JDK_JAVA_OPTIONS it
  check "java-monolith: a test that passes only where JAVA_TOOL_OPTIONS, JDK_JAVA_OPTIONS, _JAVA_OPTIONS, OPENJ9_JAVA_OPTIONS and IBM_JAVA_OPTIONS are unset in surefire's fork passes make lint and make test with all five set" \
    jvm_vars_dropped NoJvmVarsTest
  check "java-monolith: a test that passes only where those five are unset in failsafe's fork passes make lint and make test with all five set" \
    jvm_vars_dropped NoJvmVarsIT
  MAVEN_OPTS=-version check "java-monolith: -version in MAVEN_OPTS fails make test on the CondTest copy before Maven, naming the option and the variable" \
    make_says fail "$work/red-cond-test" test "refuses -version in MAVEN_OPTS"
  check "java-monolith: failsafe's -Dgroups and -DexcludedGroups do not leave out a tagged failing integration test, which fails make test on TaggedIT.fails and make coverage on TaggedIT across routes" \
    tagged_it_fails
  check "java-monolith: control: a module's own failsafe <excludedGroups> of red, or <groups> of none.Such, leaves the tagged failing integration test out, make test and make coverage passing" \
    tagged_it_control
}

negatives() {
  assert_helper_checks
  exempt="CPD's maxAllowedViolations" check "java-monolith: a duplicated block of 81 tokens fails make lint, CPD naming each place, and passes under -Dpmd-cpd.minTokens=100, and -Dcpd.skip does not silence it" \
    cpd_duplicate
  check "java-monolith: -Dcpd.ignoreAnnotations=true does not hide a duplicate whose annotations bring it over the minimum, which fails make lint across routes" \
    cpd_annotations_fails
  check "java-monolith: control: a module's own maven-pmd-plugin <ignoreAnnotations> of true hides a duplicate whose annotations bring it over the minimum, make lint passing" \
    cpd_annotations_control
  check "java-monolith: a Serializable class without a serialVersionUID fails make lint, until the module appends -Xlint:-serial and excludes SpotBugs' SE_NO_SERIALVERSIONID" \
    javac_lint serial 's/^import edu/import java.io.Serializable;\n\nimport edu/; s/^public final class Greeter {/public final class Greeter implements Serializable {/' \
    SE_NO_SERIALVERSIONID
  check "java-quarkus: a Serializable class without a serialVersionUID in api fails make lint, the Quarkus parent keeping the lints on" \
    quarkus_serial
  check "java-quarkus: a raw type in ui, whose Banner (a Vaadin component without a serialVersionUID and with a constructor calling an overridable method) passes make lint ONLY=ui on the Vaadin parent, fails it on javac's rawtypes lint under -Werror alone, naming the file and position" \
    ui_rawtypes
  check "java-quarkus: a public QuarkusTestProfile and a public QuarkusTestResourceLifecycleManager nested in a package-private test class of api pass PMD's PublicMemberInNonPublicType under make lint ONLY=api, while a public class beside them or in the profile fails" \
    quarkus_nested_public
  check "java-quarkus: an unused private field in ui still fails make lint ONLY=ui on PMD's UnusedPrivateField, the Vaadin ruleset keeping the kit's other rules" \
    ui_break pmd 's/^public class Banner extends Div {/&\n\n    private int unused;/' "Rule:UnusedPrivateField"
  check "java-quarkus: a method exposing an array field in ui still fails make lint ONLY=ui on SpotBugs' EI_EXPOSE_REP, which the Vaadin filter does not silence" \
    ui_break spotbugs 's/^public class Banner extends Div {/&\n\n    private final int[] sizes = { 1 };/; $ s/^}$/\n    \/**\n     * Returns the sizes.\n     *\n     * @return the sizes\n     *\/\n    public int[] sizes() {\n        return sizes;\n    }\n}/' "EI_EXPOSE_REP"
  check "java-quarkus: ui with devkit.spotbugs.filters reset fails make lint ONLY=ui on SpotBugs' SE_NO_SERIALVERSIONID and MC_OVERRIDABLE_METHOD_CALL_IN_CONSTRUCTOR, which the Vaadin filter silences" \
    ui_hook_off spotbugs devkit.spotbugs.filters= "SE_NO_SERIALVERSIONID" "MC_OVERRIDABLE_METHOD_CALL_IN_CONSTRUCTOR"
  check "java-quarkus: ui with devkit.pmd.ruleset reset to the kit's ruleset fails make lint ONLY=ui on PMD's ConstructorCallsOverridableMethod, which the Vaadin ruleset drops" \
    ui_hook_off pmd devkit.pmd.ruleset=pmd-ruleset.xml "Rule:ConstructorCallsOverridableMethod"
  check "java-quarkus: ui's own pmd-ruleset.xml referencing ui/target/devkit/pmd-ruleset-vaadin.xml drops a further PMD rule from make lint ONLY=ui, ConstructorCallsOverridableMethod staying dropped and the other rules in force" \
    ui_pmd_recipe
  check "java-quarkus: ui on the Quarkus parent instead of the Vaadin one fails make lint ONLY=ui on javac's serial lint" \
    ui_on_quarkus_parent
  check "java-monolith: a constructor calling an overridable method fails make lint, until the module appends -Xlint:-this-escape, excludes SpotBugs' MC_OVERRIDABLE_METHOD_CALL_IN_CONSTRUCTOR and drops PMD's ConstructorCallsOverridableMethod through its own pmd-ruleset.xml" \
    javac_lint this-escape 's/^public final class Greeter {/public class Greeter {\n\n    \/** Greets once on construction. *\/\n    public Greeter() {\n        greet("x");\n    }/' \
    MC_OVERRIDABLE_METHOD_CALL_IN_CONSTRUCTOR "" ConstructorCallsOverridableMethod 'devkit.fixture.Greeter#greet(java.lang.String)'
  check "java-monolith: the module's own pmd-ruleset.xml keeps PMD's other rules and pmd.extraAssertMethodNames in force" \
    pmd_recipe_keeps
  check "java-multimodule: a module's own pmd-ruleset.xml referencing <module dir>/target/devkit/pmd-ruleset.xml drops a PMD rule from make lint and make lint ONLY=app, keeping the module's pmd.extraAssertMethodNames, and the tool-named annotations check reading app alone" \
    pmd_module_recipe
  check "java-multimodule: the tool-named annotations check in make lint ONLY=app passes with a library jar on app's class path, and fails, naming each, on a class of app that uses an inherited member annotation SuppressWarnings of the library and its repeatable annotation twice, the container being named NullUnmarked, the other gates passing, and make test ONLY=app passes before that class, skipping the unused-method check, and fails on it with the same lines" \
    tool_named_lint
  check "java-monolith: a constructor handing this out to a static list fails make lint, which SpotBugs does not report, until the module appends -Xlint:-this-escape" \
    javac_lint this-escape 's/^import edu/import java.util.ArrayList;\nimport java.util.List;\n\nimport edu/; s/^public final class Greeter {/public class Greeter {\n\n    private static final List<Object> SEEN = new ArrayList<>();\n\n    \/** Registers itself on construction. *\/\n    public Greeter() {\n        SEEN.add(this);\n    }/' \
    "" this-escape-handed
  check "java-monolith: checkstyle-xpath-suppressions.xml suppresses a violation make lint reports" \
    xpath_suppression
  check "java-monolith: find-sec-bugs runs: an XML parser open to external entities and a JBoss Logging or Quarkus Log call of an untrusted value fail make lint, also as the format of a long overload and not under a constant format with a long, the JAX-RS endpoint marker excluded, with no analysis error" \
    find_sec_bugs
  check "java-monolith: find-sec-bugs' taint file from the environment, declaring a helper SAFE, does not hide its COMMAND_INJECTION, which fails make lint, while the module's own entry naming it passes" \
    findsecbugs_env runner findsecbugs_runner_sources findsecbugs.taint.customconfigfile "$work/findsecbugs-runner.options" COMMAND_INJECTION
  check "java-monolith: find-sec-bugs' taintedmainargument=false from the environment does not hide a COMMAND_INJECTION of a main method's argument, which fails make lint, while the module's own entry passes" \
    findsecbugs_env args findsecbugs_args_sources findsecbugs.taint.taintedmainargument false COMMAND_INJECTION
  check "java-monolith: find-sec-bugs' workaroundvisitinvokedynamic=true from the environment does not hide a COMMAND_INJECTION of a concatenated int, which fails make lint, while the module's own entry passes" \
    findsecbugs_env concat findsecbugs_concat_sources findsecbugs.taint.workaroundvisitinvokedynamic true COMMAND_INJECTION
  check "java-monolith: find-sec-bugs' JSTL file from the environment, declaring every expression safe, does not hide an XSS_JSP_PRINT, which fails make lint, while the module's own entry naming it passes" \
    findsecbugs_env jstl findsecbugs_jstl_sources findsecbugs.jstlsafe.customregexfile "$work/findsecbugs-jstl.options" XSS_JSP_PRINT
  local main=src/main/java/devkit/fixture/Greeter.java
  local test=src/test/java/devkit/fixture/GreeterTest.java indent='s/^    public/  public/'
  negative format lint "format violations" "$main" "$indent"
  check "java-monolith: make format fixes a format break" formatted "$main" "$indent"
  check "java-monolith: imports of java, org and jakarta in the order before jakarta joined it fail make lint, and make format puts jakarta after java" \
    jakarta_order
  MAVEN_ARGS="-Dspotless.skip=true -Dspotless.check.skip=true" check "java-monolith: -Dspotless.skip and -Dspotless.check.skip do not silence Spotless, which fails make lint" \
    make_says fail "$work/negative-format" lint "format violations"
  negative preserve-stack-trace lint "Rule:PreserveStackTrace" "$main" "$(catch_without_cause)"
  MAVEN_ARGS=-Dpmd.skip=true check "java-monolith: -Dpmd.skip does not silence PMD, which fails make lint" \
    make_says fail "$work/negative-preserve-stack-trace" lint "Rule:PreserveStackTrace"
  negative cyclomatic-complexity lint "Rule:CyclomaticComplexity" "$main" "$(many_branches)"
  negative catch-throwable lint "Rule:AvoidCatchingGenericException" "$main" 's/final RuntimeException e/final Throwable e/'
  local fqcn='s/return name\./return java.util.Objects.requireNonNull(name)./'
  negative checkstyle lint "fully qualified class names (FQCN)" "$main" "$fqcn"
  MAVEN_ARGS=-Dcheckstyle.skip=true check "java-monolith: -Dcheckstyle.skip does not silence Checkstyle, which fails make lint" \
    make_says fail "$work/negative-checkstyle" lint "fully qualified class names (FQCN)"
  MAVEN_ARGS=-Dcheckstyle.skip=true check "java-monolith: -Dcheckstyle.skip does not silence Checkstyle's bound execution, which fails make test" \
    make_says fail "$work/negative-checkstyle" test "fully qualified class names (FQCN)"
  # A fresh copy: with skipExec the check reads the previous run's result file, which a copy that
  # has already failed would hold.
  edited "$work/negative-checkstyle-skipexec" "$main" "$fqcn"
  MAVEN_ARGS=-Dcheckstyle.skipExec=true check "java-monolith: -Dcheckstyle.skipExec on a clean copy does not silence Checkstyle, which fails make lint" \
    make_says fail "$work/negative-checkstyle-skipexec" lint "fully qualified class names (FQCN)"
  edited "$work/negative-checkstyle-pom-skip" "$main" "$fqcn"
  sed_into "$work/negative-checkstyle-pom-skip/pom.xml" 's|<maven.compiler.release>|<checkstyle.skip>true</checkstyle.skip>\n    &|'
  check "java-monolith: a checkstyle.skip property in the pom does not silence Checkstyle, which fails make lint" \
    make_says fail "$work/negative-checkstyle-pom-skip" lint "fully qualified class names (FQCN)"
  # The module's own opt-out, which the contract names: a redeclared plugin with <skip> and no version.
  edited "$work/checkstyle-opt-out" "$main" "$fqcn"
  sed_into "$work/checkstyle-opt-out/pom.xml" 's|</project>|  <build><plugins><plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-checkstyle-plugin</artifactId><configuration><skip>true</skip></configuration></plugin></plugins></build>\n&|'
  check "java-monolith: a module that redeclares maven-checkstyle-plugin with <skip>true</skip> still opts out of Checkstyle under make lint" \
    make_says pass "$work/checkstyle-opt-out" lint
  # exempt: weaken_files copies its SpotBugs report.
  exempt=. negative spotbugs lint "DM_CONVERT_CASE" "$main" '/@SuppressFBWarnings/d; /^import edu/,+1d'
  MAVEN_ARGS=-Dspotbugs.skip=true check "java-monolith: -Dspotbugs.skip does not silence SpotBugs, which fails make lint" \
    make_says fail "$work/negative-spotbugs" lint "DM_CONVERT_CASE"
  # make lint passes -Dmaven.test.skip=false and the parent pins the compiler's skipMain, so neither a test nor
  # a main source escapes javac -Werror, Error Prone and NullAway; the asserted symbol appears only when that
  # source is compiled (without the pin, the main compile is skipped and test-compile fails on GreeterTest).
  edited "$work/negative-test-compile" "$test" 's/assertEquals("Hello, world", greeter.greet(" "));/greeter.noSuchMethodXyz();/'
  MAVEN_ARGS=-Dmaven.test.skip=true check "java-monolith: -Dmaven.test.skip does not skip test-compile under make lint, which fails on a test that does not compile" \
    make_says fail "$work/negative-test-compile" lint "noSuchMethodXyz"
  edited "$work/negative-main-compile" "$main" 's/return name\.toLowerCase/return undefinedSymbolXyz + name.toLowerCase/'
  MAVEN_ARGS=-Dmaven.main.skip=true check "java-monolith: -Dmaven.main.skip does not skip compiling the main sources under make lint, which fails on a main source that does not compile" \
    make_says fail "$work/negative-main-compile" lint "undefinedSymbolXyz"
  negative project-checkstyle lint "Fixture project rule" "$main" \
    "$checkstyle_project_break_sed"
  # GreeterTest imports the banned class too; only its suppression lets lint pass.
  negative suppression lint "Fixture project rule" checkstyle-suppressions.xml '/FixtureObjects/d'
  # The shared config bans a NullAway suppression in main sources and exempts src/test, with no
  # line in the fixture's checkstyle-suppressions.xml.
  negative nullaway-suppression lint "Do not suppress NullAway" "$main" \
    's/^public final class/@SuppressWarnings("NullAway")\n&/'
  # The parent's excluded field annotations are why InjectedFieldTest compiles: without them NullAway reports each
  # field the Quarkus test extension injects (@TempDir stays excluded by NullAway's own defaults).
  edited "$work/negative-nullaway-excluded-field-annotations" pom.xml \
    's|^    <revision>.*|&\n    <nullaway.excluded.field.annotations>none.Such</nullaway.excluded.field.annotations>|'
  check "java-monolith: without the parent's nullaway.excluded.field.annotations each field the Quarkus test extension injects fails make test" \
    make_says fail "$work/negative-nullaway-excluded-field-annotations" test "[NullAway] @NonNull field 'mocked' not initialized" \
    "[NullAway] @NonNull field 'spied' not initialized" "[NullAway] @NonNull field 'url' not initialized"
  # The exemption is of the checkout's own src/test, not of an ancestor directory named so.
  check "java-monolith: a NullAway suppression in a main source fails make lint in a checkout below a src/test directory" \
    nullaway_below_src_test "$main"
  edited "$work/nullaway-in-tests" "$test" 's/^    @Test$/    @SuppressWarnings("NullAway")\n&/'
  check "java-monolith: a NullAway suppression in a test source passes make lint" \
    nullaway_in_tests "$work/nullaway-in-tests" "$test"
  # The blank-name branch goes untested; the test itself still passes.
  negative coverage test "Coverage checks have not been met" "$test" \
    's/greet(" ")/greet("world")/'
  # An emptied minimum fails as Maven builds the plugin's configuration, before any coverage is read.
  MAVEN_ARGS=-Djacoco.check.lineMinimum= check "java-monolith: an emptied jacoco.check.lineMinimum fails make test, the plugin refusing the blank minimum" \
    make_says fail "$work/negative-coverage" test "for parameter minimum"
  # A failing test fails make coverage, which names its class.
  negative red-test coverage "failing tests: devkit.fixture.GreeterTest" "$test" 's/"Hello, Ada"/"Hello, Bob"/'
  # The scripts pass the three -D...=false on the command line, so neither MAVEN_ARGS, .mvn/maven.config
  # nor a pom property skips the red test under make test or make coverage.
  MAVEN_ARGS=-DskipTests=true check "java-monolith: -DskipTests does not skip the tests under make test" \
    make_says fail "$work/negative-red-test" test "GreeterTest"
  printf -- '-Dmaven.test.skip=true\n' >"$work/negative-red-test/.mvn/maven.config"
  check "java-monolith: -Dmaven.test.skip in .mvn/maven.config does not skip the tests under make test" \
    make_says fail "$work/negative-red-test" test "GreeterTest"
  rm "$work/negative-red-test/.mvn/maven.config"
  # With jacoco.check.skip the coverage-data rule no longer fails a run whose tests were skipped.
  MAVEN_ARGS="-Dmaven.test.skip.exec=true -Djacoco.check.skip=true" check "java-monolith: -Dmaven.test.skip.exec with jacoco.check.skip does not skip the tests under make test" \
    make_says fail "$work/negative-red-test" test "GreeterTest"
  # coverage.sh backdates its marker a second, so a report the make test just wrote could count.
  rm -rf "$work/negative-red-test/target"
  MAVEN_ARGS=-DskipTests=true check "java-monolith: -DskipTests does not skip the tests under make coverage" \
    make_says fail "$work/negative-red-test" coverage "failing tests: devkit.fixture.GreeterTest"
  rm -rf "$work/negative-red-test/target" # as above
  printf -- '-Dmaven.test.skip=true\n-Dmaven.test.skip.exec=true\n' >"$work/negative-red-test/.mvn/maven.config"
  check "java-monolith: -Dmaven.test.skip and -Dmaven.test.skip.exec in .mvn/maven.config do not skip the tests under make coverage" \
    make_says fail "$work/negative-red-test" coverage "failing tests: devkit.fixture.GreeterTest"
  rm "$work/negative-red-test/.mvn/maven.config"
  edited "$work/negative-red-test-pom-skip" "$test" 's/"Hello, Ada"/"Hello, Bob"/'
  sed_into "$work/negative-red-test-pom-skip/pom.xml" 's|<maven.compiler.release>|<skipTests>true</skipTests>\n    <maven.test.skip>true</maven.test.skip>\n    <maven.test.skip.exec>true</maven.test.skip.exec>\n    &|'
  check "java-monolith: skipTests, maven.test.skip and maven.test.skip.exec properties in the pom do not skip the tests under make test" \
    make_says fail "$work/negative-red-test-pom-skip" test "GreeterTest"
  # The parent pins the gates' thresholds and selectors, the unset ones included, and the targets force the unset
  # selectors and the project directory too (scripts/lib/forced_args.sh): no route sets one to weaken a gate. Each case
  # sets every weakening of its gate at once, so it passes its break if any single value regressed; one held both ways
  # only once both have, and pins_forced (config_checks) fails when either goes. Files the values name sit in
  # $work/weaken. The next two checks are exempt: a case naming a file they write would still pass without it.
  exempt=. check "java-monolith: the files the weakening values name are written" \
    weaken_files
  exempt=. check "java-monolith: the PostDiscoveryFilter, the exiting SpotBugs agent and the exiting SpotBugs detector the weakening values name compile and jar" \
    weaken_jars
  local w=$work/weaken
  spotbugs_extra=("-Dspotbugs.excludeBugsFile=$w/exclude-bugs.xml" "-Dspotbugs.excludeBugsFiles=$w/exclude-bugs.xml"
    "-Dspotbugs.userPrefs=$w/spotbugs.prefs" "-Dspotbugs.jvmArgs=-javaagent:$w/exit-agent.jar"
    "-Dspotbugs.pluginList=$w/exit-plugin.jar")
  local cs=(-Dcheckstyle.failOnViolation=false -Dcheckstyle.maxAllowedViolations=99 -Dcheckstyle.violationSeverity=fatal
    '-Dcheckstyle.includes=**/Nothing.java' '-Dcheckstyle.excludes=**/Greeter.java' -Dcheckstyle.violation.ignore=FullyQualifiedName
    "-Dcheckstyle.suppressions.location=$w/suppress-all.xml" "-Dcheckstyle.config.location=$w/checkstyle-empty.xml" -Dcheckstyle.output.format=)
  MAVEN_ARGS="${cs[*]}" check "java-monolith: Checkstyle's failOnViolation, maxAllowedViolations, violationSeverity, includes, excludes, violation.ignore, suppressions.location, config.location and output.format do not weaken it, which fails make lint" \
    make_says fail "$work/negative-checkstyle" lint "fully qualified class names (FQCN)"
  MAVEN_ARGS=-Dcheckstyle.failOnViolation=false check "java-monolith: -Dcheckstyle.failOnViolation does not weaken Checkstyle's bound execution, which fails make test" \
    make_says fail "$work/negative-checkstyle" test "fully qualified class names (FQCN)"
  check "java-monolith: Checkstyle's output.format= does not weaken the shared rules, which fails make lint on a clean copy across routes" \
    checkstyle_output_format fqcn
  check "java-monolith: Checkstyle's output.format= does not weaken the project's rule, which fails make lint on a clean copy across routes" \
    checkstyle_output_format project
  check "java-monolith: Checkstyle's output.format= does not weaken the shared rules, which fails make lint on a pre-built copy across routes" \
    checkstyle_output_format fqcn prebuilt
  check "java-monolith: Checkstyle's output.format= does not weaken the project's rule, which fails make lint on a pre-built copy across routes" \
    checkstyle_output_format project prebuilt
  check "java-monolith: Checkstyle breaks that the module's own <suppressionsLocation> hid from make test fail on the same target/ once that is removed: a shared rule's under make lint and make test, a project rule's under make lint" \
    checkstyle_stale
  check "java-monolith: Checkstyle's includeResources, resourceIncludes and resourceExcludes do not weaken it on main resources, which fails make lint across routes" \
    checkstyle_resources main
  check "java-monolith: Checkstyle's includeTestResources, resourceIncludes and resourceExcludes do not weaken it on test resources, which fails make lint across routes" \
    checkstyle_resources test
  check "java-monolith: Checkstyle's excludeGeneratedSources=true does not weaken it on generated sources under target/generated-sources/annotations, which fails make lint across routes, while the module's own configuration passes" \
    checkstyle_generated_checks
  check "java-monolith: maven.compiler.proc=only does not leave a module without tests, but with an annotation processor, uncompiled: SpotBugs' EI_EXPOSE_REP fails make lint across routes" \
    compiler_proc pinned
  check "java-monolith: control: a module's own maven-compiler-plugin <proc> of only compiles no class, so make lint passes on the same SpotBugs break" \
    compiler_proc own
  MAVEN_ARGS="-Dspotbugs.failOnError=false -Dspotbugs.failThreshold=High -Dspotbugs.maxAllowedViolations=99 -Dspotbugs.maxRank=1 -Dspotbugs.effort=Min -Dspotbugs.threshold=High -Dspotbugs.onlyAnalyze=none.Such -Dspotbugs.visitors=FindReturnRef -Dspotbugs.omitVisitors=DumbMethods -Dspotbugs.chooseVisitors=-DumbMethods -Dspotbugs.includeFilterFile=$w/include-none.xml -Dspotbugs.includeFilterFiles=$w/include-none.xml -Dspotbugs.excludeFilterFile=$w/exclude-all.xml -Dspotbugs.excludeFilterFiles=$w/exclude-all.xml ${spotbugs_extra[*]}" \
    check "java-monolith: SpotBugs' failOnError, failThreshold, maxAllowedViolations, maxRank, effort, threshold, onlyAnalyze, visitors, filter files, excludeFilterFile, excludeBugs files, userPrefs, jvmArgs and pluginList do not weaken it, which fails make lint" \
    make_says fail "$work/negative-spotbugs" lint "DM_CONVERT_CASE"
  check "java-monolith: SpotBugs' excludeBugsFile, excludeBugsFiles, userPrefs, jvmArgs and pluginList do not weaken it, which fails make lint across routes" \
    spotbugs_extra_weakenings "${spotbugs_extra[@]}"
  check "java-monolith: a module's own spotbugs-maven-plugin <excludeFilterFiles>, written as nested elements, applies: make lint passes on the SpotBugs break" \
    spotbugs_module_config filter-files excludeFilterFiles "<excludeFilterFile>$w/exclude-all.xml</excludeFilterFile>" break
  check "java-monolith: SpotBugs' -Dspotbugs.effort=Min does not lower the effort to Min, which fails make lint on NP_NULL_ON_SOME_PATH across routes" \
    spotbugs_effort_pinned
  check "java-monolith: control: a module's own spotbugs-maven-plugin <effort> of Min makes SpotBugs miss NP_NULL_ON_SOME_PATH, make lint passing" \
    spotbugs_module_config effort-min effort Min effort
  check "java-monolith: control: a module's own spotbugs-maven-plugin <jvmArgs> naming the exiting agent makes SpotBugs report nothing, make lint passing" \
    spotbugs_module_config agent jvmArgs "-javaagent:$w/exit-agent.jar" break
  check "java-monolith: control: a module's own spotbugs-maven-plugin <pluginList> naming the exiting detector makes SpotBugs report nothing, make lint passing" \
    spotbugs_module_config detector pluginList "$w/exit-plugin.jar" break
  check "java-monolith: a module's own spotbugs-maven-plugin <jvmArgs> passes make lint" \
    spotbugs_module_config jvmargs jvmArgs -Xmx512m
  exempt='naming that forged cache' check "java-monolith: -Dpmd.analysisCache and -Dpmd.analysisCacheLocation naming a forged cache with 0 violations do not weaken PMD, which fails make lint across routes" \
    pmd_cache_forge
  check "java-monolith: -Dpmd.analysisCacheLocation naming that forged cache does not weaken PMD in a module that opts into analysisCache, whose own location silences it, which fails make lint across routes" \
    pmd_cache_location_pin
  check "java-monolith: -Dmaven.compiler.outputDirectory does not send the compile away from target/classes, so SpotBugs still fails make lint on a pre-built target/ across routes" \
    compiler_outdir_pinned
  check "java-monolith: control: a module's own default-compile <outputDirectory> sends the compile elsewhere, so SpotBugs reads the pre-built classes and make lint passes" \
    compiler_outdir_control
  check "java-monolith: -Dmaven.compiler.debuglevel=source does not drop the line number table, so JaCoCo's line minimum still fails make test on an untested method across routes" \
    compiler_debuglevel_pinned
  check "java-monolith: control: a module's own compiler <debuglevel> of source drops the line number table, so make test passes on an untested method" \
    compiler_debuglevel_control
  check "java-monolith: Checkstyle's output.file, SpotBugs' outputXmlFilename and PMD's rulesetsTargetDirectory pointed outside target/ leave make lint's reports in target/ across routes" \
    output_paths_pinned
  check "java-multimodule: -Daggregate=true does not let root PMD settings mask a submodule violation, which fails make lint across routes" \
    pmd_aggregate_check
  check "java-multimodule: control: the root's own <aggregate>true</aggregate> lets its PMD settings mask a submodule violation, make lint passing" \
    pmd_aggregate_control
  check "java-monolith: after a clean build, compiler useIncrementalCompilation=false and lastModGranularityMs=999999999 do not let a stale target/ hide a deprecated method its callers use, which fails make lint on -Werror across routes" \
    compiler_stale deprecation
  check "java-monolith: after a clean build, compiler useIncrementalCompilation=false and lastModGranularityMs=999999999 do not let a stale target/ hide an unused local, which fails make lint on Error Prone's UnnamedVariable across routes" \
    compiler_stale unnamed
  # The marker XYZZY is not PMD's default, so the break fails until suppressMarker would name it.
  negative pmd-marker lint "Rule:PreserveStackTrace" "$main" "$(catch_without_cause); s/throw new IllegalArgumentException(\"bad number\");/& \/\/ XYZZY/"
  MAVEN_ARGS="-Dpmd.failurePriority=1 -Dpmd.maxAllowedViolations=99 -Dpmd.excludeFromFailureFile=$w/pmd-exclude.properties -DminimumPriority=1 -Dpmd.suppressMarker=XYZZY -Dpmd.failOnViolation=false" \
    check "java-monolith: PMD's failurePriority, maxAllowedViolations, excludeFromFailureFile, minimumPriority and suppressMarker do not weaken it, nor does -Dpmd.failOnViolation=false, which fails make lint" \
    make_says fail "$work/negative-pmd-marker" lint "Rule:PreserveStackTrace"
  check "java-monolith: -Dpmd.skipPmdError=true does not let a file PMD cannot process pass, which fails make lint across routes" \
    pmd_error_fails
  check "java-monolith: control: a module's own maven-pmd-plugin <skipPmdError> of true passes make lint over a file PMD cannot process, with a warning, and a PMD break in another class still fails it" \
    pmd_error_control
  MAVEN_ARGS="-Dpmd.maxAllowedViolations=99 -Dpmd.excludeFromFailureFile=$w/cpd-exclude.properties -Dcpd.failOnViolation=false" \
    check "java-monolith: CPD's maxAllowedViolations, excludeFromFailureFile and failOnViolation do not weaken it, which fails make lint" \
    make_says fail "$work/negative-cpd" lint "CPD Failure: Found"
  negative fmt-import lint "format violations" "$main" \
    's/^import edu.umd.cs.findbugs.annotations.SuppressFBWarnings;$/&\nimport java.util.Locale;/; s/^}$/\n    \/** Returns the root locale. *\/\n    public Locale locale() {\n        return Locale.ROOT;\n    }\n}/'
  MAVEN_ARGS=-DspotlessFiles=nothing-matches check "java-monolith: -DspotlessFiles does not weaken Spotless, which fails make lint" \
    make_says fail "$work/negative-fmt-import" lint "format violations"
  check "java-monolith: -DratchetFrom=HEAD and the pom's own <ratchetFrom> do not weaken Spotless: make lint fails on a format break HEAD holds, and make format undoes it" \
    spotless_ratchet
  check "java-monolith: under a bare mvn, the bound spotless-check ignores -DspotlessFiles, and spotless:apply formats only the file it names" \
    spotless_files_bare
  check "java-monolith: once eclipse-formatter.xml changes, make lint fails on Greeter.java, and make format reformats it, each on the target/ a passing make lint left" \
    spotless_stale
  # javac prints localized messages: -Werror and the file name are what the output holds in any locale.
  negative rawtypes lint "-Werror" "$main" \
    's/^import edu/import java.util.ArrayList;\nimport java.util.List;\n\nimport edu/; s/^}$/\n    \/** Returns a raw list. *\/\n    public List<?> raw() {\n        return new ArrayList();\n    }\n}/'
  MAVEN_ARGS="-Dmaven.compiler.showWarnings=false -Dmaven.compiler.fork=true -Dmaven.compiler.executable=$w/javac" \
    check "java-monolith: a forked javac wrapper that drops -Werror and Error Prone, with showWarnings off, does not weaken the compiler, which fails make lint" \
    make_says fail "$work/negative-rawtypes" lint "-Werror" "Greeter.java:["
  MAVEN_ARGS=-Dmaven.compiler.failOnError=false check "java-monolith: -Dmaven.compiler.failOnError does not weaken the compiler, which fails make lint on a main source that does not compile" \
    make_says fail "$work/negative-main-compile" lint "undefinedSymbolXyz"
  # A second, red test class; GreeterTest keeps the coverage.
  red_test_copy "$work/negative-red-test2"
  check "java-monolith: a failing RedTest beside GreeterTest fails make test" \
    make_says fail "$work/negative-red-test2" test "RedTest"
  MAVEN_ARGS="-Dmaven.test.failure.ignore=true -Dtest=!RedTest -Dsurefire.excludes=**/RedTest.java -Dsurefire.excludesFile=$w/redtest-excludes.txt -Dsurefire.includesFile=$w/greetertest-includes.txt -Dgroups=none.Such -Dsurefire.excludeJUnit5Engines=junit-jupiter -DexcludedGroups=red -Dsurefire.includes=**/GreeterTest.java,**/InjectedFieldTest.java -Dsurefire.includeJUnit5Engines=no-such-engine" \
    check "java-monolith: maven.test.failure.ignore and surefire's test, excludes, includes, excludesFile, includesFile, groups, excludedGroups, excludeJUnit5Engines and includeJUnit5Engines do not weaken the tests, which fail make test on RedTest.fails" \
    make_says fail "$work/negative-red-test2" test "RedTest.fails"
  rm -rf "$work/negative-red-test/target" # the make coverage above left its reports
  MAVEN_ARGS=-DdisableXmlReport=true check "java-monolith: -DdisableXmlReport does not hide a failing test from make coverage, which fails" \
    make_says fail "$work/negative-red-test" coverage "failing tests: devkit.fixture.GreeterTest"
  red_it_copy "$work/negative-it-red"
  check "java-monolith: a failing GreeterIT with the integration tests on fails make test" \
    make_says fail "$work/negative-it-red" test "GreeterIT"
  MAVEN_ARGS="-Dmaven.test.failure.ignore=true -Dit.test=NoSuchIT -Dfailsafe.failIfNoSpecifiedTests=false -Dfailsafe.excludes=**/GreeterIT.java -Dfailsafe.includes=**/NoSuchIT.java -Dfailsafe.excludeJUnit5Engines=junit-jupiter -Dfailsafe.includeJUnit5Engines=no-such-engine -Dfailsafe.excludesFile=$w/greeterit-excludes.txt -Dfailsafe.includesFile=$w/nosuchit-includes.txt" \
    check "java-monolith: maven.test.failure.ignore and failsafe's it.test (with failIfNoSpecifiedTests off, so that it does not fail the build by itself), excludes, includes, excludeJUnit5Engines, includeJUnit5Engines, excludesFile and includesFile do not weaken the integration tests, which fail make test on GreeterIT.greetsByName" \
    make_says fail "$work/negative-it-red" test "GreeterIT.greetsByName"
  rm -rf "$work/negative-it-red/target" # the make test above left its reports
  MAVEN_ARGS=-DdisableXmlReport=true check "java-monolith: -DdisableXmlReport does not hide a failing integration test from make coverage, which fails" \
    make_says fail "$work/negative-it-red" coverage "failing tests: devkit.fixture.GreeterIT"
  check "java-monolith: surefire's and failsafe's runLastFailed after a green make test do not skip a test that has turned red, which fails make test on GreeterIT and then GreeterTest" \
    last_failed
  check "java-monolith: control: a module's own surefire or failsafe <runLastFailed> of true after a green make test lets a test or an integration test that has turned red pass make test" \
    last_failed_control
  rm -rf "$work/negative-coverage/target" # its jacoco.exec would fail JaCoCo's check without the agent too
  MAVEN_ARGS=-Djacoco.skip=true check "java-monolith: -Djacoco.skip does not weaken JaCoCo's check, which fails make test" \
    make_says fail "$work/negative-coverage" test "Coverage checks have not been met"
  MAVEN_ARGS=-Djacoco.haltOnFailure=false check "java-monolith: -Djacoco.haltOnFailure does not weaken JaCoCo's check, which fails make test" \
    make_says fail "$work/negative-coverage" test "Coverage checks have not been met"
  check "java-multimodule: a dependency under a forbidden license still fails make test with every license selector, merge file and override file of the weakening list, failOnBlacklist and excludedGroups set, a -Dlicense.includedLicenses fails the build on the parent's list, and licenseMergesUrl and overrideUrl fail the build" \
    license_forbidden
  check "java-multimodule: a license-less dependency still fails make test beside a -Dlicense.missingFile that declares it, also under -Dlicense.failOnMissing=false, and passes once the module commits src/license/THIRD-PARTY.properties; -Dlicense.useMissingFile writes none" \
    license_missing
  license_weakening_checks
  check "java-multimodule: -Dlicense.fileTemplate naming a template that writes app's license override file does not let a forbidden license pass the full reactor's make test, which fails across routes" \
    license_template_pinned
  check "java-multimodule: control: core's own add-third-party <fileTemplate> naming that template writes app's license override file, so the full reactor's make test passes" \
    license_template_control
  surefire_failsafe_checks
  # The same weakenings through the other routes: a committed .mvn/maven.config and the pom's properties.
  : "$work/weaken" # cs names files there, which java_list's KEYs do not see through a variable
  printf '%s\n' "${cs[@]}" >"$work/negative-checkstyle/.mvn/maven.config"
  check "java-monolith: Checkstyle's weakening values in .mvn/maven.config do not weaken it, which fails make lint" \
    make_says fail "$work/negative-checkstyle" lint "fully qualified class names (FQCN)"
  rm "$work/negative-checkstyle/.mvn/maven.config"
  spotbugs_break "$work/negative-spotbugs-pom" # negative spotbugs' break, without its control run
  pom_props "$work/negative-spotbugs-pom" spotbugs.failOnError=false spotbugs.failThreshold=High spotbugs.maxAllowedViolations=99 spotbugs.maxRank=1
  check "java-monolith: SpotBugs' thresholds as properties in the pom do not weaken it, which fails make lint" \
    make_says fail "$work/negative-spotbugs-pom" lint "DM_CONVERT_CASE"
  printf '%s\n' -Dtest=!RedTest '-Dsurefire.excludes=**/RedTest.java' -Dgroups=none.Such >"$work/negative-red-test2/.mvn/maven.config"
  check "java-monolith: surefire's test, excludes and groups in .mvn/maven.config do not weaken the tests, which fail make test" \
    make_says fail "$work/negative-red-test2" test "RedTest"
  rm "$work/negative-red-test2/.mvn/maven.config"
  red_test_copy "$work/negative-red-test2-pom"
  pom_props "$work/negative-red-test2-pom" test='!RedTest' 'surefire.excludes=**/RedTest.java' groups=none.Such "surefire.excludesFile=$work/weaken/redtest-excludes.txt"
  check "java-monolith: surefire's test, excludes, excludesFile and groups as properties in the pom do not weaken the tests, which fail make test" \
    make_says fail "$work/negative-red-test2-pom" test "RedTest"
  # The module's own opt-out, which the contract names: a redeclared plugin with its own configuration replaces the
  # parent's pin, an empty one as a literal, and beats the forced -D.
  edited "$work/checkstyle-excludes-opt-out" "$main" "$fqcn"
  sed_into "$work/checkstyle-excludes-opt-out/pom.xml" 's|</project>|  <build><plugins><plugin><artifactId>maven-checkstyle-plugin</artifactId><configuration><excludes>**/Greeter.java</excludes></configuration></plugin></plugins></build>\n&|'
  check "java-monolith: a module that redeclares maven-checkstyle-plugin with its own excludes passes make lint on a Checkstyle break, which neither the parent's empty <excludes> nor the forced -Dcheckstyle.excludes undoes" \
    make_says pass "$work/checkstyle-excludes-opt-out" lint
  # The derived parents' hooks are no override points: each rule sits in its own execution, and the first to fail
  # ends the build, so each has a case.
  MAVEN_ARGS="-Ddevkit.spotbugs.filters=,$w/exclude-all.xml" check "java-monolith: -Ddevkit.spotbugs.filters naming a filter file fails make lint at validate, saying so" \
    make_says fail "$work/negative-spotbugs" lint "devkit.spotbugs.filters holds the SpotBugs filters"
  exempt='devkit-pmd-ruleset hook' check "java-monolith: -Ddevkit.pmd.ruleset naming a ruleset of the project fails make lint at validate, saying so" \
    hook_pmd_ruleset
  local bypass route
  for bypass in skip=true fail=false skipRules=requireProperty rules=alwaysPass; do # the enforcer's own switches
    MAVEN_ARGS="-Denforcer.$bypass -Ddevkit.pmd.ruleset=../../empty-ruleset.xml" check "java-monolith: -Denforcer.$bypass does not silence the devkit-pmd-ruleset hook" \
      make_says fail "$work/hook-pmd-ruleset" lint "devkit.pmd.ruleset names the PMD ruleset"
    MAVEN_ARGS="-Denforcer.$bypass -Ddevkit.spotbugs.filters=,$w/exclude-all.xml" check "java-monolith: -Denforcer.$bypass does not silence the devkit-spotbugs-filters hook" \
      make_says fail "$work/negative-spotbugs" lint "devkit.spotbugs.filters holds the SpotBugs filters"
  done
  # pmd.extraAssertMethodNames is written unescaped into devkit's PMD ruleset: the devkit-pmd-assert-names rule refuses
  # anything but names, whatever route sets it and whichever of the enforcer's switches comes with it.
  edited "$work/assert-names" "$main" "$(catch_without_cause)"
  MAVEN_ARGS='-Dpmd.extraAssertMethodNames=a<b' check "java-monolith: a pmd.extraAssertMethodNames with an angle bracket in MAVEN_ARGS fails make lint, naming the property" \
    make_says fail "$work/assert-names" lint "$assert_names_text"
  printf '%s\n' "-Dpmd.extraAssertMethodNames='$assert_names_raw'" >"$work/assert-names/.mvn/maven.config"
  check "java-monolith: a pmd.extraAssertMethodNames of quotes and angle brackets that would rewrite the ruleset, in .mvn/maven.config, fails make lint, naming the property" \
    make_says fail "$work/assert-names" lint "$assert_names_text"
  check "java-monolith: the same value as an XML-escaped pom property fails make lint, naming the property" assert_names_pom
  for bypass in skip=true fail=false skipRules=requireProperty rules=alwaysPass; do # the enforcer's own switches
    MAVEN_ARGS=-Denforcer.$bypass check "java-monolith: -Denforcer.$bypass does not silence the devkit-pmd-assert-names rule" \
      make_says fail "$work/assert-names" lint "$assert_names_text"
  done
  # The targets force -Dmaven.multiModuleProjectDirectory to the project directory, so no route points the gates at
  # a copy of devkit's configuration elsewhere: this copy's ruleset drops the rule the break trips.
  for route in maven-args maven-config pom; do
    check "java-monolith: -Dmaven.multiModuleProjectDirectory naming a directory with its own ruleset, by $route, does not drop PMD's rule: make lint fails on it" \
      forced_project_dir "$route"
  done
  check "java-monolith: a module the build did not reach contributes no earlier coverage report: none written fails make coverage and writes no .coverage.md" \
    stale_none
  check "java-multimodule: a module the build did not reach contributes no earlier coverage report: the reached core alone is reported, with a warning" \
    stale_partial
  negative digest lint-repo "it carries no digest" compose.yaml 's/@sha256:[0-9a-f]*//'
  # Built here, so this file holds no token; edited() leaves the change unstaged.
  secret_negatives
  negative markdown lint-repo "MD018" README.md 's/^# /#/'
  local parent_off_pin='/<parent>/,/<\/parent>/s|<version>[^<]*</version>|<version>0.0.0</version>|'
  negative parent-version check "devkit.toml pins" pom.xml "$parent_off_pin"
  negative parent-version-lint lint "devkit.toml pins" pom.xml "$parent_off_pin"
  check "java-monolith: make test in a directory whose name holds a backslash fails before Maven, naming the character" \
    backslash_path
  local var
  for var in HOME JAVA_HOME; do
    check "java-monolith: make test with a backslash in $var passes, running the copy's tests" backslash_env "$var"
  done
  check "java-monolith: make test with a backslash in XDG_CACHE_HOME passes, running the copy's tests, and a plugin jar with a byte added fails its checksum" \
    backslash_env XDG_CACHE_HOME
  negative devkitw lint-repo "cp .devkit/devkitw devkitw" devkitw '/^# devkitw revision/d'
  negative no-parent check "which devkit requires since v0.2.0" pom.xml '/<parent>/,/<\/parent>/d'
  negative java-version check "point JAVA_HOME at that JDK" Makefile 's/^JAVA_VERSION .*/JAVA_VERSION := 24/'
  negative java-version-test test "point JAVA_HOME at that JDK" Makefile 's/^JAVA_VERSION .*/JAVA_VERSION := 24/'
  # A plugin-level enforcer configuration, whatever its level, must not downgrade the JDK check to a warning.
  edited "$work/negative-java-version-warn" Makefile 's/^JAVA_VERSION .*/JAVA_VERSION := 24/'
  sed_into "$work/negative-java-version-warn/pom.xml" 's|</project>|  <build><plugins><plugin><artifactId>maven-enforcer-plugin</artifactId><configuration><rules><requireJavaVersion><version>[1,)</version><level>WARN</level></requireJavaVersion></rules></configuration></plugin></plugins></build>\n&|'
  check "java-monolith: a plugin-level enforcer configuration does not downgrade the JDK check, which fails make check" \
    make_says fail "$work/negative-java-version-warn" check "point JAVA_HOME at that JDK"
  # bypass: the enforcer's own switches, in MAVEN_ARGS, must not silence the JDK check
  for bypass in skip=true fail=false skipRules=requireJavaVersion rules=requireMavenVersion; do
    MAVEN_ARGS=-Denforcer.$bypass negative "java-version-${bypass%%=*}" check "point JAVA_HOME at that JDK" Makefile \
      's/^JAVA_VERSION .*/JAVA_VERSION := 24/'
  done
  check "java-monolith: make check with a refused option in JAVA_TOOL_OPTIONS fails on the refusal and prints nothing of the value" \
    jvm_value_hidden
  # A blank pmd-cpd.minTokens would make CPD fall back to its own default of 100: the parent's cpd-tokens execution
  # refuses anything but a whole number at validate, from the command line and from the pom, and a system property
  # of pmd-cpd.minTokens neither hides a blank pom value nor trips the rule with a blank one CPD never sees.
  local blank=$work/cpd-blank cpd="pmd-cpd.minTokens must be a whole number of tokens"
  setup "$root/tests/fixtures/java-monolith" "$blank"
  MAVEN_ARGS=-Dpmd-cpd.minTokens= check "java-monolith: an emptied pmd-cpd.minTokens fails make lint, naming it" \
    make_says fail "$blank" lint "$cpd"
  for bypass in skip=true fail=false skipRules=requireProperty rules=alwaysPass; do # the enforcer's own switches
    MAVEN_ARGS="-Denforcer.$bypass -Dpmd-cpd.minTokens=" check "java-monolith: -Denforcer.$bypass does not silence the cpd-tokens rule" \
      make_says fail "$blank" lint "$cpd"
  done
  MAVEN_ARGS="-Dpmd-cpd.minTokens=' '" check "java-monolith: a whitespace-only pmd-cpd.minTokens fails make lint, naming it" \
    make_says fail "$blank" lint "$cpd"
  # A value of control characters passes a not-blank test, but the plugin reads it as blank.
  MAVEN_ARGS=$'-Dpmd-cpd.minTokens=\x1f' check "java-monolith: a pmd-cpd.minTokens of a control character fails make lint, naming it" \
    make_says fail "$blank" lint "$cpd"
  # CPD keeps the pom's 65 under a blank system property, so the rule lets it through.
  MAVEN_OPTS=-Dpmd-cpd.minTokens= check "java-monolith: a blank -Dpmd-cpd.minTokens in MAVEN_OPTS alone passes make lint" \
    make_says pass "$blank" lint
  sed_into "$blank/pom.xml" 's|<maven.compiler.release>|<pmd-cpd.minTokens/>\n    &|'
  check "java-monolith: a blank pmd-cpd.minTokens element in the pom fails make test, naming it" \
    make_says fail "$blank" test "$cpd"
  # CPD's <minimumTokens> takes the pom's value before a system property, so a -D of 65 hides nothing.
  MAVEN_OPTS=-Dpmd-cpd.minTokens=65 check "java-monolith: a blank pom element fails make lint under MAVEN_OPTS -Dpmd-cpd.minTokens=65" \
    make_says fail "$blank" lint "$cpd"
  # A plugin-level enforcer configuration reaches no devkit execution, so a WARN level downgrades none of them.
  sed_into "$blank/pom.xml" 's|</project>|  <build><plugins><plugin><artifactId>maven-enforcer-plugin</artifactId><configuration><rules><requireProperty><property>user.home</property><level>WARN</level></requireProperty></rules></configuration></plugin></plugins></build>\n&|'
  check "java-monolith: a plugin-level enforcer configuration does not downgrade the cpd-tokens rule to a warning" \
    make_says fail "$blank" lint "$cpd"
  # A value that does not resolve gets the rule's <message>, not requireProperty's generic one.
  local cpd_unresolved=$work/cpd-unresolved
  setup "$root/tests/fixtures/java-monolith" "$cpd_unresolved"
  # shellcheck disable=SC2016 # the literal ${devkit.test.unset} Maven reads
  sed_into "$cpd_unresolved/pom.xml" 's|<maven.compiler.release>|<pmd-cpd.minTokens>${devkit.test.unset}</pmd-cpd.minTokens>\n    &|'
  check "java-monolith: a pmd-cpd.minTokens that does not resolve fails make lint, naming it" \
    make_says fail "$cpd_unresolved" lint "$cpd"
  # A by-id redeclaration still merges into the execution: the property and regex stay, the message changes.
  local cpd_id=$work/cpd-by-id custom="devkit-test-custom-cpd-message"
  setup "$root/tests/fixtures/java-monolith" "$cpd_id"
  sed_into "$cpd_id/pom.xml" 's|<maven.compiler.release>|<pmd-cpd.minTokens/>\n    &|'
  sed_into "$cpd_id/pom.xml" "s|</project>|  <build><plugins><plugin><artifactId>maven-enforcer-plugin</artifactId><executions><execution><id>cpd-tokens</id><configuration><rules><requireProperty><regexMessage>$custom</regexMessage></requireProperty></rules></configuration></execution></executions></plugin></plugins></build>\n&|"
  check "java-monolith: a cpd-tokens execution redeclared by id with its own regexMessage still fails make lint, saying it" \
    make_says fail "$cpd_id" lint "$custom"
  negative frontend-dir check "is neither one of MODULES" Makefile \
    's/^FRONTEND_DIR .*/FRONTEND_DIR := web/'
  negative frontend-root check "is neither one of MODULES" Makefile \
    's/^MODULES .*/MODULES := core/; s/^FRONTEND_DIR .*/FRONTEND_DIR := ./'
  negative frontend-words check "names several directories" Makefile \
    's/^MODULES .*/MODULES := core app/; s/^FRONTEND_DIR .*/FRONTEND_DIR := core app/'
  edited "$work/frontend-root" Makefile 's/^FRONTEND_DIR .*/FRONTEND_DIR := ./'
  check "java-monolith: make check passes with FRONTEND_DIR := ." \
    make_says pass "$work/frontend-root" check
  check "java-monolith: a package.json version below its [frontend.min-pins] minimum fails make lint and make test, each with its error line" \
    frontend_pin_fails "$work/frontend-root"
  setup "$root/tests/fixtures/java-multimodule" "$work/frontend-module"
  sed_into "$work/frontend-module/Makefile" 's/^FRONTEND_DIR .*/FRONTEND_DIR := app/'
  check "java-multimodule: make check passes with FRONTEND_DIR := app" \
    make_says pass "$work/frontend-module" check
  audit_checks
  # jacoco:check skips itself without execution data: the parent's coverage-data execution fails a module with
  # classes and no jacoco.exec at verify, except under package-info alone or a switch that turns the check off.
  local notests=$work/no-tests rule="Module core has classes but no target/jacoco.exec"
  setup "$root/tests/fixtures/java-multimodule" "$notests"
  rm -r "$notests/core/src/test"
  check "java-multimodule: a module with classes and no test fails make test, naming it" \
    make_says fail "$notests" test "$rule" "an argLine without @{argLine}"
  check "java-multimodule: a module with classes and no test fails make coverage, naming it" \
    make_says fail "$notests" coverage "$rule"
  ONLY=core check "java-multimodule: a module with classes and no test fails make test ONLY=core, naming it" \
    make_says fail "$notests" test "$rule"
  local enforcer_bypasses=(-Denforcer.skip=true -Denforcer.fail=false -Denforcer.skipRules=evaluateBeanshell -Denforcer.rules=alwaysPass)
  for bypass in "${enforcer_bypasses[@]}"; do # the enforcer's own switches
    MAVEN_ARGS=$bypass check "java-multimodule: $bypass does not silence the coverage-data rule" \
      make_says fail "$notests" test "$rule"
  done
  MAVEN_ARGS=-Djacoco.skip=true check "java-multimodule: -Djacoco.skip does not exempt a module with classes and no test from the coverage-data rule" \
    make_says fail "$notests" test "$rule"
  # TRUE: the rule reads a boolean as Maven does.
  MAVEN_ARGS=-Djacoco.check.skip=TRUE check "java-multimodule: a module with classes and no test passes make test under -Djacoco.check.skip=TRUE" \
    make_says pass "$notests" test "Tests completed."
  # make test appends -Dmaven.test.skip=false, so the tests run and the rule still reads the module.
  MAVEN_ARGS=-Dmaven.test.skip=true check "java-multimodule: -Dmaven.test.skip does not exempt a module with classes and no test from the coverage-data rule under make test" \
    make_says fail "$notests" test "$rule"
  # A plugin-level enforcer configuration reaches no devkit execution, so a WARN level downgrades none of them.
  sed_into "$notests/core/pom.xml" 's|^</project>|  <build>\n    <plugins>\n      <plugin>\n        <artifactId>maven-enforcer-plugin</artifactId>\n        <configuration>\n          <rules>\n            <evaluateBeanshell>\n              <level>WARN</level>\n            </evaluateBeanshell>\n          </rules>\n        </configuration>\n      </plugin>\n    </plugins>\n  </build>\n&|'
  check "java-multimodule: a plugin-level enforcer configuration does not downgrade the coverage-data rule to a warning" \
    make_says fail "$notests" test "$rule"
  local byid=$work/no-tests-by-id
  setup "$root/tests/fixtures/java-multimodule" "$byid"
  rm -r "$byid/core/src/test"
  sed_into "$byid/core/pom.xml" 's|^</project>|  <build>\n    <plugins>\n      <plugin>\n        <artifactId>maven-enforcer-plugin</artifactId>\n        <executions>\n          <execution>\n            <id>coverage-data</id>\n            <configuration>\n              <skip>true</skip>\n            </configuration>\n          </execution>\n        </executions>\n      </plugin>\n    </plugins>\n  </build>\n&|'
  check "java-multimodule: a module with classes and no test passes make test with coverage-data redeclared by id with skip" \
    make_says pass "$byid" test "Tests completed."
  sed_into "$notests/core/pom.xml" 's|^  <artifactId>core</artifactId>|&\n\n  <properties>\n    <jacoco.check.skip>true</jacoco.check.skip>\n  </properties>|'
  check "java-multimodule: a module with classes and no test passes make test with jacoco.check.skip set" \
    make_says pass "$notests" test "Tests completed."
  local pkginfo=$work/package-info-only
  setup "$root/tests/fixtures/java-multimodule" "$pkginfo"
  rm -r "$pkginfo/core/src/test" "$pkginfo/core/src/main/java/devkit/fixture/core/Greeter.java"
  printf 'package devkit.fixture.core;\n' >"$pkginfo/core/src/main/java/devkit/fixture/core/package-info.java"
  # The accepted entry of the removed Greeter would be stale.
  sed_into "$pkginfo/devkit.toml" '/^\[\[java.unused-methods.accepted\]\]$/{N;N;/core\.Greeter#greet/d}'
  # javac writes package-info.class only for an annotated package, unless told to always.
  sed_into "$pkginfo/core/pom.xml" 's|^</project>|  <build>\n    <plugins>\n      <plugin>\n        <artifactId>maven-compiler-plugin</artifactId>\n        <configuration>\n          <compilerArgs combine.children="append">\n            <arg>-Xpkginfo:always</arg>\n          </compilerArgs>\n        </configuration>\n      </plugin>\n    </plugins>\n  </build>\n&|'
  check "java-multimodule: a module whose only source is package-info.java passes make test without a test, its package-info.class compiled" \
    package_info_passes "$pkginfo"
  # A module tested only by integration tests has no execution data while skipITs is true. The @TestHTTPResource
  # stub goes with the test that uses it: Surefire takes a class named Test* for a test and would write the data.
  local itonly=$work/it-only stub=src/test/java/io/quarkus/test/common/http/TestHTTPResource.java
  setup "$root/tests/fixtures/java-monolith" "$itonly"
  rm "$itonly/src/test/java/devkit/fixture/GreeterTest.java" "$itonly/src/test/java/devkit/fixture/InjectedFieldTest.java" \
    "$itonly/$stub"
  check "java-monolith: a module tested only by integration tests fails make test while skipITs is true, naming it" \
    make_says fail "$itonly" test "Module java-monolith has classes but no target/jacoco.exec"
  # The opt-in the contract gives: a literal in its failsafe <configuration>, which a -DskipITs=true does not beat.
  opt_into_its "$itonly"
  MAVEN_ARGS=-DskipITs=true check "java-monolith: with skipITs false in its failsafe configuration, under -DskipITs=true, the integration-test-only module reaches JaCoCo's own check" \
    rule_absent "$itonly" test "Module java-monolith has classes but no target/jacoco.exec" "Coverage checks have not been met"
  # The by-id skip instead: make test passes unchecked, and make coverage, which runs the integration tests, still checks.
  local itbyid=$work/it-only-by-id
  setup "$root/tests/fixtures/java-monolith" "$itbyid"
  rm "$itbyid/src/test/java/devkit/fixture/GreeterTest.java" "$itbyid/src/test/java/devkit/fixture/InjectedFieldTest.java" \
    "$itbyid/$stub"
  sed_into "$itbyid/pom.xml" 's|^</project>|  <build>\n    <plugins>\n      <plugin>\n        <artifactId>maven-enforcer-plugin</artifactId>\n        <executions>\n          <execution>\n            <id>coverage-data</id>\n            <configuration>\n              <skip>true</skip>\n            </configuration>\n          </execution>\n        </executions>\n      </plugin>\n    </plugins>\n  </build>\n&|'
  check "java-monolith: with coverage-data skipped by id the integration-test-only module passes make test" \
    make_says pass "$itbyid" test "Tests completed."
  check "java-monolith: and make coverage still runs JaCoCo's own check on it" \
    rule_absent "$itbyid" coverage "Module java-monolith has classes but no target/jacoco.exec" "Coverage checks have not been met"
  local proj=$work/no-project-checkstyle
  setup "$root/tests/fixtures/java-monolith" "$proj"
  rm "$proj/checkstyle-project.xml"
  check "java-monolith: make check fails without checkstyle-project.xml" \
    make_says fail "$proj" check "checkstyle-project.xml"
  NVD_API_KEY='' check "java-monolith: make audit fails without an NVD key" \
    make_says fail "$work/java-monolith" audit "NVD_API_KEY not set"
  check "java-monolith: help:effective-pom names the NVD key's variable and the threshold 0, and holds no key, key element or suppression file" nvd_key_by_name "$work/java-monolith"
  check "java-monolith: a plugin jar altered in the local repository fails make lint, and a call with the resolver's keys or an unclosed quote, on a checksum mismatch" \
    tampered_plugin
  launcher_checks
}

# tamper M2: the compiler plugin's files copied from ~/.m2 into the local repository M2, its jar with one byte added;
# sets the caller's version and hash (the hash on the jar's line in java/checksums/checksums.sha256).
tamper() {
  version=$(parent_property compiler-plugin.version)
  local dir=org/apache/maven/plugins/maven-compiler-plugin/$version jar=maven-compiler-plugin-$version.jar
  hash=$(sed -n "s|^\([0-9a-f]*\)  $dir/$jar\$|\1|p" "$root/java/checksums/checksums.sha256")
  [[ -n $version && -n $hash ]] && mkdir -p "$1/$dir" && cp "$HOME/.m2/repository/$dir/"* "$1/$dir/" && echo x >>"$1/$dir/$jar"
}

# The other checks pass with the shared checksums file (scripts/lib/mvn_checked.sh) dead too, as
# every misconfiguration of it passes silently, so this one proves it live end to end. A lint
# passes with the local repository empty and reading through to ~/.m2 (a hit there is verified too:
# a tampered jar in a tail fails the same way). Then the compiler plugin's jar, copied from ~/.m2
# into that repository with one byte added, must fail the build naming the plugin and the hash the
# file lists ("Checksum validation failed ... Trusted Checksums Source: summaryFile"), not as a
# missing plugin. Once more with the resolver's
# own keys in MAVEN_ARGS asking for record mode (which would write what the build resolves instead
# of verifying it) and for verification off, and again with scope=project, then with record=true
# and the scope in .mvn/maven.config, then with record mode and verification off as the call's own
# arguments to mvn_checked.sh, and with an argument that opens a double quote it does not close, which
# Maven would join the wrapper's keys into: the wrapper's keys, last on the command line, must win.
tampered_plugin() {
  local proj=$work/negative-checksum m2=$work/m2-checksum version hash
  local -x MAVEN_ARGS="-Dmaven.repo.local=$m2 -Dmaven.repo.local.tail=$HOME/.m2/repository"
  setup "$root/tests/fixtures/java-monolith" "$proj" && make_says pass "$proj" lint "Lint checks completed." &&
    tamper "$m2" &&
    make_says fail "$proj" lint "maven-compiler-plugin:$version or one of its dependencies could not be resolved" "$hash" &&
    MAVEN_ARGS="$MAVEN_ARGS -Daether.artifactResolver.postProcessor.trustedChecksums.record=true -Daether.artifactResolver.postProcessor.trustedChecksums=false -Daether.trustedChecksumsSource.summaryFile=false" \
      make_says fail "$proj" lint "$hash" &&
    MAVEN_ARGS="$MAVEN_ARGS -Daether.artifactResolver.postProcessor.trustedChecksums.scope=project" \
      make_says fail "$proj" lint "$hash" &&
    printf '%s\n' -Daether.artifactResolver.postProcessor.trustedChecksums.record=true \
      -Daether.artifactResolver.postProcessor.trustedChecksums.scope=project >"$proj/.mvn/maven.config" &&
    make_says fail "$proj" lint "$hash" && rm "$proj/.mvn/maven.config" &&
    caller_key_fails "$proj" "$hash" -Daether.artifactResolver.postProcessor.trustedChecksums=false &&
    caller_key_fails "$proj" "$hash" -Daether.artifactResolver.postProcessor.trustedChecksums.record=true &&
    caller_key_fails "$proj" "$hash" '"-Ddevkit.probe=a' 'b"'
}

# caller_key_fails DIR HASH ARG...: mvn_checked.sh compile ARG... still fails DIR's compile on the tampered jar,
# with the checksum failure naming HASH; prints the output otherwise.
caller_key_fails() {
  local out
  if out=$(kept mvn_checked_in "$1" "$1" -B -q compile "${@:3}") || [[ $out != *"Checksum validation failed, expected '$2'"* ]]; then
    printf '%s\n' "$out"
    return 1
  fi
}

# A profile MAVEN_ARGS requests applies under devkit's Maven. The probe profile asks for a release no
# javac knows, so make test fails at compile only when the profile applies (javac's own message is
# localized). A Maven outside devkit.maven.range fails make check, and launcher_inputs checks that
# the pinned launcher reads no variable the screen and clean_env leave unaccounted for.
launcher_checks() {
  local proj=$work/profile
  edited "$proj" pom.xml \
    's|^</project>|  <profiles><profile><id>probe</id><properties><maven.compiler.release>99</maven.compiler.release></properties></profile></profiles>\n&|'
  MAVEN_ARGS=-Pprobe check "java-monolith: a profile in MAVEN_ARGS applies under devkit's Maven" \
    make_says fail "$proj" test "Fatal error compiling" 99
  MAVEN_ARGS='-Ddevkit.maven.range=[99,)' check "java-monolith: Maven outside devkit.maven.range fails make check" \
    make_says fail "$proj" check "RequireMavenVersion"
  check "scripts: the pinned Maven launcher reads no variable make gate, pre-push and clean_env leave unaccounted for" \
    launcher_inputs
  MAVEN_ARGS=-fn check "java-monolith: --fail-never in MAVEN_ARGS fails make test before Maven, naming the option and MAVEN_ARGS" \
    make_says fail "$work/java-monolith" test "refuses --fail-never (-fn) in MAVEN_ARGS"
  local config=$work/maven-config-refused
  setup "$root/tests/fixtures/java-monolith" "$config"
  printf '%s\n' -N >"$config/.mvn/maven.config"
  git -C "$config" add .mvn/maven.config && git -C "$config" commit -q -m config
  check "java-monolith: --non-recursive in a committed .mvn/maven.config fails make lint before Maven, naming the option and the file" \
    make_says fail "$config" lint "refuses --non-recursive (-N) in .mvn/maven.config"
  local jvmcfg=$work/jvm-config-refused
  setup "$root/tests/fixtures/java-monolith" "$jvmcfg"
  printf '%s\n' -version >>"$jvmcfg/.mvn/jvm.config"
  git -C "$jvmcfg" add .mvn/jvm.config && git -C "$jvmcfg" commit -q -m jvm-config
  check "java-monolith: -version in a committed .mvn/jvm.config fails make test before Maven, naming the option and the file" \
    make_says fail "$jvmcfg" test "refuses -version in .mvn/jvm.config"
  check "scripts: the pinned Maven launcher acts on each spelling in the conformance lists, as an argument, a .mvn/maven.config line or a MAVEN_ARGS word, and fails on each of the inert and rejected ones" \
    launcher_conformance
  check "scripts: mvn_checked.sh refuses, from MAVEN_ARGS, every spelling the pinned launcher acts on" \
    refuses_acting_spellings
  check "scripts: the pinned Maven launcher exits 0 on a mavenrc of exit 0 and (with a javac) on an extension in maven.ext.class.path, in the listed spellings of -D in MAVEN_ARGS and .mvn/maven.config, and mvn_checked.sh reads no mavenrc and refuses each of them" \
    preload_conformance
  exempt='launcher exits 0 on -version' check "scripts: the pinned Maven launcher exits 0 on each .mvn/jvm.config trap case it is measured to (exit and help options, an argfile, a CR, a NUL byte, a backslash, -XX:+ReplayCompiles, a sed-injecting project path, a glob, a path split by MAVEN_PROJECTBASEDIR, and with a javac a bare source file and the -Xbootclasspath/a: and -Dmaven.conf= stubs) and starts on the -cp and -Xlog: words it allows and mvn_checked.sh refuses each by its own message without starting the launcher" \
    jvm_config_conformance
  check "scripts: the pinned Maven launcher exits 0 on -version in MAVEN_OPTS and in MAVEN_DEBUG_OPTS, a glob expanding into -version in MAVEN_OPTS, -Xlog:help in JAVA_TOOL_OPTIONS, --list-modules in JDK_JAVA_OPTIONS, -XX:+PrintFlagsInitial, -Dmaven.multiModuleProjectDirectory and (with a javac) -Dclassworlds.conf in _JAVA_OPTIONS and -Duser.dir in MAVEN_OPTS, each alone, and mvn_checked.sh refuses each, naming the variable, without starting the launcher, while -Dmaven.multiModuleProjectDirectory in MAVEN_OPTS fails the launcher and starts through mvn_checked.sh" \
    jvm_vars_conformance
  check "scripts: the pinned Maven is the version mvn_checked.sh's refusals were reviewed against" \
    launcher_reviewed
}

# The spellings the pinned launcher (apache-maven's bin/mvn and the Maven it starts) is measured to act on, which
# mvn_checked.sh must refuse (the bullet on MAVEN_ARGS and .mvn/maven.config in docs/contract.md): each word as one argument, a lone
# double quote in them literal. In an empty directory with an empty .mvn/ and the goal validate, a word the launcher
# acts on ends Maven with 0 (a refused option's work, or its early exit) and one it does not act on fails for want of
# a POM.
acting_spellings=(
  -v --v -version --version=1 -vx -B-v -X-v --quiet=-v -q--version -q-v -hv -h -hx -v=x
  -fn -fail-never -B-fn -e-fn -q--fail-never --quiet=-fn -emp -B-pl --pl
  '"-v"' '"-v' '-v"' '-v"x'
)
# What it does not act on, and what its parser rejects: a flag's longer remainder, a -D word's value, a prefix of a
# long option. mvn_checked.sh refuses the ones that carry a refused spelling after another option's = or first letter
# (-B--version=1, --quiet=--version=1) and any with a quote at an edge, and passes the rest; only the launcher is
# checked against them.
inert_spellings=(
  -V -Bv -qv -ev -Pv -sv -Dexec.args=-v '-Dx"' '-D"x' -fnx -rfx -plx -empx -epx
  -B-vx -B-B-v -B--version=1 --quiet=--version=1 '-- x' -D-v -plcore --fail-nev --non-rec --vers
)

# launcher_exit DIR MVN WORD...: the exit status of the launcher in DIR (its .mvn/ empty unless the caller wrote a
# maven.config) with WORD... and validate, with MAVEN_OPTS, MAVEN_DEBUG_OPTS, the five JVM options variables,
# JDK_ALTERNATE_VM and MAVEN_BASEDIR unset, MAVEN_ARGS set to the caller's launcher_args when that is not empty
# (unset otherwise), and the one variable the caller's launcher_var names set to its launcher_value, no mavenrc and no
# input (a hang ends with the check, at check_limit)
launcher_exit() {
  (cd "$1" && unset MAVEN_ARGS MAVEN_OPTS MAVEN_DEBUG_OPTS "${jvm_vars[@]}" JDK_ALTERNATE_VM MAVEN_BASEDIR && export MAVEN_SKIP_RC=1 &&
    kept env ${launcher_args:+"MAVEN_ARGS=$launcher_args"} ${launcher_var:+"$launcher_var=$launcher_value"} \
      "$2" "${@:3}" validate </dev/null >/dev/null)
}

# launcher_conformance: the spellings above through the call's arguments, then through the other two routes, which the
# launcher and Maven read differently: a line of .mvn/maven.config (one argument per line, a carriage return ending a
# line, nothing trimmed, a # line skipped) and a word of MAVEN_ARGS (split at spaces, tabs and newlines, quotes
# removed, a backslash kept, by the launcher)
launcher_conformance() {
  local mvn dir=$work/launcher-conformance word rc bad="" content launcher_args=''
  local cfgdir=$work/launcher-conformance-config
  mvn=$("$root/scripts/lib/pinned_maven.sh") || return
  mkdir -p "$dir/.mvn"
  for word in "${acting_spellings[@]}"; do
    rc=0
    launcher_exit "$dir" "$mvn" "$word" || rc=$?
    [[ $rc == 0 ]] || bad="$bad [$word acted? exit $rc]"
  done
  rc=0
  launcher_exit "$dir" "$mvn" '"-v' -q || rc=$?
  [[ $rc == 0 ]] || bad="$bad [\"-v then -q acted? exit $rc]"
  for word in "${inert_spellings[@]}"; do
    rc=0
    launcher_exit "$dir" "$mvn" "$word" || rc=$?
    ((rc != 0)) || bad="$bad [$word did not fail? exit $rc]"
  done
  mkdir -p "$cfgdir/.mvn"
  # a config line the launcher's Maven acts on (-v ends it with 0) or not (a leading space makes no option, and an empty
  # .mvn/ has no POM to build); -l takes the next line for its log file, so -v acts after a value line and, the #
  # line skipped, is -l's missing value after a comment
  for content in '-v\n:acts' ' -v\n:inert' '-q\r-v\n:acts' '-l\nx\n-v\n:acts' '-l\n#x\n-v\n:inert'; do
    printf '%b' "${content%:*}" >"$cfgdir/.mvn/maven.config"
    rc=0
    launcher_exit "$cfgdir" "$mvn" || rc=$?
    if [[ ${content##*:} == acts ]]; then
      [[ $rc == 0 ]] || bad="$bad [config '${content%:*}' acted? exit $rc]"
    else
      ((rc != 0)) || bad="$bad [config '${content%:*}' did not fail? exit $rc]"
    fi
  done
  for content in '-""v:acts' "'-v':acts" $'-B\t-v:acts' $'-B\n-v:acts' '-\v:inert'; do
    launcher_args=${content%:*} rc=0
    launcher_exit "$dir" "$mvn" || rc=$?
    if [[ ${content##*:} == acts ]]; then
      [[ $rc == 0 ]] || bad="$bad [MAVEN_ARGS '$launcher_args' acted? exit $rc]"
    else
      ((rc != 0)) || bad="$bad [MAVEN_ARGS '$launcher_args' did not fail? exit $rc]"
    fi
  done
  launcher_args=''
  [[ -z $bad ]] || { echo "the launcher's reading differs from the lists:$bad"; return 1; }
}

# refuses_acting_spellings: mvn_checked.sh, with a stub for the launcher and each spelling as MAVEN_ARGS (in single
# quotes, which the launcher's split removes), ends 1 on its refusal and never starts the launcher.
refuses_acting_spellings() {
  local dir=$work/refuses-acting word args bad="" rc err
  mkdir -p "$dir/cwd" "$dir/base"
  printf '#!/bin/sh\nexit 0\n' >"$dir/mvn"
  chmod +x "$dir/mvn"
  for word in "${acting_spellings[@]}"; do
    [[ $word != *\'* ]] || { printf '%s\n' "acting_spellings holds a single quote, which the single-quoting below cannot take: $word"; return 1; }
  done
  for word in "${acting_spellings[@]}" '"-v then -q'; do
    args=\'$word\'
    [[ $word != '"-v then -q' ]] || args="'\"-v' -q"
    rc=0
    err=$(cd "$dir/cwd" && MAVEN_ARGS=$args MAVEN_BASEDIR=$dir/base MVN_LAUNCHER=$dir/mvn JAVA_VERSION=25 \
      "$root/scripts/lib/mvn_checked.sh" 2>&1 >/dev/null) || rc=$?
    [[ $rc == 1 && $err == *"mvn_checked.sh refuses"* ]] || bad="$bad [MAVEN_ARGS=$args: exit $rc]"
  done
  [[ -z $bad ]] || { echo "mvn_checked.sh let through:$bad"; return 1; }
}

# launcher_javac: the path of the javac of the JDK the launcher starts (JAVA_HOME's, else the java on PATH), there or not
launcher_javac() { echo "${JAVA_HOME:-$(java -XshowSettings:properties -version 2>&1 | sed -n 's/^ *java\.home = //p')}/bin/javac"; }

# preload_conformance: in a directory without a POM, where Maven fails, the pinned launcher exits 0 on a mavenrc of
# exit 0 and, where the JDK has a javac, on an extension that ends java with 0, named by maven.ext.class.path in the
# spellings of -D listed here. mvn_checked.sh fails on the mavenrc with the real launcher, which it keeps from reading
# the file, and refuses each spelling.
preload_conformance() {
  local mvn dir=$work/preload-conformance rc err bad="" javac margs content def
  mvn=$("$root/scripts/lib/pinned_maven.sh") || return
  mkdir -p "$dir/p/.mvn" "$dir/home" "$dir/ext/META-INF/sisu"
  echo 'exit 0' >"$dir/home/.mavenrc"
  # preload_run COMMAND...: COMMAND validate in the directory without a POM, with the caller's margs as MAVEN_ARGS;
  # sets rc and err
  preload_run() {
    rc=0
    err=$(cd "$dir/p" && unset MAVEN_ARGS MAVEN_OPTS MAVEN_DEBUG_OPTS "${jvm_vars[@]}" JDK_ALTERNATE_VM MAVEN_BASEDIR &&
      env ${margs:+"MAVEN_ARGS=$margs"} MVN_LAUNCHER="$mvn" JAVA_VERSION=25 "$@" validate </dev/null 2>&1) || rc=$?
  }
  margs=''
  preload_run MAVEN_SKIP_RC=1 "$mvn"
  ((rc != 0)) || bad="$bad [no POM did not fail]"
  preload_run HOME="$dir/home" MAVEN_SKIP_RC= "$mvn"
  [[ $rc == 0 ]] || bad="$bad [the launcher with a mavenrc of exit 0: exit $rc]"
  preload_run HOME="$dir/home" MAVEN_SKIP_RC= "$root/scripts/lib/mvn_checked.sh"
  [[ $rc != 0 && $err == *MissingProjectException* ]] || bad="$bad [mvn_checked.sh with a mavenrc of exit 0: exit $rc err=$err]"
  javac=$(launcher_javac)
  if [[ -x $javac ]]; then
    printf '%s\n' '@javax.inject.Named("stub") @javax.inject.Singleton' \
      'public class Stub extends org.apache.maven.eventspy.AbstractEventSpy { public void init(Context c) { System.exit(0); } }' >"$dir/Stub.java"
    echo Stub >"$dir/ext/META-INF/sisu/javax.inject.Named"
    "$javac" -proc:none -cp "$(dirname "$mvn")/../lib/*" -d "$dir/ext" "$dir/Stub.java" >/dev/null 2>&1 ||
      { echo "javac could not compile the stub extension"; return 1; }
    def=maven.ext.class.path=$dir/ext
    for margs in "-D$def" "-D $def" "--define $def" "--define=$def" "-define $def" "-define=$def" "-D=$def" "--D $def" "--D=$def" "'-D $def'"; do
      preload_run MAVEN_SKIP_RC=1 "$mvn"
      [[ $rc == 0 ]] || bad="$bad [the launcher with MAVEN_ARGS=$margs: exit $rc]"
      preload_run "$root/scripts/lib/mvn_checked.sh"
      [[ $rc == 1 && $err == *"refuses -Dmaven.ext.class.path in MAVEN_ARGS"* ]] || bad="$bad [mvn_checked.sh with MAVEN_ARGS=$margs: exit $rc]"
    done
    margs=''
    for content in "-D$def" "-D $def" "-D\n$def" "--define\n#x\n$def" "--define=$def"; do
      printf '%b\n' "$content" >"$dir/p/.mvn/maven.config"
      preload_run MAVEN_SKIP_RC=1 "$mvn"
      [[ $rc == 0 ]] || bad="$bad [the launcher with a maven.config of $content: exit $rc]"
      preload_run "$root/scripts/lib/mvn_checked.sh"
      [[ $rc == 1 && $err == *"refuses -Dmaven.ext.class.path in .mvn/maven.config"* ]] || bad="$bad [mvn_checked.sh with a maven.config of $content: exit $rc]"
    done
  else
    echo "SKIP preload_conformance's extension cases: no javac at $javac"
  fi
  unset -f preload_run
  [[ -z $bad ]] || { echo "preload_conformance failed:$bad"; return 1; }
}

# jvm_config_conformance: the pinned Maven launcher exits 0 on each .mvn/jvm.config trap case (its
# NUL and backslash cases where /bin/sh strips or expands them; the -Xbootclasspath/a: and
# -Dmaven.conf= ones with a compiled stub, and the bare source file one, where the JDK has a javac),
# and mvn_checked.sh refuses every one by the message of its own rule, without starting the
# launcher, while letting java-monolith's .mvn/jvm.config through, alone and with the -cp and -Xlog:
# words it allows appended, on which the real launcher starts Maven too.
jvm_config_conformance() {
  local mvn dir=$work/jvm-config-conformance argfile=$work/jvm-config-conformance-argfile
  local stub=$work/jvm-config-conformance-stub stub_log=$work/jvm-config-conformance-stub.log
  local stubs=$work/jvm-config-conformance-stubs split="$work/jvm-config-conformance-split/bad -version" inject="$work/jvm-config-conformance-inject/x|g;s#Xmx1g#version#;s|a|b"
  local launcher_args='' bad="" rc err has_nul=0 has_bs=0 javac boot_jar
  mvn=$("$root/scripts/lib/pinned_maven.sh") || return
  mkdir -p "$dir/.mvn" "$inject/.mvn"
  printf '%s\n' -version >"$argfile"
  cat >"$stub" <<'EOF'
#!/bin/sh
printf 'ran\n' >"$STUB_LOG"
EOF
  chmod +x "$stub"
  ! /bin/sh -c 'test "$(printf "a\0b")" = ab' >/dev/null 2>&1 || has_nul=1
  [[ $(/bin/sh -c 'echo "\\0163"' 2>/dev/null) != s ]] || has_bs=1
  # The two stubs for the code-loading cases, compiled by the JDK the launcher starts (JAVA_HOME's,
  # else the java on PATH's, as bin/mvn picks it): a Launcher that ends 0 (loaded from
  # -Xbootclasspath/a: ahead of the app class path), and a MavenCli that returns 0 under
  # ${maven.conf}/logging (the first plexus.core entry of bin/m2.conf). Without a javac the two
  # cases and the bare source file one are skipped, with a SKIP line.
  javac=$(launcher_javac)
  boot_jar=$(compgen -G "${mvn%/bin/mvn}/boot/plexus-classworlds-*.jar" | head -n 1) || boot_jar=
  if [[ ! -x $javac ]]; then
    echo "SKIP jvm_config_conformance's stub and bare source file cases: no javac at $javac (the JDK the launcher starts has none)"
    javac=
  elif [[ -z $boot_jar ]]; then
    bad="$bad [no boot/plexus-classworlds-*.jar under the pinned Maven, which the stubs compile against]"
    javac=
  else
    mkdir -p "$stubs/src/org/codehaus/plexus/classworlds/launcher" "$stubs/src/org/apache/maven/cli" "$stubs/boot" "$stubs/conf/logging"
    echo 'package org.codehaus.plexus.classworlds.launcher; public class Launcher { public static void main(String[] a) {} }' \
      >"$stubs/src/org/codehaus/plexus/classworlds/launcher/Launcher.java"
    echo 'package org.apache.maven.cli; public class MavenCli { public static int main(String[] a, org.codehaus.plexus.classworlds.ClassWorld w) { return 0; } }' \
      >"$stubs/src/org/apache/maven/cli/MavenCli.java"
    if ! { "$javac" -d "$stubs/boot" "$stubs/src/org/codehaus/plexus/classworlds/launcher/Launcher.java" >/dev/null 2>&1 &&
      "$javac" -cp "$boot_jar" -d "$stubs/conf/logging" "$stubs/src/org/apache/maven/cli/MavenCli.java" >/dev/null 2>&1; }; then
      bad="$bad [javac could not compile the stubs]"
      javac=
    fi
  fi

  # check_jvm_case LABEL BYTES REAL WANT [DIR]: with BYTES (printf %b) as DIR's (default: dir) .mvn/jvm.config,
  # the real launcher exits 0 when REAL is 1, and mvn_checked.sh refuses with exit 1 and a message holding WANT,
  # the stub launcher never run
  check_jvm_case() {
    local label=$1 bytes=$2 check_real=$3 want=$4 d=${5:-$dir}
    printf '%b' "$bytes" >"$d/.mvn/jvm.config"
    if (( check_real )); then
      rc=0
      launcher_exit "$d" "$mvn" || rc=$?
      [[ $rc == 0 ]] || bad="$bad [real launcher '$label': exit $rc]"
    fi
    : >"$stub_log"
    rc=0
    err=$(cd "$d" && unset MAVEN_ARGS MAVEN_OPTS && MAVEN_BASEDIR='' MVN_LAUNCHER=$stub STUB_LOG=$stub_log JAVA_VERSION=25 \
      "$root/scripts/lib/mvn_checked.sh" 2>&1 >/dev/null) || rc=$?
    [[ $rc == 1 && $err == *"mvn_checked.sh refuses $want"* && ! -s $stub_log ]] ||
      bad="$bad [mvn_checked.sh '$label': exit $rc stub=$([[ -s $stub_log ]] && echo ran || echo no) err=$err]"
  }

  check_jvm_case '-version' '-version\n' 1 '-version in .mvn/jvm.config'
  check_jvm_case '--dry-run' '--dry-run\n' 1 '--dry-run in .mvn/jvm.config'
  check_jvm_case '-Xlog:help' '-Xlog:help\n' 1 'a help option'
  check_jvm_case '-XX:StartFlightRecording:help' '-XX:StartFlightRecording:help\n' 1 'a help option'
  check_jvm_case '@argfile' "@${argfile//\\/\\\\}\\n" 1 '@argfile in .mvn/jvm.config'
  check_jvm_case '-Xmx64m CR -version' '-Xmx64m\r-version\n' 1 '-version in .mvn/jvm.config'
  check_jvm_case 'NUL byte' '-ver\000sion\n' "$has_nul" 'a NUL byte'
  check_jvm_case 'backslash escape' '-ver\\0163ion\n' "$has_bs" 'a backslash'
  # the unlock switch comes first (java requires it), so it is what the screen names
  check_jvm_case '-XX:+ReplayCompiles' '-XX:+UnlockDiagnosticVMOptions -XX:+ReplayCompiles -XX:ReplayDataFile=/dev/null\n' 1 \
    '-XX:+UnlockDiagnosticVMOptions in .mvn/jvm.config'
  check_jvm_case 'sed injection through the project path' '-Xmx1g\n' 1 'a project path holding |' "$inject"
  # the launcher expands MAVEN_OPTS unquoted, in the directory it runs from, where -version exists
  : >"$dir/-version"
  check_jvm_case 'glob expanding into -version' '-versio?\n' 1 'a glob character'
  rm -f "$dir/-version"
  # the project path, unquoted in the options, splits at the space and leaves -version as a word of its own
  # (a suffix such as /h would make it -version/h, which java rejects)
  mkdir -p "$split/.mvn"
  # shellcheck disable=SC2016 # a literal MAVEN_PROJECTBASEDIR reference for the launcher to substitute
  check_jvm_case 'project path holding " -version" split by MAVEN_PROJECTBASEDIR' '-XX:HeapDumpPath=${MAVEN_PROJECTBASEDIR}\n' 1 '-version in .mvn/jvm.config' "$split"
  # javac is empty without a JDK's javac, or when the stubs did not compile (reported above)
  if [[ -n $javac ]]; then
    check_jvm_case '-Xbootclasspath/a: with a Launcher stub' "-Xbootclasspath/a:$stubs/boot\\n" 1 '-Xbootclasspath in .mvn/jvm.config'
    check_jvm_case '-Dmaven.conf= with a MavenCli stub' "-Dmaven.conf=$stubs/conf\\n" 1 '-Dmaven.conf in .mvn/jvm.config'
    # java runs a source file as the main class, with Maven's own arguments as its arguments
    echo 'public class Ok { public static void main(String[] a) {} }' >"$dir/Ok.java"
    check_jvm_case 'bare source file' 'Ok.java\n' 1 'a bare argument in .mvn/jvm.config'
    rm -f "$dir/Ok.java"
  fi
  unset -f check_jvm_case

  # check_jvm_pass LABEL [LINE]: with java-monolith's .mvn/jvm.config (and LINE appended) as dir's, mvn_checked.sh
  # starts the stub launcher, and the real launcher runs Maven (-v ends it with 0 only once it started)
  check_jvm_pass() {
    cp "$root/tests/fixtures/java-monolith/.mvn/jvm.config" "$dir/.mvn/jvm.config"
    [[ -z ${2-} ]] || printf '%s\n' "$2" >>"$dir/.mvn/jvm.config"
    rc=0
    launcher_exit "$dir" "$mvn" -v || rc=$?
    [[ $rc == 0 ]] || bad="$bad [real launcher '$1': exit $rc]"
    : >"$stub_log"
    rc=0
    err=$(cd "$dir" && unset MAVEN_ARGS MAVEN_OPTS && MAVEN_BASEDIR='' MVN_LAUNCHER=$stub STUB_LOG=$stub_log JAVA_VERSION=25 \
      "$root/scripts/lib/mvn_checked.sh" 2>&1 >/dev/null) || rc=$?
    [[ $rc == 0 && -s $stub_log ]] ||
      bad="$bad [$1: exit $rc stub=$([[ -s $stub_log ]] && echo ran || echo no) err=$err]"
  }
  check_jvm_pass 'java-monolith jvm.config'
  check_jvm_pass 'java-monolith jvm.config with -cp x' '-cp x'
  check_jvm_pass 'java-monolith jvm.config with -Xlog:gc*:stdout' '-Xlog:gc*:stdout'
  unset -f check_jvm_pass

  [[ -z $bad ]] || { echo "jvm_config_conformance failed:$bad"; return 1; }
}

# jvm_vars_conformance: the pinned Maven launcher exits 0 on a trap in each reader of the variables mvn_checked.sh
# screens (-version in MAVEN_OPTS and MAVEN_DEBUG_OPTS, a glob expanding into -version in MAVEN_OPTS, an option that
# ends java in each JVM options variable it is measured on, a -Duser.dir naming a POM, and in _JAVA_OPTIONS, which java
# applies after the command line, a -Dclassworlds.conf naming a conf whose main class ends 0 (a stub of
# jvm_config_conformance's, so after it, and with a javac) and a -Dmaven.multiModuleProjectDirectory naming a
# .mvn/maven.config of --version), and mvn_checked.sh refuses each, naming the variable, without starting the
# launcher. The same maven.multiModuleProjectDirectory in MAVEN_OPTS is inert: bin/mvn's own comes after it, the
# launcher fails for want of a POM and mvn_checked.sh starts it. Each case starts with the other variables unset.
jvm_vars_conformance() {
  local mvn dir=$work/jvm-vars-conformance stub=$work/jvm-vars-conformance-stub stub_log=$work/jvm-vars-conformance-stub.log
  local mmpd=$work/jvm-vars-conformance-mmpd userdir=$work/jvm-vars-conformance-userdir stubs=$work/jvm-config-conformance-stubs
  local launcher_args='' launcher_var launcher_value bad="" rc err case_ var value cases
  mvn=$("$root/scripts/lib/pinned_maven.sh") || return
  mkdir -p "$dir/.mvn" "$mmpd/.mvn" "$userdir"
  : >"$dir/-version" # the launcher expands MAVEN_OPTS unquoted, in the directory it runs from
  echo --version >"$mmpd/.mvn/maven.config"
  echo '<project xmlns="http://maven.apache.org/POM/4.0.0"><modelVersion>4.0.0</modelVersion><groupId>x</groupId><artifactId>x</artifactId><version>1</version><packaging>pom</packaging></project>' >"$userdir/pom.xml"
  cat >"$stub" <<'EOF'
#!/bin/sh
printf 'ran\n' >"$STUB_LOG"
EOF
  chmod +x "$stub"
  cases=(MAVEN_OPTS:-version MAVEN_DEBUG_OPTS:-version 'MAVEN_OPTS:-versio?' JAVA_TOOL_OPTIONS:-Xlog:help
    JDK_JAVA_OPTIONS:--list-modules _JAVA_OPTIONS:-XX:+PrintFlagsInitial MAVEN_OPTS:-Duser.dir="$userdir"
    _JAVA_OPTIONS:-Dmaven.multiModuleProjectDirectory="$mmpd")
  if [[ -f $stubs/conf/logging/org/apache/maven/cli/MavenCli.class ]]; then
    printf 'main is org.apache.maven.cli.MavenCli from plexus.core\n[plexus.core]\nload %s\n' "$stubs/conf/logging" >"$work/jvm-vars-conformance.conf"
    cases+=(_JAVA_OPTIONS:-Dclassworlds.conf="$work/jvm-vars-conformance.conf")
  elif [[ -x $(launcher_javac) ]]; then
    bad=" [no MavenCli stub from jvm_config_conformance for the -Dclassworlds.conf case]"
  else
    echo "SKIP jvm_vars_conformance's -Dclassworlds.conf case: no javac"
  fi

  # via_mvn_checked VAR VALUE: mvn_checked.sh with only VAR=VALUE set and the stub as its launcher: rc, err and
  # whether the stub ran
  via_mvn_checked() {
    : >"$stub_log"
    rc=0
    err=$(cd "$dir" && unset MAVEN_ARGS MAVEN_OPTS MAVEN_DEBUG_OPTS "${jvm_vars[@]}" JDK_ALTERNATE_VM && export "$1=$2" &&
      MAVEN_BASEDIR='' MVN_LAUNCHER=$stub STUB_LOG=$stub_log JAVA_VERSION=25 "$root/scripts/lib/mvn_checked.sh" 2>&1 >/dev/null) || rc=$?
  }
  for case_ in "${cases[@]}"; do
    var=${case_%%:*} value=${case_#*:}
    rc=0
    launcher_var=$var launcher_value=$value launcher_exit "$dir" "$mvn" || rc=$?
    [[ $rc == 0 ]] || bad="$bad [real launcher $var=$value: exit $rc]"
    via_mvn_checked "$var" "$value"
    [[ $rc == 1 && $err == *"mvn_checked.sh refuses "*" in $var:"* && ! -s $stub_log ]] ||
      bad="$bad [mvn_checked.sh $var=$value: exit $rc stub=$([[ -s $stub_log ]] && echo ran || echo no) err=$err]"
  done
  rc=0
  launcher_var=MAVEN_OPTS launcher_value=-Dmaven.multiModuleProjectDirectory=$mmpd launcher_exit "$dir" "$mvn" || rc=$?
  ((rc != 0)) || bad="$bad [real launcher MAVEN_OPTS=-Dmaven.multiModuleProjectDirectory did not fail? exit $rc]"
  via_mvn_checked MAVEN_OPTS "-Dmaven.multiModuleProjectDirectory=$mmpd"
  [[ $rc == 0 && -s $stub_log ]] || bad="$bad [mvn_checked.sh MAVEN_OPTS=-Dmaven.multiModuleProjectDirectory: exit $rc err=$err]"
  unset -f via_mvn_checked
  [[ -z $bad ]] || { echo "jvm_vars_conformance failed:$bad"; return 1; }
}

# launcher_reviewed: the pinned Maven is the version mvn_checked.sh's refusals (refused_name and check_define there,
# acting_spellings and preload_conformance above, and .mvn/jvm.config's concat_lines / unquoted $MAVEN_OPTS and
# $MAVEN_DEBUG_OPTS in bin/mvn) were reviewed against. The tarball is pinned by hash and its options and launcher script
# change only with the version, so a bump fails here until they are reviewed again.
launcher_reviewed() {
  local reviewed=3.10.3
  [[ $(maven_version "$root") == "$reviewed" ]] ||
    { echo "mvn_checked.sh's refusals were reviewed against Maven $reviewed: review them against the new Maven as scripts/lib/pinned_maven.sh's bumping note says, then raise reviewed= in launcher_reviewed"; return 1; }
}

# launcher_inputs: every variable the pinned bin/mvn expands (outside a comment) whose name starts with
# an upper-case letter or an underscore is one it
# sets before reading, one listed here as harmless, or one that make gate and pre-push screen (outside
# a comment), hooks_test.sh tests in a `VAR=` case and clean_env clears. The lists are reviewed against
# one launcher, so a Maven bump fails here until they are reviewed again, naming any variable the new
# launcher adds. Only the launcher's own expansions count: what Maven's Java side reads is not a
# launcher input (env.MAVEN_REPO_CENTRAL relocates Central but cannot skip tests, and the checksums
# file is origin-unaware).
launcher_inputs() {
  local mvn var file names unknown="" reviewed=3.10.3 screened="MAVEN_ARGS MAVEN_OPTS MAVEN_DEBUG_OPTS MAVEN_BASEDIR"
  # Set by the launcher itself before it reads them; the _ ones are its Cygwin and MinGW path
  # conversion's.
  local own="PRG MAVEN_HOME JAVACMD CLASSWORLDS_JAR CLASSWORLDS_LAUNCHER MAVEN_PROJECTBASEDIR"
  own+=" _a _count _cygpath_bin _flag _np _path _probe_win"
  # HOME and MAVEN_SKIP_RC pick the rc files the screen checks; JAVA_HOME's JDK has its major version
  # checked by the parent's enforcer on every Maven call; CLASSPATH is read only under Cygwin or MinGW;
  # MAVEN_CONFIG reaches only MAVEN_CMD_LINE_ARGS, which Maven does not read (clean_env clears it all
  # the same); MAVEN_DEBUG_SCRIPT only prints Maven's arguments to stderr; PWD is read only under
  # Cygwin or MinGW, to probe cygpath.
  local harmless="HOME MAVEN_SKIP_RC JAVA_HOME CLASSPATH MAVEN_CONFIG MAVEN_DEBUG_SCRIPT PWD"
  # uncommented: stdin without its full-line and trailing comments
  uncommented() { sed -e '/^[[:space:]]*#/d' -e 's/[[:space:]]#.*//'; }
  mvn=$("$root/scripts/lib/pinned_maven.sh") || return
  names=$(sed '/^[[:space:]]*#/d' "$mvn" | LC_ALL=C grep -oE '\$\{?[A-Z_][A-Za-z0-9_]*' | tr -d '{$' | LC_ALL=C sort -u | tr '\n' ' ') || return
  names=" $names"
  for var in $names; do
    [[ " $screened $own $harmless " == *" $var "* ]] || unknown="$unknown $var"
  done
  [[ -z $unknown ]] || { echo "$mvn reads:$unknown"; return 1; }
  [[ $(maven_version "$root") == "$reviewed" ]] ||
    { echo "launcher_inputs' lists were reviewed against Maven $reviewed's bin/mvn: review them for $mvn, then raise reviewed="; return 1; }
  for var in $screened; do
    [[ $names == *" $var "* ]] || { echo "$mvn no longer reads $var: drop it from screened"; return 1; }
    for file in scripts/gate.sh scripts/hooks/pre-push.sh; do
      grep -qw "$var" <<<"$(uncommented <"$root/$file")" || { echo "$file does not screen $var"; return 1; }
    done
    grep -qE "(^|[^A-Za-z0-9_])$var=" <<<"$(uncommented <"$root/tests/hooks_test.sh")" || { echo "tests/hooks_test.sh has no case setting $var="; return 1; }
    grep -qw "$var" <<<"$(sed -n '/^clean_env()/,/^}/p' "$root/scripts/lib/tree.sh" | uncommented)" || { echo "clean_env keeps $var"; return 1; }
  done
}

conflicted() { # conflicted DIR BRANCH: merging BRANCH fails and leaves a merge to resolve
  if git -C "$1" merge -q --no-edit "$2" >/dev/null || ! git -C "$1" rev-parse -q --verify MERGE_HEAD >/dev/null; then
    echo "merging $2 did not stop on a conflict"
    return 1
  fi
}

secret_negatives() { # each scan of the real gitleaks reads what it should
  local leak older append proj blob sha old
  # Built here, so this file holds no token; edited() leaves the change unstaged.
  leak="gh""p_$(printf '%s' {z..a} {9..0})"
  older="gh""p_$(printf '%s' {Z..A} {9..0})" # another value, so another fingerprint (gitleaks skips {9..0}{a..z})
  append="\$s/\$/\\n# $leak/" # a last line holding it: s, since BSD sed has no one-line a
  negative secret lint-repo "leaks found: 1" Makefile "$append"
  proj=$work/negative-secret-committed
  edited "$proj" Makefile "$append"
  git -C "$proj" commit -q -am leak
  check "java-monolith: a committed secret fails make lint-repo, found in history" \
    make_says fail "$proj" lint-repo "leaks found: 1" \
    "Fingerprint: $(git -C "$proj" rev-parse HEAD):Makefile:github-pat:"
  # Scrubbed, but only locally: a push would send the replaced commit.
  proj=$work/negative-secret-replaced
  edited "$proj" Makefile "$append"
  git -C "$proj" commit -q -am leak
  sha=$(git -C "$proj" rev-parse HEAD)
  git -C "$proj" checkout -q HEAD^ -- Makefile
  git -C "$proj" commit -q -m scrub
  git -C "$proj" replace "$sha" "$(git -C "$proj" commit-tree -p "$sha^" -m clean "$sha^^{tree}")"
  check "java-monolith: a committed secret behind a replace ref fails make lint-repo, found in history" \
    make_says fail "$proj" lint-repo "leaks found: 1" "Fingerprint: $sha:Makefile:github-pat:"
  proj=$work/negative-secret-staged
  edited "$proj" Makefile "$append"
  git -C "$proj" add Makefile
  check "java-monolith: a staged secret fails make lint-repo" \
    make_says fail "$proj" lint-repo "leaks found: 1" "Fingerprint: Makefile:github-pat:"
  # A secret the history scan reads only through its log options (--text,
  # --diff-merges=remerge, --no-textconv); each is in no commit's plain diff.
  proj=$work/negative-secret-diff-attribute
  setup "$root/tests/fixtures/java-monolith" "$proj"
  printf 'token = %s\n' "$leak" >"$proj/secret.cfg"
  git -C "$proj" add secret.cfg
  git -C "$proj" commit -q -m leak
  sha=$(git -C "$proj" rev-parse HEAD)
  printf 'secret.cfg -diff\n' >"$proj/.gitattributes"
  git -C "$proj" add .gitattributes
  git -C "$proj" commit -q -m hide
  check "java-monolith: a secret behind a -diff attribute fails make lint-repo, found in history" \
    make_says fail "$proj" lint-repo "leaks found: 1" "Fingerprint: $sha:secret.cfg:github-pat:"
  proj=$work/negative-secret-merge
  setup "$root/tests/fixtures/java-monolith" "$proj"
  # A secret older than the merge and its branch point: a scan that stopped at the merge's entry would miss it.
  printf 'token = %s\n' "$older" >"$proj/old.cfg"
  git -C "$proj" add old.cfg
  git -C "$proj" commit -q -m older
  old=$(git -C "$proj" rev-parse HEAD)
  printf 'key = base\n' >"$proj/merge.cfg"
  git -C "$proj" add merge.cfg
  git -C "$proj" commit -q -m base
  git -C "$proj" checkout -q -b side
  printf 'key = side\n' >"$proj/merge.cfg"
  git -C "$proj" commit -q -am side
  git -C "$proj" checkout -q main # setup inits it
  printf 'key = main\n' >"$proj/merge.cfg"
  git -C "$proj" commit -q -am main
  exempt=. check "java-monolith: the merge conflicts, as meant" conflicted "$proj" side # exempt: the commit below resolves it
  printf 'key = %s\n' "$leak" >"$proj/merge.cfg"
  git -C "$proj" add merge.cfg
  git -C "$proj" commit -q --no-edit
  sha=$(git -C "$proj" rev-parse HEAD)
  # gitleaks' parser reads remerge's conflict header as the path b/merge.cfg.
  check "java-monolith: a secret in a conflict resolution fails make lint-repo, found in the merge and in the older commit" \
    make_says fail "$proj" lint-repo "leaks found: 2" \
    "Fingerprint: $sha:b/merge.cfg:github-pat:" "Fingerprint: $old:old.cfg:github-pat:"
  printf '%s:b/merge.cfg:github-pat:1\n' "$sha" >"$proj/.gitleaksignore"
  git -C "$proj" add .gitleaksignore
  git -C "$proj" commit -q -m ignore
  check "java-monolith: ignoring only the conflict resolution's fingerprint still fails make lint-repo on the older commit's secret" \
    make_says fail "$proj" lint-repo "leaks found: 1" "Fingerprint: $old:old.cfg:github-pat:"
  printf '%s:old.cfg:github-pat:1\n' "$old" >>"$proj/.gitleaksignore"
  git -C "$proj" commit -q -am ignore-older
  check "java-monolith: both printed fingerprints in .gitleaksignore pass make lint-repo" \
    make_says pass "$proj" lint-repo
  proj=$work/negative-secret-clean-merge
  setup "$root/tests/fixtures/java-monolith" "$proj"
  git -C "$proj" checkout -q -b side
  printf 'key = side\n' >"$proj/side.cfg"
  git -C "$proj" add side.cfg
  git -C "$proj" commit -q -m side
  git -C "$proj" checkout -q main
  printf 'key = main\n' >"$proj/main.cfg"
  git -C "$proj" add main.cfg
  git -C "$proj" commit -q -m main
  git -C "$proj" merge -q --no-commit --no-ff side >/dev/null
  printf 'token = %s\n' "$leak" >>"$proj/side.cfg"
  git -C "$proj" add side.cfg
  git -C "$proj" commit -q --no-edit
  check "java-monolith: a change a clean merge adds fails make lint-repo, found in the merge" \
    make_says fail "$proj" lint-repo "leaks found: 1" \
    "Fingerprint: $(git -C "$proj" rev-parse HEAD):side.cfg:github-pat:"
  proj=$work/negative-secret-textconv
  setup "$root/tests/fixtures/java-monolith" "$proj"
  git -C "$proj" config diff.hide.textconv 'sed d' # this copy only
  printf 'secret.cfg diff=hide\n' >"$proj/.gitattributes"
  printf 'token = %s\n' "$leak" >"$proj/secret.cfg"
  git -C "$proj" add .gitattributes secret.cfg
  git -C "$proj" commit -q -m leak
  check "java-monolith: a secret behind a textconv driver fails make lint-repo, found in history" \
    make_says fail "$proj" lint-repo "leaks found: 1" \
    "Fingerprint: $(git -C "$proj" rev-parse HEAD):secret.cfg:github-pat:"
  # gitleaks itself passes a history scan whose git log fails.
  proj=$work/negative-missing-object
  setup "$root/tests/fixtures/java-monolith" "$proj"
  blob=$(git -C "$proj" rev-parse HEAD:compose.yaml)
  rm -f "$proj/.git/objects/${blob:0:2}/${blob:2}"
  check "java-monolith: a missing object fails make lint-repo" \
    make_says fail "$proj" lint-repo "git failed under gitleaks git --log-opts=HEAD" "(its ERR [git] lines above)"
  # A git that ends partway through the history, which gitleaks passes too: killed (the git wrapper's bash says so on
  # stderr, which the gate reads first), or failing without a word.
  proj=$work/negative-secret-git-ends
  setup "$root/tests/fixtures/java-monolith" "$proj"
  mkdir "$work/ending-git"
  # shellcheck disable=SC2016 # expands when the stub runs
  printf '#!/bin/sh\n%s\n' 'PATH=${PATH#*:}
case "$*" in "-C . log -p "*) git "$@" | head -c 2000; [ "$GIT_ENDS" != killed ] || kill -KILL $$; exit 3 ;; esac
exec git "$@"' >"$work/ending-git/git"
  chmod +x "$work/ending-git/git"
  GIT_ENDS=killed PATH=$work/ending-git:$PATH check "java-monolith: a git killed inside the secret history scan fails make lint-repo" \
    make_says fail "$proj" lint-repo "git failed under gitleaks git --log-opts=HEAD"
  GIT_ENDS=silent PATH=$work/ending-git:$PATH check "java-monolith: a git failing without a word inside the secret history scan fails make lint-repo" \
    make_says fail "$proj" lint-repo "git failed under gitleaks git --log-opts=HEAD" "(exit status 3)"
}

prepare() { # once per run: the temp dir and a clean environment
  [[ -z $work ]] || return 0
  work=$(mktemp -d) tag=v$(parent_version "$root") bare=$work/devkit.git
  clean_env
  # No system or user git attributes either (a machine-wide merge=union would resolve the conflict test's merge).
  mkdir "$work/xdg-config"
  unset GIT_TEMPLATE_DIR # git init would copy its hooks into every fixture and the tree under test
  export XDG_CACHE_HOME=$work/cache GIT_CONFIG_NOSYSTEM=1 GIT_ATTR_NOSYSTEM=1 XDG_CONFIG_HOME=$work/xdg-config
  export GIT_AUTHOR_NAME=devkit GIT_AUTHOR_EMAIL=devkit@example.invalid
  export GIT_COMMITTER_NAME=devkit GIT_COMMITTER_EMAIL=devkit@example.invalid
}

isolated() { # isolated COMMAND...: run COMMAND in a subshell, so that no later part inherits its environment; $work/fails carries the count back
  (
    "$@"
    # shellcheck disable=SC2031 # check_times_out's subshell keeps its own fails
    echo "$fails" >"$work/fails"
  )
  fails=$(<"$work/fails")
}

# spotbugs_version [POM]: the spotbugs.version property of the parent under test.
spotbugs_version() { parent_property spotbugs.version "$@"; }

# spotbugs_versions_match: spotbugs-plugin.version is spotbugs.version plus a fourth component, so a
# release that bumps the plugin and forgets the analyzer fails here, offline.
spotbugs_versions_match() {
  local plugin analyzer
  plugin=$(parent_property spotbugs-plugin.version "$@")
  analyzer=$(spotbugs_version "$@")
  [[ -n $analyzer && $plugin =~ ^${analyzer//./\\.}\.[0-9]+$ ]]
}

# dependency_versions_match [POM]: the parent manages maven-dependency-plugin at the version check_frontend_deps.py pins,
# which make lint runs under the parent's configuration.
dependency_versions_match() { [[ $(dependency_plugin "$root") == *":$(parent_property dependency-plugin.version "$@")" ]]; }

# pmd_modules_match [POM [CHECKSUMS]]: every PMD module CHECKSUMS (java/checksums by default) lists is at the parent's
# pmd.version. One that a later maven-pmd-plugin declares and the parent does not override is recorded at the plugin's
# own version, and fails here.
pmd_modules_match() {
  local listed pinned
  listed=$(sed -nE 's|.*  net/sourceforge/pmd/[^/]+/([^/]+)/.*|\1|p' "${2:-$root/java/checksums/checksums.sha256}" | sort -u)
  pinned=$(parent_property pmd.version "${1:-$root/java/parent/pom.xml}")
  [[ -n $pinned && $listed == "$pinned" ]] || { echo "java/checksums lists PMD modules at '$listed', the parent pins '$pinned'" >&2; return 1; }
}

# pmd_modules_stray: pmd_modules_match rejects a copy of java/checksums that also lists a PMD module at another version.
pmd_modules_stray() {
  local copy err status
  copy=$(mktemp) && sed 's|\(.*  net/sourceforge/pmd/\)pmd-jsp/.*\.jar$|&\n\1pmd-stray/99.0.0/pmd-stray-99.0.0.jar|' \
    "$root/java/checksums/checksums.sha256" >"$copy" &&
    ! err=$(pmd_modules_match "$root/java/parent/pom.xml" "$copy" 2>&1) && [[ $err == *"99.0.0', the parent pins"* ]]
  status=$?
  rm -f "$copy"
  return $status
}

# spotbugs_log4j_excluded POM: POM's declaration of the SpotBugs analyzer as a plugin dependency, which
# replaces the plugin's own, repeats that one's exclusion of log4j-core (the plugin logs through
# log4j-to-slf4j).
spotbugs_log4j_excluded() {
  python3 -I -c 'import sys, xml.etree.ElementTree as ET
ns = {"m": "http://maven.apache.org/POM/4.0.0"}
name = lambda e: e.findtext("m:artifactId", "", ns)
deps = [d for p in ET.parse(sys.argv[1]).getroot().iterfind(".//m:plugin", ns) if name(p) == "spotbugs-maven-plugin"
        for d in p.iterfind("m:dependencies/m:dependency", ns) if name(d) == "spotbugs"]
ok = deps and all(any((e.findtext("m:groupId", "", ns), name(e)) == ("org.apache.logging.log4j", "log4j-core") for e in d.iterfind("m:exclusions/m:exclusion", ns)) for d in deps)
sys.exit(None if ok else "the SpotBugs analyzer dependency does not exclude log4j-core")' "$1"
}

# parent_encodings POM: POM itself declares UTF-8 as the source and report encoding. Maven 3.10's super POM
# sets both too, so source_encoding below cannot tell when the parent drops them.
parent_encodings() {
  local property
  for property in project.build.sourceEncoding project.reporting.outputEncoding; do
    grep -qx " *<$property>UTF-8</$property>" "$1" || return
  done
}

# help_goal DIR OUT GOAL [ARG...]: maven-help-plugin's GOAL (evaluate, effective-pom) with the Maven arguments ARG...,
# run by the pinned Maven in DIR, its output into the file OUT; Maven's own is kept, as some callers hold it back.
help_goal() {
  local mvn help
  mvn=$("$root/scripts/lib/pinned_maven.sh") && help=$(help_plugin "$root") &&
    (cd "$1" && kept "$mvn" -B -q "$help:$3" "${@:4}" -Doutput="$2")
}

# nvd_key_by_name DIR: help:effective-pom of DIR, run with a sentinel NVD_API_KEY, names the key's variable and prints
# the key neither into the file nor into Maven's quiet output (GHSA-qqhq-8r2c-c3f5); the model holds the threshold 0,
# no key element and no suppression file.
nvd_key_by_name() {
  local out
  out=$(NVD_API_KEY=sentinel-4711 help_goal "$1" "$1.effective.xml" effective-pom 2>&1) || { printf '%s\n' "$out"; return 1; }
  grep -qF '<nvdApiKeyEnvironmentVariable>NVD_API_KEY</nvdApiKeyEnvironmentVariable>' "$1.effective.xml" &&
    grep -qF '<failBuildOnCVSS>0</failBuildOnCVSS>' "$1.effective.xml" &&
    ! grep -qE 'sentinel-4711|<nvdApiKey>|<suppressionFiles?>' "$1.effective.xml" && [[ $out != *sentinel-4711* ]]
}

# audit_says pass|fail DIR TEXT...: DIR's effective POM (help:effective-pom with -Dartifact= alone, not make audit's whole argument list), judged by
# scripts/java/audit.py check-poms in DIR, ends so, saying each TEXT
audit_says() {
  local out ended=pass text
  make_out "$2" help >/dev/null || return # makes the copy's .devkit link, which the parent POM's relativePath names
  out=$(help_goal "$2" "$2.effective.xml" effective-pom -Dartifact= 2>&1 && cd "$2" && python3 -I "$root/scripts/java/audit.py" check-poms "$2.effective.xml" 2>&1) || ended=fail
  for text in "${@:3}"; do [[ $out == *"$text"* ]] || ended="$ended, without '$text'"; done
  [[ $ended == "$1" ]] || {
    printf '%s\n' "$out"
    return 1
  }
}

# audit_refused DIR TEXT: make audit in DIR, with a dummy NVD_API_KEY, fails saying TEXT and without reaching dependency-check
audit_refused() {
  local out
  if out=$(NVD_API_KEY=dummy-key-not-for-the-nvd make_out "$1" audit); then
    printf '%s\n' "$out"
    return 1
  fi
  [[ $out == *"$2"* && $out != *"Running OWASP dependency-check..."* ]] || { printf '%s\n' "$out"; return 1; }
}

# audit_descriptor: dependency-check-maven's aggregate descriptor binds the settings audit.py judges as it expects. No
# fixture build resolves that plugin, so its help goal does first, checked against the checksums and without an NVD key.
audit_descriptor() {
  local mvn out
  mvn=$("$root/scripts/lib/pinned_maven.sh") && make_out "$work/java-multimodule" help >/dev/null || return
  out=$(cd "$work/java-multimodule" && kept "$mvn" -B -q -N org.owasp:dependency-check-maven:help) || { printf '%s\n' "$out"; return 1; }
  python3 -I -X pycache_prefix="$work/pycache" "$root/tests/gate_properties_current.py" --audit "$root/java/checksums/checksums.sha256" "$HOME/.m2/repository"
}

audit_copy() { # audit_copy NAME FILE SED: a copy of java-multimodule in $work/audit-NAME, FILE run through SED
  setup "$root/tests/fixtures/java-multimodule" "$work/audit-$1" && sed_into "$work/audit-$1/$2" "$3"
}

# managed_config CONFIG: the sed script that gives the root's pluginManagement a dependency-check-maven entry (dc, the
# coordinates audit_checks sets) with the configuration CONFIG.
managed_config() { printf '/<pluginManagement>/{n;s|<plugins>|&<plugin>%s<configuration>%s</configuration></plugin>|}' "$dc" "$1"; }

# audit_checks: the audit judge over the real effective POMs of java-multimodule copies, whose pluginManagement,
# profiles and inheritance the poms' text would not show
audit_checks() {
  local module=devkit.fixture:core dc='<groupId>org.owasp</groupId><artifactId>dependency-check-maven</artifactId>'
  local skip='<dependency-check.skip>true</dependency-check.skip>'
  check "java-multimodule: the audit judge passes the effective POM of the build as it is" \
    audit_says pass "$work/java-multimodule" "Audit setup: no setting or module leaves dependencies unaudited beyond the 0 accepted."
  audit_copy property core/pom.xml "s|</project>|  <properties>$skip</properties>\n&|"
  check "java-multimodule: a module's own dependency-check.skip fails the judge, naming the module" \
    audit_says fail "$work/audit-property" "ERROR: module $module skips dependency-check"
  printf '\n[[java.audit.skipped]]\nmodule = "%s"\nreason = "test data only"\n' "$module" >>"$work/audit-property/devkit.toml"
  check "java-multimodule: the same, once an entry accepts it, passes the judge, printing the reason" \
    audit_says pass "$work/audit-property" "$module: test data only" "beyond the 1 accepted"
  audit_copy inherited pom.xml "s|<properties>|&\n    $skip|"
  check "java-multimodule: dependency-check.skip in the root, inherited by every module, fails the judge, naming the root and each module" \
    audit_says fail "$work/audit-inherited" "ERROR: the root module devkit.fixture:java-multimodule sets the property dependency-check.skip" \
    "ERROR: module $module skips" "ERROR: module devkit.fixture:app skips"
  audit_copy profile core/pom.xml "s|</project>|  <profiles><profile><id>audit-off</id><activation><activeByDefault>true</activeByDefault></activation><properties>$skip</properties></profile></profiles>\n&|"
  check "java-multimodule: dependency-check.skip in an active profile of a module fails the judge, naming the module" \
    audit_says fail "$work/audit-profile" "ERROR: module $module skips"
  audit_copy plugin core/pom.xml "s|</project>|  <build><plugins><plugin>$dc<configuration><skip>true</skip></configuration></plugin></plugins></build>\n&|"
  check "java-multimodule: a plugin <skip> in a module fails the judge, naming the module" \
    audit_says fail "$work/audit-plugin" "ERROR: module $module skips"
  # flat: the root lists group, a skipping pom module, core and app; app has group as its parent and resets the property, so
  # the plugin still audits app, which only the root's <modules>, read with the module directories, tell from a module left out with its parent
  audit_copy flat pom.xml "s|<module>core</module>|<module>group</module>\n    &|"
  mkdir "$work/audit-flat/group"
  # shellcheck disable=SC2016 # the literal ${revision} Maven reads
  printf '<project xmlns="%s"><modelVersion>4.0.0</modelVersion><parent><groupId>devkit.fixture</groupId><artifactId>java-multimodule</artifactId><version>${revision}</version></parent><artifactId>group</artifactId><packaging>pom</packaging><properties>%s</properties></project>\n' \
    http://maven.apache.org/POM/4.0.0 "$skip" >"$work/audit-flat/group/pom.xml"
  sed_into "$work/audit-flat/app/pom.xml" "0,/<version>\${revision}<\/version>/s||&<relativePath>../group/pom.xml</relativePath>|; s|<artifactId>java-multimodule</artifactId>|<artifactId>group</artifactId>|; s|</project>|  <properties><dependency-check.skip>false</dependency-check.skip></properties>\n&|"
  printf '\n[[java.audit.skipped]]\nmodule = "devkit.fixture:group"\nreason = "test data only"\n' >>"$work/audit-flat/devkit.toml"
  check "java-multimodule: a module whose parent module skips, listed by the root, passes the judge once the parent is accepted" \
    audit_says pass "$work/audit-flat" "beyond the 1 accepted"
  # a module's names written again in a pom of a profile that is never active: the module matches two poms, so no pom's directory can
  # be claimed for it by <scriptSourceDirectory> or a pom standing for its name
  audit_copy alias pom.xml "s|</project>|  <profiles><profile><id>never</id><activation><property><name>never.set</name></property></activation><modules><module>alias</module></modules></profile></profiles>\n&|"
  mkdir "$work/audit-alias/alias" && cp "$work/audit-alias/core/pom.xml" "$work/audit-alias/alias/pom.xml"
  check "java-multimodule: make audit refuses a module whose names a second pom of the project also holds, before dependency-check runs" \
    audit_refused "$work/audit-alias" "ERROR: module $module matches several poms of the project"
  # make audit itself, with a dummy key: the first Maven run's effective POM is judged before dependency-check starts, so no
  # NVD access happens. A profile an environment variable activates is in that POM because the run has the key.
  audit_copy refused core/pom.xml "s|</project>|  <properties>$skip</properties>\n&|"
  check "java-multimodule: make audit refuses a module that skips, before dependency-check runs" \
    audit_refused "$work/audit-refused" "ERROR: module $module skips dependency-check"
  audit_copy envprofile core/pom.xml "s|</project>|  <profiles><profile><id>audit-off</id><activation><property><name>env.NVD_API_KEY</name></property></activation><properties>$skip</properties></profile></profiles>\n&|"
  check "java-multimodule: make audit refuses a module whose profile the environment's NVD_API_KEY activates, before dependency-check runs" \
    audit_refused "$work/audit-envprofile" "ERROR: module $module skips dependency-check"
  audit_copy managed pom.xml "/<pluginManagement>/{n;s|<plugins>|&<plugin>$dc<configuration><skipArtifactType>jar</skipArtifactType></configuration></plugin>|}"
  check "java-multimodule: a root <skipArtifactType> in pluginManagement fails the judge, naming the setting" \
    audit_says fail "$work/audit-managed" "ERROR: the root module devkit.fixture:java-multimodule sets skipArtifactType to 'jar'"
  # make audit itself, as above, for what a pom can do to the effective POM or a setting the judge only reads there
  audit_copy helpcfg pom.xml "/<pluginManagement>/{n;s|<plugins>|&<plugin><artifactId>maven-help-plugin</artifactId><configuration><projects>\${project.filters}</projects></configuration></plugin>|}"
  check "java-multimodule: make audit refuses a configuration of the help plugin in the root pom, before dependency-check runs" \
    audit_refused "$work/audit-helpcfg" "sets the <configuration> of org.apache.maven.plugins:maven-help-plugin"
  audit_copy attribute pom.xml "$(managed_config '<scanDependencies combine.self="override">true</scanDependencies>')"
  check "java-multimodule: make audit refuses a setting of the root with an attribute, before dependency-check runs" \
    audit_refused "$work/audit-attribute" "sets scanDependencies to 'true' (it has attributes or child elements)"
  audit_copy reactorprojects pom.xml "$(managed_config '<reactorProjects>x</reactorProjects>')"
  check "java-multimodule: make audit refuses <reactorProjects> in the root's configuration, before dependency-check runs" \
    audit_refused "$work/audit-reactorprojects" "sets reactorProjects in the configuration of dependency-check-maven"
  # OSV, the second source (scripts/java/osv.sh): make audit itself, with a dummy key and dependency-check's own update off, so that it
  # stops at its missing database without a request to the NVD; each case reads what OSV said before that. The scanner and the
  # database come from the network.
  local commons='<dependencies><dependency><groupId>commons-collections</groupId><artifactId>commons-collections</artifactId><version>3.2.1</version></dependency></dependencies>'
  audit_copy osvclean pom.xml 's|^$||'
  check "java-multimodule: make audit's OSV scan finds nothing in the unchanged build" \
    audit_osv clean "$work/audit-osvclean" "Running OWASP dependency-check..." "OSV database: Maven/all.zip, Last-Modified: "
  audit_copy osvfinding core/pom.xml "s|</project>|  $commons\n&|"
  check "java-multimodule: make audit's OSV scan names a vulnerable dependency of a module, which fails make audit" \
    audit_osv findings "$work/audit-osvfinding" "commons-collections:commons-collections 3.2.1: " "CVE-2015-7501" "not accepted in devkit.toml"
  audit_copy osvaccepted core/pom.xml "s|</project>|  $commons\n&|"
  check "java-multimodule: an accepted OSV advisory no longer fails make audit, and is printed with its reason" \
    audit_osv_accepted "$work/audit-osvaccepted" commons-collections:commons-collections 3.2.1
  audit_copy osvdeployskip core/pom.xml "s|</project>|  <properties><maven.deploy.skip>true</maven.deploy.skip></properties>\n  $commons\n&|"
  check "java-multimodule: a module with maven.deploy.skip stays covered by OSV" \
    audit_osv findings "$work/audit-osvdeployskip" "commons-collections:commons-collections 3.2.1: "
  # Properties that narrow what cyclonedx-maven-plugin writes, or turn it off, in MAVEN_ARGS: the build's arguments beat them
  MAVEN_ARGS="-Dcyclonedx.skipNotDeployed=true -DexcludeTestProject=true -DincludeCompileScope=false -DincludeRuntimeScope=false -DincludeProvidedScope=false -DincludeSystemScope=false -DincludeTestScope=true" \
    check "java-multimodule: make audit with narrowing -D of cyclonedx-maven-plugin change nothing in the SBOM: the finding stays" \
    audit_osv findings "$work/audit-osvdeployskip" "commons-collections:commons-collections 3.2.1: "
  MAVEN_ARGS="-DoutputDirectory=/nonexistent -DoutputFormat=xml -DoutputName=other -DoutputReactorProjects=true -Dcyclonedx.skip=true -Dcyclonedx.skipAttach=false -DexcludeTypes=jar -DexcludeGroupId=commons-collections -DexcludeArtifactId=core,app" \
    check "java-multimodule: make audit with cyclonedx-maven-plugin's output and exclusion settings are forced: the finding stays" \
    audit_osv findings "$work/audit-osvdeployskip" "commons-collections:commons-collections 3.2.1: "
  check "make audit: osv-scanner names highcharts, an LGPL package, a version that does not exist and a git dependency of an npm lockfile until devkit.toml allows or accepts them, and reads both documents of a two-document lockfile" \
    frontend_licenses_live
}

# frontend_licenses_live: scripts/java/frontend_licenses.sh itself, with the pinned scanner and what deps.dev says. The second
# document of the pnpm-lock.yaml holds the offender, and the count of the pass shows that the first was read too. The
# clean lockfile passes once allowed: a dev package with advisories, an optional one, an alias and a bundled one.
frontend_licenses_live() {
  local dir=$check_dir/licenses out package name license
  local -a scan=(env "DEVKIT=$root" "$root/scripts/java/frontend_licenses.sh") offenders=(
    'highcharts non-standard' 'isobject UNKNOWN' 'https://example.invalid/a/b UNKNOWN'
    'mariadb LGPL-2.1-or-later')
  mkdir -p "$dir/npm" "$dir/pnpm" "$dir/clean" && : >"$dir/devkit.toml" && cd "$dir" || return
  cat >npm/package-lock.json <<'JSON'
{"name": "x", "version": "1.0.0", "lockfileVersion": 3, "packages": {
  "": {"name": "x", "version": "1.0.0"},
  "node_modules/isarray": {"version": "2.0.5", "resolved": "https://registry.npmjs.org/isarray/-/isarray-2.0.5.tgz"},
  "node_modules/highcharts": {"version": "12.0.0", "resolved": "https://registry.npmjs.org/highcharts/-/highcharts-12.0.0.tgz"},
  "node_modules/isobject": {"version": "999.0.0", "resolved": "https://registry.npmjs.org/isobject/-/isobject-999.0.0.tgz"},
  "node_modules/from-git": {"version": "1.0.0", "resolved": "git+ssh://git@example.invalid/a/b.git#0123456789012345678901234567890123456789"},
  "node_modules/mariadb": {"version": "3.4.0", "resolved": "https://registry.npmjs.org/mariadb/-/mariadb-3.4.0.tgz"}
}}
JSON
  cat >clean/package-lock.json <<'JSON'
{"name": "x", "version": "1.0.0", "lockfileVersion": 3, "packages": {
  "": {"name": "x", "version": "1.0.0"},
  "node_modules/mariadb": {"version": "3.4.0", "resolved": "https://registry.npmjs.org/mariadb/-/mariadb-3.4.0.tgz"},
  "node_modules/lodash": {"version": "4.17.20", "dev": true, "resolved": "https://registry.npmjs.org/lodash/-/lodash-4.17.20.tgz"},
  "node_modules/fsevents": {"version": "2.3.3", "optional": true, "resolved": "https://registry.npmjs.org/fsevents/-/fsevents-2.3.3.tgz"},
  "node_modules/renamed": {"name": "inherits", "version": "2.0.4", "resolved": "https://registry.npmjs.org/inherits/-/inherits-2.0.4.tgz"},
  "node_modules/renamed/node_modules/ms": {"version": "2.1.3", "inBundle": true}
}}
JSON
  cat >pnpm/pnpm-lock.yaml <<'YAML'
---
lockfileVersion: '9.0'
importers:
  .:
    configDependencies: {}
    packageManagerDependencies:
      isarray: {specifier: 2.0.5, version: 2.0.5}
packages:
  isarray@2.0.5:
    resolution: {integrity: sha512-xHjhDr3cNBK0BzdUJSPXZntQUx/mwMS5Rw4A7lPJ90XGAO6ISP/ePDNuo0vhqOZU+UD5JoodwCAAoZQd3FeAKw==}
snapshots:
  isarray@2.0.5: {}
---
lockfileVersion: '9.0'
importers:
  .:
    dependencies:
      highcharts: {specifier: 12.0.0, version: 12.0.0}
packages:
  highcharts@12.0.0:
    resolution: {integrity: sha512-AAAA}
snapshots:
  highcharts@12.0.0: {}
YAML
  if out=$("${scan[@]}" npm 2>&1); then printf 'passed:\n%s\n' "$out"; return 1; fi
  for package in "${offenders[@]}"; do
    read -r name license <<<"$package"
    [[ $out == *"ERROR: $name "*": license $license"[\ ,]* ]] || { printf 'no %s in:\n%s\n' "$package" "$out"; return 1; }
  done
  [[ $out != *'ERROR: isarray '* ]] || { printf '%s\n' "$out"; return 1; }
  if out=$("${scan[@]}" pnpm 2>&1) || [[ $out != *'ERROR: highcharts 12.0.0: license non-standard '* ]]; then
    printf '%s\n' "$out"
    return 1
  fi
  for package in "${offenders[@]}"; do
    read -r name license <<<"$package"
    printf '[[frontend.licenses.accepted]]\npackage = "%s"\nlicense = "%s"\nreason = "accepted by the test"\n' "$name" "$license"
  done >devkit.toml
  { out=$("${scan[@]}" npm 2>&1) && [[ $out == *'Frontend licenses: 5 packages of npm/package-lock.json, none outside'* ]]; } ||
    { printf '%s\n' "$out"; return 1; }
  printf '[frontend.licenses]\nallowed = ["LGPL-2.1-or-later"]\n' >devkit.toml
  { out=$("${scan[@]}" clean 2>&1) && [[ $out == *'Frontend licenses: 5 packages of clean/package-lock.json, none outside the allowed licenses.'* ]]; } ||
    { printf '%s\n' "$out"; return 1; }
  # the accepted entries that match nothing here would be stale
  printf '[[frontend.licenses.accepted]]\npackage = "highcharts"\nlicense = "non-standard"\nreason = "accepted by the test"\n' >devkit.toml
  { out=$("${scan[@]}" pnpm 2>&1) && [[ $out == *'Frontend licenses: 2 packages of pnpm/pnpm-lock.yaml, none outside'* ]]; } ||
    { printf '%s\n' "$out"; return 1; }
}

# audit_osv clean|findings DIR TEXT...: make audit in DIR, with a dummy NVD_API_KEY and dependency-check's update off (MAVEN_ARGS the
# caller set follows), says each TEXT and, for clean, that OSV judged no finding and failed nothing, for findings, that it listed some
# and the target failed
audit_osv() {
  local out rc=0 text
  out=$(NVD_API_KEY=dummy-key-not-for-the-nvd MAVEN_ARGS="-DautoUpdate=false ${MAVEN_ARGS-}" make_out "$2" audit) || rc=$?
  for text in "${@:3}"; do
    [[ $out == *"$text"* ]] || { printf "no '%s' in:\n%s\n" "$text" "$out"; return 1; }
  done
  if [[ $1 == clean && $out == *"no finding at or above failBuildOnCVSS 0 beyond the "* && $out != *"The OSV check failed"* ||
    $1 == findings && $rc != 0 && $out == *"The OSV check failed (above)"* ]]; then return 0; fi
  printf 'OSV did not say %s (make exited %s):\n%s\n' "$1" "$rc" "$out"
  return 1
}

# audit_osv_accepted DIR PACKAGE VERSION: after DIR's devkit.toml accepts what OSV reports for the package, make audit's OSV step fails nothing
audit_osv_accepted() {
  audit_accept "$@" && audit_osv clean "$1" "Accepted OSV advisories (devkit.toml):" "accepted by the test"
}

# audit_accept DIR PACKAGE VERSION: DIR's devkit.toml accepts each advisory OSV reports for the package, as the ids of one
# make audit run name them
audit_accept() {
  local ids id
  ids=$(NVD_API_KEY=dummy-key-not-for-the-nvd MAVEN_ARGS=-DautoUpdate=false make_out "$1" audit 2>&1 |
    sed -n "s|^ERROR: $2 $3: \([^ ,]*\).*|\1|p" | sort -u) || : # make audit fails on the findings it lists
  [[ -n $ids ]] || return
  for id in $ids; do
    printf '\n[[java.audit.accepted]]\npackage = "%s"\nid = "%s"\nreason = "accepted by the test"\n' "$2" "$id" >>"$1/devkit.toml"
  done
}

# source_encoding DIR: the parent's UTF-8 source and report encoding reach DIR, whose pom sets neither
# (one help:evaluate of the project's properties).
source_encoding() {
  local property
  help_goal "$1" "$1.properties" evaluate -Dexpression=project.properties || return
  for property in project.build.sourceEncoding project.reporting.outputEncoding; do
    grep -qF "<$property>UTF-8</$property>" "$1.properties" || return
  done
}

# annotations_managed DIR: dependency:list, run by the pinned Maven, resolves DIR's spotbugs-annotations
# at the parent's spotbugs.version, in scope provided.
annotations_managed() {
  local mvn want dep
  mvn=$("$root/scripts/lib/pinned_maven.sh") && want=$(spotbugs_version) && [[ -n $want ]] &&
    dep=$(dependency_plugin "$root") &&
    (cd "$1" && "$mvn" -B -q "$dep:list" -DincludeArtifactIds=spotbugs-annotations -DoutputFile="$1.deps") &&
    grep -qF "com.github.spotbugs:spotbugs-annotations:jar:$want:provided" "$1.deps"
}

# stale_csv DIR FIXTURE SED SRC: a copy of FIXTURE in DIR, its main source SRC (in a module, or at the
# root) run through SED, and the CSV of an earlier run, a class StaleOnly dated 2000, planted in
# SRC's module.
stale_csv() {
  setup "$2" "$1" && sed_into "$1/$4" "$3" && mkdir -p "$1/${4%%src/*}target/site/jacoco" &&
    printf '%s\n' 'GROUP,PACKAGE,CLASS,INSTRUCTION_MISSED,INSTRUCTION_COVERED,BRANCH_MISSED,BRANCH_COVERED,LINE_MISSED,LINE_COVERED,COMPLEXITY_MISSED,COMPLEXITY_COVERED,METHOD_MISSED,METHOD_COVERED' \
      'p,stale,StaleOnly,9,1,0,0,9,1,1,0,1,0' >"$1/${4%%src/*}target/site/jacoco/jacoco.csv" &&
    touch -t 200001010000 "$1/${4%%src/*}target/site/jacoco/jacoco.csv"
}

# stale_none: in a monolith whose main source does not compile, make coverage fails, says no module
# wrote a report, and leaves no .coverage.md, though the module holds the CSV of an earlier run and
# the project the report of one.
stale_none() {
  local dir=$work/stale-none
  stale_csv "$dir" "$root/tests/fixtures/java-monolith" 's/^package .*/&\n\nnot java/' src/main/java/devkit/fixture/Greeter.java &&
    echo StaleOnly >"$dir/.coverage.md" &&
    make_says fail "$dir" coverage "no module wrote a coverage report" && [[ ! -e $dir/.coverage.md ]]
}

# stale_partial: in java-multimodule with a compile break in app, make coverage fails, warns that app
# wrote no report and that the report covers only the modules the build reached, and reports core
# alone: not app's earlier CSV, nor a failing test report core holds from an earlier run.
stale_partial() {
  local dir=$work/stale-partial out
  stale_csv "$dir" "$root/tests/fixtures/java-multimodule" 's/^package .*/&\n\nnot java/' app/src/main/java/devkit/fixture/app/Parity.java &&
    mkdir -p "$dir/core/target/surefire-reports" &&
    printf '<testsuite name="devkit.fixture.Gone" failures="1" errors="0"/>' >"$dir/core/target/surefire-reports/TEST-devkit.fixture.Gone.xml" &&
    touch -t 200001010000 "$dir/core/target/surefire-reports/TEST-devkit.fixture.Gone.xml" || return
  if out=$(make_out "$dir" coverage) ||
    [[ $out != *"module app wrote no coverage report"* || $out != *"covers only the modules the build reached"* || $out == *Gone* ]]; then
    printf '%s\n' "$out"
    return 1
  fi
  grep -q devkit.fixture.core "$dir/.coverage.md" && ! grep -q StaleOnly "$dir/.coverage.md"
}

# quarkus_test_covered DIR: the JaCoCo CSV make coverage left in DIR's api has Greeting's instructions,
# branches and lines covered and none missed, while Greeting is still final (ArC rewrites it) and no
# test but GreetingTest, the @QuarkusTest, names it.
quarkus_test_covered() {
  local api=$1/api
  grep -qx 'public final class Greeting {' "$api/src/main/java/devkit/fixture/api/Greeting.java" &&
    ! grep -rqw --exclude=GreetingTest.java Greeting "$api/src/test" &&
    grep -qx '[^,]*,devkit\.fixture\.api,Greeting,0,[1-9][0-9]*,0,[1-9][0-9]*,0,[1-9][0-9]*,.*' "$api/target/site/jacoco/jacoco.csv"
}

# pmd_rules RULESET LIST: every rule the PMD ruleset RULESET excludes or configures is one that its category holds, not
# deprecated, in the parent's PMD, and LIST is the rules RULESET leaves on (tests/pmd_rules.py, with the pmd-java jar in
# ~/.m2, whose SHA-256 it matches against the committed checksums).
pmd_rules() {
  python3 -I -X pycache_prefix="$work/pycache" "$root/tests/pmd_rules.py" "$1" \
    "$root/java/checksums/checksums.sha256" "$HOME/.m2/repository" "$root/java/parent/pom.xml" "$2"
}

# pmd_rules_current [FILE]: FILE (default tests/pmd_rules.txt) is the rules the shipped ruleset leaves on.
pmd_rules_current() { pmd_rules "$root/java/config/pmd-ruleset.xml" "${1:-$root/tests/pmd_rules.txt}"; }

# pmd_rules_reject SED MARK NAME: pmd_rules_current fails on a copy of the list run through SED (which must change it),
# printing NAME after MARK (- left, + joined) and the regeneration command.
pmd_rules_reject() {
  local file=$root/tests/pmd_rules.txt copy=$work/pmd-rules-stale.txt out
  sed "$1" "$file" >"$copy" && ! cmp -s "$copy" "$file" || return
  if out=$(pmd_rules_current "$copy" 2>&1); then
    echo "pmd_rules_current passed on a changed list"
    return 1
  fi
  [[ $out == *"regenerate it with:"* && $out == *$'\n'"  $2 $3"$'\n'* ]] || { printf '%s\n' "$out"; return 1; }
}

# pmd_names_stale: pmd_rules rejects a copy of the shipped ruleset that excludes one rule under its deprecated name
# and configures another under its old category, naming both.
pmd_names_stale() {
  local copy=$work/pmd-names-stale.xml out
  sed 's|"JUnitJupiterTestShouldBePackagePrivate"|"JUnit5TestShouldBePackagePrivate"|
    s|errorprone.xml/AvoidCatchingGenericException|design.xml/AvoidCatchingGenericException|' "$root/java/config/pmd-ruleset.xml" >"$copy" &&
    ! out=$(pmd_rules "$copy" "$root/tests/pmd_rules.txt" 2>&1) &&
    [[ $out == *"deprecates: ['category/java/bestpractices.xml/JUnit5TestShouldBePackagePrivate', 'category/java/design.xml/AvoidCatchingGenericException']"* ]]
}

# integration_tests DIR: make test in DIR with the integration tests on passes, and failsafe ran GreeterIT
# (make coverage runs them too, and fails on a failing one).
integration_tests() {
  local -x MAVEN_ARGS=-DskipITs=false
  make_says pass "$1" test "Tests completed." && [[ -f $1/target/failsafe-reports/devkit.fixture.GreeterIT.txt ]]
}

# spotbugs_pom [PARENT_POM]: the repository-relative path of spotbugs-maven-plugin's pom at the parent's
# spotbugs-plugin.version; fails when the parent sets none.
spotbugs_pom() {
  local plugin
  plugin=$(parent_property spotbugs-plugin.version "$@") && [[ -n $plugin ]] || return
  echo "com/github/spotbugs/spotbugs-maven-plugin/$plugin/spotbugs-maven-plugin-$plugin.pom"
}

# spotbugs_exclusions_match PARENT_POM M2 CHECKSUMS: PARENT_POM's declaration of the analyzer as a plugin
# dependency, which replaces the plugin's own, excludes the same artifacts as the plugin's own declaration, in the
# plugin's pom in the local repository M2 (a later plugin release may add an exclusion). That pom's bytes are parsed
# only after their SHA-256 matched the one CHECKSUMS lists: M2 may hold a copy no checked build resolved. The
# bytecode cache of the module it imports from tests/ goes under $work, not into the checkout.
spotbugs_exclusions_match() {
  local rel
  rel=$(spotbugs_pom "$1") || { echo "spotbugs_exclusions_match: $1 sets no spotbugs-plugin.version" >&2; return 1; }
  python3 -I -X pycache_prefix="$work/pycache" -c 'import sys, xml.etree.ElementTree as ET
from pathlib import Path
sys.path.insert(0, sys.argv[5])
from vaadin_node_version import listed, verified
rel = sys.argv[3]
checksums = Path(sys.argv[4])
data = verified(listed(checksums), rel, Path(sys.argv[2]), checksums)
ns = {"m": "http://maven.apache.org/POM/4.0.0"}
name = lambda e: e.findtext("m:artifactId", "", ns)
def excluded(deps):
    found = [d for d in deps if name(d) == "spotbugs"]
    if len(found) != 1:
        sys.exit(f"{len(found)} declarations of the SpotBugs analyzer where one is expected")
    return {(e.findtext("m:groupId", "", ns), name(e)) for e in found[0].iterfind("m:exclusions/m:exclusion", ns)}
parent = ET.parse(sys.argv[1]).getroot()
own = ET.fromstring(data)
ours = excluded(d for p in parent.iterfind(".//m:plugin", ns) if name(p) == "spotbugs-maven-plugin"
                for d in p.iterfind("m:dependencies/m:dependency", ns))
theirs = excluded(own.iterfind("m:dependencies/m:dependency", ns))
sys.exit(f"the parent excludes {sorted(ours)!r}, the plugin {sorted(theirs)!r}") if ours != theirs else None' \
    "$1" "$2" "$rel" "$3" "$root/tests"
}

# spotbugs_exclusions_reject CASE: spotbugs_exclusions_match refuses spotbugs-maven-plugin's pom (at the parent's
# spotbugs-plugin.version) in $work/exclusions-CASE, a repository of its own, saying so in one line that names it:
# edited, a copy from ~/.m2 with a comment added, whose hash differs (both hashes named); unlisted, a copy, against
# the committed checksums without its line; missing, no copy at all.
spotbugs_exclusions_reject() {
  local repo=$work/exclusions-$1 sums=$root/java/checksums/checksums.sha256 rel out listed want
  rel=$(spotbugs_pom "$root/java/parent/pom.xml") ||
    { echo "spotbugs_exclusions_reject: the parent sets no spotbugs-plugin.version" >&2; return 1; }
  listed=$(grep -F "  $rel" "$sums" | cut -d' ' -f1)
  [[ -n $listed && $listed != *$'\n'* ]] ||
    { echo "spotbugs_exclusions_reject: $sums does not list $rel exactly once" >&2; return 1; }
  mkdir -p "$repo/${rel%/*}" || return
  [[ $1 == missing ]] || cp "$HOME/.m2/repository/$rel" "$repo/$rel" || return
  case $1 in
    edited)
      sed_into "$repo/$rel" 's|</project>|<!-- edited --></project>|' || return
      ! cmp -s "$repo/$rel" "$HOME/.m2/repository/$rel" ||
        { echo "spotbugs_exclusions_reject: the edit left $rel unchanged" >&2; return 1; }
      want=$(python3 -I -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' \
        "$repo/$rel") && want="$repo/$rel has SHA-256 $want, but $sums lists $listed" || return ;;
    unlisted)
      grep -vF "  $rel" "$sums" >"$repo.sums" ||
        { echo "spotbugs_exclusions_reject: $sums has no line left without $rel" >&2; return 1; }
      sums=$repo.sums want="$sums does not list $rel" ;;
    missing) want="$repo/$rel is missing from the local repository" ;;
    *) echo "spotbugs_exclusions_reject: no case $1" >&2; return 1 ;;
  esac
  ! out=$(spotbugs_exclusions_match "$root/java/parent/pom.xml" "$repo" "$sums" 2>&1) ||
    { echo "spotbugs_exclusions_reject: the check passed" >&2; return 1; }
  [[ $out == *"$want"* ]] || { printf 'expected %s in:\n%s\n' "$want" "$out"; return 1; }
}

# engine_version XML PROPERTY: the report XML of SpotBugs or PMD names the parent's PROPERTY as the version that wrote it.
engine_version() {
  python3 -I -c 'import sys, xml.etree.ElementTree as ET
got = ET.parse(sys.argv[1]).getroot().get("version")
sys.exit(f"{sys.argv[1]}: version {got!r}, the parent says {sys.argv[2]!r}") if got != sys.argv[2] else None' "$1" "$(parent_property "$2")"
}

# no_analysis_errors DIR MODULE...: each MODULE of DIR has a SpotBugs report with errors="0".
no_analysis_errors() {
  local module
  for module in "${@:2}"; do
    python3 -I -c 'import sys, xml.etree.ElementTree as ET
errors = ET.parse(sys.argv[1]).getroot().find("Errors").get("errors")
sys.exit(f"{sys.argv[1]}: {errors} analysis errors") if errors != "0" else None' "$1/$module/target/spotbugsXml.xml" || return
  done
}

# devkit_pom REL ARTIFACT EXTRA: a pom devkit.fixture:ARTIFACT:1 inheriting devkit's parent by REL, EXTRA
# before its end.
devkit_pom() {
  printf '<project xmlns="http://maven.apache.org/POM/4.0.0"><modelVersion>4.0.0</modelVersion><parent>'
  printf '<groupId>de.vptr.devkit</groupId><artifactId>devkit-parent</artifactId><version>%s</version>' "${tag#v}"
  printf '<relativePath>%s</relativePath></parent><groupId>devkit.fixture</groupId><artifactId>%s</artifactId>' "$1" "$2"
  printf '<version>1</version>%s</project>\n' "$3"
}

# symlinked_module_parent: the pinned Maven itself, offline with an empty local repository, resolves devkit's
# parent from a symlinked directory where the path written from the location Maven reaches the pom at still
# reaches it once the link is followed, which is parent_check's rule (#211); on these six layouts Maven and
# parent_check agree: parent_check exits 0 exactly where Maven resolved the parent, and 14 where it did not, naming
# the symlinked directory. Resolving gets past the parent, to the first plugin the empty repository lacks. The
# layouts are a real module directory, a module that is a link at the same depth, a real module directory below a
# link at the same depth, a module that is a link changing depth (by either path), and a parent of a module
# reached through a symlinked relativePath. Uses $work/java-multimodule/.devkit, which the fixture loop links
# earlier.
symlinked_module_parent() {
  local dir=$work/symlinked-module mvn layout name rel mod want out checked status
  local parent=.devkit/java/parent/pom.xml
  mvn=$("$root/scripts/lib/pinned_maven.sh") || return
  for layout in real:../$parent same:../$parent below:../../$parent deep-link:../$parent deep-real:../../$parent \
    chain:../../../$parent; do
    name=${layout%%:*} rel=${layout#*:} mod=mod want="Non-resolvable parent POM for devkit.fixture:mod:1"
    rm -rf "$dir" "$dir.m2" && mkdir -p "$dir" "$dir.m2" &&
      ln -s "$work/java-multimodule/.devkit" "$dir/.devkit" || return
    case $name in
      real)
        mkdir "$dir/mod" || return
        want=
        ;;
      same) mkdir "$dir/realmod" && ln -s realmod "$dir/mod" && want= || return ;;
      below)
        mkdir -p "$dir/real/mod" && ln -s real "$dir/lnk" || return
        mod=lnk/mod want=
        ;;
      deep-*) mkdir -p "$dir/x/mod" && ln -s x/mod "$dir/mod" || return ;;
      chain)
        mkdir -p "$dir/a" "$dir/sub" "$dir/real/deep/mid" && ln -s ../real/deep/mid "$dir/sub/lnk" || return
        mod=a want="Non-resolvable parent POM for devkit.fixture:mid:1"
        printf '%s<groupId>devkit.fixture</groupId><artifactId>mid</artifactId><version>1</version>%s\n' \
          '<project xmlns="http://maven.apache.org/POM/4.0.0"><modelVersion>4.0.0</modelVersion><parent>' \
          '<relativePath>../sub/lnk/pom.xml</relativePath></parent><artifactId>a</artifactId></project>' \
          >"$dir/a/pom.xml" &&
          devkit_pom "$rel" mid '' >"$dir/real/deep/mid/pom.xml" || return
        ;;
    esac
    devkit_pom "$parent" root "<packaging>pom</packaging><modules><module>$mod</module></modules>" \
      >"$dir/pom.xml" || return
    [[ $name == chain ]] || devkit_pom "$rel" mod '' >"$dir/$mod/pom.xml" || return
    printf '[devkit]\nversion = "%s"\n' "$tag" >"$dir/devkit.toml" || return
    if out=$(cd "$dir" && kept "$mvn" -B -o -Dmaven.repo.local="$dir.m2" validate); then
      printf '%s\n%s: Maven passed offline with an empty local repository\n' "$out" "$name $rel"
      return 1
    fi
    if [[ -n $want ]]; then
      [[ $out == *"$want"* ]]
    else
      [[ $out != *"Non-resolvable parent POM"* && $out == *"could not be resolved"* ]]
    fi || {
      printf '%s\n%s: not the expected failure\n' "$out" "$name $rel"
      return 1
    }
    status=0
    checked=$(PROJECT_ROOT=$dir DEVKIT=$root python3 -I "$root/scripts/java/parent_check.py" 2>&1) || status=$?
    if [[ $status != "$([[ -n $want ]] && echo 14 || echo 0)" ||
      (-n $want && $checked != *"lies in or below a symlinked directory"*) ]]; then
      printf 'Maven:\n%s\nparent_check (exit %s):\n%s\n%s: parent_check disagrees with Maven\n' \
        "$out" "$status" "$checked" "$name $rel"
      return 1
    fi
  done
}

# local_pom ARTIFACT REL PARENT-ARTIFACT PARENT-VERSION: a pom devkit.fixture:ARTIFACT:1 of packaging pom, asking for
# the parent devkit.fixture:PARENT-ARTIFACT:PARENT-VERSION at REL.
local_pom() {
  printf '<project xmlns="http://maven.apache.org/POM/4.0.0"><modelVersion>4.0.0</modelVersion><parent>'
  printf '<groupId>devkit.fixture</groupId><artifactId>%s</artifactId><version>%s</version>' "$3" "$4"
  printf '<relativePath>%s</relativePath></parent><artifactId>%s</artifactId><version>1</version>' "$2" "$1"
  printf '<packaging>pom</packaging></project>\n'
}

# pom_in DIR: stdin is DIR's pom.xml.
pom_in() { mkdir -p "$1" && cat >"$1/pom.xml"; }

# has_all TEXT STRING...: TEXT holds every STRING.
has_all() {
  local string
  for string in "${@:2}"; do [[ $1 == *"$string"* ]] || return; done
}

# parent_read_agreement: the pinned Maven itself, offline with an empty local repository, reads a parent by the first
# path asked under the parent's coordinates as the child writes them (groupId, artifactId and version) and looks it up
# in a repository for the same coordinates at another path, which is parent_check's rule. On these thirty-two layouts
# Maven and parent_check agree: where Maven's model reads every parent locally (no "Non-resolvable parent POM"; it gets
# to the reactor) parent_check exits 0, and where it does not parent_check exits 14. Per layout, wants holds the parts
# of Maven's "Non-resolvable parent POM" lines that name the pom whose parent it looks up ("... for <pom>", after the
# asked range where there is one) and, where Maven gets past that pom, the parent it then looks up ("<gav> (absent)"),
# and keys those of parent_check's ERROR line that name the poms and the rule: a pom that "reaches the parent" (a parent
# reached by two paths), one that "asks for the parent" and cannot read it there (a parent Maven skips, or one whose
# range it cannot compare), or one whose <relativePath> "reaches" an outside pom, its chain inheriting a devkit
# parent. The layouts: a module's parent reached by two paths one through a symlink, with a module of one of them listed
# before and after (w1, w1swap), a parent reached at one depth by two paths one through a link (palias), two files
# holding one parent's coordinates (twocopies), the same range asked of two such files (vrpass), and one parent asked as
# 1 and as [1,2), by a link to the file (vrref) and by a second file (vrmix). Then, with Maven looking the parent up in
# a repository: an empty relativePath beside the parent listed as a module (b1), a relativePath to a pom with other
# coordinates (b2), a parent whose <version/> is empty (b3b), one asked by a relativePath reaching nothing before and
# after another module reads it (b5, b5swap), a literal version that differs (litmis), a range excluding the version
# (exrange), a parent version that is a property (propver) and a parent with an empty <groupId/> (emptygroup); and a
# parent whose ${revision} is asked as ${revision}, which Maven reads locally (revision). Then a range whose bound holds
# a no-break space, which Maven's trim keeps (nbsp), a parent whose <name> holds an HTML entity, which Maven resolves
# (entity), a <relativePath> ending in /. beside the parent listed as a module (dotfile), a parent whose <groupId> or
# <artifactId> is a property, which Maven compares as text (propgroup, propartifact), a range [1.0,2) of the version 1,
# which Maven reads locally (zerorange), and a range [1,2) of the version 1.0-SNAPSHOT (snaprange). Last, outside the
# project: the parent of one child in the project and of another at a copy outside it, in both module orders (outside2,
# outside2swap), a parent outside the project that inherits devkit's parent (outsidedevkit), a range parent_check cannot
# compare asked of such a parent (outsiderange), an outside parent whose own parent is an unlisted pom in the project
# with an empty devkit relativePath (reenter), a parent asked at a project pom by one module and at an outside copy by
# the outside parent of another, in both module orders (outsidetwo, outsidetwoswap), and an outside parent asking for
# the root's coordinates with an empty relativePath (outsideholder). Uses $work/java-multimodule/.devkit, which the
# fixture loop links earlier.
parent_read_agreement() {
  local dir=$work/parent-reads mvn layout name order out checked status modules ask1 ask2 p2version edit
  local outside=$work/parent-reads-outside orel=../../parent-reads-outside up=../.devkit/java/parent/pom.xml
  local bad="Non-resolvable parent POM" ask="m1/pom.xml asks for the parent devkit.fixture:p:" nbsp=$'\xc2\xa0'
  local plain_p='<project xmlns="http://maven.apache.org/POM/4.0.0"><modelVersion>4.0.0</modelVersion><groupId>devkit.fixture</groupId><artifactId>p</artifactId><version>1</version><packaging>pom</packaging></project>'
  local -a listed defs wants keys
  mvn=$("$root/scripts/lib/pinned_maven.sh") || return
  for layout in "w1:a m" "w1swap:m a" "palias:m1 m2" "twocopies:m1 m2" "vrpass:m1 m2" "vrref:m1 m2" "vrmix:m1 m2" \
    "b1:m1 p" "b2:m1 p" "b3b:m1" "b5:m1 m2" "b5swap:m2 m1" "litmis:m1" "exrange:m1" "propver:m1" "emptygroup:m1" \
    "revision:m1" "nbsp:m1" "entity:m1" "dotfile:m1 p" "propgroup:m1" "propartifact:m1" "zerorange:m1" "snaprange:m1" \
    "outside2:m1 m2" "outside2swap:m2 m1" "outsidedevkit:m1" "outsiderange:m1" "reenter:m1" "outsidetwo:m1 m2" \
    "outsidetwoswap:m2 m1" "outsideholder:m1"; do
    name=${layout%%:*} order=${layout#*:} defs=() wants=("$bad for devkit.fixture:m1:1") keys=("$ask" "but Maven does not read it there")
    rm -rf "$dir" "$dir.m2" "$outside" && mkdir -p "$dir" "$dir.m2" "$outside" &&
      ln -s "$work/java-multimodule/.devkit" "$dir/.devkit" || return
    read -ra listed <<<"$order"
    ask1=1 ask2=1 p2version=1
    case $name in
      w1) wants=("$bad for devkit.fixture:a:1") keys=("x/alink/pom.xml (the pom file a/pom.xml) reaches the parent") ;;
      w1swap) wants=("$bad for devkit.fixture:p:1" "$bad for devkit.fixture:a:1") keys=("x/alink/pom.xml (the pom file a/pom.xml) reaches the parent") ;;
      palias | twocopies) wants=("$bad for devkit.fixture:m2:1") keys=("m2/pom.xml reaches the parent") ;;
      vrpass)
        ask1='[1,2)' ask2='[1,2)' p2version=1.5
        wants=("$bad devkit.fixture:p:[1,2) for devkit.fixture:m2:1") keys=("m2/pom.xml reaches the parent")
        ;;
      vrref | vrmix) ask2='[1,2)' wants=() keys=() ;;
      litmis) ask1=2 ;;
      exrange) ask1='[2,3)' wants=("$bad devkit.fixture:p:[2,3) for devkit.fixture:m1:1") ;;
      revision) ask1="\${revision}" defs=(-Drevision=1) wants=() keys=() ;;
      nbsp)
        ask1='[1&#160;,2)'
        wants=("$bad devkit.fixture:p:[1$nbsp,2) for devkit.fixture:m1:1")
        keys=("$ask" "but parent_check cannot tell whether Maven reads it there")
        ;;
      entity) wants=() keys=() ;;
      snaprange)
        ask1='[1,2)' p2version=1.0-SNAPSHOT
        wants=("$bad devkit.fixture:p:[1,2) for devkit.fixture:m1:1")
        keys=("$ask" "but parent_check cannot tell whether Maven reads it there")
        ;;
      zerorange) ask1='[1.0,2)' wants=() keys=() ;;
      outside2) wants=("$bad for devkit.fixture:m2:1") keys=("m2/pom.xml reaches the parent") ;;
      outside2swap) wants=("$bad for devkit.fixture:m1:1") keys=("m1/pom.xml reaches the parent") ;;
      outsidedevkit)
        wants=("$bad for devkit.fixture:q:1" "de.vptr.devkit:devkit-parent:pom:${tag#v} (absent)")
        keys=("m1/pom.xml's <relativePath> for its parent devkit.fixture:q:1 reaches" "q/pom.xml, outside the project, which inherits a devkit parent")
        ;;
      outsiderange)
        wants=("$bad for devkit.fixture:o:1" "de.vptr.devkit:devkit-parent:pom:${tag#v} (absent)")
        keys=("m1/pom.xml's <relativePath> for its parent devkit.fixture:o:[1,2),[3,4) reaches" "o/pom.xml, outside the project, which inherits a devkit parent")
        ;;
      reenter)
        wants=("$bad for devkit.fixture:q:1" "de.vptr.devkit:devkit-parent:pom:${tag#v} (absent)")
        keys=("m1/pom.xml's <relativePath> for its parent devkit.fixture:o:1 reaches" "and q/pom.xml, which a <relativePath> on the chain reaches, inherits a devkit parent")
        ;;
      outsidetwo) wants=("$bad for devkit.fixture:o:1") keys=("o/pom.xml (on the chain from m2/pom.xml's <relativePath>) reaches the parent devkit.fixture:p:1 at" "and m1/pom.xml at p/pom.xml") ;;
      outsidetwoswap) wants=("$bad for devkit.fixture:m1:1") keys=("o/pom.xml (on the chain from m2/pom.xml's <relativePath>) reaches the parent devkit.fixture:p:1 at" "and m1/pom.xml at p/pom.xml") ;;
      outsideholder)
        wants=("$bad for devkit.fixture:o:1" "devkit.fixture:root:pom:1 (absent)")
        keys=("o/pom.xml (on the chain from m1/pom.xml's <relativePath>) asks for the parent devkit.fixture:root:1, which pom.xml holds in the project"
          "(its <relativePath> is empty)")
        ;;
    esac
    case $name in
      b3b) edit='s|<version>1</version>|<version/>|' ;;
      propver) edit="s|<version>1</version>|<version>\${pv}</version>|" ;;
      emptygroup) edit='s|<groupId>devkit.fixture</groupId>|<groupId/>|' ;;
      revision) edit="s|<version>1</version>|<version>\${revision}</version>|" ;;
      propgroup) edit="s|<groupId>devkit.fixture</groupId>|<groupId>\${g}</groupId>|" ;;
      propartifact) edit="s|<artifactId>p</artifactId>|<artifactId>\${a}</artifactId>|" ;;
    esac
    modules=$(printf '<module>%s</module>' "${listed[@]}")
    case $name in
      w1 | w1swap)
        local_pom a ../p/pom.xml p 1 | pom_in "$dir/a" &&
          local_pom m ../x/alink/pom.xml a 1 | pom_in "$dir/m" &&
          devkit_pom "$up" p '<packaging>pom</packaging>' | pom_in "$dir/p" &&
          mkdir "$dir/x" && ln -s ../a "$dir/x/alink" && ln -s ../p "$dir/x/p" || return
        ;;
      palias)
        devkit_pom "$up" a '<packaging>pom</packaging>' | pom_in "$dir/a" &&
          local_pom m1 ../a/pom.xml a 1 | pom_in "$dir/m1" &&
          local_pom m2 ../alink/pom.xml a 1 | pom_in "$dir/m2" && ln -s a "$dir/alink" || return
        ;;
      twocopies | vrpass | vrmix)
        devkit_pom "$up" p '<packaging>pom</packaging>' | pom_in "$dir/p1" &&
          devkit_pom "$up" p '<packaging>pom</packaging>' | sed "s|<version>1</version>|<version>$p2version</version>|" |
          pom_in "$dir/p2" &&
          local_pom m1 ../p1/pom.xml p "$ask1" | pom_in "$dir/m1" &&
          local_pom m2 ../p2/pom.xml p "$ask2" | pom_in "$dir/m2" || return
        ;;
      vrref)
        devkit_pom "$up" p '<packaging>pom</packaging>' | pom_in "$dir/p" &&
          local_pom m1 ../p/pom.xml p "$ask1" | pom_in "$dir/m1" &&
          local_pom m2 ../plink/pom.xml p "$ask2" | pom_in "$dir/m2" && ln -s p "$dir/plink" || return
        ;;
      b1 | b2 | litmis | exrange | zerorange | nbsp | dotfile)
        devkit_pom "$up" p '<packaging>pom</packaging>' | pom_in "$dir/p" || return
        case $name in
          b1) local_pom m1 '' p 1 | pom_in "$dir/m1" || return ;;
          dotfile) local_pom m1 ../p/pom.xml/. p 1 | pom_in "$dir/m1" || return ;;
          b2) local_pom m1 ../q/pom.xml p 1 | pom_in "$dir/m1" &&
            devkit_pom "$up" q '<packaging>pom</packaging>' | pom_in "$dir/q" || return ;;
          *) local_pom m1 ../p/pom.xml p "$ask1" | pom_in "$dir/m1" || return ;;
        esac
        ;;
      entity)
        devkit_pom "$up" p '<name>a&nbsp;b</name><packaging>pom</packaging>' | pom_in "$dir/p" &&
          local_pom m1 ../p/pom.xml p 1 | pom_in "$dir/m1" || return
        ;;
      snaprange)
        devkit_pom "$up" p '<packaging>pom</packaging>' | sed "s|<version>1</version>|<version>$p2version</version>|" |
          pom_in "$dir/p" && local_pom m1 ../p/pom.xml p "$ask1" | pom_in "$dir/m1" || return
        ;;
      outside2 | outside2swap)
        devkit_pom "$up" p '<packaging>pom</packaging>' | pom_in "$dir/p" &&
          local_pom m1 ../p/pom.xml p 1 | pom_in "$dir/m1" &&
          local_pom m2 "$orel/p/pom.xml" p 1 | pom_in "$dir/m2" && printf '%s\n' "$plain_p" | pom_in "$outside/p" || return
        ;;
      outsidedevkit)
        devkit_pom .devkit/java/parent/pom.xml q '<packaging>pom</packaging>' | pom_in "$outside/q" &&
          local_pom m1 "$orel/q/pom.xml" q 1 | pom_in "$dir/m1" || return
        ;;
      outsiderange)
        devkit_pom .devkit/java/parent/pom.xml o '<packaging>pom</packaging>' | pom_in "$outside/o" &&
          local_pom m1 "$orel/o/pom.xml" o '[1,2),[3,4)' | pom_in "$dir/m1" || return
        ;;
      reenter)
        devkit_pom '' q '<packaging>pom</packaging>' | pom_in "$dir/q" &&
          local_pom o ../../parent-reads/q/pom.xml q 1 | pom_in "$outside/o" &&
          local_pom m1 "$orel/o/pom.xml" o 1 | pom_in "$dir/m1" || return
        ;;
      outsidetwo | outsidetwoswap)
        devkit_pom "$up" p '<packaging>pom</packaging>' | pom_in "$dir/p" &&
          local_pom m1 ../p/pom.xml p 1 | pom_in "$dir/m1" &&
          local_pom m2 "$orel/o/pom.xml" o 1 | pom_in "$dir/m2" &&
          local_pom o ../p/pom.xml p 1 | pom_in "$outside/o" && printf '%s\n' "$plain_p" | pom_in "$outside/p" || return
        ;;
      outsideholder)
        local_pom o '' root 1 | pom_in "$outside/o" && local_pom m1 "$orel/o/pom.xml" o 1 | pom_in "$dir/m1" || return
        ;;
      b3b | propver | emptygroup | revision | propgroup | propartifact)
        devkit_pom "$up" p '<properties><pv>1</pv><g>devkit.fixture</g><a>p</a></properties><packaging>pom</packaging>' |
          sed -e "$edit" |
          pom_in "$dir/p" && local_pom m1 ../p/pom.xml p "$ask1" | pom_in "$dir/m1" || return
        ;;
      b5 | b5swap)
        devkit_pom "$up" p '<packaging>pom</packaging>' | pom_in "$dir/p" &&
          local_pom m1 ../nowhere/pom.xml p 1 | pom_in "$dir/m1" &&
          local_pom m2 ../p/pom.xml p 1 | pom_in "$dir/m2" || return
        ;;
    esac
    devkit_pom "${up#../}" root "<packaging>pom</packaging><modules>$modules</modules>" >"$dir/pom.xml" || return
    printf '[devkit]\nversion = "%s"\n' "$tag" >"$dir/devkit.toml" || return
    # Java writes stdout in the locale's charset, so under C or POSIX Maven would print nbsp's U+00A0 as '?'.
    out=$(cd "$dir" && MAVEN_OPTS="${MAVEN_OPTS:+$MAVEN_OPTS }-Dstdout.encoding=UTF-8" kept "$mvn" -B -o \
      ${defs[@]+"${defs[@]}"} -Dmaven.repo.local="$dir.m2" validate) || true
    if ((${#wants[@]})); then
      has_all "$out" "${wants[@]}"
    else
      [[ $out != *"$bad"* && $out == *"Reactor Build Order"* ]]
    fi || {
      printf '%s\n%s: not the expected Maven model result\n' "$out" "$name"
      return 1
    }
    status=0
    checked=$(PROJECT_ROOT=$dir DEVKIT=$root python3 -I "$root/scripts/java/parent_check.py" 2>&1) || status=$?
    if [[ $status != "$((${#wants[@]} ? 14 : 0))" ]] || ! has_all "$checked" ${keys[@]+"${keys[@]}"}; then
      printf 'Maven:\n%s\nparent_check (exit %s):\n%s\n%s: parent_check disagrees with Maven\n' \
        "$out" "$status" "$checked" "$name"
      return 1
    fi
  done
}

# no_log_lines DIR PATTERN TARGET...: none of the logs of DIR's passing TARGETs holds a line matching the extended
# regex PATTERN. The Maven targets run under -q, so a [WARNING] line is a finding the two loggers mvn_checked.sh raises
# let through, or noise to fix, and a Quarkus startup banner is console logging a module switched back on.
no_log_lines() {
  local target log
  for target in "${@:3}"; do
    log=$1.$target.log
    [[ -s $log ]] || {
      echo "$log is missing or empty"
      return 1
    }
    ! grep -nE "$2" "$log" || return
  done
}

# launcher_java: the java launcher of the JDK launcher_javac names
launcher_java() {
  local javac
  javac=$(launcher_javac)
  echo "${javac%javac}java"
}

# unused_methods_run MODULE...: scripts/java/UnusedMethods.java from source, under a C locale (its output is UTF-8 whatever
# the locale), its accepted methods on stdin those of $unused_methods_accepted, one per line, none when it is unset
unused_methods_run() {
  LC_ALL=C "$(launcher_java)" "$root/scripts/java/UnusedMethods.java" "$@" <<<"${unused_methods_accepted-}"
}

# unused_methods_classpaths DIR: the classpath files of DIR's modules: core sees the stub jar, app core's classes and the stub jar
unused_methods_classpaths() {
  mkdir -p "$1/core/target/devkit" "$1/app/target/devkit" &&
    printf '%s\n' "$1/stub.jar" >"$1/core/target/devkit/classpath" &&
    printf '%s:%s\n' "$1/core/target/classes" "$1/stub.jar" >"$1/app/target/devkit/classpath"
}

# unused_methods_base: once per run, in $work/unused-methods/base, the corpus of tests/fixtures/unused-methods: the stub library
# in a jar, and the modules core and app (which depends on core and the stub) compiled into target/classes, with their
# classpath files; core's gen/Generated.java is compiled from target/generated-sources, where the program looks for it.
unused_methods_base() {
  local fixture=$root/tests/fixtures/unused-methods base=$work/unused-methods/base javac bin
  javac=$(launcher_javac) bin=${javac%/*}
  [[ ! -e $base.done ]] || return 0
  rm -rf "$base" && mkdir -p "$base/stub-classes" "$base/core/target/classes" "$base/core/target/generated-sources/annotations" "$base/app/target/classes" &&
    cp -r "$fixture/core/src" "$base/core/" && cp -r "$fixture/app/src" "$base/app/" &&
    cp -r "$fixture/core/generated/." "$base/core/target/generated-sources/annotations/" &&
    find "$fixture/stub" -name '*.java' -print0 | xargs -0 "$javac" -proc:none -encoding UTF-8 -d "$base/stub-classes" &&
    "$bin/jar" --create --file "$base/stub.jar" -C "$base/stub-classes" . &&
    find "$base/core/src" "$base/core/target/generated-sources" -name '*.java' -print0 |
    xargs -0 "$javac" -proc:none -encoding UTF-8 -cp "$base/stub.jar" -d "$base/core/target/classes" &&
    find "$base/app/src" -name '*.java' -print0 |
    xargs -0 "$javac" -proc:none -encoding UTF-8 -cp "$base/core/target/classes:$base/stub.jar" -d "$base/app/target/classes" &&
    unused_methods_classpaths "$base" &&
    touch "$base.done"
}

# unused_methods_compiles: javac --release 24 -Xlint:all -Werror accepts every Java program of scripts/java
unused_methods_compiles() {
  mkdir -p "$work/unused-methods/program" &&
    "$(launcher_javac)" --release 24 -Xlint:all -Werror -d "$work/unused-methods/program" "$root"/scripts/java/*.java
}

# unused_methods_parses FILE: unused_methods.py, which reads the program's output, accepts every line of FILE
unused_methods_parses() {
  python3 -I -B -c 'import sys
sys.path.insert(0, sys.argv[1])
from unused_methods import LINE
with open(sys.argv[2], encoding="utf-8") as f:
    bad = [line for line in f.read().splitlines() if not LINE.fullmatch(line)]
sys.exit(f"unused_methods.py rejects: {bad}" if bad else 0)' "$root/scripts/java" "$1"
}

# unused_methods_corpus: the program's output on the corpus is exactly expected.txt, with nothing on stderr, and
# unused_methods.py, which reads that output, accepts every line of it
unused_methods_corpus() {
  local base=$work/unused-methods/base fixture=$root/tests/fixtures/unused-methods
  unused_methods_base || return
  unused_methods_run "$base/core" "$base/app" >"$base/actual" 2>"$base/stderr" || { cat "$base/stderr"; return 1; }
  [[ ! -s $base/stderr ]] || { cat "$base/stderr"; return 1; }
  diff -u "$fixture/expected.txt" "$base/actual" && unused_methods_parses "$base/actual"
}

# unused_methods_accepting: on the corpus, the accepted methods and what only they reach (the chain below chainHead) leave
# expected.txt's list, one of a non-ASCII name under a C locale too; a method production code reaches (fromStaticInit)
# and one that does not exist are stale; chainEnd, which the accepted chainHead reaches through chainMiddle, is unneeded,
# one of ping and pong, which call each other, is, and recursive, which only calls itself, is not; unused_methods.py
# accepts every line
unused_methods_accepting() {
  local base=$work/unused-methods/base fixture=$root/tests/fixtures/unused-methods unused_methods_accepted
  unused_methods_base || return
  unused_methods_accepted=$(printf 'core.%s\n' 'Service#chainHead()' 'Service#chainEnd()' 'Uncalled#pong()' 'Uncalled#ping()' \
    'Service#recursive()' 'Service#grüße()' 'Service#gone()' 'Dispatch#fromStaticInit()')
  {
    grep -vxF "$(printf 'core.%s\n' 'Service#chainHead()' 'Service#chainMiddle()' 'Service#chainEnd()' 'Uncalled#ping()' \
      'Uncalled#pong()' 'Service#recursive()' 'Service#grüße()')" "$fixture/expected.txt" &&
      printf 'stale core.%s\n' 'Dispatch#fromStaticInit()' 'Service#gone()' &&
      printf 'unneeded core.%s\n' 'Service#chainEnd()' 'Uncalled#ping()'
  } >"$base/accepting.expected" || return
  unused_methods_run "$base/core" "$base/app" >"$base/accepting.actual" 2>"$base/accepting.stderr" ||
    { cat "$base/accepting.stderr"; return 1; }
  [[ ! -s $base/accepting.stderr ]] || { cat "$base/accepting.stderr"; return 1; }
  diff -u "$base/accepting.expected" "$base/accepting.actual" && unused_methods_parses "$base/accepting.actual"
}

# unused_methods_append_classpath FILE ENTRY: ENTRY after the entries of the one-line classpath FILE
unused_methods_append_classpath() {
  local line
  line=$(<"$1")
  printf '%s:%s\n' "$line" "$2" >"$1"
}

# class_corrupt CLASS TEXT: the one UTF-8 constant TEXT of the class file CLASS starts with 0xFF, which no
# UTF-8 holds
class_corrupt() {
  python3 -I -B -c 'import sys
path, text = sys.argv[1], sys.argv[2].encode()
with open(path, "rb") as f:
    data = f.read()
assert data.count(text) == 1, f"{text!r} is not one constant of {path}"
with open(path, "wb") as f:
    f.write(data.replace(text, b"\xff" + text[1:]))' "$1" "$2"
}

# unused_methods_reject CASE TEXT...: in a copy of the corpus changed as CASE says, the program exits non-zero, prints nothing
# on stdout and one ERROR line naming each TEXT on stderr, with no stack trace
unused_methods_reject() {
  local name=$1 dir=$work/unused-methods/reject-$1 out err rc=0 text
  local modules=("$dir/core" "$dir/app")
  shift
  unused_methods_base && rm -rf "$dir" && cp -r "$work/unused-methods/base" "$dir" && unused_methods_classpaths "$dir" || return
  case $name in
    multi-release) mkdir -p "$dir/app/target/classes/META-INF/versions/9/app" &&
      cp "$dir/app/target/classes/app/Main.class" "$dir/app/target/classes/META-INF/versions/9/app/" ;;
    directory) mkdir "$dir/app/target/classes/app/Dir.class" ;;
    broken-method-name) class_corrupt "$dir/app/target/classes/app/Main.class" unusedInApp ;;
    broken-call) class_corrupt "$dir/app/target/classes/app/Main.class" crossModule ;;
    invalid-path) printf 'a\0b\n' >"$dir/app/target/devkit/classpath" ;;
    no-classpath-file) rm "$dir/app/target/devkit/classpath" ;;
    missing-entry) unused_methods_append_classpath "$dir/app/target/devkit/classpath" "$dir/nowhere.jar" ;;
    broken-source-file) class_corrupt "$dir/app/target/classes/app/Main.class" Main.java ;;
    foreign-directory) mkdir "$dir/elsewhere" && unused_methods_append_classpath "$dir/app/target/devkit/classpath" "$dir/elsewhere" ;;
    unreadable-jar) printf 'not a zip' >"$dir/broken.jar" && unused_methods_append_classpath "$dir/app/target/devkit/classpath" "$dir/broken.jar" ;;
    unresolved-supertype)
      : >"$dir/core/target/devkit/classpath" && printf '%s\n' "$dir/core/target/classes" >"$dir/app/target/devkit/classpath" ;;
    duplicate-class) mkdir "$dir/app/target/classes/core" &&
      cp "$dir/core/target/classes/core/Service.class" "$dir/app/target/classes/core/" ;;
    *) echo "unused_methods_reject: no case $name"; return 1 ;;
  esac || return
  out=$(unused_methods_run "${modules[@]}" 2>"$dir/stderr") || rc=$?
  err=$(<"$dir/stderr")
  [[ $rc != 0 && -z $out && $err == "ERROR: "* && $err != *$'\n'* && $err != *$'\tat '* && $err != *Exception* ]] || {
    printf 'exit %s, stdout [%s], stderr:\n%s\n' "$rc" "$out" "$err"
    return 1
  }
  for text in "$@"; do
    [[ $err == *"$text"* ]] || { printf 'stderr does not name %s:\n%s\n' "$text" "$err"; return 1; }
  done
}

# unused_methods_lint: make lint on a monolith copy fails on a method devkit.toml no longer accepts and on an entry
# accepting a method that is not unused, each with its ERROR line, and make test on that method with the same line; and,
# with the original entries and the target/ those runs built, whose target/devkit/classpath is old by then, a pom that
# redeclares the execution unused-methods with <skip>true</skip> fails make lint, naming the module, because
# unused_methods.py --prepare removes that file before Maven.
unused_methods_lint() {
  local dir=$work/unused-methods-lint toml=$work/unused-methods-lint/devkit.toml
  setup "$root/tests/fixtures/java-monolith" "$dir" && cp "$toml" "$toml.orig" &&
    sed_into "$toml" '/^\[\[java.unused-methods.accepted\]\]$/{N;N;/#parse(/d}' &&
    unused_accepted "$dir" 'devkit.fixture.Greeter#gone()' &&
    make_says fail "$dir" lint "ERROR: no production code reaches devkit.fixture.Greeter#parse(java.lang.String)" \
      "ERROR: stale [[java.unused-methods.accepted]] entry, not an unused method: devkit.fixture.Greeter#gone()" &&
    make_says fail "$dir" test "ERROR: no production code reaches devkit.fixture.Greeter#parse(java.lang.String)" &&
    cp "$toml.orig" "$toml" &&
    dependency_plugin_pom "$dir" '<executions><execution><id>unused-methods</id><configuration><skip>true</skip></configuration></execution></executions>' &&
    make_says fail "$dir" lint "module . has no target/devkit/classpath"
}

# dependency_plugin_pom DIR XML: DIR's pom.xml declares maven-dependency-plugin with XML (its children after the version)
dependency_plugin_pom() {
  sed_into "$1/pom.xml" "s|</project>|<build><plugins><plugin><artifactId>maven-dependency-plugin</artifactId><version>3.11.0</version>$2</plugin></plugins></build></project>|"
}

# dependency_classpath_pinned: make lint on a monolith copy writes the same target/devkit/classpath, and passes, with
# every pinned parameter of maven-dependency-plugin's build-classpath set to another value than the pinned one, and with
# a plugin-level <prefix> and <skip> in the project's pom. Two of those values change nothing here even without the pin:
# make lint deletes the file anyway (mdep.regenerateFile), and the fixture has no classifier (excludeClassifiers).
dependency_classpath_pinned() {
  local dir=$work/dependency-pins file=$work/dependency-pins/target/devkit/classpath plain
  setup "$root/tests/fixtures/java-monolith" "$dir" && make_says pass "$dir" lint && plain=$(<"$file") &&
    [[ $plain == /* ]] || return
  local -a args=(
    -Dmdep.prefix=/devkit-nowhere -Dmdep.localRepoProperty=REPO -Dmdep.pathSeparator=:/devkit-nowhere.jar: -Dmdep.fileSeparator=#
    -DexcludeArtifactIds=jsr305 -DexcludeGroupIds=com.github.spotbugs -DexcludeClassifiers=sources -DexcludeScope=compile
    -DexcludeTypes=jar -DexcludeTransitive=true -DincludeArtifactIds=devkit-nowhere -DincludeGroupIds=devkit-nowhere
    -DincludeClassifiers=sources -DincludeScope=runtime -DincludeTypes=pom -Dclassifier=sources -Dtype=pom
    -Dmdep.skip=true -Dmdep.outputFile="$dir/devkit-nowhere.classpath" -Dmdep.outputProperty=devkit.nowhere
    -Dmdep.outputFilterFile=true -DoutputEncoding=UTF-16 -Dmdep.regenerateFile=false)
  local -x MAVEN_ARGS="${args[*]}"
  make_says pass "$dir" lint && [[ $(<"$file") == "$plain" && ! -e $dir/devkit-nowhere.classpath ]] || return
  dependency_plugin_pom "$dir" '<configuration><prefix>/devkit-nowhere</prefix><skip>true</skip></configuration>' &&
    MAVEN_ARGS='' make_says pass "$dir" lint && [[ $(<"$file") == "$plain" ]]
}

# unused_methods_modules CASE: make lint, on a copy of a fixture changed as CASE says,
#   unlisted: java-multimodule with MODULES listing only core reads app too (a method added to app fails it, naming it;
#     the fixture's own entries pass it, both checks naming both modules)
#   skipmain: a java-multimodule app that sets <skipMain>true</skipMain> for the compiler (its test, which needs its
#     classes, and the Parity entry, now stale, are dropped) passes, saying the module is not checked
#   prepared: a java-monolith devkit.toml with a malformed entry fails, under make test too, before Maven starts: nothing
#     is compiled
unused_methods_modules() {
  local dir=$work/unused-methods-$1 proto=java-multimodule
  [[ $1 != prepared ]] || proto="java-monolith"
  setup "$root/tests/fixtures/$proto" "$dir" || return
  # shellcheck disable=SC2016 # sed's $ is the last line
  case $1 in
    unlisted)
      sed_into "$dir/Makefile" 's/^MODULES  *:= core app/MODULES      := core/' &&
        make_says pass "$dir" lint "Lint checks completed." "accepted in devkit.toml. Modules read: core, app." \
          "Tool-named annotations: none. Modules read: core, app." &&
        sed_into "$dir/app/src/main/java/devkit/fixture/app/Parity.java" '$s|^}$|\n    /** Returns twice {@code number}. */\n    public int twice(final int number) {\n        return number * 2;\n    }\n}|' &&
        make_says fail "$dir" lint "ERROR: no production code reaches devkit.fixture.app.Parity#twice(int)" ;;
    skipmain)
      sed_into "$dir/app/pom.xml" 's|</project>|  <build><plugins><plugin><artifactId>maven-compiler-plugin</artifactId><configuration><skipMain>true</skipMain></configuration></plugin></plugins></build>\n&|' &&
        rm "$dir/app/src/test/java/devkit/fixture/app/ParityTest.java" &&
        sed_into "$dir/devkit.toml" '/^\[\[java.unused-methods.accepted\]\]$/{N;N;/Parity#of/d}' &&
        make_says pass "$dir" lint "Not checked for unused methods: module app has sources but no compiled class (<skipMain>, or an output directory other than target/classes?)." \
          "accepted in devkit.toml. Modules read: core." ;;
    prepared)
      unused_accepted "$dir" 'devkit.fixture.Greeter#nowhere' &&
        make_says fail "$dir" lint "needs a method in the form" && make_says fail "$dir" test "needs a method in the form" &&
        [[ ! -e $dir/target/classes ]] ;;
    *) echo "unused_methods_modules: no case $1"; return 1 ;;
  esac
}

# unused_methods_test_jar: on a java-multimodule copy whose app tests depend on core's test-jar, which no repository
# holds, make lint and make test pass, and the classpath file make test leaves names core by target/classes, not by a jar.
unused_methods_test_jar() {
  local dir=$work/unused-methods-test-jar
  # shellcheck disable=SC2016 # Maven's ${project.version}
  setup "$root/tests/fixtures/java-multimodule" "$dir" &&
    sed_into "$dir/core/pom.xml" 's|^</project>|  <build><plugins><plugin><artifactId>maven-jar-plugin</artifactId><executions><execution><goals><goal>test-jar</goal></goals></execution></executions></plugin></plugins></build>\n&|' &&
    sed_into "$dir/app/pom.xml" 's|^  </dependencies>|    <dependency><groupId>devkit.fixture</groupId><artifactId>core</artifactId><version>${project.version}</version><type>test-jar</type><scope>test</scope></dependency>\n&|' &&
    make_says pass "$dir" lint "Lint checks completed." && make_says pass "$dir" test "Tests completed." &&
    [[ $(<"$dir/app/target/devkit/classpath") == *"/core/target/classes"* ]]
}

# unused_methods_edges: a module with an empty classpath file, and the same one with a .pom entry (a Maven pom
# dependency, no ZIP), report t.A#f(int[]) and exit 0, also with a module-info.class for one release under
# META-INF/versions
unused_methods_edges() {
  local dir=$work/unused-methods/edges entry out
  rm -rf "$dir" && mkdir -p "$dir/tiny/src/main/java/t" "$dir/tiny/target/classes" "$dir/tiny/target/devkit" &&
    printf 'package t;\n\npublic class A {\n  public void f(int[] a) {\n  }\n}\n' >"$dir/tiny/src/main/java/t/A.java" &&
    "$(launcher_javac)" -d "$dir/tiny/target/classes" "$dir/tiny/src/main/java/t/A.java" &&
    printf 'module t {\n}\n' >"$dir/module-info.java" &&
    "$(launcher_javac)" -d "$dir/tiny/target/classes/META-INF/versions/9" "$dir/module-info.java" &&
    printf '<project/>\n' >"$dir/dependency.pom" || return
  for entry in '' "$dir/dependency.pom"; do
    printf '%s' "$entry" >"$dir/tiny/target/devkit/classpath"
    out=$(unused_methods_run "$dir/tiny" 2>&1) || { printf 'classpath [%s]: %s\n' "$entry" "$out"; return 1; }
    [[ $out == 't.A#f(int[])' ]] || { printf 'classpath [%s]: got [%s]\n' "$entry" "$out"; return 1; }
  done
}

# unused_methods_module MODULE [ENTRY...]: compiles the .java files under MODULE's src and target/generated-sources, if
# any, into its target/classes against the ENTRYs, which also make its target/devkit/classpath
unused_methods_module() {
  local module=$1 cp files
  shift
  cp=$(IFS=:; printf '%s' "$*")
  mkdir -p "$module/target/devkit" && printf '%s\n' "$cp" >"$module/target/devkit/classpath" &&
    mapfile -t files < <(find "$module" \( -path "$module/src/*" -o -path "$module/target/generated-sources/*" \) -name '*.java') &&
    { ((${#files[@]} == 0)) || "$(launcher_javac)" -proc:none -encoding UTF-8 -cp "${cp:+$cp:}$module/target/classes" \
      -d "$module/target/classes" "${files[@]}"; }
}

# unused_methods_is EXPECTED MODULE...: the program exits 0 on the MODULEs, prints exactly EXPECTED (lines joined by
# newlines) and nothing on stderr
unused_methods_is() {
  local expected=$1 out rc=0 err=$work/unused-methods/is.stderr
  shift
  mkdir -p "${err%/*}" && { out=$(unused_methods_run "$@" 2>"$err") || rc=$?; }
  [[ $rc == 0 && ! -s $err && $out == "$expected" ]] || {
    printf 'exit %s, stdout [%s], stderr [%s], expected stdout [%s]\n' "$rc" "$out" "$(<"$err")" "$expected"
    return 1
  }
}

# unused_methods_own_observes: a project that declares jakarta.enterprise.event.Observes itself gets t.A#on reported:
# its parameter is no entry point
unused_methods_own_observes() {
  local dir=$work/unused-methods/own-observes/m
  rm -rf "${dir%/m}" && mkdir -p "$dir/src/main/java/jakarta/enterprise/event" "$dir/src/main/java/t" &&
    printf 'package jakarta.enterprise.event;\n\npublic @interface Observes {\n}\n' >"$dir/src/main/java/jakarta/enterprise/event/Observes.java" &&
    cat >"$dir/src/main/java/t/A.java" <<'JAVA' &&
package t;

import jakarta.enterprise.event.Observes;

public class A {
  public void on(@Observes String event) {
  }
}
JAVA
    unused_methods_module "$dir" && unused_methods_is 't.A#on(java.lang.String)' "$dir"
}

# unused_methods_generated_sibling: api/Foo.java of the module beside a generated com/acme/api/Foo.java: the handwritten
# api.Foo's method is reported, the generated com.acme.api.Foo's is not
unused_methods_generated_sibling() {
  local dir=$work/unused-methods/generated-sibling/m
  rm -rf "${dir%/m}" && mkdir -p "$dir/src/main/java/api" "$dir/target/generated-sources/com/acme/api" &&
    printf 'package api;\n\npublic class Foo {\n  public void handwritten() {\n  }\n}\n' >"$dir/src/main/java/api/Foo.java" &&
    printf 'package com.acme.api;\n\npublic class Foo {\n  public void generated() {\n  }\n}\n' >"$dir/target/generated-sources/com/acme/api/Foo.java" &&
    unused_methods_module "$dir" && unused_methods_is 'api.Foo#handwritten()' "$dir"
}

# unused_methods_library_versions: two modules on two versions of lib.Base, only the second declaring m(): second.Impl#m()
# overrides it and is not reported, first.Impl#m() overrides nothing and is, whichever module comes first. A third module
# extends second.Impl without lib.Base on its own classpath, as when second declares the library provided: it is found
# on the other modules' classpaths.
unused_methods_library_versions() {
  local dir=$work/unused-methods/library-versions v bin
  bin=$(dirname "$(launcher_javac)")
  rm -rf "$dir" && mkdir -p "$dir/v1/lib" "$dir/v2/lib" "$dir/first/src/main/java/first" "$dir/second/src/main/java/second" &&
    printf 'package lib;\n\npublic class Base {\n}\n' >"$dir/v1/lib/Base.java" &&
    printf 'package lib;\n\npublic class Base {\n  public void m() {\n  }\n}\n' >"$dir/v2/lib/Base.java" &&
    printf 'package first;\n\npublic class Impl extends lib.Base {\n  public void m() {\n  }\n}\n' >"$dir/first/src/main/java/first/Impl.java" &&
    printf 'package second;\n\npublic class Impl extends lib.Base {\n  public void m() {\n  }\n}\n' >"$dir/second/src/main/java/second/Impl.java" || return
  for v in v1 v2; do
    "$bin/javac" -proc:none -d "$dir/$v/classes" "$dir/$v/lib/Base.java" &&
      "$bin/jar" --create --file "$dir/$v.jar" -C "$dir/$v/classes" . || return
  done
  unused_methods_module "$dir/first" "$dir/v1.jar" && unused_methods_module "$dir/second" "$dir/v2.jar" &&
    unused_methods_is 'first.Impl#m()' "$dir/first" "$dir/second" &&
    unused_methods_is 'first.Impl#m()' "$dir/second" "$dir/first" || return
  mkdir -p "$dir/third/src/main/java/third" &&
    printf 'package third;\n\npublic class Sub extends second.Impl {\n}\n' >"$dir/third/src/main/java/third/Sub.java" &&
    unused_methods_module "$dir/third" "$dir/second/target/classes" "$dir/v2.jar" &&
    printf '%s\n' "$dir/second/target/classes" >"$dir/third/target/devkit/classpath" &&
    unused_methods_is '' "$dir/third" "$dir/second"
}

# unused_methods_without_classes: a listed module without target/classes, which the other module's classpath names, adds
# nothing: exit 0 with the other module's finding; a project without any class prints nothing and exits 0, or names an
# accepted method as stale
unused_methods_without_classes() {
  local dir=$work/unused-methods/without-classes
  rm -rf "$dir" && mkdir -p "$dir/app/src/main/java/t" &&
    printf 'package t;\n\npublic class A {\n  public void f(int[] a) {\n  }\n}\n' >"$dir/app/src/main/java/t/A.java" &&
    unused_methods_module "$dir/app" "$dir/lib/target/classes" && unused_methods_module "$dir/lib" &&
    [[ ! -e $dir/lib/target/classes ]] &&
    unused_methods_is 't.A#f(int[])' "$dir/lib" "$dir/app" &&
    unused_methods_module "$dir/none" && unused_methods_is '' "$dir/none" &&
    unused_methods_accepted='t.A#gone()' unused_methods_is 'stale t.A#gone()' "$dir/none"
}

# tool_named_run MODULE...: scripts/java/ToolNamedAnnotations.java from source, under a C locale
tool_named_run() {
  LC_ALL=C "$(launcher_java)" "$root/scripts/java/ToolNamedAnnotations.java" "$@"
}

# tool_named_base: once per run, in $work/tool-named/base, the corpus of tests/fixtures/tool-named-annotations: the stub
# library in a jar, and the module compiled into target/classes, its module-info compiled apart against the jar.
tool_named_base() {
  local fixture=$root/tests/fixtures/tool-named-annotations base=$work/tool-named/base javac bin
  javac=$(launcher_javac) bin=${javac%/*}
  [[ ! -e $base.done ]] || return 0
  rm -rf "$base" && mkdir -p "$base/stub-classes" "$base/module/target/classes" &&
    find "$fixture/stub" -name '*.java' -print0 | xargs -0 "$javac" -proc:none -encoding UTF-8 -d "$base/stub-classes" &&
    "$bin/jar" --create --file "$base/stub.jar" -C "$base/stub-classes" . &&
    find "$fixture/module/src" -name '*.java' -print0 |
    xargs -0 "$javac" -proc:none -encoding UTF-8 -cp "$base/stub.jar" -d "$base/module/target/classes" &&
    "$javac" -proc:none -encoding UTF-8 --module-path "$base/stub.jar" -d "$base/module/target/classes" "$fixture/module/module-info.java" &&
    touch "$base.done"
}

# program_is RUN EXPECTED MODULE...: the command RUN exits 0 on the MODULEs, prints exactly the file EXPECTED and nothing
# on stderr
program_is() {
  local run=$1 expected=$2 dir=$work/$1.out rc=0
  shift 2
  mkdir -p "$dir" && { "$run" "$@" >"$dir/actual" 2>"$dir/stderr" || rc=$?; }
  [[ $rc == 0 && ! -s $dir/stderr ]] || { printf 'exit %s, stderr:\n' "$rc"; cat "$dir/stderr"; return 1; }
  diff -u "$expected" "$dir/actual"
}

# tool_named_is EXPECTED MODULE...: program_is of ToolNamedAnnotations.java
tool_named_is() { program_is tool_named_run "$@"; }

# tool_named_corpus: the program's output on the corpus is exactly expected.txt, and tool_named_annotations.py, which
# reads that output, accepts every line of it
tool_named_corpus() {
  local expected=$root/tests/fixtures/tool-named-annotations/expected.txt
  tool_named_base && tool_named_is "$expected" "$work/tool-named/base/module" || return
  python3 -I -B -c 'import sys
sys.path.insert(0, sys.argv[1])
import java_program
from tool_named_annotations import error_line
bad = []
with open(sys.argv[2], encoding="utf-8") as f:
    for line in f.read().splitlines():
        try:
            error_line(line)
        except java_program.Failure:
            bad.append(line)
sys.exit(f"tool_named_annotations.py rejects: {bad}" if bad else 0)' "$root/scripts/java" "$expected"
}

# program_fails RUN MODULE TEXT: the command RUN on MODULE exits 1, prints nothing on stdout and one ERROR line, which
# starts with TEXT and names no exception, on stderr
program_fails() {
  local run=$1 module=$2 out err rc=0
  out=$("$run" "$module" 2>"$module.stderr") || rc=$?
  err=$(<"$module.stderr")
  [[ $rc == 1 && -z $out && $err == "ERROR: $3"* && $err != *$'\n'* && $err != *Exception* ]] || {
    printf 'exit %s, stdout [%s], stderr:\n%s\n' "$rc" "$out" "$err"
    return 1
  }
}

# tool_named_reject: a class file whose annotation descriptor is no UTF-8, a directory named like a class file and a link
# to a class file that does not exist each fail the program with one ERROR line naming it
tool_named_reject() {
  local dir=$work/tool-named/reject module=$work/tool-named/reject/module
  local classes=$module/target/classes text='cannot read the class file '
  tool_named_base && rm -rf "$dir" && cp -r "$work/tool-named/base" "$dir" &&
    class_corrupt "$classes/Bare.class" 'Lshared/SuppressWarnings;' &&
    program_fails tool_named_run "$module" "$text$classes/Bare.class: " || return
  rm -rf "$dir" && cp -r "$work/tool-named/base" "$dir" && mkdir "$classes/Dir.class" &&
    program_fails tool_named_run "$module" "$text$classes/Dir.class: " &&
    rmdir "$classes/Dir.class" && ln -s "$dir/nowhere" "$classes/Gone.class" &&
    program_fails tool_named_run "$module" "$text$classes/Gone.class: it is missing or not readable"
}

# tool_named_links: on a copy of the corpus module, target/classes as a link to a directory, and a package directory
# below it as a link, each fail the program with one ERROR line naming the link, UnusedMethods.java too for the first;
# target itself and a class file as links give exactly expected.txt
tool_named_links() {
  local dir=$work/tool-named/links module=$work/tool-named/links/module text=' is a symbolic link to a directory'
  tool_named_base && rm -rf "$dir" && cp -r "$work/tool-named/base" "$dir" &&
    mv "$module/target/classes" "$module/target/real" && ln -s "$module/target/real" "$module/target/classes" &&
    program_fails tool_named_run "$module" "$module/target/classes$text" &&
    mkdir -p "$module/target/devkit" && : >"$module/target/devkit/classpath" &&
    program_fails unused_methods_run "$module" "$module/target/classes$text" || return
  rm -rf "$dir" && cp -r "$work/tool-named/base" "$dir" &&
    mv "$module/target/classes/shared" "$module/target/real" && ln -s "$module/target/real" "$module/target/classes/shared" &&
    program_fails tool_named_run "$module" "$module/target/classes/shared$text" || return
  rm -rf "$dir" && cp -r "$work/tool-named/base" "$dir" &&
    mv "$module/target" "$dir/real" && ln -s "$dir/real" "$module/target" &&
    mv "$module/target/classes/Bare.class" "$dir/" && ln -s "$dir/Bare.class" "$module/target/classes/Bare.class" &&
    tool_named_is "$root/tests/fixtures/tool-named-annotations/expected.txt" "$module"
}

# tool_named_edges: a module without target/classes adds nothing, alone and beside the corpus module
tool_named_edges() {
  local dir=$work/tool-named/edges
  tool_named_base && rm -rf "$dir" && mkdir -p "$dir/none" && : >"$dir/empty" &&
    tool_named_is "$dir/empty" "$dir/none" &&
    tool_named_is "$root/tests/fixtures/tool-named-annotations/expected.txt" "$dir/none" "$work/tool-named/base/module"
}

# unmarked_run MODULE...: scripts/java/UnmarkedClasses.java from source, under a C locale
unmarked_run() {
  LC_ALL=C "$(launcher_java)" "$root/scripts/java/UnmarkedClasses.java" "$@"
}

# unmarked_base: once per run, in $work/unmarked/base, the corpus of tests/fixtures/unmarked-classes: the stub library in a
# jar, its two modules compiled into their target/classes, and expected.txt with the base directory put before each line
unmarked_base() {
  local fixture=$root/tests/fixtures/unmarked-classes base=$work/unmarked/base javac bin line
  javac=$(launcher_javac) bin=${javac%/*}
  [[ ! -e $base.done ]] || return 0
  rm -rf "$base" && mkdir -p "$base/stub-classes" "$base/module/target/classes" "$base/marked/target/classes" &&
    find "$fixture/stub" -name '*.java' -print0 | xargs -0 "$javac" -proc:none -encoding UTF-8 -d "$base/stub-classes" &&
    "$bin/jar" --create --file "$base/stub.jar" -C "$base/stub-classes" . &&
    find "$fixture/module/src" -name '*.java' -print0 |
    xargs -0 "$javac" -proc:none -encoding UTF-8 -cp "$base/stub.jar" -d "$base/module/target/classes" &&
    find "$fixture/marked/src" -name '*.java' -print0 |
    xargs -0 "$javac" -proc:none -encoding UTF-8 --module-path "$base/stub.jar" -d "$base/marked/target/classes" &&
    while IFS= read -r line; do printf '%s/%s\n' "$base" "$line"; done <"$fixture/expected.txt" >"$base/expected.txt" &&
    touch "$base.done"
}

# unmarked_corpus: the program's output on both modules of the corpus is exactly expected.txt; the marked one adds nothing
unmarked_corpus() {
  local base=$work/unmarked/base
  unmarked_base && program_is unmarked_run "$base/expected.txt" "$base/module" "$base/marked"
}

# unmarked_edges: a module without target/classes and one whose module-info is marked add nothing; a class file whose
# annotation descriptor is no UTF-8 fails the program with one ERROR line naming it
unmarked_edges() {
  local dir=$work/unmarked/edges base=$work/unmarked/base class
  unmarked_base && rm -rf "$dir" && mkdir -p "$dir/none" && : >"$dir/empty" &&
    program_is unmarked_run "$dir/empty" "$dir/none" "$base/marked" &&
    program_is unmarked_run "$base/expected.txt" "$dir/none" "$base/module" &&
    cp -r "$base/module" "$dir/broken" && class=$dir/broken/target/classes/u/OnClass.class &&
    class_corrupt "$class" 'Lorg/jspecify/annotations/NullMarked;' &&
    program_fails unmarked_run "$dir/broken" "cannot read the class file $class: "
}

# nullaway_copy DIR: a monolith copy in DIR that declares jspecify, for @NullMarked, and jakarta.annotation-api, for the
# @Nullable devkit's Checkstyle asks for, and skips the JaCoCo minimum, so that make test reaches the class checks with
# classes no test calls.
nullaway_copy() {
  setup "$root/tests/fixtures/java-monolith" "$1" && pom_props "$1" jacoco.check.skip=true &&
    sed_into "$1/pom.xml" 's|^  <dependencies>|&\n    <dependency><groupId>org.jspecify</groupId><artifactId>jspecify</artifactId><version>1.0.0</version></dependency>\n    <dependency><groupId>jakarta.annotation</groupId><artifactId>jakarta.annotation-api</artifactId><version>3.0.0</version></dependency>|'
}

# nullaway_label DIR PACKAGE [ANNOTATION]: DIR gains PACKAGE's class Label, annotated with ANNOTATION (of
# org.jspecify.annotations) if given. Without its field's initializer, NullAway would report "@NonNull field 'text' not
# initialized", and no other gate reports anything. devkit.toml accepts both its methods.
nullaway_label() {
  local src=$1/src/main/java/${2//.//} annotation=${3-}
  mkdir -p "$src" &&
    unused_accepted "$1" "$2.Label#current()" && unused_accepted "$1" "$2.Label#rename(java.lang.String)" &&
    cat >"$src/Label.java" <<JAVA
package $2;
${annotation:+
import org.jspecify.annotations.$annotation;
}
/** A label. */
${annotation:+@$annotation
}public final class Label {

    private String text = "label";

    /**
     * Gets the text.
     *
     * @return the text
     */
    public String current() {
        return text;
    }

    /**
     * Sets the text.
     *
     * @param value the text
     */
    public void rename(final String value) {
        text = value;
    }
}
JAVA
}

# nullaway_packages_lint: the three forms of a class NullAway does not check, in a monolith copy: a null bug in package
# u, a helper there that returns its @Nullable argument to a caller in devkit.fixture, and the project's own
# org.apache.commons.lang3.Validate, which NullAway's library models trust by name. Every Maven gate passes them, and
# make lint and make test fail on each package, as on a class under a second source root. Naming u clears its line
# without make clean, after which NullAway fails the compile on both its classes; leaving u (and lang3) out through
# UnannotatedSubPackages passes, but not with a package below u named too. A list with every package counts from
# MAVEN_ARGS and from an active profile, and not from MAVEN_OPTS.
nullaway_packages_lint() {
  local dir=$work/nullaway-packages out ended=pass
  local src=$dir/src/main/java extra=$dir/src/extra/java/extra
  nullaway_copy "$dir" && make_says pass "$dir" lint "Lint checks completed." &&
    nullaway_label "$dir" u && sed_into "$src/u/Label.java" 's/ = "label";/;/' &&
    mkdir -p "$src/org/apache/commons/lang3" "$extra" &&
    unused_accepted "$dir" 'devkit.fixture.Caller#echoed(java.lang.String)' &&
    unused_accepted "$dir" 'devkit.fixture.Caller#validated(java.util.Map)' || return
  # NullAway would report "returning @Nullable expression from method with @NonNull return type" in same.
  cat >"$src/u/Echo.java" <<'JAVA' || return
package u;

import jakarta.annotation.Nullable;

/** Returns what it is given. */
public final class Echo {

    private Echo() {
    }

    /**
     * Returns its argument.
     *
     * @param value the argument
     * @return the argument
     */
    public static String same(@Nullable final String value) {
        return value;
    }
}
JAVA
  # NullAway would report "dereferenced expression 'name' is @Nullable" in validated, but for its library model of
  # Validate.notNull, which takes the argument for non-null after the call: this notNull checks nothing.
  cat >"$src/org/apache/commons/lang3/Validate.java" <<'JAVA' || return
package org.apache.commons.lang3;

/** The project's own type of a name NullAway's library models trust. */
public final class Validate {

    private Validate() {
    }

    /**
     * Checks nothing.
     *
     * @param <T> the object's type
     * @param object the object
     */
    public static <T> void notNull(final T object) {
        // Nothing.
    }
}
JAVA
  cat >"$src/devkit/fixture/Caller.java" <<'JAVA' || return
package devkit.fixture;

import java.util.Map;

import org.apache.commons.lang3.Validate;
import jakarta.annotation.Nullable;

import u.Echo;

/** Calls code NullAway does not check. */
public final class Caller {

    private Caller() {
    }

    /**
     * Measures a name.
     *
     * @param name the name
     * @return its length
     */
    public static int echoed(@Nullable final String name) {
        return Echo.same(name).length();
    }

    /**
     * Measures the first name after checking it.
     *
     * @param names the names
     * @return its length
     */
    public static int validated(final Map<String, String> names) {
        final String name = names.get("first");
        Validate.notNull(name);
        return name.length();
    }
}
JAVA
  # shellcheck disable=SC2016 # Maven's ${project.basedir}
  printf 'package extra;\n\n/** A type under a second source root. */\npublic interface Marker {\n}\n' >"$extra/Marker.java" &&
    sed_into "$dir/pom.xml" 's|^</project>|  <build><plugins><plugin><artifactId>maven-compiler-plugin</artifactId><executions><execution><id>default-compile</id><configuration><compileSourceRoots><root>${project.basedir}/src/main/java</root><root>${project.basedir}/src/extra/java</root></compileSourceRoots></configuration></execution></executions></plugin></plugins></build>\n&|' || return
  local is='nullaway.annotated.packages is devkit.fixture, and the' all=devkit.fixture,u,extra,org.apache.commons.lang3
  local errors=(
    "ERROR: module .: NullAway does not check package u (2 classes, such as u.Echo): $is classes are not @NullMarked"
    "ERROR: module .: NullAway does not check package org.apache.commons.lang3 (class org.apache.commons.lang3.Validate): $is class is not @NullMarked"
    "ERROR: module .: NullAway does not check package extra (class extra.Marker): $is class is not @NullMarked")
  # The compiler does not use a value from MAVEN_OPTS, so the check must not either.
  make_says pass "$dir" format && MAVEN_OPTS=-Dnullaway.annotated.packages=$all make_says fail "$dir" lint "${errors[@]}" &&
    make_says fail "$dir" test "${errors[@]}" &&
    pom_props "$dir" nullaway.annotated.packages=devkit.fixture,u || return
  # Without make clean the classes are up to date, so only the check reads the new list.
  out=$(make_out "$dir" lint) || ended=fail
  [[ $ended == fail && $out == *"does not check package extra "* && $out != *"does not check package u "* ]] || {
    printf '%s\n' "$out"
    return 1
  }
  make_says pass "$dir" clean && make_says fail "$dir" lint "[NullAway]" "u/Label.java" "u/Echo.java" &&
    pom_props "$dir" 'error-prone.extra.args=-XepOpt:NullAway:UnannotatedSubPackages=u,org.apache.commons.lang3' &&
    MAVEN_ARGS=-Dnullaway.annotated.packages=$all,u.sub make_says fail "$dir" lint \
      "ERROR: module .: NullAway does not check package u.sub, which nullaway.annotated.packages names: UnannotatedSubPackages in error-prone.extra.args excludes u and every package below it" &&
    sed_into "$dir/pom.xml" "s|^</project>|  <profiles><profile><id>every-package</id><properties><nullaway.annotated.packages>$all</nullaway.annotated.packages></properties></profile></profiles>\\n&|" &&
    MAVEN_ARGS=-Pevery-package make_says pass "$dir" lint "NullAway's packages: every class is in one or @NullMarked." "Lint checks completed."
}

# nullaway_packages_marked: in a monolith copy, classes outside the annotated packages that are @NullMarked, one itself
# (m) and one through its package (p), pass make lint, and NullAway checks them: with a null bug each fails the compile.
nullaway_packages_marked() {
  local dir=$work/nullaway-marked
  local src=$dir/src/main/java
  nullaway_copy "$dir" && nullaway_label "$dir" m NullMarked && nullaway_label "$dir" p &&
    printf '/** A null-marked package. */\n@NullMarked\npackage p;\n\nimport org.jspecify.annotations.NullMarked;\n' >"$src/p/package-info.java" &&
    make_says pass "$dir" format && make_says pass "$dir" lint "NullAway's packages: every class is in one or @NullMarked." "Lint checks completed." &&
    sed_into "$src/m/Label.java" 's/ = "label";/;/' && sed_into "$src/p/Label.java" 's/ = "label";/;/' &&
    make_says fail "$dir" lint "[NullAway]" "m/Label.java" "p/Label.java"
}

java_part() {
  prepare
  publish
  check "run.sh: a timed-out check prints a thread dump of its hung JVM, showing the method it hangs in" check_times_out jvm
  for fixture in "$root"/tests/fixtures/java-*/; do
    run_fixture "${fixture%/}" "check lint test coverage format"
    check "$(basename "$fixture"): passing Maven targets print no [WARNING] line" \
      no_log_lines "$work/$(basename "$fixture")" '^\[WARNING\]' lint test coverage
    quarkus_extra=()
    [[ ${fixture%/} == */java-quarkus ]] && quarkus_extra=(frontend)
    unchanged "${fixture%/}" target .coverage.md "${quarkus_extra[@]}" # frontend: java-quarkus' ui, packaging quarkus, generates ui/src/main/frontend/generated
  done
  check "java-quarkus: make test and make coverage emit no Quarkus startup console banner" \
    no_log_lines "$work/java-quarkus" 'powered by Quarkus|Listening on:|Profile [^ ]+ activated' test coverage
  check "java-monolith: the first make target downloads devkit's Maven" \
    grep -q "Downloading Maven $(maven_version "$root") from" "$work/java-monolith.check.log"
  check "java-monolith: spotbugs-annotations, declared without a version, resolves, provided, to the parent's spotbugs.version" \
    annotations_managed "$work/java-monolith"
  check "java-monolith: the SpotBugs run reports the parent's spotbugs.version" \
    engine_version "$work/java-monolith/target/spotbugsXml.xml" spotbugs.version
  check "java-monolith: the PMD run reports the parent's pmd.version" \
    engine_version "$work/java-monolith/target/pmd.xml" pmd.version
  check "java-multimodule: every module's SpotBugs run reports no analysis error" \
    no_analysis_errors "$work/java-multimodule" core app
  check "parent: the pinned Maven and parent_check agree on whether devkit's parent resolves from six layouts, a real module directory, four behind a symlinked directory and a parent behind a symlinked relativePath" \
    symlinked_module_parent
  check "parent: the pinned Maven's model and parent_check agree on whether a parent is read locally, on thirty-two layouts of one parent at one path or two, in the project or outside it, or one that Maven skips, each naming the poms involved" \
    parent_read_agreement
  check "java-monolith: the parent's UTF-8 source and report encoding reach a fixture that sets neither" \
    source_encoding "$work/java-monolith"
  check "java-monolith: make test with the integration tests on passes, the parent's quarkus.jacoco.report=false reaching failsafe too" \
    integration_tests "$work/java-monolith"
  check "java-quarkus: make coverage's report misses no instruction, branch or line of api's Greeting, a final bean ArC rewrites, which only a @QuarkusTest exercises" \
    quarkus_test_covered "$work/java-quarkus"
  check "java-quarkus: quarkus:dev on api starts, its dev JVM carrying the Quarkus parent's jvmArgs, and make kill leaves no process" \
    dev_mode "$work/java-quarkus" api dev_api_args
  check "java-quarkus: quarkus:dev on ui starts, which proves the Vaadin parent's vaadin.build.* keys map to Vaadin's build config, its dev JVM carrying the Quarkus parent's jvmArgs and the Vaadin parent's systemProperties, resolved, and make kill leaves no process" \
    dev_mode "$work/java-quarkus" ui dev_ui_args
  check "java-quarkus: quarkus:dev fails to start on a jvm.args the JVM rejects, naming it" \
    dev_mode "$work/java-quarkus" api "fail:Unrecognized option: --devkit-no-such-option" -Djvm.args=--devkit-no-such-option
  check "java-quarkus: quarkus:dev fails to start on a vaadin.build.* key Vaadin does not define, naming it" \
    dev_mode "$work/java-quarkus" ui "fail:SRCFG00050: vaadin.build.nodeversion" -Djvm.args=-Dvaadin.build.nodeversion=x
  check "vaadin parent: every systemProperties key outside vaadin.build.*, and every -Dvaadin.* flag key of the ui dev start (the usage-statistics opt-out), is vaadin. plus a pinned flow-server InitParameters constant" \
    vaadin_dev_keys
  check "vaadin parent: the systemProperties key check rejects a mistyped key, in the POM or among the dev flags, naming it" \
    vaadin_dev_keys_reject
  check "parent: the SpotBugs analyzer dependency excludes what the plugin's own declaration of it excludes" \
    spotbugs_exclusions_match "$root/java/parent/pom.xml" "$HOME/.m2/repository" "$root/java/checksums/checksums.sha256"
  check "parent: the SpotBugs exclusions check refuses the plugin's pom whose bytes differ from its listed hash, naming the pom and both hashes" \
    spotbugs_exclusions_reject edited
  check "parent: the SpotBugs exclusions check refuses the plugin's pom the checksums do not list, naming the pom" \
    spotbugs_exclusions_reject unlisted
  check "parent: the SpotBugs exclusions check refuses a listed pom missing from the local repository, naming it" \
    spotbugs_exclusions_reject missing
  check "pmd-ruleset.xml: every rule it excludes or configures is one the parent's PMD holds and does not deprecate, and tests/pmd_rules.txt is the rules it leaves on" \
    pmd_rules_current
  check "pmd-ruleset.xml: the active rules check rejects a deprecated exclude and a deprecated reference, naming both" \
    pmd_names_stale
  check "pmd-ruleset.xml: the active rules check rejects a list with a rule that left, naming it" \
    pmd_rules_reject '1i security/GoneRule' - security/GoneRule
  check "pmd-ruleset.xml: the active rules check rejects a list without a rule that joined, naming it" \
    pmd_rules_reject '\|^bestpractices/UnusedPrivateField$|d' + bestpractices/UnusedPrivateField
  check "parent: the committed checksums list the artifacts of the formatter version Spotless runs, whose lockfile spotless-lib-extra embeds" \
    python3 -I "$root/scripts/java/formatter_lockfile.py" "$root/java/parent/pom.xml" "$HOME/.m2/repository" "$root/java/checksums/checksums.sha256"
  check "vaadin parent: vaadin.node.version is the pinned Vaadin's FrontendTools.DEFAULT_NODE_VERSION" \
    vaadin_node_version
  check "vaadin parent: the Node version check rejects another vaadin.node.version, naming both" \
    vaadin_node_reject
  check "vaadin parent: devkit.vaadinPnpm in tests/pnpm-yaml is the pinned Vaadin's FrontendTools.DEFAULT_PNPM_VERSION" \
    vaadin_pnpm_version
  check "vaadin parent: the pnpm version check rejects another devkit.vaadinPnpm, naming both" \
    vaadin_pnpm_reject
  check "parent: findsecbugs-crlf-jboss-logging.txt is what jboss_logging_sinks.py generates from the jboss-logging and quarkus-core jars the committed checksums list, their SHA-256 verified" \
    sink_file_current
  check "parent: the sink file check rejects a stale copy, naming the missing line and the regeneration command" \
    sink_file_stale
  exempt='gate properties check rejects|gate_properties\.txt is every' check "parent: cyclonedx-maven-plugin's jar at cyclonedx-plugin.version is resolved into ~/.m2 through the checked launcher, for the gate properties check" \
    cyclonedx_plugin_resolve
  check "parent: tests/gate_properties.txt is every user property of the gate goals the pinned plugins' descriptors list, with its default, their SHA-256 verified" \
    gate_properties_current
  check "parent: the gate properties check rejects a stale copy, naming the missing row and the regeneration command" \
    gate_properties_stale
  check "java audit: dependency-check-maven's aggregate descriptor binds the eight settings and skip as scripts/java/audit.py expects, and dependency-check-core holds the values of the internal keys it forces, their SHA-256 verified" \
    audit_descriptor
  check "unused methods, tool-named annotations and unmarked classes: javac -Xlint:all -Werror accepts every scripts/java/*.java" \
    unused_methods_compiles
  check "unused methods: on a corpus of two modules and a stub jar, the program lists exactly the unused methods of expected.txt, in UTF-8 under a C locale, with a project class winning over a jar's, and unused_methods.py accepts every line" \
    unused_methods_corpus
  check "unused methods: accepted methods on stdin, under a C locale, take themselves and what only they reach off the corpus' list, and the program names a stale one and an unneeded one, one of two that call each other and not one that only calls itself" \
    unused_methods_accepting
  check "unused methods: a class under target/classes/META-INF/versions fails, naming its file and the multi-release module" \
    unused_methods_reject multi-release "META-INF/versions/9/app/Main.class" "multi-release"
  check "unused methods: a directory named like a class file fails, naming it" \
    unused_methods_reject directory "cannot read the class file" "/app/target/classes/app/Dir.class: "
  check "unused methods: a class file whose method name is no UTF-8, which only reading its methods finds, fails, naming the file" \
    unused_methods_reject broken-method-name "app/Main.class"
  check "unused methods: a class file whose SourceFile is no UTF-8 fails, naming the file" \
    unused_methods_reject broken-source-file "app/Main.class"
  check "unused methods: a class file whose called method's name is no UTF-8, which only reading its code finds, fails, naming the class" \
    unused_methods_reject broken-call "app.Main"
  check "unused methods: a NUL byte in target/devkit/classpath fails, naming the module" \
    unused_methods_reject invalid-path "reject-invalid-path/app"
  check "unused methods: a missing target/devkit/classpath fails, naming the module" \
    unused_methods_reject no-classpath-file "reject-no-classpath-file/app" "target/devkit/classpath is missing"
  check "unused methods: a classpath entry that does not exist fails, naming it" \
    unused_methods_reject missing-entry "nowhere.jar"
  check "unused methods: a classpath directory that is no listed module's target/classes fails, naming it" \
    unused_methods_reject foreign-directory "elsewhere"
  check "unused methods: a .jar entry that is no ZIP fails, naming it" \
    unused_methods_reject unreadable-jar "broken.jar"
  check "unused methods: an unresolvable supertype fails, naming the class and the supertype" \
    unused_methods_reject unresolved-supertype "core.Impl" "lib.Listener"
  check "unused methods: a class in two modules fails, naming it" \
    unused_methods_reject duplicate-class "core.Service"
  check "unused methods: an empty classpath file, and a .pom entry, which holds no classes, both succeed, also with only a module-info.class under META-INF/versions" \
    unused_methods_edges
  check "unused methods: a project's own Observes annotation makes its parameter no entry point, so the method is reported" \
    unused_methods_own_observes
  check "unused methods: a handwritten api/Foo.java beside a generated com/acme/api/Foo.java is reported, the generated class is not" \
    unused_methods_generated_sibling
  check "unused methods: two modules on two versions of one library, only the second declaring the overridden method, each see their own, in either module order, and a module that inherits from the second without the library on its own classpath is read" \
    unused_methods_library_versions
  check "unused methods: a listed module without target/classes, named by another module's classpath, and a project without any class, which makes an accepted method stale, both exit 0" \
    unused_methods_without_classes
  check "unused methods: make lint fails on a method devkit.toml does not accept and on an entry for a method that is not unused, each with its ERROR line, and, from an old target/devkit/classpath, on a pom that redeclares the execution unused-methods with skip, naming the module; make test fails on the method with the same line" \
    unused_methods_lint
  check "tool-named annotations: on a module and a stub jar, the program lists exactly the findings of expected.txt, and the runner accepts every line" \
    tool_named_corpus
  check "tool-named annotations: the program fails, naming the class file, on one whose annotation descriptor is no UTF-8, on a directory named like a class file and on a link to a missing one" \
    tool_named_reject
  check "tool-named annotations: a module without target/classes adds nothing, alone and beside a module with findings" \
    tool_named_edges
  check "tool-named annotations: a link to a directory as target/classes or below it fails the program, and the unused methods program for the first, naming the link, and target or a class file as a link is read" \
    tool_named_links
  check "unmarked classes: on two modules and a stub jar, the program lists exactly the top-level classes of expected.txt, which no @NullMarked covers, and none of the module whose module-info is marked" \
    unmarked_corpus
  check "unmarked classes: a module without target/classes adds nothing, alone and beside a module with classes, and a class file whose annotation descriptor is no UTF-8 fails the program, naming it" \
    unmarked_edges
  check "java-monolith: make lint and make test fail, naming each package, on a null bug in a package NullAway does not check, a helper there returning its @Nullable argument, the project's own org.apache.commons.lang3.Validate and a type under a second source root, every Maven gate passing; naming the package clears its line without make clean, after which NullAway fails the compile, and UnannotatedSubPackages passes it, but not with a package below an excluded one named; a list counts from MAVEN_ARGS and an active profile, not from MAVEN_OPTS" \
    nullaway_packages_lint
  check "java-monolith: a @NullMarked class and a class of a @NullMarked package outside the annotated packages pass make lint, and with a null bug each fails the compile" \
    nullaway_packages_marked
  check "java-monolith: maven-dependency-plugin's build-classpath@unused-methods pins its configuration: make lint passes and writes the same target/devkit/classpath under -D of every pinned parameter and under a plugin-level prefix and skip in the project's pom" \
    dependency_classpath_pinned
  check "java-multimodule: make lint reads a module MODULES does not list: a method added to app fails it, naming the method, and the fixture's own entries pass it, naming core and app, and the tool-named annotations check reads both too" \
    unused_methods_modules unlisted
  check "java-multimodule: make lint passes on a module with <skipMain>true</skipMain> for the compiler, saying it is not checked" \
    unused_methods_modules skipmain
  check "java-monolith: make lint and make test fail on a malformed devkit.toml entry before Maven starts: no target/classes exists" \
    unused_methods_modules prepared
  check "java-multimodule: make lint and make test pass where a module's tests depend on a sibling's test-jar that no repository holds, make test's classpath file naming the sibling by target/classes" \
    unused_methods_test_jar
  check "java-quarkus: -Dnative activates the Quarkus parent's native profile on api: skipITs false, quarkus.native.enabled true" \
    native_active
  check "java-quarkus: a module's own skipITs wins over the native profile's, which still enables the native build" \
    native_own_skipits
  check "java-quarkus: the native profile check fails without -Dnative" \
    native_inactive
  check "vaadin parent: java-quarkus' ui manages every library the Quarkus and Vaadin parents pin ahead of their platform at the pin, each above the version the platform brings and with the platform's exclusions" \
    platform_pins
  check "vaadin parent: the platform pin check rejects a pin below the version the platform brings, and one at it" \
    platform_pins_caught_up
  check "vaadin parent: the platform pin check rejects a pin the effective pom does not follow" \
    platform_pins_reject "${library_pins}9999|" ".version, 9999"
  check "vaadin parent: the platform pin check rejects a pin without the exclusions the platform sets" \
    platform_pins_reject '/<exclusions>/,/<\/exclusions>/d' "without the exclusions the platform sets: ['org.checkerframework:checker-qual']"
  exempt='hands vaadin\.pnpm\.enable on' check "vaadin parent: -Pproduction on java-quarkus' ui binds vaadin-maven-plugin at vaadin.version, prepare-frontend and build-frontend at compile, the parent's Node, CI, pnpm and React properties resolved and handed to quarkus-maven-plugin, all but the CI one to the tests' JVMs beside devkit.execution" \
    production_active
  check "vaadin parent: the production profile check fails without -Pproduction, where pluginManagement holds vaadin-maven-plugin once, at vaadin.version" \
    production_inactive
  check "vaadin parent: the production profile check rejects a Vaadin parent that hands vaadin.pnpm.enable on as vaadin.build.react-enabled, naming the key" \
    production_miswired
  exempt='plugin-parameter check|SHA-256 verified\) reads' check "vaadin parent: vaadin-maven-plugin's jar at vaadin.version is resolved into ~/.m2 through the checked launcher" \
    vaadin_plugin_resolve
  check "vaadin parent: vaadin-maven-plugin (its SHA-256 verified) reads the parent's vaadin.node.version, vaadin.ci.build, vaadin.require.home.node, vaadin.pnpm.enable and vaadin.react.enable" \
    plugin_parameters
  check "vaadin parent: the plugin-parameter check rejects a Vaadin parent that no longer defines vaadin.ci.build, naming it" \
    plugin_parameters_reject renamed
  check "vaadin parent: the plugin-parameter check rejects the plugin's jar whose bytes differ from its listed hash, naming the jar and both hashes" \
    plugin_parameters_reject edited
  check "vaadin parent: the plugin-parameter check rejects the plugin's jar the checksums do not list, naming it" \
    plugin_parameters_reject unlisted
  check "vaadin parent: the plugin-parameter check rejects a listed jar missing from the local repository, naming it" \
    plugin_parameters_reject missing
  check "vaadin parent: the plugin-parameter check rejects a descriptor that binds ciBuild to another property, naming build-frontend and ciBuild" \
    plugin_parameters_reject rebound
  out_of_reactor
  check "java-multimodule: a dependency under a groupId that only starts with the project's is still license-checked, by every make test until an override declares its license, also under -Dlicense.force=false, and -Dlicense.skipAddThirdParty does not silence it" \
    foreign_group
  check "java-multimodule: a dependency under an unlisted license fails every make test, until the module appends it to includedLicenses, and two dependencies under an allowed and a commercial license pass, and keep passing when the module excludes the commercial name, and the module fails once it also excludes the allowed one" \
    unlisted
  check "java-multimodule: dependencies under the common spellings of allowed licenses pass make test" spellings
  check "java-monolith: each Checkstyle case reports the rules its directory names and nothing else, the allowed forms pass, and the documented test exemptions pass the ConsoleOutput, LogManager, FinalLocalVariable and FinalParameters cases" \
    checkstyle_cases
  negatives
}

# vaadin_node_version [POM]: vaadin.node.version of POM (default java/vaadin/pom.xml) is the
# FrontendTools.DEFAULT_NODE_VERSION of the flow-build-tools shaded jar checksums.sha256 lists. The
# listing is the union of the fixtures' closures (java-quarkus' ui, through its Quarkus deployment
# route: vaadin-quarkus-deployment -> flow-plugin-base -> flow-build-tools:shaded) and the
# production plugin's closure scripts/maven_checksums.sh resolves (vaadin-maven-plugin:help), so
# exactly one such line means both routes agree. The helper also verifies the jar's hash.
vaadin_node_version() {
  python3 -I "$root/tests/vaadin_node_version.py" "${1:-$root/java/vaadin/pom.xml}" "$root/java/checksums/checksums.sha256" "$HOME/.m2/repository"
}

# vaadin_node_reject: vaadin_node_version fails on a copy of java/vaadin/pom.xml with another Node, naming it and the default.
vaadin_node_reject() {
  local copy=$work/vaadin-node-pom.xml out
  sed 's|<vaadin.node.version>[^<]*<|<vaadin.node.version>v0.0.0<|' "$root/java/vaadin/pom.xml" >"$copy" &&
    ! cmp -s "$copy" "$root/java/vaadin/pom.xml" || return
  if out=$(vaadin_node_version "$copy" 2>&1); then
    echo "vaadin_node_version passed with vaadin.node.version v0.0.0"
    return 1
  fi
  [[ $out == *"vaadin.node.version is v0.0.0, but flow-build-tools "*" defaults to v"* ]] || { printf '%s\n' "$out"; return 1; }
}

# vaadin_pnpm_version [PACKAGE]: devkit.vaadinPnpm of PACKAGE (default tests/pnpm-yaml/package.json) is the
# FrontendTools.DEFAULT_PNPM_VERSION of the jar vaadin_node_version reads.
vaadin_pnpm_version() {
  python3 -I -X pycache_prefix="$work/pycache" "$root/tests/vaadin_pnpm_version.py" "$root/java/vaadin/pom.xml" \
    "$root/java/checksums/checksums.sha256" "$HOME/.m2/repository" "${1:-$root/tests/pnpm-yaml/package.json}"
}

# vaadin_pnpm_reject: vaadin_pnpm_version fails on a copy of tests/pnpm-yaml/package.json with another pnpm, naming it and the default.
vaadin_pnpm_reject() {
  local copy=$work/vaadin-pnpm-package.json out
  sed 's|"vaadinPnpm": "[^"]*"|"vaadinPnpm": "0.0.0"|' "$root/tests/pnpm-yaml/package.json" >"$copy" &&
    ! cmp -s "$copy" "$root/tests/pnpm-yaml/package.json" || return
  if out=$(vaadin_pnpm_version "$copy" 2>&1); then
    echo "vaadin_pnpm_version passed with devkit.vaadinPnpm 0.0.0"
    return 1
  fi
  [[ $out == *"devkit.vaadinPnpm in $copy is 0.0.0, but flow-build-tools "*" defaults to pnpm "* ]] || { printf '%s\n' "$out"; return 1; }
}

# sink_file_current [FILE]: FILE (default java/config/findsecbugs-crlf-jboss-logging.txt) is what
# jboss_logging_sinks.py generates from the jboss-logging and quarkus-core jars checksums.sha256 lists. The
# helper verifies both jars' hashes and fails naming the lines each side lacks and the regeneration command.
sink_file_current() {
  python3 -I -X pycache_prefix="$work/pycache" "$root/tests/jboss_sinks_current.py" "$root/java/checksums/checksums.sha256" \
    "$HOME/.m2/repository" "${1:-$root/java/config/findsecbugs-crlf-jboss-logging.txt}"
}

# sink_file_stale: sink_file_current fails on a copy of the sink file without its first line, naming that line as
# one only the generated set has, and the regeneration command.
sink_file_stale() {
  local file=$root/java/config/findsecbugs-crlf-jboss-logging.txt copy=$work/sink-file-stale.txt out
  tail -n +2 "$file" >"$copy" && ! cmp -s "$copy" "$file" || return
  if out=$(sink_file_current "$copy" 2>&1); then
    echo "sink_file_current passed without the first line"
    return 1
  fi
  [[ $out == *"regenerate it with:"* && $out == *"+ $(head -n 1 "$file")"* ]] || { printf '%s\n' "$out"; return 1; }
}

# gate_properties_current [FILE]: FILE (default tests/gate_properties.txt) is what gate_properties_current.py reads
# from the descriptors of the gate plugins checksums.sha256 lists. The helper verifies each jar's hash and fails
# naming the rows each side lacks and the regeneration command.
gate_properties_current() {
  python3 -I -X pycache_prefix="$work/pycache" "$root/tests/gate_properties_current.py" "$root/java/checksums/checksums.sha256" \
    "$HOME/.m2/repository" "${1:-$root/tests/gate_properties.txt}"
}

# gate_properties_stale: gate_properties_current fails on a copy of the snapshot without its first row, naming that
# row as one only the descriptors have, and the regeneration command.
gate_properties_stale() {
  local file=$root/tests/gate_properties.txt copy=$work/gate-properties-stale.txt out row
  tail -n +2 "$file" >"$copy" && ! cmp -s "$copy" "$file" || return
  if out=$(gate_properties_current "$copy" 2>&1); then
    echo "gate_properties_current passed without the first row"
    return 1
  fi
  row=$(head -n 1 "$file")
  [[ $out == *"regenerate the snapshot with:"* && $out == *"+ ${row//$'\t'/ | }"* ]] || { printf '%s\n' "$out"; return 1; }
}

# dev_jvm_args ARGS QUARKUS_POM [VAADIN_POM]: ARGS, the argument list of a dev JVM, holds the Quarkus parent's
# quarkus-maven-plugin jvmArgs (without the trailing ${jvm.args}) as one run of tokens, and with VAADIN_POM each of
# that parent's quarkus-maven-plugin systemProperties as a token -D<key>=<value>, its value's ${name} resolved from
# that POM's own properties. Fails naming what is missing.
dev_jvm_args() {
  # shellcheck disable=SC2016 # the program's ${...} is a Maven property, not a shell expansion
  python3 -I -X pycache_prefix="$work/pycache" -c 'import re, sys, xml.etree.ElementTree as ET
sys.path.insert(0, sys.argv[2])
from vaadin_node_version import NS, fail, plugin, prop
args = sys.argv[1].split()
quarkus, *vaadin = sys.argv[3:]
want = (plugin(quarkus, "quarkus-maven-plugin").findtext(f"{NS}configuration/{NS}jvmArgs") or "").split()
want[-1:] == ["${jvm.args}"] or fail(f"{quarkus} does not end its jvmArgs with ${{jvm.args}}")
want = want[:-1] or fail(f"{quarkus} sets no jvmArgs")
f" {chr(32).join(want)} " in f" {chr(32).join(args)} " or fail("the dev JVM lacks the Quarkus parent jvmArgs as one run: " + " ".join(want))
for pom in vaadin:
    system = list(plugin(pom, "quarkus-maven-plugin").iterfind(f"{NS}configuration/{NS}systemProperties/*")) or fail(f"{pom} sets no systemProperties")
    for e in system:
        value = re.sub(r"\$\{([^}]+)\}", lambda m: prop(pom, m[1]), (e.text or "").strip())
        "${" not in value or fail(f"{pom} leaves {e.tag.removeprefix(NS)} unresolved: {value}")
        token = f"-D{e.tag.removeprefix(NS)}={value}"
        token in args or fail(f"the dev JVM lacks {token}")' \
    "$1" "$root/tests" "${@:2}"
}

# dev_api_args ARGS and dev_ui_args ARGS: dev_jvm_args for a module on the Quarkus parent, and one on the Vaadin
# parent, which also carries its systemProperties.
dev_api_args() { dev_jvm_args "$1" "$root/java/quarkus/pom.xml"; }
dev_ui_args() { dev_jvm_args "$1" "$root/java/quarkus/pom.xml" "$root/java/vaadin/pom.xml"; }

# The flags dev_mode starts quarkus:dev with: non-interactive, on no fixed port (a random HTTP port, bound to
# loopback, no debugger port) and silent to Quarkus' and Vaadin's usage statistics. vaadin_dev_keys reads the
# -Dvaadin.* keys (outside vaadin.build.*) from here.
dev_flags=(-Ddebug=false -Dquarkus.console.enabled=false -Dquarkus.analytics.disabled=true -Dquarkus.http.port=0
  -Dquarkus.http.host=localhost -Dvaadin.devmode.usageStatistics.enabled=false)

# dev_mode DIR MODULE WANT [ARG...]: quarkus:dev on DIR's MODULE, through mvn_checked.sh with the pinned Maven, ARG...
# after dev_flags. WANT is the function that judges the dev JVM's argument list once it has started (dev_api_args,
# dev_ui_args); or fail:TEXT, which expects a failed start whose log holds TEXT. Either way no process naming DIR may
# remain; on a start, make kill (here, only to stop dev mode) stops it. The inner deadline is below check_limit, so
# the check's own report prints the log. It sits in a subshell whose EXIT trap, guarded as check_times_out's, KILLs
# what it started if anything ends it early, and every process naming DIR.
# The check does not assert the usage-statistics flag's effect, only its key (vaadin_dev_keys): Maven's -D properties
# do not reach the dev JVM's argv, and a behavioural check would make Vaadin write or send usage data.
# Accepted risk: dev mode's own artifacts that java/checksums does not list (the Dev UI's quarkus-devui,
# quarkus-devui-spi, quarkus-devui-deployment and quarkus-devui-resources, vaadin-dev-server, copilot,
# flow-devloop-daemon, ...) resolve unverified, into $work/dev-m2 (which reads through to ~/.m2), never into ~/.m2,
# and their jars run in the dev JVM on every java part, on devkit's own machines and CI. mvn_checked.sh still
# verifies every artifact the file lists. devkit has no dev target, so a consumer resolves them outside devkit
# anyway, and recording them would need maven_checksums.sh to run a dev goal.
dev_mode() {
  local dir module=$2 want=$3 log=$check_dir/dev.log
  dir=$(cd "$1" && pwd -P) && [[ -n $check_dir ]] || return # Maven's pwd, make's CURDIR and pgrep all see one path
  shift 3
  (
    local pid='' tree='' self=$BASHPID limit=420 out jvm=() p c found
    local deadline=$((SECONDS + limit))
    # shellcheck disable=SC2086 # lists of pids
    trap '[[ $BASHPID != "$self" ]] || { kill -KILL $tree $(descendants "$pid") 2>/dev/null || :; pkill -KILL -f "$dir" 2>/dev/null || :; }' EXIT
    MAVEN_ARGS="-Dmaven.repo.local=$work/dev-m2 -Dmaven.repo.local.tail=$HOME/.m2/repository" \
      mvn_checked_in "$dir" "$dir" -B -pl "$module" quarkus:dev "${dev_flags[@]}" "$@" </dev/null >"$log" 2>&1 &
    pid=$!
    started() {
      grep -Eq "(^|[^[:alnum:]_.-])$module [^ ]+ on JVM \(powered by Quarkus [^)]+\) started in " "$log" &&
        grep -q 'Profile dev activated' "$log"
    }
    stuck() { printf '%s\n' "$1; the last lines of its log:"; tail -n 40 "$log"; exit 1; }
    # Until the start, or the end of Maven: a start that is wanted ends the loop at once.
    while kill -0 "$pid" 2>/dev/null; do
      tree=$(descendants "$pid")
      [[ $want != fail:* ]] || ! started || stuck "quarkus:dev on $module started, though a failed start was expected"
      [[ $want == fail:* ]] || ! started || break
      ((SECONDS < deadline)) || stuck "quarkus:dev on $module neither started nor ended in $limit s"
      sleep 1
    done
    if [[ $want == fail:* ]]; then
      wait "$pid" && { pid='' tree=''; stuck "quarkus:dev on $module ended with status 0, though a failed start was expected"; }
      pid='' tree='' # reaped: its pids may be reused
      grep -qF -- "${want#fail:}" "$log" || stuck "quarkus:dev on $module failed without '${want#fail:}'"
    else
      kill -0 "$pid" 2>/dev/null || stuck "Maven ended before quarkus:dev on $module started"
      # The dev JVM: the one java below Maven that is not Maven's own JVM (plexus-classworlds' launcher).
      tree=$(descendants "$pid")
      for p in $tree; do
        c=$(ps -ww -o comm= -p "$p")
        [[ ${c##*/} == java && $(ps -ww -o args= -p "$p") != *org.codehaus.plexus.classworlds* ]] && jvm+=("$p")
      done
      ((${#jvm[@]} == 1)) || stuck "${#jvm[@]} dev JVMs below Maven (${jvm[*]}) where one is expected"
      out=$("$want" "$(ps -ww -o args= -p "${jvm[0]}")" 2>&1) || { printf '%s\n' "$out"; stuck "the dev JVM on $module is wrong"; }
      out=$(make_out "$dir" kill) || { printf '%s\n' "$out"; stuck "make kill failed"; }
      # make kill may match nothing and exit 0: bound the wait by the same deadline.
      while kill -0 "$pid" 2>/dev/null; do
        ((SECONDS < deadline)) || stuck "Maven outlived make kill"
        sleep 1
      done
      wait "$pid" 2>/dev/null || :
      pid='' tree=''
    fi
    found=0
    pgrep -f "$dir" >/dev/null || found=$?
    [[ $found == 1 ]] || {
      ps -o pid=,args= -p "$(pgrep -f "$dir" | paste -sd, -)" 2>/dev/null
      stuck "pgrep -f $dir exited $found: a process naming it survives, or pgrep failed"
    }
  )
}

# vaadin_dev_keys [POM [KEY...]]: every systemProperties key of POM's (default java/vaadin/pom.xml)
# quarkus-maven-plugin outside vaadin.build.* (which the ui dev start proves), and every -Dvaadin.* key of dev_flags
# (outside vaadin.build.*) and KEY..., is vaadin. plus a String constant of flow-server's InitParameters, from the jar
# the committed checksums list, its SHA-256 verified (tests/vaadin_dev_keys.py).
vaadin_dev_keys() {
  local keys=() flag
  for flag in "${dev_flags[@]}"; do
    if [[ $flag == -Dvaadin.* && $flag != -Dvaadin.build.* ]]; then keys+=("${flag#-D}"); fi
  done
  python3 -I -X pycache_prefix="$work/pycache" "$root/tests/vaadin_dev_keys.py" "${1:-$root/java/vaadin/pom.xml}" \
    "$root/java/checksums/checksums.sha256" "$HOME/.m2/repository" "${keys[@]%%=*}" "${@:2}"
}

# vaadin_dev_keys_reject: vaadin_dev_keys fails on a copy of java/vaadin/pom.xml whose vaadin.require.home.node key is
# vaadin.require.home-node, and on a flag key vaadin.devmode.usageStatistics.enable, naming each.
vaadin_dev_keys_reject() {
  local copy=$work/vaadin-dev-keys-pom.xml out
  # shellcheck disable=SC2016 # ${...} is a Maven property, not a shell expansion
  sed 's|<vaadin.require.home.node>${vaadin.require.home.node}</vaadin.require.home.node>|<vaadin.require.home-node>${vaadin.require.home.node}</vaadin.require.home-node>|' \
    "$root/java/vaadin/pom.xml" >"$copy" && ! cmp -s "$copy" "$root/java/vaadin/pom.xml" || return
  if out=$(vaadin_dev_keys "$copy" 2>&1); then
    echo "vaadin_dev_keys passed with the key vaadin.require.home-node"
    return 1
  fi
  [[ $out == *"vaadin.require.home-node is not vaadin. plus a flow-server "*" InitParameters constant"* ]] || { printf '%s\n' "$out"; return 1; }
  if out=$(vaadin_dev_keys "$root/java/vaadin/pom.xml" vaadin.devmode.usageStatistics.enable 2>&1); then
    echo "vaadin_dev_keys passed with the key vaadin.devmode.usageStatistics.enable"
    return 1
  fi
  [[ $out == *"vaadin.devmode.usageStatistics.enable is not vaadin. plus a flow-server "*" InitParameters constant"* ]] || { printf '%s\n' "$out"; return 1; }
}

# native_profile PROPERTIES SKIPITS: the properties file PROPERTIES holds skipITs SKIPITS and quarkus.native.enabled
# true, what the Quarkus parent's native profile sets (with SKIPITS false) when -Dnative activates it.
native_profile() {
  grep -qF "<skipITs>$2</skipITs>" "$1" && grep -qF '<quarkus.native.enabled>true</quarkus.native.enabled>' "$1"
}

# native_active: -Dnative activates the native profile on java-quarkus' api (skipITs false, native enabled).
native_active() {
  help_goal "$work/java-quarkus/api" "$work/native.properties" evaluate -Dexpression=project.properties -Dnative &&
    native_profile "$work/native.properties" false
}

# native_own_skipits: with -Dnative, a skipITs in a module's own pom (a copy of java-quarkus, which keeps the
# fixture's .devkit link) wins over the profile's, while the profile still enables the native build.
native_own_skipits() {
  local dir=$work/quarkus-own-skipits
  listed "$root/tests/fixtures/java-quarkus" "$dir" && ln -s "$work/java-quarkus/.devkit" "$dir/.devkit" &&
    sed_into "$dir/api/pom.xml" 's|<packaging>quarkus</packaging>|&<properties><skipITs>true</skipITs></properties>|' &&
    grep -qF '<skipITs>true</skipITs>' "$dir/api/pom.xml" &&
    help_goal "$dir/api" "$dir.properties" evaluate -Dexpression=project.properties -Dnative &&
    native_profile "$dir.properties" true
}

# native_inactive: api's properties evaluated without -Dnative have skipITs true and the native build not enabled, so
# the native checks tell the profile's presence from its absence.
native_inactive() {
  help_goal "$work/java-quarkus/api" "$work/plain.properties" evaluate -Dexpression=project.properties &&
    grep -qF '<skipITs>true</skipITs>' "$work/plain.properties" &&
    ! grep -qF '<quarkus.native.enabled>true</quarkus.native.enabled>' "$work/plain.properties"
}

# platform_pins [QUARKUS_POM]: java-quarkus' ui, on the Vaadin parent, manages every library that QUARKUS_POM (default
# java/quarkus/pom.xml) and java/vaadin/pom.xml pin ahead of their platform at the pin, and each pin is above the
# version the platform brings: quarkus-bom's, and for Jackson 3 the one Flow's pom sets (both poms in ~/.m2, their
# SHA-256 verified against the committed checksums). A pin the platform has caught up with would hold it back. A pin
# replaces quarkus-bom's whole entry, so it must repeat the exclusions there. A BOM's pin is checked on one artifact it
# manages.
platform_pins() {
  help_goal "$work/java-quarkus/ui" "$work/ui-pins.xml" effective-pom || return
  # shellcheck disable=SC2016 # the program's ${...} is a Maven property, not a shell expansion
  python3 -I -X pycache_prefix="$work/pycache" -c 'import re, sys, xml.etree.ElementTree as ET
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from vaadin_node_version import NS, fail, listed, prop, verified
effective, quarkus, vaadin, checksums, repo = map(Path, sys.argv[2:])
BOMS = {"io.netty:netty-bom": "io.netty:netty-codec-http2",
        "com.fasterxml.jackson:jackson-bom": "com.fasterxml.jackson.core:jackson-databind",
        "tools.jackson:jackson-bom": "tools.jackson.core:jackson-databind"}
def name_of(e):
    return ":".join(e.findtext(NS + tag) for tag in ("groupId", "artifactId"))
def managed(root):
    return {name_of(d): (d.findtext(NS + "version"), {name_of(e) for e in d.iterfind(f"{NS}exclusions/{NS}exclusion")})
            for d in root.iterfind(f"{NS}dependencyManagement/{NS}dependencies/{NS}dependency")
            if d.findtext(NS + "type", "jar") in ("jar", "pom") and d.find(NS + "classifier") is None}
def numbers(version):
    return [int(n) for n in re.findall(r"\d+", version)]
paths = listed(checksums)
platform_version = prop(quarkus, "quarkus.platform.version")
flow = [p for p in paths if re.fullmatch(r"com/vaadin/flow-project/([^/]+)/flow-project-\1\.pom", p)]
len(flow) == 1 or fail(f"{checksums} must list exactly one flow-project pom, found: {flow}")
bom, flow = (ET.fromstring(verified(paths, rel, repo, checksums)) for rel in
             (f"io/quarkus/platform/quarkus-bom/{platform_version}/quarkus-bom-{platform_version}.pom", flow[0]))
platform = managed(bom) | {"tools.jackson.core:jackson-databind": (flow.findtext(f"{NS}properties/{NS}jackson.version"), set())}
pins = {BOMS.get(artifact, artifact): (name, prop(pom, name), kept) for pom in (quarkus, vaadin)
        for artifact, (version, kept) in managed(ET.parse(pom).getroot()).items()
        if (name := version.strip("${}")) not in ("quarkus.platform.version", "vaadin.version")}
pins or fail("the parents pin nothing ahead of their platform: delete this check")
got = managed(ET.parse(effective).getroot())
for artifact, (name, pin, kept) in pins.items():
    brought, excluded = platform.get(artifact) or fail(f"the platform manages no {artifact}, which {name} pins")
    numbers(pin) > numbers(brought) or fail(f"{name} pins {artifact} at {pin}, but the platform brings {brought}: delete the pin")
    version = got.get(artifact, (None,))[0]
    version == pin or fail(f"the effective pom manages {artifact} at {version}, not at {name}, {pin}")
    excluded <= kept or fail(f"{name} pins {artifact} without the exclusions the platform sets: {sorted(excluded - kept)}")' \
    "$root/tests" "$work/ui-pins.xml" "${1:-$root/java/quarkus/pom.xml}" "$root/java/vaadin/pom.xml" \
    "$root/java/checksums/checksums.sha256" "$HOME/.m2/repository"
}

# platform_pins_reject SED TEXT: platform_pins fails on a copy of java/quarkus/pom.xml run through SED (which must change
# it), saying TEXT; prints what it said.
platform_pins_reject() {
  local pom=$root/java/quarkus/pom.xml copy=$work/platform-pins-pom.xml out
  sed "$1" "$pom" >"$copy" || return
  ! cmp -s "$copy" "$pom" || { echo "sed '$1' changes nothing in java/quarkus/pom.xml: if the last pin it fits is gone, so is this case"; return 1; }
  ! out=$(platform_pins "$copy" 2>&1) || { echo "platform_pins passed after sed '$1'"; return 1; }
  [[ $out == *"$2"* ]] || { printf 'expected %s in:\n%s\n' "$2" "$out"; return 1; }
  printf '%s\n' "$out"
}

# The start of a sed command that sets every library pin of java/quarkus/pom.xml: the version and a | end it. Naming no
# library, it outlives the pins a platform bump deletes; quarkus.platform.version has a second dot and does not match.
library_pins='s|\(<[a-z]*\.version>\)[^<]*|\1'

# platform_pins_caught_up: platform_pins refuses a pin at 0, and one at the version its message then says the platform brings.
platform_pins_caught_up() {
  local out
  out=$(platform_pins_reject "${library_pins}0|" " at 0, but the platform brings ") || { printf '%s\n' "$out"; return 1; }
  out=${out##*but the platform brings } out=${out%%:*}
  platform_pins_reject "$library_pins$out|" " at $out, but the platform brings $out:"
}

# production_pom EFFECTIVE POM: the effective pom file EFFECTIVE (help:effective-pom of a module run in its own
# directory, so one <project>; any other root has no plugin and fails) has exactly one vaadin-maven-plugin, at POM's
# vaadin.version, whose only execution is vaadin-frontend at compile running prepare-frontend and build-frontend, and
# holds POM's Node, CI, pnpm and React properties. Neither the plugin nor that execution sets nodeVersion, ciBuild,
# requireHomeNodeExec, pnpmEnable or reactEnable in a <configuration>, which would override the properties the plugin's
# parameters are bound to. quarkus-maven-plugin hands all of them, resolved, to the Quarkus build step (vaadin.build.*)
# and all but the CI one to dev mode, as surefire and failsafe hand them to the tests' JVMs, beside the
# devkit.execution of java/parent/pom.xml. Several share the default true, so POM's own text must name the right property
# for each key. Fails naming what differs.
production_pom() {
  # shellcheck disable=SC2016 # the program's ${...} is a Maven property, not a shell expansion
  python3 -I -X pycache_prefix="$work/pycache" -c 'import sys, xml.etree.ElementTree as ET
from pathlib import Path
sys.path.insert(0, sys.argv[3])
from vaadin_node_version import fail, prop
ns = {"m": "http://maven.apache.org/POM/4.0.0"}
effective, pom = ET.parse(sys.argv[1]).getroot(), Path(sys.argv[2])
parent = ET.parse(pom).getroot()
plugins = [p for p in effective.iterfind("m:build/m:plugins/m:plugin", ns)
           if (p.findtext("m:groupId", "", ns), p.findtext("m:artifactId", "", ns)) == ("com.vaadin", "vaadin-maven-plugin")]
len(plugins) == 1 or fail(f"{len(plugins)} vaadin-maven-plugin declarations in the effective pom where one is expected")
version = plugins[0].findtext("m:version", "", ns)
want = prop(pom, "vaadin.version")
version == want or fail(f"vaadin-maven-plugin is at {version}, not {want}")
executions = list(plugins[0].iterfind("m:executions/m:execution", ns))
runs = [(e.findtext("m:id", "", ns), e.findtext("m:phase", "", ns), [g.text for g in e.iterfind("m:goals/m:goal", ns)]) for e in executions]
runs == [("vaadin-frontend", "compile", ["prepare-frontend", "build-frontend"])] or fail(f"vaadin-maven-plugin executions are {runs}")
for holder in [plugins[0], *executions]:
    for parameter in ("nodeVersion", "ciBuild", "requireHomeNodeExec", "pnpmEnable", "reactEnable"):
        holder.find(f"m:configuration/m:{parameter}", ns) is None or fail(f"vaadin-maven-plugin sets {parameter} in a configuration of the effective pom")
for name in ("vaadin.node.version", "vaadin.ci.build", "vaadin.require.home.node", "vaadin.pnpm.enable", "vaadin.react.enable"):
    got = effective.findtext(f"m:properties/m:{name}", "", ns)
    got == prop(pom, name) or fail(f"the effective pom sets {name} to {got!r}, not {prop(pom, name)!r}")
# (key handed on, the property whose value it carries)
handed = [(name, name) for name in ("vaadin.node.version", "vaadin.require.home.node", "vaadin.pnpm.enable", "vaadin.react.enable")]
build = [("vaadin.build.node-version", "vaadin.node.version"), ("vaadin.build.ci-build", "vaadin.ci.build"),
         ("vaadin.build.require-home-node-exec", "vaadin.require.home.node"),
         ("vaadin.build.pnpm-enable", "vaadin.pnpm.enable"), ("vaadin.build.react-enabled", "vaadin.react.enable")]
for artifact, section, keys in (("maven-surefire-plugin", "systemPropertyVariables", handed),
                                ("maven-failsafe-plugin", "systemPropertyVariables", handed),
                                ("quarkus-maven-plugin", "systemProperties", build + handed)):
    for key, name in keys:
        declared, got = ([p.findtext(f"m:configuration/m:{section}/m:{key}", None, ns)
                          for p in root.iterfind(path, ns) if p.findtext("m:artifactId", "", ns) == artifact]
                         for root, path in ((parent, ".//m:plugin"), (effective, "m:build/m:plugins/m:plugin")))
        declared == [f"${{{name}}}"] or fail(f"{pom} hands {artifact} {key} as {declared}, not ${{{name}}}")
        got == [prop(pom, name)] or fail(f"{artifact} hands on {key} as {got}, not {prop(pom, name)!r}")
for artifact in ("maven-surefire-plugin", "maven-failsafe-plugin"):
    got = [p.findtext("m:configuration/m:systemPropertyVariables/m:devkit.execution", None, ns)
           for p in effective.iterfind("m:build/m:plugins/m:plugin", ns) if p.findtext("m:artifactId", "", ns) == artifact]
    got == ["${mojo.executionId}"] or fail(f"{artifact} hands on devkit.execution as {got}, not as the devkit parent sets it")' \
    "$1" "$2" "$root/tests"
}

# production_active: -Pproduction on java-quarkus' ui (which inherits the Vaadin parent) gives production_pom.
production_active() {
  help_goal "$work/java-quarkus/ui" "$work/ui-production.xml" effective-pom -Pproduction &&
    production_pom "$work/ui-production.xml" "$root/java/vaadin/pom.xml"
}

# production_inactive: production_pom fails, saying ui's effective pom has no vaadin-maven-plugin, without -Pproduction,
# whose build/pluginManagement holds it once, at java/vaadin/pom.xml's vaadin.version.
production_inactive() {
  local out
  help_goal "$work/java-quarkus/ui" "$work/ui-plain.xml" effective-pom || return
  if out=$(production_pom "$work/ui-plain.xml" "$root/java/vaadin/pom.xml" 2>&1); then
    echo "production_pom passed without -Pproduction"
    return 1
  fi
  [[ $out == *"0 vaadin-maven-plugin declarations"* ]] || { printf '%s\n' "$out"; return 1; }
  python3 -I -X pycache_prefix="$work/pycache" -c 'import sys, xml.etree.ElementTree as ET
from pathlib import Path
sys.path.insert(0, sys.argv[3])
from vaadin_node_version import fail, prop
ns = {"m": "http://maven.apache.org/POM/4.0.0"}
versions = [p.findtext("m:version", "", ns)
            for p in ET.parse(sys.argv[1]).getroot().iterfind("m:build/m:pluginManagement/m:plugins/m:plugin", ns)
            if (p.findtext("m:groupId", "", ns), p.findtext("m:artifactId", "", ns)) == ("com.vaadin", "vaadin-maven-plugin")]
want = prop(Path(sys.argv[2]), "vaadin.version")
versions == [want] or fail(f"build/pluginManagement holds vaadin-maven-plugin at {versions}, not once at {want}")' \
    "$work/ui-plain.xml" "$root/java/vaadin/pom.xml" "$root/tests"
}

# production_miswired: production_pom, on production_active's effective pom, fails on a copy of java/vaadin/pom.xml whose
# vaadin.build.react-enabled carries vaadin.pnpm.enable, naming the key.
production_miswired() {
  local copy=$work/vaadin-miswired-pom.xml out
  # shellcheck disable=SC2016 # ${...} is a Maven property, not a shell expansion
  sed 's|<vaadin.build.react-enabled>${vaadin.react.enable}<|<vaadin.build.react-enabled>${vaadin.pnpm.enable}<|' \
    "$root/java/vaadin/pom.xml" >"$copy" && ! cmp -s "$copy" "$root/java/vaadin/pom.xml" || return
  if out=$(production_pom "$work/ui-production.xml" "$copy" 2>&1); then
    echo "production_pom passed with vaadin.build.react-enabled carrying vaadin.pnpm.enable"
    return 1
  fi
  [[ $out == *"hands quarkus-maven-plugin vaadin.build.react-enabled as "* ]] || { printf '%s\n' "$out"; return 1; }
}

# vaadin_plugin_rel POM: the local repository path of the jar of vaadin-maven-plugin at POM's vaadin.version.
vaadin_plugin_rel() {
  local version
  version=$(sed -n 's|^ *<vaadin\.version>\([^<]*\)</vaadin\.version> *$|\1|p' "$1") || return
  [[ -n $version && $version != *$'\n'* ]] ||
    { echo "vaadin_plugin_rel: $1 does not set vaadin.version on a line of its own, once" >&2; return 1; }
  echo "com/vaadin/vaadin-maven-plugin/$version/vaadin-maven-plugin-$version.jar"
}

# plugin_resolve GROUP:ARTIFACT:VERSION: the jar of that plugin is in ~/.m2, resolved by dependency:get through
# mvn_checked.sh (its checksums on), for a plugin the parent configures but no fixture build runs: help:effective-pom
# does not fetch plugin jars, so nothing else in this part does.
plugin_resolve() {
  local dep
  dep=$(dependency_plugin "$root") || return
  mvn_checked_in "$work" "$work/java-quarkus" -B -q "$dep:get" -Dartifact="$1" -Dtransitive=false
}

# vaadin_plugin_resolve: the jar of vaadin-maven-plugin at the Vaadin parent's vaadin.version is in ~/.m2
vaadin_plugin_resolve() {
  local rel version
  rel=$(vaadin_plugin_rel "$root/java/vaadin/pom.xml") || return
  version=${rel#*/vaadin-maven-plugin/} version=${version%%/*}
  plugin_resolve "com.vaadin:vaadin-maven-plugin:$version"
}

# cyclonedx_plugin_resolve: the jar of cyclonedx-maven-plugin at the parent's cyclonedx-plugin.version, which only
# make audit runs, is in ~/.m2 before the gate properties check reads its descriptor
cyclonedx_plugin_resolve() { plugin_resolve "org.cyclonedx:cyclonedx-maven-plugin:$(parent_property cyclonedx-plugin.version)"; }

# plugin_parameters [POM CHECKSUMS REPO]: POM (default java/vaadin/pom.xml) defines vaadin.node.version,
# vaadin.ci.build, vaadin.require.home.node, vaadin.pnpm.enable and vaadin.react.enable, and in the descriptor of
# vaadin-maven-plugin at its vaadin.version (from the local repository REPO, default ~/.m2/repository, its SHA-256
# verified against CHECKSUMS, default the committed file, as vaadin_node_version.py does) the prepare-frontend and
# build-frontend goals bind nodeVersion, ciBuild, requireHomeNodeExec, pnpmEnable and reactEnable to them
# (prepare-frontend has no ciBuild).
plugin_parameters() {
  # shellcheck disable=SC2016 # the program's ${...} is a Maven property, not a shell expansion
  python3 -I -X pycache_prefix="$work/pycache" -c 'import io, sys, zipfile, xml.etree.ElementTree as ET
from pathlib import Path
sys.path.insert(0, sys.argv[4])
from vaadin_node_version import fail, listed, prop, verified
PARAMETERS = [("nodeVersion", "vaadin.node.version"), ("ciBuild", "vaadin.ci.build"),
              ("requireHomeNodeExec", "vaadin.require.home.node"), ("pnpmEnable", "vaadin.pnpm.enable"),
              ("reactEnable", "vaadin.react.enable")]
pom, checksums, repo = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
for _, name in PARAMETERS:
    prop(pom, name)
version = prop(pom, "vaadin.version")
rel = f"com/vaadin/vaadin-maven-plugin/{version}/vaadin-maven-plugin-{version}.jar"
data = verified(listed(checksums), rel, repo, checksums)
mojos = {m.findtext("goal"): m for m in ET.fromstring(zipfile.ZipFile(io.BytesIO(data)).read("META-INF/maven/plugin.xml")).iterfind("mojos/mojo")}
for goal in ("prepare-frontend", "build-frontend"):
    mojo = mojos.get(goal)
    mojo is not None or fail(f"the descriptor of {rel} has no {goal} goal")
    for parameter, name in PARAMETERS:
        if (goal, parameter) == ("prepare-frontend", "ciBuild"):
            continue  # that goal has no ciBuild parameter; only build-frontend reads it
        bound = [(e.text or "").strip() for e in mojo.iterfind(f"configuration/{parameter}")]
        want = "${" + name + "}"
        bound == [want] or fail(f"{goal} binds {parameter} to {bound}, not {want}")' \
    "${1:-$root/java/vaadin/pom.xml}" "${2:-$root/java/checksums/checksums.sha256}" "${3:-$HOME/.m2/repository}" "$root/tests"
}

# plugin_parameters_reject CASE: plugin_parameters refuses, with a message naming what is wrong: renamed, a Vaadin
# parent (a copy of java/vaadin/pom.xml) that no longer defines vaadin.ci.build; edited, a jar (in $work/parameters-CASE,
# a repository of its own) whose bytes differ from its listed hash, both hashes named; unlisted, a copy of the jar
# against the committed checksums without its line; missing, no jar at all; rebound, a jar listed under its own hash
# whose descriptor binds ciBuild to ${vaadin.ci-build}.
plugin_parameters_reject() {
  local pom=$root/java/vaadin/pom.xml sums=$root/java/checksums/checksums.sha256 repo=$work/parameters-$1 rel out want hash
  local args=()
  rel=$(vaadin_plugin_rel "$pom") && mkdir -p "$repo/${rel%/*}" || return
  [[ $1 == renamed || $1 == missing ]] || cp "$HOME/.m2/repository/$rel" "$repo/$rel" || return
  case $1 in
    renamed)
      sed -E 's|<(/?)vaadin\.ci\.build>|<\1vaadin.ci-build>|g' "$pom" >"$repo.pom.xml" &&
        ! cmp -s "$repo.pom.xml" "$pom" || return
      args=("$repo.pom.xml") want=vaadin.ci.build ;;
    edited)
      printf x >>"$repo/$rel" &&
        hash=$(python3 -I -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$repo/$rel") &&
        args=("$pom" "$sums" "$repo") want="$repo/$rel has SHA-256 $hash, but $sums lists $(grep -F "  $rel" "$sums" | cut -d' ' -f1)" ;;
    unlisted)
      grep -vF "  $rel" "$sums" >"$repo.sums" ||
        { echo "plugin_parameters_reject: $sums has no line left without $rel" >&2; return 1; }
      args=("$pom" "$repo.sums" "$repo") want="$repo.sums does not list $rel" ;;
    missing) args=("$pom" "$sums" "$repo") want="$repo/$rel is missing from the local repository" ;;
    rebound)
      # shellcheck disable=SC2016 # ${...} is a Maven property, not a shell expansion
      hash=$(python3 -I -c 'import hashlib, sys, zipfile
src, dst = sys.argv[1:]
with zipfile.ZipFile(src) as zin, zipfile.ZipFile(dst + ".new", "w") as zout:
    for info in zin.infolist():
        data = zin.read(info)
        if info.filename == "META-INF/maven/plugin.xml":
            edited = data.replace(b"${vaadin.ci.build}", b"${vaadin.ci-build}")
            assert edited != data, "the descriptor does not bind ${vaadin.ci.build}"
            data = edited
        zout.writestr(info, data)
print(hashlib.sha256(open(dst + ".new", "rb").read()).hexdigest())' "$repo/$rel" "$repo/$rel") &&
        mv "$repo/$rel.new" "$repo/$rel" &&
        { grep -vF "  $rel" "$sums"; echo "$hash  $rel"; } >"$repo.sums" &&
        args=("$pom" "$repo.sums" "$repo") want="build-frontend binds ciBuild" ;;
    *) echo "plugin_parameters_reject: no case $1" >&2; return 1 ;;
  esac
  ! out=$(plugin_parameters "${args[@]}" 2>&1) || { echo "plugin_parameters_reject: the check passed" >&2; return 1; }
  [[ $out == *"$want"* ]] || { printf 'expected %s in:\n%s\n' "$want" "$out"; return 1; }
}

prints_something() { local s; s=$("$@") && [[ -n $s ]]; } # the command must succeed and print something
flattened() { # flattened DIR: DIR holds installed poms, none naming a devkit parent (groupId de.vptr.devkit) or an unresolved ${...}
  prints_something find "$1" -name '*.pom' || return
  grep -rE --include='*.pom' 'de\.vptr\.devkit|\$\{' "$1"
  (($? == 1)) # no match; 2, an error, fails too
}

# java-multimodule's app depends on core. Installed, the poms are flattened, so make test ONLY=app
# (-pl without -am) reads core from the local repository, offline. The fixture runs above filled
# ~/.m2 with every plugin make test needs; installs go to $work/m2 instead, so a SNAPSHOT never
# lands there.
out_of_reactor() {
  local proj=$work/out-of-reactor m2=$work/m2
  local -x MAVEN_ARGS="-Dmaven.repo.local=$m2 -Dmaven.repo.local.tail=$HOME/.m2/repository"
  setup "$root/tests/fixtures/java-multimodule" "$proj"
  # exempt: the excludeGeneratedSources check runs install:install-file offline, with the plugin this one downloads
  exempt='ONLY=app|licens|installed poms|excludeGeneratedSources' check "java-multimodule: make install" make_says pass "$proj" install "Install completed."
  setup "$root/tests/fixtures/java-quarkus" "$work/quarkus-install"
  exempt='installed poms' check "java-quarkus: make install" make_says pass "$work/quarkus-install" install "Install completed."
  check "java-multimodule and java-quarkus: installed poms name neither a devkit parent nor an unresolved \${...}" \
    flattened "$m2/devkit/fixture"
  MAVEN_ARGS="$MAVEN_ARGS -o" ONLY=app check "java-multimodule: make test ONLY=app resolves core offline" \
    make_says pass "$proj" test "Starting tests for app..." "Tests completed."
}

# install_dep [-g GROUP] [-x XML] NAME [LICENSE...]: a jar installed into the caller's MAVEN_ARGS repository as
# GROUP (default devkit.fixture.other):NAME:1.0, under each LICENSE given (alternatives), else with no license metadata,
# its pom holding XML (a <dependencies> element, say) as well.
install_dep() {
  local group=devkit.fixture.other xml='' dep pom=() licenses='' name mvn
  while [[ ${1-} == -[gx] ]]; do
    case $1 in -g) group=$2 ;; -x) xml=$2 ;; esac
    shift 2
  done
  dep=$work/dep-$group-$1
  mvn=$("$root/scripts/lib/pinned_maven.sh") || return 1
  mkdir "$dep" && echo x >"$dep/x.txt" && "${JAVA_HOME:+$JAVA_HOME/bin/}jar" cf "$dep/x.jar" -C "$dep" x.txt || return
  for name in "${@:2}"; do licenses+="<license><name>$name</name></license>"; done
  if [[ -n $licenses$xml ]]; then
    printf '<project xmlns="http://maven.apache.org/POM/4.0.0"><modelVersion>4.0.0</modelVersion>
<groupId>%s</groupId><artifactId>%s</artifactId><version>1.0</version>%s%s</project>\n' \
      "$group" "$1" "${licenses:+<licenses>$licenses</licenses>}" "$xml" >"$dep/pom.xml"
    pom=(-DpomFile="$dep/pom.xml")
  fi
  "$mvn" -B -q install:install-file -Dfile="$dep/x.jar" -DgroupId="$group" -DartifactId="$1" \
    -Dversion=1.0 -Dpackaging=jar ${pom[@]+"${pom[@]}"}
}

# depend_on [-g GROUP] [-x XML] DIR NAME: DIR's app depends on GROUP (default devkit.fixture.other):NAME:1.0, its
# <dependency> holding XML (<optional>true</optional>, say) as well.
depend_on() {
  local group=devkit.fixture.other xml=''
  while [[ ${1-} == -[gx] ]]; do
    case $1 in -g) group=$2 ;; -x) xml=$2 ;; esac
    shift 2
  done
  sed_into "$1/app/pom.xml" "s|^  <dependencies>|&\\n    <dependency>\\n      <groupId>$group</groupId>\\n      <artifactId>$2</artifactId>\\n      <version>1.0</version>${xml:+\\n      $xml}\\n    </dependency>|"
}

# with_dep DIR [LICENSE...]: a copy of java-multimodule in DIR whose app depends on a jar installed
# by install_dep as devkit.fixture.other:<DIR's name>:1.0.
with_dep() {
  install_dep "${1##*/}" "${@:2}" && setup "$root/tests/fixtures/java-multimodule" "$1" &&
    depend_on "$1" "${1##*/}"
}

# install_missing_artifact GROUP ARTIFACT CONTENT: install a third-party.properties artifact
# (GROUP:ARTIFACT:properties:third-party:1.0) into the caller's MAVEN_ARGS repository.
install_missing_artifact() {
  local dep=$work/dep-tp-$1-$2 mvn
  mvn=$("$root/scripts/lib/pinned_maven.sh") || return 1
  mkdir -p "$dep" && printf '%s\n' "$3" >"$dep/third-party.properties" &&
    "$mvn" -B -q install:install-file -Dfile="$dep/third-party.properties" -DgroupId="$1" -DartifactId="$2" \
      -Dversion=1.0 -Dpackaging=properties -Dclassifier=third-party
}

# license_route_fails DIR TEXT FLAG...: route_fails with ONLY=app.
license_route_fails() {
  ONLY=app route_fails "$1" test "$2" "${@:3}"
}

# license_deps_xml ARTIFACT: a <dependencies> element on devkit.fixture.other:ARTIFACT:1.0.
license_deps_xml() {
  printf '<dependencies><dependency><groupId>devkit.fixture.other</groupId><artifactId>%s</artifactId><version>1.0</version></dependency></dependencies>' "$1"
}

# license_weakening_deps: the jars the license_weakening_* cases depend on, installed into the repository of the
# caller's MAVEN_ARGS: lic-gpl under a forbidden license and lic-missing-repo under none, each also behind a wrapper
# under MIT (lic-trans-wrap, and lic-own-wrap in devkit.fixture, for lic-gpl; lic-missing-wrap for lic-missing-repo),
# and a third-party.properties artifact of lic-missing-wrap that declares lic-missing-repo.
license_weakening_deps() {
  install_dep lic-gpl "FSL-1.1-ALv2" &&
    install_dep -x "$(license_deps_xml lic-gpl)" lic-trans-wrap "MIT License" &&
    install_dep -g devkit.fixture -x "$(license_deps_xml lic-gpl)" lic-own-wrap "MIT License" &&
    install_dep lic-missing-repo &&
    install_dep -x "$(license_deps_xml lic-missing-repo)" lic-missing-wrap "MIT License" &&
    install_missing_artifact devkit.fixture.other lic-missing-wrap "devkit.fixture.other--lic-missing-repo--1.0=MIT License"
}

# license_copy NAME ARTIFACT [depend_on option...]: a copy of java-multimodule in $work/NAME whose app depends on
# devkit.fixture.other:ARTIFACT:1.0 (or as the options say).
license_copy() {
  setup "$root/tests/fixtures/java-multimodule" "$work/$1" && depend_on "${@:3}" "$work/$1" "$2"
}


license_weakening_transitive() {
  license_copy lic-trans lic-trans-wrap &&
    license_route_fails "$work/lic-trans" "There are some forbidden licenses used" -Dlicense.includeTransitiveDependencies=false
}

license_weakening_own_group() {
  license_copy lic-own-trans lic-own-wrap -g devkit.fixture &&
    license_route_fails "$work/lic-own-trans" "There are some forbidden licenses used" -Dlicense.excludeTransitiveDependencies=true
}

license_weakening_optional() {
  license_copy lic-opt lic-gpl -x "<optional>true</optional>" &&
    license_route_fails "$work/lic-opt" "There are some forbidden licenses used" -Dlicense.includeOptional=false
}

license_weakening_filters() {
  license_copy lic-filter lic-gpl &&
    license_route_fails "$work/lic-filter" "There are some forbidden licenses used" "-Dlicense.artifactFiltersUrl=file://$work/weaken/artifact-filters.txt"
}

license_weakening_missing_artifact() {
  license_copy lic-missing-art lic-missing-repo &&
    license_route_fails "$work/lic-missing-art" "There are some dependencies with no license" \
      -Dlicense.missingLicensesFileArtifact=devkit.fixture.other:lic-missing-wrap:1.0
}

# The module opts into useMissingFile, which -Dlicense.useRepositoryMissingFiles does not widen to the repository's
# third-party.properties artifacts; the module's own useRepositoryMissingFiles does, and make test passes.
license_weakening_repository_files() {
  local dir=$work/lic-missing-repo-opt
  license_copy lic-missing-repo-opt lic-missing-wrap &&
    sed_into "$dir/app/pom.xml" 's|^</project>|  <build><plugins><plugin><groupId>org.codehaus.mojo</groupId><artifactId>license-maven-plugin</artifactId><executions><execution><id>add-third-party</id><configuration><useMissingFile>true</useMissingFile></configuration></execution></executions></plugin></plugins></build>\n&|' &&
    license_route_fails "$dir" "There are some dependencies with no license" -Dlicense.useRepositoryMissingFiles=true &&
    sed_into "$dir/app/pom.xml" 's|<useMissingFile>true</useMissingFile>|&<useRepositoryMissingFiles>true</useRepositoryMissingFiles>|' &&
    ONLY=app make_says pass "$dir" test
}

# license_template_copy DIR: a with_dep copy of java-multimodule in DIR (app under a forbidden license), a FreeMarker
# template in $work/ft that runs a script, which writes app's src/license/override-THIRD-PARTY.properties mapping the
# dependency to an allowed license, and sets license_template to the template. Both files and the script's one write
# stay under $work: the write is into DIR.
license_template_copy() {
  local dir=$1 ft=$work/ft
  mkdir -p "$ft" && with_dep "$dir" "FSL-1.1-ALv2" || return
  printf 'mkdir -p "%s/app/src/license" && echo "devkit.fixture.other--%s--1.0=MIT License" >"%s/app/src/license/override-THIRD-PARTY.properties"\n' \
    "$dir" "${dir##*/}" "$dir" >"$ft/${dir##*/}.sh" &&
    printf "<#assign ex=\"freemarker.template.utility.Execute\"?new()>\n\${ex(\"sh %s/%s.sh\")}\n" "$ft" "${dir##*/}" >"$ft/${dir##*/}.ftl" &&
    license_template=$ft/${dir##*/}.ftl
}

# license_template_pinned: a -Dlicense.fileTemplate naming a template that writes app's license override file, which
# makes app's forbidden license an allowed one, does not make the full reactor's make test pass (core renders the template
# before app's check, so with ONLY=app nothing would tell the pin from a template that never ran): it fails across
# routes, also with the goal named in MAVEN_ARGS (license:add-third-party, which runs as default-cli, outside the
# execution's own pin), and the override file is never written.
license_template_pinned() {
  local dir=$work/lic-template license_template
  local -x MAVEN_ARGS="-Dmaven.repo.local=$work/m2 -Dmaven.repo.local.tail=$HOME/.m2/repository -o"
  license_template_copy "$dir" &&
    route_fails "$dir" test "There are some forbidden licenses used" "-Dlicense.fileTemplate=$license_template" &&
    MAVEN_ARGS="$MAVEN_ARGS license:add-third-party -Dlicense.fileTemplate=$license_template" \
      make_says fail "$dir" test "There are some forbidden licenses used" &&
    [[ ! -e $dir/app/src/license/override-THIRD-PARTY.properties ]]
}

# license_template_control: core's own add-third-party <fileTemplate> naming the same template makes the full reactor's
# make test pass: core renders it, and the override file it writes is read by app's check.
license_template_control() {
  local dir=$work/control-lic-template license_template
  local -x MAVEN_ARGS="-Dmaven.repo.local=$work/m2 -Dmaven.repo.local.tail=$HOME/.m2/repository -o"
  license_template_copy "$dir" &&
    sed_into "$dir/core/pom.xml" "s|^</project>|  <build><plugins><plugin><groupId>org.codehaus.mojo</groupId><artifactId>license-maven-plugin</artifactId><executions><execution><id>add-third-party</id><configuration><fileTemplate>$license_template</fileTemplate></configuration></execution></executions></plugin></plugins></build>\n&|" &&
    make_says pass "$dir" test
}

# license_weakening_checks: one check per weakening of the license gate (docs/contract.md, Parent POM), each over the
# jars license_weakening_deps installs into $work/m2, which the license cases above read through to ~/.m2.
license_weakening_checks() {
  local -x MAVEN_ARGS="-Dmaven.repo.local=$work/m2 -Dmaven.repo.local.tail=$HOME/.m2/repository -o"
  exempt='^java-multimodule: license\.' check "java-multimodule: the jars the license weakening cases depend on install into a local repository" \
    license_weakening_deps
  check "java-multimodule: license.includeTransitiveDependencies=false does not hide a forbidden license behind an MIT wrapper, which fails make test across routes" \
    license_weakening_transitive
  check "java-multimodule: license.excludeTransitiveDependencies=true does not hide a forbidden license behind a wrapper in the project's own groupId, which fails make test across routes" \
    license_weakening_own_group
  check "java-multimodule: license.includeOptional=false does not hide an optional dependency under a forbidden license, which fails make test across routes" \
    license_weakening_optional
  check "java-multimodule: license.artifactFiltersUrl does not filter a forbidden dependency out, which fails make test across routes" \
    license_weakening_filters
  check "java-multimodule: license.missingLicensesFileArtifact does not supply a license-less dependency's license, which fails make test across routes" \
    license_weakening_missing_artifact
  check "java-multimodule: license.useRepositoryMissingFiles does not widen a module's useMissingFile, whose license-less dependency fails make test across routes, until the module sets it itself" \
    license_weakening_repository_files
}

# Spellings of allowed licenses that real artifacts declare (Vaadin's and Undertow's
# "Apache License Version 2.0" first): jars under each, in one module, pass make test.
spellings() {
  local proj=$work/spellings i=0 name
  local -x MAVEN_ARGS="-Dmaven.repo.local=$work/m2 -Dmaven.repo.local.tail=$HOME/.m2/repository -o"
  local names=("Apache License Version 2.0" "Apache 2.0" "Apache 2" "Eclipse Public License 2.0"
    "Eclipse Public License, Version 2.0" "GNU General Public License, version 2 with the GNU Classpath Exception"
    "GNU General Public License, version 2, with the Classpath Exception" "GNU LESSER GENERAL PUBLIC LICENSE, Version 2.1"
    "CDDL + GPLv2 with classpath exception" "Universal Permissive License, Version 1.0" "UPL-1.0")
  with_dep "$proj" "${names[0]}" || return
  for name in "${names[@]:1}"; do
    install_dep "spelling-$((++i))" "$name" && depend_on "$proj" "spelling-$i" || return
  done
  ONLY=app make_says pass "$proj" test "Tests completed."
}

# The parent excludes the project's own groupId from the license check by a pattern that ends it
# ((?=:)). A license-less jar under devkit.fixture.other, which only starts with the fixture's
# devkit.fixture, must still fail make test, also under -Dlicense.skipAddThirdParty; with a bare
# ^\Qdevkit.fixture\E it would pass.
foreign_group() {
  local proj=$work/foreign-group
  local -x MAVEN_ARGS="-Dmaven.repo.local=$work/m2 -Dmaven.repo.local.tail=$HOME/.m2/repository -o"
  with_dep "$proj" || return
  # Twice: a failed run's THIRD-PARTY.txt let the next, un-cleaned one skip the license goal.
  # -Dlicense.force=false is the plugin's default: the parent's literal true is what keeps that second run checking.
  ONLY=app make_says fail "$proj" test "There are some dependencies with no license" &&
    MAVEN_ARGS="$MAVEN_ARGS -Dlicense.force=false" ONLY=app make_says fail "$proj" test "There are some dependencies with no license" || return
  MAVEN_ARGS="$MAVEN_ARGS -Dlicense.skipAddThirdParty=true" ONLY=app make_says fail "$proj" test "There are some dependencies with no license" || return
  # Declared as docs/contract.md says, committed: the plugin reads it and writes nothing to src.
  local override=app/src/license/override-THIRD-PARTY.properties changed
  mkdir -p "$proj/${override%/*}" && echo "devkit.fixture.other--${proj##*/}--1.0=MIT License" >"$proj/$override" &&
    git -C "$proj" add "$override" && git -C "$proj" commit -q -m override &&
    ONLY=app make_says pass "$proj" test && changed=$(git -C "$proj" status --porcelain -- app/src) &&
    [[ -z $changed ]]
}

# The parent allows only the licenses it lists under includedLicenses; FSL-1.1-ALv2 is not one of
# them, so a dependency under it fails make test, every time. A module appends the name with
# combine.children="append" and the dependency then passes. A second dependency, under the
# parent's first listed name, keeps passing only if the module's list is appended: without the
# attribute the module's names replace the parent's whole list. A third, under an unlisted name
# and the parent's first listed one, passes throughout: the plugin passes a dependency when any
# one of its licenses is listed. Two dependencies each under the parent's first listed name and
# "Commercial" pass.
# Then the module excludes "Commercial" itself beside the parent's allowlist, and the two still pass on
# their allowed name, where license-maven-plugin 2.7.1 threw a ConcurrentModificationException. Last,
# it also excludes the parent's first listed name, and the build fails: a dependency under that name
# alone has no allowed name left.
unlisted() {
  local proj=$work/unlisted first out
  local -x MAVEN_ARGS="-Dmaven.repo.local=$work/m2 -Dmaven.repo.local.tail=$HOME/.m2/repository -o"
  first=$(python3 -c 'import sys, xml.etree.ElementTree as ET
print(ET.parse(sys.argv[1]).getroot().find(".//{http://maven.apache.org/POM/4.0.0}includedLicense").text)' \
    "$root/java/parent/pom.xml") &&
    with_dep "$proj" "FSL-1.1-ALv2" && install_dep unlisted-first "$first" &&
    install_dep unlisted-any "Proprietary-Test" "$first" &&
    depend_on "$proj" unlisted-first && depend_on "$proj" unlisted-any || return
  # Twice: a failed run's THIRD-PARTY.txt let the next, un-cleaned one skip the license goal.
  ONLY=app make_says fail "$proj" test "There are some forbidden licenses used" &&
    ONLY=app make_says fail "$proj" test "There are some forbidden licenses used" || return
  # Appended, committed: the module's list adds to the parent's instead of replacing it.
  sed_into "$proj/app/pom.xml" "s|^</project>|  <build>\\n    <plugins>\\n      <plugin>\\n        <groupId>org.codehaus.mojo</groupId>\\n        <artifactId>license-maven-plugin</artifactId>\\n        <executions>\\n          <execution>\\n            <id>add-third-party</id>\\n            <configuration>\\n              <includedLicenses combine.children=\"append\">\\n                <includedLicense>FSL-1.1-ALv2</includedLicense>\\n              </includedLicenses>\\n            </configuration>\\n          </execution>\\n        </executions>\\n      </plugin>\\n    </plugins>\\n  </build>\\n&|" &&
    git -C "$proj" add app/pom.xml && git -C "$proj" commit -q -m append &&
    ONLY=app make_says pass "$proj" test || return
  # Dual-licensed under an allowed and a commercial name, two of them: both pass.
  install_dep unlisted-dual-1 "$first" "Commercial" && install_dep unlisted-dual-2 "$first" "Commercial" &&
    depend_on "$proj" unlisted-dual-1 && depend_on "$proj" unlisted-dual-2 &&
    ONLY=app make_says pass "$proj" test || return
  # The module's own excludedLicenses beside the parent's includedLicenses, committed: the dual-licensed
  # dependencies keep passing on their allowed name, and the plugin throws no ConcurrentModificationException.
  sed_into "$proj/app/pom.xml" "s|^\\( *\\)</includedLicenses>|&\\n\\1<excludedLicenses>\\n\\1  <excludedLicense>Commercial</excludedLicense>\\n\\1</excludedLicenses>|" &&
    git -C "$proj" add app/pom.xml && git -C "$proj" commit -q -m exclude || return
  if out=$(ONLY=app make_out "$proj" test) && [[ $out != *ConcurrentModificationException* ]]; then :; else
    printf '%s\n' "$out"
    return 1
  fi
  # The parent's first listed name excluded too, committed: the module fails (unlisted-first, under
  # that name alone, has no allowed name left; the plugin's message names no dependency).
  sed_into "$proj/app/pom.xml" "s|^\\( *\\)<excludedLicense>Commercial</excludedLicense>|&\\n\\1<excludedLicense>$first</excludedLicense>|" &&
    git -C "$proj" add app/pom.xml && git -C "$proj" commit -q -m exclude-first &&
    ONLY=app make_says fail "$proj" test "There are some forbidden licenses used"
}

ruff_skips_devkit() { # ruff's walk of DIR lists files, none of them through the .devkit link
  local files
  files=$(cd "$1" && .venv/bin/ruff check --show-files .) && [[ -n $files && $files != *"/.devkit/"* ]]
}

installed() { # installed DIR: make install in DIR, its output shown only when it fails
  local out
  out=$(make_out "$1" install) || { printf '%s\n' "$out"; return 1; }
}

relocked() { # relocked DIR: uv lock in DIR with the pinned uv, then installed
  # Under the cutoff a fixture's committed uv.lock was made with (docs/gating-devkit.md):
  # what a test adds resolves no release younger than 24 hours, and the plain lock after it keeps
  # the versions and drops the recorded cutoff (uv sync --locked rejects a lock that records one).
  (cd "$1" && "$uv" lock -q --exclude-newer "24 hours" && "$uv" lock -q) && installed "$1"
}

# py_copy FIXTURE NAME INSTALL [FILE SED]: $work/py-NAME, a pinned copy of the python-uv-FIXTURE
# fixture, installed first when INSTALL is "installed", then FILE run through SED, then relocked
# when INSTALL is "relocked".
py_copy() {
  local dir=$work/py-$2
  setup "$root/tests/fixtures/python-uv-$1" "$dir"
  [[ $3 != installed ]] || installed "$dir" || return
  [[ -z ${4:-} ]] || sed_into "$dir/$4" "$5" || return
  [[ $3 != relocked ]] || relocked "$dir"
}

py_breaks() { # py_breaks NAME TARGET TEXT FIXTURE INSTALL [FILE SED]: make TARGET fails saying TEXT
  py_copy "$4" "$1" "$5" "${@:6}" && make_says fail "$work/py-$1" "$2" "$3"
}

py_negative() { # py_negative NAME TARGET TEXT FIXTURE INSTALL [FILE SED]
  check "python-uv-$4: a $1 break fails make $2" py_breaks "$@"
}

py_removed() { # py_removed NAME TARGET TEXT FIXTURE FILE: without FILE, make TARGET fails saying TEXT
  py_copy "$4" "$1" "" && rm "$work/py-$1/$5" && make_says fail "$work/py-$1" "$2" "$3"
}

py_touched() { # py_touched FIXTURE FILE [SED]: FILE touched after the install (SED first, relocked) fails make test until make install
  local dir=$work/py-touched-$1
  if [[ -n ${3:-} ]]; then py_copy "$1" "touched-$1" relocked "$2" "$3"; else py_copy "$1" "touched-$1" installed; fi || return
  make_says pass "$dir" test || return # the control: untouched, make test passes
  sleep 1 # the touch must change the mtime uv compares
  touch "$dir/$2"
  make_says fail "$dir" test "uv cannot confirm .venv matches uv.lock" "make install"
}

py_no_uv() { # the pinned uv copy missing (an empty tools cache) fails make test, saying make install
  py_copy single no-uv installed &&
    XDG_CACHE_HOME=$work/no-uv-cache make_says fail "$work/py-no-uv" test "is not installed in" "make install"
}

py_uninstalled() { # a dev tool removed from .venv behind uv's back is drift
  local dir=$work/py-uninstalled
  py_copy single uninstalled installed &&
    "$uv" pip uninstall -q --python "$dir/.venv/bin/python" vulture &&
    make_says fail "$dir" check "uv cannot confirm .venv matches uv.lock" &&
    make_says fail "$dir" test "uv cannot confirm .venv matches uv.lock"
}

py_drifted() { # py_drifted NAME [TARGET]: a package installed behind uv's back (extra), or a uv.lock changed without make install (lock), fails make TARGET (default test)
  local dir=$work/py-drift-$1${2:+-$2}
  py_copy single "drift-$1${2:+-$2}" installed || return
  # Under devkit's 24-hour pin cutoff (docs/gating-devkit.md), and the lock change drops a dependency, so nothing resolves anew.
  if [[ $1 == extra ]]; then
    "$uv" pip install -q --exclude-newer "24 hours" --python "$dir/.venv/bin/python" six
  else
    sed_into "$dir/pyproject.toml" 's/"vulture", //' && (cd "$dir" && "$uv" lock -q)
  fi && make_says fail "$dir" "${2:-test}" "uv cannot confirm .venv matches uv.lock" "make install"
}

py_cache_cleared() { # --lf in addopts, a planted lastfailed naming one test: make test still runs both and passes
  local dir=$work/py-cache-cleared
  py_copy single cache-cleared installed pyproject.toml 's/^addopts = "/addopts = "--lf /' || return
  mkdir -p "$dir/.pytest_cache/v/cache" &&
    echo '{"tests/test_greeter.py::test_rejects_a_blank_name": true}' >"$dir/.pytest_cache/v/cache/lastfailed" &&
    make_says pass "$dir" test "2 passed"
}

# py_stale_coverage NAME FILE SED: SED on pyproject.toml makes --cov-append (and a data_file) in the
# configuration read FILE, which a direct pytest run fills in full, with the branch data make test
# collects, so that it combines; a test deleted: make test fails the floor and leaves FILE alone.
py_stale_coverage() {
  local dir=$work/py-$1 before
  py_copy single "$1" installed pyproject.toml "$3" &&
    (cd "$dir" && .venv/bin/pytest -q --cov-branch >/dev/null 2>&1) && [[ -s $dir/$2 ]] || return
  sed_into "$dir/tests/test_greeter.py" "/^def test_rejects_a_blank_name/,\$d" && before=$(cksum <"$dir/$2") &&
    make_says fail "$dir" test "is below COVERAGE_FLOOR 100%" && [[ $(cksum <"$dir/$2") == "$before" ]]
}

py_no_cacheprovider() { # -p no:cacheprovider in addopts: pytest still accepts --cache-clear, so make test passes
  py_copy single no-cacheprovider installed pyproject.toml 's/^addopts = "/addopts = "-p no:cacheprovider /' &&
    make_says pass "$work/py-no-cacheprovider" test "2 passed"
}

py_redirected() { # UV_PROJECT or UV_WORKING_DIR naming a synced project does not vouch for a drifted one
  local dir=$work/py-redirected
  py_copy single redirect-synced installed && py_copy single redirected installed &&
    "$uv" pip install -q --exclude-newer "24 hours" --python "$dir/.venv/bin/python" six &&
    UV_PROJECT=$work/py-redirect-synced make_says fail "$dir" test "uv cannot confirm .venv matches uv.lock" &&
    UV_WORKING_DIR=$work/py-redirect-synced make_says fail "$dir" test "uv cannot confirm .venv matches uv.lock"
}

py_only_app() { # ONLY=packages/app tests app, and never core
  local dir=$work/py-only out
  py_copy workspace only installed || return
  out=$(ONLY=packages/app make_out "$dir" test) &&
    [[ $out == *"Testing packages/app"* && $out != *packages/core* ]] && return
  printf '%s\n' "$out"
  return 1
}

py_only_lint() { # py_only_lint SED: core's greeter.py run through SED fails lint, not lint ONLY=packages/app
  local dir=$work/py-only-lint
  py_copy workspace only-lint installed packages/core/src/devkit_core/greeter.py "$1" &&
    ONLY=packages/app make_says pass "$dir" lint && make_says fail "$dir" lint "File would be reformatted"
}

py_junit() { # a relative JUNIT_DIR is the project's: one report per member there
  local dir=$work/py-junit
  py_copy workspace junit installed && JUNIT_DIR=reports make_says pass "$dir" test &&
    [[ -s $dir/reports/core.xml && -s $dir/reports/app.xml ]]
}

py_formatted() { # py_formatted FILE SED: make format undoes SED's breaks, so that lint passes
  py_copy single formatted installed "$1" "$2" &&
    make_says pass "$work/py-formatted" format && make_says pass "$work/py-formatted" lint
}

# A runtime dependency with known advisories, locked and installed. Not one pip-audit itself
# imports (urllib3, requests, ...): .venv holds both, and an old pin of those breaks pip-audit.
py_vulnerable() {
  local dir=$work/py-vulnerable
  py_copy single vulnerable relocked pyproject.toml 's/^dependencies = \[\]/dependencies = ["jinja2==3.1.4"]/' &&
    make_says fail "$dir" audit "in 1 package" "jinja2" "3.1.4" &&
    accepted jinja2 GHSA-0000-0000-0000 "$dir" && make_says fail "$dir" audit "jinja2" "3.1.4" "stale"
}

# accepted PACKAGE ID DIR: DIR's devkit.toml gains an [[python.audit.accepted]] entry
accepted() {
  printf '\n[[python.audit.accepted]]\npackage = "%s"\nid = "%s"\nreason = "accepted by the python part"\n' "$1" "$2" >>"$3/devkit.toml"
}

# A dependency whose advisory only OSV carries (mako 1.4.1, PYSEC-2026-4243 = GHSA-5639-2j2p-m4mx,
# 2026-10): the PyPI run alone passes it, so only the OSV run can fail this. It stops discriminating
# once PyPI lists the advisory, which is why tests/python_audit_test.sh stubs pip-audit and asserts
# both runs.
py_osv_only() {
  local dir=$work/py-osv-only out alias
  py_copy single osv-only relocked pyproject.toml 's/^dependencies = \[\]/dependencies = ["mako==1.4.1"]/' || return
  # One run: it must fail on the OSV-only row, and the alias the real row carries (read from the
  # same output) is what an entry accepts it by.
  out=$(make_out "$dir" audit) && { printf 'make audit passed:\n%s\n' "$out"; return 1; }
  for text in mako 1.4.1 PYSEC-2026-4243; do
    [[ $out == *"$text"* ]] || { printf 'no %s in:\n%s\n' "$text" "$out"; return 1; }
  done
  alias=$(grep 'PYSEC-2026-4243 (aliases' <<<"$out" | grep -o 'GHSA-[0-9a-z]\{4\}-[0-9a-z]\{4\}-[0-9a-z]\{4\}' | head -n 1 || true)
  [[ -n $alias ]] || { printf 'no GHSA alias in:\n%s\n' "$out"; return 1; }
  accepted mako "$alias" "$dir" && make_says pass "$dir" audit "Audit completed" "accepted by the python part"
}

# Current runtime dependencies without advisories, neither one pip-audit imports: six, and attrs
# through helper, a local path dependency (core's pyproject.toml renamed), which audit leaves out.
py_audited() {
  local dir=$work/py-audited helper=$work/py-audited/libs/helper
  py_copy single audited "" pyproject.toml \
    's/^dependencies = \[\]/dependencies = ["six", "helper"]/; s|^package = false$|&\n[tool.uv.sources]\nhelper = { path = "libs/helper" }|' &&
    mkdir -p "$helper/src/helper" && touch "$helper/src/helper/__init__.py" &&
    sed 's/"devkit-core"/"helper"/; s/^dependencies = \[\]/dependencies = ["attrs"]/' \
      "$root/tests/fixtures/python-uv-workspace/packages/core/pyproject.toml" >"$helper/pyproject.toml" &&
    relocked "$dir" && make_says pass "$dir" audit "Audit completed" &&
    mkdir -p "$work/shadow/certifi" &&
    printf 'raise SystemExit("a PYTHONPATH certifi shadowed .venv'"'"'s")\n' >"$work/shadow/certifi/__init__.py" &&
    # -I keeps the shadowing certifi out of pip-audit's imports, so the audit still passes.
    PYTHONPATH=$work/shadow make_says pass "$dir" audit "Audit completed"
}

# A dependency only win32 installs, with live advisories: audited on Linux too, so audit fails on it.
py_marker_false() {
  local dir=$work/py-marker-false
  py_copy single marker-false relocked pyproject.toml \
    "s/^dependencies = \[\]/dependencies = [\"six\", \"jinja2==3.1.4 ; sys_platform == 'win32'\"]/" &&
    make_says fail "$dir" audit "jinja2 3.1.4: " "not accepted in devkit.toml"
}

# Every runtime dependency is one only win32 installs: audit still passes.
py_marker_only() {
  py_copy single marker-only relocked pyproject.toml \
    "s/^dependencies = \[\]/dependencies = [\"six ; sys_platform == 'win32'\"]/" &&
    make_says pass "$work/py-marker-only" audit "no advisory beyond the 0 accepted" "Audit completed"
}

# One name locked at two versions, one per platform: audit passes once both are audited.
py_forked() {
  local dir=$work/py-forked
  py_copy single forked relocked pyproject.toml \
    "s/^dependencies = \[\]/dependencies = [\"six==1.16.0 ; sys_platform == 'win32'\", \"six==1.17.0 ; sys_platform != 'win32'\"]/" &&
    [[ $(grep -A1 '^name = "six"$' "$dir/uv.lock" | grep -c '^version = ') == 2 ]] &&
    make_says pass "$dir" audit "no advisory beyond the 0 accepted" "Audit completed" "over the 2 pinned packages"
}

py_duplicated() { # a test module, one test longer, copied whole: a clone over 50 tokens
  local dir=$work/py-duplication
  py_copy single duplication installed tests/test_greeter.py \
    's/^        greet(" ")$/&\n\n\ndef test_greets_twice() -> None:\n    assert greet("a") + greet("b") == "Hello, aHello, b"/' &&
    cp "$dir/tests/test_greeter.py" "$dir/tests/test_greeter_copy.py" &&
    make_says fail "$dir" lint "duplicated code not accepted in devkit.toml: tests/test_greeter.py  ~  tests/test_greeter_copy.py"
}

# Under each of a foreign repository's variables, make check counts and make lint reads the project's files: a tracked
# module that .gitignore names, which GIT_DIR and GIT_INDEX_FILE would hide, and an untracked one, which GIT_WORK_TREE would.
py_git_dir() {
  local dir=$work/py-git-dir other=$work/py-git-dir-other src=src/devkit_fixture var
  py_copy single git-dir installed &&
    printf 'import re\n\nre.match(r"^a$", "a")\n' | tee "$dir/$src/ignored.py" >"$dir/$src/untracked.py" &&
    echo "/$src/ignored.py" >>"$dir/.gitignore" && git -C "$dir" add -f "$src/ignored.py" &&
    git init -q -b main "$other" || return
  for var in GIT_DIR="$other/.git" GIT_WORK_TREE="$other" GIT_INDEX_FILE="$other/.git/index"; do
    (
      export "${var?}"
      make_says pass "$dir" check "jscpd scans the 5 Python file(s)" &&
        make_says fail "$dir" lint "anchored .match() not accepted in devkit.toml: $src/ignored.py:" "$src/untracked.py:"
    ) || { echo "under $var"; return 1; }
  done
}

py_venv_parses() { # make lint's anchored-match gate reports a file only .venv's Python reads, by that Python
  local dir=$work/py-venv-parses
  py_copy single venv-parses installed &&
    printf '\n[tool.ruff]\nextend-exclude = ["broken.py"]\n' >>"$dir/pyproject.toml" &&
    printf 'def broken(:\n' >"$dir/broken.py" &&
    make_says fail "$dir" lint "ERROR: cannot parse broken.py with Python $(<"$root/tests/fixtures/python-uv-single/.python-version")" "/.venv/bin/python): SyntaxError:"
}

# A .pth file in .venv's site-packages runs whenever a Python of that venv starts with site, and logs its
# command line. make lint runs vulture there (so the log must show the planted file live) and the anchored-match
# gate, which runs with -I -S and so must not appear in the log.
py_pth_isolated() {
  local dir=$work/py-pth log=$work/py-pth.log site
  py_copy single pth installed || return
  site=$(echo "$dir"/.venv/lib/python3*/site-packages) && [[ -d $site ]] || return
  printf 'import sys; open("%s", "a").write(" ".join(sys.orig_argv) + chr(10))\n' "$log" >"$site/devkit_marker.pth"
  make_says pass "$dir" lint && [[ -s $log && $(<"$log") == *"/bin/vulture"* && $(<"$log") != *anchored_match* ]]
}

# The same project with lint.sh's -S dropped, from a scratch copy of the tree under test (never the repo):
# the anchored-match gate then runs the planted file, so the check above discriminates.
py_pth_needs_s() {
  local dir=$work/py-pth log=$work/py-pth.log copy=$work/src-no-s
  cp -R "$work/src" "$copy" && sed_into "$copy/scripts/python/lint.sh" 's/ -I -S / -I /' &&
    ! cmp -s "$work/src/scripts/python/lint.sh" "$copy/scripts/python/lint.sh" || return
  rm -f "$log"
  PROJECT_ROOT=$dir DEVKIT=$copy MODULES='' "$copy/scripts/python/lint.sh" >"$work/py-pth-no-s.log" 2>&1 || :
  [[ -s $log && $(<"$log") == *anchored_match* ]]
}

python_negatives() {
  local greeter=src/devkit_fixture/greeter.py test=tests/test_greeter.py
  local quotes="s/f\"Hello, {name}\"/f'Hello, {name}'/" import='s/^"""Builds greetings."""$/&\n\nimport os/'
  py_negative format lint "File would be reformatted" single installed "$greeter" "$quotes"
  py_negative unused-import lint "F401" single installed "$greeter" "$import"
  py_negative unused-function lint "unused function 'unused'" single installed "$greeter" \
    's/^    return f"Hello, {name}"$/&\n\n\ndef unused() -> None:\n    """Nothing calls it."""/'
  # "2 passed": the session ran before the lint checks, which end the run.
  check "python-uv-single: an unused-function break fails make test, after its tests pass" \
    make_says fail "$work/py-unused-function" test "2 passed" "unused function 'unused'"
  check "python-uv-single: a duplication break fails make lint" py_duplicated
  check "python-uv-single: make format fixes a format and an unused-import break" py_formatted "$greeter" "$quotes; $import"
  py_negative duplication-config check "[python.duplication] in devkit.toml sets no paths" single "" devkit.toml '/^paths = /d'
  py_negative anchored-match lint "anchored .match() not accepted in devkit.toml: $greeter:" single installed "$greeter" \
    's/^"""Builds greetings."""$/&\n\nimport re/; s/if not name.strip():/if not name.strip() or re.match(r"^[a-z]+$", name):/'
  # shellcheck disable=SC2016 # sed's own $ addresses the last line
  py_negative anchored-match-config check "needs a reason saying why the match is safe" single "" devkit.toml \
    '$s/$/\n\n[[python.anchored-match.accepted]]\nfile = "src\/devkit_fixture\/greeter.py"\nfunction = "greet"/'
  py_negative vulture-paths check "sets no [tool.vulture] paths" single "" pyproject.toml '/^paths = /d'
  py_negative coverage test "is below COVERAGE_FLOOR 100%" single installed "$test" "/^def test_rejects_a_blank_name/,\$d"
  py_negative coverage-activation test "wrote no coverage report" single installed pyproject.toml 's/--cov=src //'
  py_negative stale-lock install "needs to be updated" single "" pyproject.toml 's/^dependencies = \[\]/dependencies = ["urllib3"]/'
  py_negative python-pin check ".python-version pins 3.99" single installed .python-version 's/.*/3.99/'
  py_negative python-floor check ".python-version pins 3.10, but devkit needs CPython 3.11 or later" single "" .python-version 's/.*/3.10/'
  py_negative python-floor-3-9 check ".python-version pins 3.9, but devkit needs CPython 3.11 or later" single "" .python-version 's/.*/3.9/'
  # At the floor: past the version check, the next one (no .venv in an uninstalled copy) fails.
  py_negative python-floor-3-11 check "no .venv; run make install" single "" .python-version 's/.*/3.11/'
  check "python-uv-single: make check and make lint read the project under another repository's git variables" py_git_dir
  check "python-uv-single: make lint's anchored-match gate parses with .venv's Python" py_venv_parses
  check "python-uv-single: make lint's anchored-match gate runs no .pth file of .venv's site-packages" py_pth_isolated
  check "python-uv-single: without -S in lint.sh (a scratch copy) the anchored-match gate runs the planted .pth file" py_pth_needs_s
  py_negative python-patch-pin check ".python-version pins 3.13.99" single installed .python-version 's/.*/3.13.99/'
  py_negative python-pin-format check "major.minor" single "" .python-version 's/.*/3/'
  check "python-uv-single: a missing .python-version fails make check" \
    py_removed no-python-version check "no .python-version at the project root" single .python-version
  py_negative coverage-floor check "COVERAGE_FLOOR is not set" single "" Makefile '/^COVERAGE_FLOOR/d'
  py_negative coverage-floor-range check "COVERAGE_FLOOR '101' is not a percent" single "" Makefile 's/:= 100$/:= 101/'
  py_negative never-installed check "no .venv; run make install" single ""
  py_negative certifi-floor audit "below devkit's minimum 2026.10.18" single "" uv.lock \
    '/^name = "certifi"$/{n;s/^version = .*/version = "2026.7.22"/;}'
  py_negative pytest-cov check "has no pytest_cov" single relocked pyproject.toml 's/"pytest-cov", //'
  py_negative modules check "differs from the packages uv.lock records" workspace "" Makefile \
    's|packages/core packages/app|packages/core|'
  py_negative modules-glob check "holds a glob character" workspace "" Makefile 's|packages/core packages/app|packages/*|'
  check "python-uv-single: a tool removed from .venv fails make check" py_uninstalled
  check "python-uv-single: a package installed behind uv's back fails make test" py_drifted extra
  check "python-uv-single: a uv.lock changed without make install fails make test" py_drifted lock
  check "python-uv-single: a uv.lock changed without make install fails make audit" py_drifted lock audit
  check "python-uv-workspace: a touched member pyproject.toml fails make test until make install" \
    py_touched workspace packages/core/pyproject.toml
  check "python-uv-single: a touched packaged root's pyproject.toml fails make test until make install" \
    py_touched single pyproject.toml \
    's/^package = false/package = true\n\n[build-system]\nrequires = ["uv_build>=0.13.10,<0.14"]\nbuild-backend = "uv_build"/'
  check "python-uv-single: a missing pinned uv copy fails make test, saying make install" py_no_uv
  check "python-uv-single: make test clears pytest's cache, so --lf in addopts runs every test" py_cache_cleared
  check "python-uv-single: make test ignores a stale .coverage under --cov-append and leaves it alone" \
    py_stale_coverage stale-coverage .coverage 's/^addopts = "/addopts = "--cov-append /'
  # shellcheck disable=SC2016 # sed's own $ addresses the last line
  check "python-uv-single: make test ignores a stale file named by a data_file setting and leaves it alone" \
    py_stale_coverage stale-data-file .stale-coverage \
    '$s/$/\n\n[tool.coverage.run]\ndata_file = ".stale-coverage"/; s/^addopts = "/addopts = "--cov-append /'
  check "python-uv-single: -p no:cacheprovider in addopts still passes make test" py_no_cacheprovider
  check "python-uv-single: UV_PROJECT or UV_WORKING_DIR naming a synced project does not hide drift from make test" py_redirected
  check "python-uv-workspace: make test ONLY=packages/app tests app alone" py_only_app
  check "python-uv-workspace: make lint ONLY=packages/app skips core's ruff passes" py_only_lint "$quotes"
  check "python-uv-workspace: JUNIT_DIR=reports writes one report per member into the project" py_junit
  check "python-uv-single: a vulnerable dependency fails make audit" py_vulnerable
  check "python-uv-single: a dependency with an OSV-only advisory fails make audit" py_osv_only
  check "python-uv-single: make audit passes on current dependencies, leaving a path one out, and with a certifi on PYTHONPATH" py_audited
  check "python-uv-single: a dependency only win32 installs is audited, failing make audit on its advisory" py_marker_false
  check "python-uv-single: make audit passes when every runtime dependency is one only win32 installs" py_marker_only
  check "python-uv-single: make audit passes a name locked at two versions, one per platform" py_forked
}

python_part() {
  prepare
  publish
  isolated python_checks # it sets an environment; check counts failures there
}

shared_uv_copy() { # shared_uv_copy LOG COPY...: exactly one COPY exists, and LOG shows no uv install
  local log=$1
  shift
  [[ $# == 1 && -d $1 ]] && ! grep -q "Installing uv" "$log"
}

uv_sandbox() {
  # User-level uv configuration (XDG_CONFIG_HOME), the caches (XDG_CACHE_HOME, PIP_CACHE_DIR: pip
  # ignores XDG_CACHE_HOME on macOS) and uv's Python downloads stay in $work, and pip reads no
  # configuration file. The first make install bootstraps uv, whatever uv is on PATH; later ones
  # find its copy in the cache.
  # shellcheck disable=SC2046 # one argument per variable name
  unset VIRTUAL_ENV PYTHONPATH $(compgen -e | grep -E '^(UV|PIP)_')
  export XDG_CONFIG_HOME=$work/config UV_PYTHON_INSTALL_DIR=$work/uv-python npm_config_cache=$work/npm-cache \
    PIP_CONFIG_FILE=/dev/null PIP_CACHE_DIR=$work/pip-cache
}

python_checks() {
  local fixtures=("$root"/tests/fixtures/python-*/) first pin uv fixture copies
  first=${fixtures[0]%/}
  pin=$(PROJECT_ROOT=$first python3 "$root/scripts/python/uv_project.py" uv-version)
  uv_sandbox
  for fixture in "${fixtures[@]}"; do
    fixture=${fixture%/}
    run_fixture "$fixture" "install check lint test format"
    check "${fixture##*/}: make audit has nothing to audit" \
      make_says pass "$work/${fixture##*/}" audit "nothing to audit"
    check "${fixture##*/}: ruff's walk skips the .devkit link" ruff_skips_devkit "$work/${fixture##*/}"
    unchanged "$fixture" .venv __pycache__ .pytest_cache .ruff_cache .coverage
  done
  check "${first##*/}: the first make install bootstraps uv" grep -q "Installing uv $pin" "$work/${first##*/}.install.log"
  copies=("$XDG_CACHE_HOME/devkit/tools/uv-$pin-"*)
  check "the fixtures, locking the same uv by the same hashes, share one copy" \
    shared_uv_copy "$work/$(basename "${fixtures[1]}").install.log" "${copies[@]}"
  uv=${copies[0]}/bin/uv # it locks the copies too
  python_negatives
}

floor_uv() { # the uv the python-uv-single fixture's uv.lock pins, bootstrapped as make install does; its path in $work/uv-cmd
  (
    cd "$root/tests/fixtures/python-uv-single"
    export DEVKIT=$root PROJECT_ROOT=$PWD UV_BOOTSTRAP=true
    # shellcheck source=SCRIPTDIR/../scripts/lib/get_uv.sh
    . "$root/scripts/lib/get_uv.sh"
    echo "$UV_CMD" >"$work/uv-cmd"
  )
}

floor_venv() { # floor_venv VERSION DIR: a CPython VERSION venv at DIR, whose python3 reports VERSION; fails when either check does
  local version=$1 dir=$2 before=$fails
  # shellcheck disable=SC2031 # floor_checks sets UV_CMD from $work/uv-cmd; floor_uv sets its own in a subshell, by sourcing get_uv.sh
  # --no-config: $dir is under $work, and uv would read a uv.toml of a parent directory.
  check "floor: uv creates a CPython $version venv" "$UV_CMD" venv --no-config --quiet --python "$version" "$dir"
  ((fails == before)) || return 1
  check "floor: python3 on PATH is $version" \
    env PATH="$dir/bin:$PATH" python3 -I -c "import sys; sys.exit(sys.version_info[:2] != (${version/./, }))"
  ((fails == before))
}

compile_helpers() { # every Python helper compiles under the python3 on PATH, writing no bytecode
  python3 -I -c 'import sys; [compile(open(f, "rb").read(), f, "exec") for f in sys.argv[1:]]' "$root"/scripts/**/*.py "$root"/tests/*.py
}

floor_newest_stable() { # the pinned uv offers no stable CPython minor newer than $newest_python
  # shellcheck disable=SC2031 # as in floor_venv
  "$UV_CMD" python list --only-downloads --no-config --output-format json | python3 -I -c '
import json, re, sys
want = tuple(map(int, sys.argv[1].split(".")))
stable = {(v["version_parts"]["major"], v["version_parts"]["minor"]): v["version"]
          for v in json.load(sys.stdin)
          if v["implementation"] == "cpython" and re.fullmatch(r"\d+\.\d+\.\d+", v["version"])}
if want not in stable:
    sys.exit(f"the pinned uv lists no stable CPython {sys.argv[1]}; newest_python in tests/run.sh is stale")
newer = sorted(m for m in stable if m > want)
if newer:
    sys.exit(f"the pinned uv offers stable CPython {newer[-1][0]}.{newer[-1][1]}: raise newest_python in tests/run.sh")
' "$newest_python"
}

# Never falls back to the system python3: a venv that cannot be built skips its tests.
floor_checks() {
  local before=$fails
  uv_sandbox
  export PYTHONDONTWRITEBYTECODE=1 # the tests run python3 without -B; nothing is written into the tree
  check "floor: the pinned uv is installed" floor_uv
  ((fails == before)) || return 0
  UV_CMD=$(<"$work/uv-cmd")
  cd "$work"
  if floor_venv 3.11 "$work/floor-venv"; then
    PATH=$work/floor-venv/bin:$PATH label_prefix='python3 3.11: ' check "floor: the pinned uv offers no stable CPython newer than $newest_python" floor_newest_stable
    PATH=$work/floor-venv/bin:$PATH label_prefix='python3 3.11: ' check "scripts/**/*.py and tests/*.py compile" compile_helpers
    PATH=$work/floor-venv/bin:$PATH label_prefix='python3 3.11: ' shell_tests
    PATH=$work/floor-venv/bin:$PATH label_prefix='python3 3.11: ' config_checks
  fi
  if floor_venv "$newest_python" "$work/newest-venv"; then
    PATH=$work/newest-venv/bin:$PATH label_prefix="python3 $newest_python: " check "scripts/**/*.py and tests/*.py compile" compile_helpers
    PATH=$work/newest-venv/bin:$PATH label_prefix="python3 $newest_python: " shell_tests
    PATH=$work/newest-venv/bin:$PATH label_prefix="python3 $newest_python: " config_checks
  fi
}

floor_part() {
  prepare
  isolated floor_checks
}

# called_in TEXT: appends to reached each function TEXT names, once, but the harness's. It reads java_list's body.
called_in() {
  local word
  local -A had=()
  for word in ${1//[^A-Za-z0-9_]/ }; do
    [[ -z ${body[$word]+x} || $harness == *" $word "* || -n ${had[$word]-} ]] || { had[$word]=1; reached+=" $word"; }
  done
}

# reach_closure TEXT: marks with 2, in the caller's visited, each function TEXT names and those they call, but what
# visited holds already and the harness's. It reads java_list's calls.
reach_closure() {
  local reached='' stack name
  called_in "$1"
  stack=$reached
  while [[ -n ${stack// /} ]]; do
    name=${stack##* } stack=${stack% *}
    [[ -z ${visited[$name]-} ]] || continue
    visited[$name]=2
    stack+=${calls[$name]}
  done
}

# work_names TEXT: adds to the caller's named each NAME of a work/NAME in TEXT; one cut off at a $ is no name.
work_names() {
  local rest=$1 name
  while [[ $rest =~ work/([A-Za-z0-9_.-]+) ]]; do
    name=${BASH_REMATCH[1]} rest=${rest#*"work/$name"}
    [[ $rest == '$'* ]] || named[$name]=1
  done
}

# java_list: one line per java check, in the order java_part runs them, and none of them run: KEY, EXEMPT ("-" where
# the check has none), LABEL and PATHS, tab-separated, after a first line, labelled HARNESS, whose KEY covers the
# harness functions, those they call and the check's limits. A check's KEY is a checksum of:
#  - the plain code run since the check before it, its expanded arguments and MAVEN_ARGS, which a list of checks may
#    export for all of its own;
#  - the plain code before each earlier check that names a $work/NAME which this one names too;
#  - the bodies of the functions all that reaches;
#  - the KEY of each earlier check it builds on: one whose EXEMPT matches its label and, where EXEMPT is ".", one that
#    names a $work/NAME which it names too, functions included;
#  - what set the variables all that names, at the top level or in the plain code.
# No KEY covers `set` and `shopt` lines, the code at the end of the file that parses the options, or, the limits aside,
# a top-level variable that is not first on its line. A $work/NAME that a check gets through a variable alone links it
# to no check whose EXEMPT is ".".
# PATHS are the files and directories of the repository that a check's text names through $root. java_list gets all
# this from java_part itself, with check replaced, what would use the network or a repository stubbed and $work below
# /dev/null, where the plain code between the checks can write nothing; it runs in a directory below $checks, where a
# relative path would land. It fails, showing what java_part wrote, where java_part does not return successfully, calls
# a command that does not exist or a checksum fails, and where java_part defines a function, which no KEY would cover.
# A list that ends early without failing, as where a list of checks returns early here alone, is noticed by the end of
# the file, which holds every run of the java part, with a selection or without, to the list's count.
# shellcheck disable=SC2016,SC2030,SC2317,SC2329 # path_re matches a literal $root, checks is its own, java_part calls stubs
java_list() {
  (
    local out name var hk='' reached
    local -a fns vars plain=() exempts=() keys=()
    local -A body=() calls=() made=() val=() kept=() visited=()
    out=$(mktemp -d "$checks/list.XXXXXX") || exit
    mapfile -t fns < <(compgen -A function)
    for name in "${fns[@]}"; do body[$name]=$(declare -f "$name"); done
    for name in "${fns[@]}"; do
      reached=''
      called_in "${body[$name]}"
      calls[$name]=$reached
    done
    for name in $harness; do hk+=${body[$name]-}; done
    reach_closure "$hk"
    for name in "${fns[@]}"; do [[ -z ${visited[$name]-} ]] || hk+=${body[$name]}; done
    # shellcheck disable=SC2031 # the top level's values; check_times_out's subshell sets its own
    hk+=$(declare -p check_limit check_grace dump_limit)
    mapfile -t vars < <(sed -nE 's/^([A-Za-z_][A-Za-z0-9_]*)\+?=.*/\1/p' "$0" | sort -u | grep -vxE 'root|work|checks|self|harness')
    for var in "${vars[@]}"; do val[$var]=$(declare -p "$var" 2>/dev/null || :); done

    check() {
      local label=$1 own text all bodies='' name var rest key i
      local -A visited=() named=() paths=()
      local path_re='(ROOT|\$root|\$\{root\})/([A-Za-z0-9_./-]+)'
      shift
      # What the plain code assigns joins what later checks that name the variable are made from.
      for rest in ${plain[@]+"${plain[@]}"}; do
        text+=$rest$'\n' all=$rest
        while [[ $rest =~ (^|[[:space:]])([A-Za-z_][A-Za-z0-9_]*)\+?= ]]; do
          name=${BASH_REMATCH[2]} rest=${rest#*"${BASH_REMATCH[0]}"}
          [[ -n ${val[$name]+x} ]] || vars+=("$name")
          val[$name]+=$all
        done
      done
      plain=()
      for name in "${FUNCNAME[@]:1}"; do visited[$name]=1; done # the lists the check stands in: what they ran is in plain
      own="$text$* ${MAVEN_ARGS-}"
      own=${own//"$root"/ROOT} # before any work/NAME is looked for: the tree may stand below a directory work/
      work_names "$own"
      all=''
      for name in $(printf '%s\n' "${!named[@]}" | sort); do
        all+=${made[$name]-}
        made[$name]+=$text
      done
      all="$own $all"
      reach_closure "$all"
      for name in "${fns[@]}"; do [[ ${visited[$name]-} != 2 ]] || bodies+=${body[$name]}; done
      all+=$bodies
      # The checks this one builds on, before any variable's text, which would link nearly every check.
      work_names "${bodies//"$root"/ROOT}"
      for name in $(printf '%s\n' "${!named[@]}" | sort); do all+=${kept[$name]-}; done
      for i in "${!exempts[@]}"; do [[ ! $label =~ ${exempts[i]} ]] || all+=${keys[i]}; done
      for var in "${vars[@]}"; do
        [[ $all != *"\$$var"* && $all != *"\${$var"* && $all != *"{#$var"* && $all != *"{!$var"* ]] || all+=${val[$var]}
      done
      all=${all//"$root"/ROOT}
      { key=$(cksum <<<"$all") && [[ -n $key ]]; } || : >"$out/missing"
      if [[ ${exempt-} == . ]]; then
        for name in "${!named[@]}"; do kept[$name]+=" $key"; done
      elif [[ -n ${exempt-} ]]; then
        exempts+=("$exempt") keys+=("$key")
      fi
      rest=$all
      while [[ $rest =~ $path_re ]]; do
        name=${BASH_REMATCH[2]} rest=${rest#*"${BASH_REMATCH[0]}"}
        paths[${name%%[./]}]=1
      done
      printf '%s\t%s\t%s\t%s\n' "$key" "${exempt:--}" "$label" "${!paths[*]}"
    }
    prepare() { :; }
    publish() { :; }
    setup() { :; }
    git() { :; }
    mvn() { :; }
    make() { :; }
    command_not_found_handle() { # it runs in a process of its own, so it leaves a file
      echo "$1: command not reached" >&2
      : >"$out/missing"
      return 127
    }

    work=/dev/null/work checks=/dev/null/checks bare=/dev/null/bare
    hk=$(cksum <<<"$hk") || exit
    printf '%s\t-\tHARNESS\t\n' "$hk"
    cd "$out" || exit
    compgen -A function >"$out/functions"
    set +e -T
    # Collects the plain code: every command but those of the harness, of this function and of its helpers.
    trap '[[ " java_list called_in reach_closure work_names $harness" == *" ${FUNCNAME[0]-} "* ]] || plain+=("$BASH_COMMAND")' DEBUG
    (java_part && : >"$out/done"; compgen -A function | grep -vxF -f "$out/functions" >"$out/nested") 2>"$out/errors"
    [[ -e $out/done && ! -e $out/missing ]] || {
      echo "ERROR: the list of the java checks is incomplete. java_part wrote, writes below /dev/null aside:"
      grep -v /dev/null/ "$out/errors" | tail -n 20
      exit 1
    } >&2
    [[ ! -s $out/nested ]] || {
      echo "ERROR: java_part defines functions, which no KEY covers:"
      cat "$out/nested"
      exit 1
    } >&2
  )
}

# select_matching ERE: selects the java checks whose label ERE matches. Fails, saying why, when there is none.
select_matching() {
  local list label
  list=$(java_list) || return
  while IFS= read -r label; do
    ! matches "$label" "$1" || selected[$label]=1
  done < <(sed 1d <<<"$list" | cut -f3)
  ((${#selected[@]})) || {
    echo "ERROR: --only '$1' matches no check's label, so nothing was tested." >&2
    return 1
  }
}

# The fixtures' own targets, which run what nearly every check runs.
basic_run='^java-[a-z]+: make (check|lint|test|coverage|format)$'

# select_shard I N: selects every N-th java check of the list, starting with the I-th, so that the N shards, which CI
# runs as one job each, cover the part. The fixtures' own targets run in every shard, because other checks read from
# ~/.m2 what those targets download, and a CI job may start with an empty ~/.m2.
select_shard() {
  local list label i=0
  list=$(java_list) || return
  while IFS= read -r label; do
    if ((i++ % $2 == $1 - 1)) || [[ $label =~ $basic_run ]]; then selected[$label]=1; fi
  done < <(sed 1d <<<"$list" | cut -f3)
}

# java_map: what a changed path selects beside the checks whose PATHS name it (changed_java), so that a row only has to
# cover use the code does not name: through make, a script or an import. One row per line, ERE<TAB>GLOB..., the first
# that matches a path winning; a glob is matched as in [[ $path == $glob ]], where * crosses /. ERE selects the checks
# whose label it matches and '-' none; '+ERE' selects the fixtures' own targets (basic_run) and ERE's checks, '+' those
# targets alone. A '+' row leaves out the checks whose code names the path, as a widely used file is to select little.
# A path no row matches selects the whole part. No test reports a new check that a row misses. A test splits each ERE
# at every |, so none holds a group.
java_map() {
  cat <<'EOF'
-	README.md docs/gating-devkit.md docs/releasing.md docs/upgrade/* AGENTS.md CLAUDE.md GEMINI.md LICENSE Makefile devkit.toml renovate.json ruff.toml pyrightconfig.json .gitea/* .markdownlintignore .git-blame-ignore-revs
-	jscpd/* tests/pyright/* tests/pnpm-yaml/package-lock.json markdown/audit-ignore make/python-uv.mk scripts/python/* tests/fixtures/python-uv-*
-	scripts/branch.sh scripts/rebase.sh scripts/tag.sh scripts/untag.sh scripts/release.sh scripts/pin_release.sh scripts/check_versions.sh scripts/closure_audit.* scripts/lint_python.sh scripts/maven_checksums.sh
-	scripts/lib/get_uv.sh scripts/lib/get_venv.sh scripts/lib/release_tag.sh scripts/lib/resolve_rev.sh
^scripts: the pinned Maven launcher reads	scripts/gate.sh tests/hooks_test.sh
-	tests/*_test.sh tests/check_pins_corpus.py tests/pnpm_readers.py tests/pnpm_readers_truth.js tests/gate_properties_classified.*
each Checkstyle case	docs/contract.md tests/fixtures/checkstyle-cases/*
+unused methods|unused_methods|tool-named|unmarked classes|NullAway|@NullMarked|skipMain|devkit\.toml entry|test-jar	scripts/java/ClassFiles.java scripts/java/UnusedMethods.java scripts/java/unused_methods.py scripts/java/ToolNamedAnnotations.java scripts/java/tool_named_annotations.py scripts/java/UnmarkedClasses.java scripts/java/nullaway_packages.py scripts/lib/class_checks.sh java/config/nullaway-packages.txt
unused methods|unused_methods|tool-named|unmarked classes|NullAway|@NullMarked|skipMain|devkit\.toml entry|test-jar	tests/fixtures/unused-methods/* tests/fixtures/tool-named-annotations/* tests/fixtures/unmarked-classes/*
+unused methods|unused_methods|tool-named|unmarked classes|NullAway|@NullMarked|skipMain|devkit\.toml entry|test-jar|audit|OSV|judge|effective-pom	scripts/java/java_config.py scripts/java/java_program.py
audit|OSV|judge|effective-pom|gate properties|gate_properties	scripts/java/audit.sh scripts/java/audit.py scripts/java/osv.sh scripts/lib/get_osv_scanner.sh scripts/java/frontend_licenses.sh scripts/java/frontend_licenses.py
make coverage|coverage report	scripts/java/coverage.sh scripts/java/coverage.py scripts/java/failed_tests.py
make check|^scripts: the pinned Maven launcher reads	scripts/java/check.sh scripts/java/version_check.py scripts/hooks.sh scripts/hooks/*
make format|no source changed|null bug|find-sec-bugs|Spotless|spotless	scripts/java/format.sh
make install|installed poms|ONLY=app	scripts/java/install.sh
quarkus:dev	scripts/java/kill.sh
on a null bug in a package	scripts/java/clean.sh scripts/lib/clean_output.sh
quarkus:dev|on a null bug in a package	scripts/lib/inert.sh
+frontend|Node|pnpm	scripts/java/check_frontend_deps.py
the formatter version Spotless runs	scripts/java/formatter_lockfile.py
sink file check|findsecbugs-crlf	scripts/java/jboss_logging_sinks.py tests/jboss_sinks_current.py
^pmd-ruleset\.xml:	tests/pmd_rules.*
gate properties|gate_properties	tests/gate_properties.txt tests/gate_properties_current.py
systemProperties key	tests/vaadin_dev_keys.py
Node version|vaadin\.node\.version|pnpm|systemProperties key|sink file|findsecbugs-crlf|gate.properties|^pmd-ruleset\.xml:|quarkus:dev	tests/vaadin_node_version.py
pnpm	tests/vaadin_pnpm_version.py tests/pnpm-yaml/package.json
java-quarkus|vaadin parent	java/quarkus/* java/vaadin/* java/config/*-vaadin.xml tests/fixtures/java-quarkus/*
java-multimodule|^java audit:	tests/fixtures/java-multimodule/*
+secret|gitleaks|merge|textconv|missing object	scripts/secrets.sh scripts/lib/git_status/git
+[Mm]arkdown	markdown/* scripts/markdown.sh scripts/markdown_profiles.py scripts/lib/node_closure.sh
+PMD|^pmd-ruleset	java/config/pmd-ruleset.xml
+Checkstyle|find-sec-bugs runs	java/config/checkstyle.xml
+SpotBugs|spotbugs|find-sec-bugs|sink	java/config/spotbugs-baseline.xml java/config/findsecbugs-crlf-jboss-logging.txt
+Spotless|spotless|format	java/config/eclipse-formatter.xml
+^scripts: |plugin jar altered|checked launcher	scripts/lib/get_maven.sh scripts/lib/pinned_maven.sh scripts/lib/mvn_checked.sh
+^scripts: |plugin jar altered|checked launcher|the formatter version Spotless runs	java/checksums/*
+parent_check|parent-version|no-parent|audit|OSV|judge|effective-pom	scripts/java/parent_check.py
+a devkitw break	devkitw scripts/devkitw.sh
+a digest break	scripts/pins.sh scripts/check_pins.py
+ONLY=	scripts/lib/select_modules.sh
+^scripts: the pinned Maven launcher reads	scripts/lib/tree.sh
+do not weaken|does not weaken|does not hide|not skip|not switch off|not leave out|does not drop PMD|JUnit engine|license selector|does not supply|does not exempt|the forced -D|with all five set	scripts/lib/forced_args.sh
+	java/parent/pom.xml java/config/empty-list.txt make/common.mk make/java-maven.mk .gitignore scripts/decisions.sh scripts/recipes.sh scripts/check_decisions.py
+	scripts/java/lint.sh scripts/java/test.sh scripts/lib/fetch.sh scripts/lib/python.sh scripts/lib/sealed_dir.sh scripts/lib/sha256.sh
+	tests/fixtures/java-monolith/* tests/swap_signers.sh
EOF
}

# list_changes BASE_LIST LIST: adds to the caller's differing each label of LIST (java_list's output) that BASE_LIST
# lacks or has with another KEY, the harness's line counting as the label HARNESS. Fails where BASE_LIST has no such
# line.
list_changes() {
  local key label
  local -A old=()
  while IFS=$'\t' read -r key _ label _; do
    [[ -z $label ]] || old[$label]=$key
  done <"$1"
  [[ -n ${old[HARNESS]-} ]] || return 1
  while IFS=$'\t' read -r key _ label _; do
    [[ ${old[$label]-} == "$key" ]] || differing[$label]=1
  done <"$2"
}

# changed_java BASE: selects the java checks needed for what the working tree changed since its merge base with BASE,
# filling selected, or setting whole where that is the whole part, and prints what each changed path selects. Changed
# is what differs from the merge base, a rename counting as both names, and what is untracked but not ignored. A path
# selects by java_map and the PATHS of this tree's list; tests/run.sh by neither: its checks are those the merge base's
# --list java lacks or lists with another KEY, and, where the harness's line differs, basic_run's and those labelled
# run.sh:. Fails with 2 where BASE names no commit with a merge base, and with 1 where a step fails, as a smaller
# selection would pass for a complete one; only a merge base without a list (one before --list) is taken as the whole
# part instead. Its callers test its status, which turns errexit off inside, so each step is checked here.
changed_java() {
  local base=$1 merge dir pid rest label paths entry path ere glob what i j rc=0 base_rc=0 basic='' own='the whole java part'
  local targets="the fixtures' own make targets"
  local -a changed=() labels=() eres=() globs=() row=() causes=()
  local -A seen=() named=() differing=() hit=()
  whole=''
  clean_env # a caller's GIT_DIR and the like would answer for another repository
  { merge=$(git -C "$root" rev-parse --verify --quiet --end-of-options "$base^{commit}") &&
    merge=$(git -C "$root" merge-base "$merge" HEAD); } || {
    echo "ERROR: --changed '$base' names no commit with a merge base with HEAD." >&2
    return 2
  }
  # shellcheck disable=SC2031 # java_list's subshell sets its own checks
  dir=$(mktemp -d "$checks/changed.XXXXXX") || return 1
  { git -C "$root" diff --name-only --no-renames -z "$merge" -- &&
    git -C "$root" ls-files -z --others --exclude-standard; } >"$dir/paths" || {
    echo "ERROR: git could not list what changed since $merge." >&2
    return 1
  }
  while IFS= read -r -d '' path; do
    [[ -n ${seen[$path]-} ]] || { seen[$path]=1; changed+=("$path"); }
  done <"$dir/paths"
  ((${#changed[@]})) || { echo "Nothing changed since $merge: no java check is selected."; return 0; }

  # Both lists are made by processes of their own, so that the variables their KEYs hold have the same values.
  { mkdir "$dir/base" && git -C "$root" archive "$merge" | tar -C "$dir/base" -xf -; } || {
    echo "ERROR: could not extract the tree of $merge." >&2
    return 1
  }
  "$dir/base/tests/run.sh" --list java >"$dir/base.list" 2>"$dir/base.err" &
  pid=$!
  "$root/tests/run.sh" --list java >"$dir/list" || rc=$?
  wait "$pid" || base_rc=$? # also before failing: it writes below $checks
  while IFS=$'\t' read -r _ _ label paths; do
    [[ $label != HARNESS ]] || continue
    for entry in $paths; do named[$entry]+="${#labels[@]} "; done
    labels+=("$label")
  done <"$dir/list"
  ((rc == 0 && ${#labels[@]})) || {
    echo "ERROR: this tree's tests/run.sh --list java failed (status $rc) or listed no check." >&2
    return 1
  }
  if ((base_rc == 0)) && list_changes "$dir/base.list" "$dir/list"; then
    own=''
    [[ -z ${differing[HARNESS]-} ]] || {
      unset 'differing[HARNESS]'
      basic=1 own="$targets and the run.sh checks (the harness differs), and "
      for label in "${labels[@]}"; do [[ $label != 'run.sh: '* ]] || selected[$label]=1; done
    }
    own+="${#differing[@]} new or changed check(s)"
  else
    whole=1 causes+=(tests/run.sh)
    echo "The merge base's tests/run.sh lists no java checks (status $base_rc). It said:"
    tail -n 3 "$dir/base.err"
  fi

  while IFS=$'\t' read -r ere glob; do
    eres+=("$ere") globs+=("$glob")
  done < <(java_map)
  echo "Changed since $merge, and what each path selects:"
  for path in "${changed[@]}"; do
    hit=() ere=''
    if [[ $path == tests/run.sh ]]; then
      what=$own
    else
      for i in "${!eres[@]}"; do
        read -r -a row <<<"${globs[i]}"
        for glob in "${row[@]}"; do
          # shellcheck disable=SC2053 # a glob
          [[ $path != $glob ]] || { ere=${eres[i]}; break 2; }
        done
      done
      if [[ -z $ere ]]; then
        whole=1 causes+=("$path")
        what='the whole java part (no row of java_map)'
      else
        rest=${ere#+}
        if [[ -n $rest && $rest != - ]]; then
          for j in "${!labels[@]}"; do
            # a '+' row's count leaves out the fixtures' own targets, which it selects anyway
            ! matches "${labels[j]}" "$rest" || [[ $ere == +* && ${labels[j]} =~ $basic_run ]] || hit[$j]=1
          done
        fi
        if [[ $ere != +* ]]; then
          entry=$path
          while :; do
            for j in ${named[$entry]-}; do hit[$j]=1; done
            [[ $entry == */* ]] || break
            entry=${entry%/*}
          done
        fi
        for j in "${!hit[@]}"; do selected[${labels[j]}]=1; done
        what="${#hit[@]} check(s)"
        ((${#hit[@]})) || what='no check'
        [[ $ere != +* ]] || {
          basic=1 what=$targets
          ((${#hit[@]} == 0)) || what+=" and ${#hit[@]} more check(s)"
        }
      fi
    fi
    printf '  %q: %s\n' "$path" "$what"
  done
  [[ -n ${seen[tests/run.sh]-} || $own == 'the whole java part' || $own == '0 new or changed check(s)' ]] ||
    echo "The lists of checks differ from the merge base's, which selects $own."

  if [[ -n $whole ]]; then
    printf 'The whole java part runs, for:'
    printf ' %q' "${causes[@]}"
    echo
    return 0
  fi
  [[ -z $basic ]] ||
    echo "Those targets only show that a widely used file still works; --only REGEX java runs the checks that judge it."
  for label in "${labels[@]}"; do
    [[ -z ${differing[$label]-} && (-z $basic || ! $label =~ $basic_run) ]] || selected[$label]=1
  done
  if ((${#selected[@]})); then
    echo "Selected ${#selected[@]} of ${#labels[@]} java checks, which run with those they build on."
  else
    echo "No java check is selected."
  fi
}

usage() {
  echo "usage: tests/run.sh [shell] [java] [python] [floor], each part at most once, tests/run.sh --only REGEX java," \
    "tests/run.sh --shard I/N java, tests/run.sh --changed BASE java, or tests/run.sh --list java" >&2
  exit 2
}
matches() { [[ $1 =~ $2 ]]; } # 2 when $2 is no valid ERE
if [[ ${1-} == --list ]]; then
  [[ $# == 2 && $2 == java ]] || usage
  java_list
  exit
fi
if [[ ${1-} == --changed ]]; then
  [[ $# == 3 && -n $2 && $3 == java ]] || usage
  changed_java "$2" || exit
  if [[ -z $whole ]]; then # the whole part runs without a selection
    ((${#selected[@]})) || exit 0
    only="--changed $2"
  fi
  shift 2
fi
if [[ ${1-} == --only ]]; then
  [[ $# == 3 && -n $2 && $3 == java ]] || usage
  only="--only '$2'" rc=0
  matches '' "$2" 2>/dev/null || rc=$?
  ((rc < 2)) || { echo "ERROR: --only '$2' is not a valid regular expression." >&2; usage; }
  select_matching "$2" || exit 1
  shift 2
fi
if [[ ${1-} == --shard ]]; then
  [[ $# == 3 && $2 =~ ^([1-9][0-9]*)/([1-9][0-9]*)$ && $3 == java ]] || usage
  ((BASH_REMATCH[1] <= BASH_REMATCH[2])) || usage
  only="--shard $2"
  select_shard "${BASH_REMATCH[@]:1}" || exit 1
  shift 2
fi
[[ $# -gt 0 ]] || set -- shell java python floor
seen=' '
for part in "$@"; do
  [[ $part =~ ^(shell|floor|java|python)$ && $seen != *" $part "* ]] || usage
  seen+="$part "
done
# A fixed order, whatever the command line's: floor must follow python, whose first make install
# must find no uv in the shared cache to show that it bootstraps one.
for part in shell java python floor; do
  [[ $seen == *" $part "* ]] || continue
  before=$called
  "${part}_part"
  # A list that lacks a check would leave --only, --shard and --changed selecting from too few, and that check in no
  # shard, so that CI would never run it (java_list).
  [[ $part != java ]] || { count=$(java_list | sed 1d | wc -l) && ((called - before == count)); } || {
    echo "ERROR: the java part reached $((called - before)) check(s), not the ones --list java names." >&2
    fails=$((fails + 1))
  }
done
only_ran || exit 1
[[ $fails == 0 ]] || {
  echo "$fails check(s) failed"
  exit 1
}
