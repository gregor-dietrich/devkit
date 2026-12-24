# Upgrading from v0.15.x

In a Maven project, the parent now also pins most of the filters and selectors
that `make lint`, `make test` and `make coverage` empty with a `-D`
([contract](../contract.md#parent-pom) lists them). With the bump:

- A `-D`, a `.mvn/maven.config` line or a project property of a pinned name
  (`spotbugs.onlyAnalyze`, `checkstyle.excludes`, `surefire.excludes`) no longer
  reaches `make install`, a bare `mvn` or an IDE either. One of
  `license.includedTypes` or `maven.test.dependency.excludes`, which the targets
  did not empty, no longer reaches the targets either. One the project's gates
  need goes into the plugin's `<configuration>`, where it applies under the
  targets too (Spotless: see below). `-Dtest`, `-Dit.test`, `-Dgroups`,
  `-DexcludedGroups`, `-Dmaven.surefire.debug`, `-Dmaven.failsafe.debug`, the
  JUnit engine lists (`-Dsurefire.includeJUnit5Engines` and the like) and
  `spotless:apply` with `-DspotlessFiles` still work with a bare `mvn`.
- Review the nested lists your poms set for surefire, failsafe and SpotBugs. In
  a module that inherits a devkit parent, the targets ignored them and now apply
  them: a test that an `<exclude>` names no longer runs under `make test`, and
  no gate reports it. The JUnit engine lists stay ignored there. This finds the
  others, among other plugins' lists of the same names:

  ```sh
  git grep -nE '<(excludes|includes|additionalClasspathElements|includeFilterFiles|excludeFilterFiles|excludeBugsFiles)[ >]' -- '*pom.xml'
  ```

- A `<filePatterns>` in Spotless' plugin `<configuration>` no longer narrows the
  format check that `make test`, `make coverage` and `make install` run: repeat
  it in the execution `spotless-check`.
- A bare `mvn test` or `mvn verify` now also drops `JAVA_TOOL_OPTIONS`,
  `JDK_JAVA_OPTIONS`, `_JAVA_OPTIONS`, `OPENJ9_JAVA_OPTIONS` and
  `IBM_JAVA_OPTIONS` from the forked test JVM. A setting the tests need goes
  into the pom's `<argLine>` property.
- Every Java target refuses a surefire or failsafe
  `<excludedEnvironmentVariables>` written as nested elements, which Maven now
  ignores under a bare `mvn` too: write it as one comma-separated string that
  also names these five.
- Four find-sec-bugs options no longer come from the environment:
  `findsecbugs.taint.customconfigfile`, `findsecbugs.jstlsafe.customregexfile`,
  `findsecbugs.taint.taintedmainargument` and
  `findsecbugs.taint.workaroundvisitinvokedynamic`. Set one in SpotBugs'
  `<systemPropertyVariables>`; every Java target refuses one in `<jvmArgs>`.

Every Maven target now fails, in `parent_check`, on a pom that takes the
platform or the published pom out of the parents' hands. With the bump:

- In a project where a pom inherits the Quarkus parent or the Vaadin parent, no
  pom may import `quarkus-bom` or give `quarkus-maven-plugin` a `<version>`:
  remove both. Declare that plugin with the groupId `io.quarkus.platform` only.
  Another BOM of `io.quarkus.platform` takes `${quarkus.platform.version}` as
  its version. Where a pom refers to `quarkus.platform.group-id` or
  `quarkus.platform.artifact-id`, write `io.quarkus.platform` or `quarkus-bom`,
  then remove these two properties.
- In a project where a pom inherits the Vaadin parent, no pom may import a
  `com.vaadin` BOM or give `vaadin-maven-plugin` a `<version>` either.
- In such a project, a pom removes its whole declaration of that plugin, not
  just the `<version>`, unless it inherits the parent that sets the version (for
  `quarkus-maven-plugin` the Quarkus parent, which the Vaadin parent inherits)
  or a parent of its own that does: Maven would take the newest release. A
  module that needs the plugin or the BOM inherits devkit's parent for it.
- In a pom that inherits one of devkit's parents, remove the `<version>`,
  `<configuration>` and `<executions>` of flatten-maven-plugin.

The Vaadin parent now pins Vaadin 25.4.1 rather than 25.4.0 and Node v26.15.1
rather than v26.15.0. With the parent's `vaadin.require.home.node` the frontend
build downloads that Node into `~/.vaadin` on its first run, so a CI cache or
image that carries the old one is refreshed. A project that inherits the Vaadin
parent and commits its frontend files does this with the bump:

- Regenerate them, or `check_frontend_deps` fails on the `@vaadin/*` versions.
  The contract's [Vaadin parent](../contract.md#vaadin-parent) section has the
  command.
- With `vaadin.react.enable` at `true`, the new files no longer hold
  `@vaadin/react-components-pro`, nor the commercially licensed web components
  and Highcharts it brings, unless a commercial Vaadin component is on the
  classpath. Drop from `[frontend.min-pins]` each package they no longer
  declare: the check fails on it.

`make test` now runs every check of `make lint` but the repository gates, after
the tests: in a Maven project the unused-method, tool-named annotations,
NullAway's packages and frontend pin checks, in a uv project ruff, vulture, the
anchored-match gate and the copy-paste gate. `make gate` and `pre-push`, which
run `make lint-repo test`, so fail on findings of `make lint` they let through
before. With the bump:

- Once the other steps of this file are done, run `make lint` and fix or
  accept what it lists, before `make test` finds it at the end of a run.
- A CI job that runs `make test` in a uv project needs node (22.22.2 or later)
  with npm and, on first use, the npm registry; in a Maven project it needs a
  `JAVA_VERSION` of 24 or later.
- A CI that runs `make lint-repo` and `make test`, without `ONLY`, no longer
  needs `make lint`, and `make lint test` runs these checks twice: use `make
  lint-repo test`. With a Vaadin frontend it also runs `make install`, whose pin
  check reads the files before a test can rewrite them.

In a Maven project, a method that a `[[java.unused-methods.accepted]]` entry
accepts now counts as called, so what only it calls needs no entry of its own,
and `make lint` and `make test` fail on an entry whose method another accepted
method reaches, until it is removed. With the bump, run `make lint` and remove
the entries it names as unneeded, all at once. The message for an unused method
now reads `no production code reaches`, for whoever matches on it.

In a Maven project, `make clean` now removes `logs`, `node_modules` and
`src/main/frontend/generated` only when git ignores the directory, not just the
files in it, and tracks nothing in it. It names each one it leaves. Add those
that hold only build output to `.gitignore`, with the patterns of step 3 in
[Adopting devkit](../../README.md#adopting-devkit); one that holds a tracked
file, such as a `logs/.gitkeep`, stays until that file goes. Outside a git work
tree it leaves all of them.

When the project uses pnpm, the frontend pin check now fails on a
`packageManager` and on a `devEngines.packageManager` in the frontend's
`package.json`: remove it, since it can make pnpm run another version than the
one Vaadin runs. A CI step that took pnpm's version from it then names the
version itself.

`lint-pins` is stricter about `[pins] first-party` in `devkit.toml`. With the
bump, `make lint` and `make lint-repo` fail until both steps are done:

- Replace an entry that is only a registry host (`ghcr.io`, `localhost`,
  `docker.io/ghcr.io`) by the namespaces the project publishes under there
  (`ghcr.io/team`).
- Write `pull_policy: build` in each compose service that has `build:` and a
  first-party `image:`. Without it, compose may take the image from the
  registry instead of building it. Where the image is meant to be pulled, by a
  server's `docker compose pull` or `docker stack deploy`, move `build:` to
  another compose file instead: with `pull_policy: build` the first fetches
  nothing and the second rejects the file.

`make coverage` (Java) now fails in three cases it could pass before. The
contract's [Scripts](../contract.md#scripts) section has the details.

- A test JVM hits the timeout a module sets in surefire's or failsafe's own
  `<forkedProcessTimeoutInSeconds>`. The killed tests leave no report. Raise the
  timeout or fix the test that hangs.
- Tests fail, but no report shows it: a second execution wrote over the report,
  or it was not written to a real `target/<name>-reports`, as when `target` is a
  symbolic link. Fix the tests, which Maven's output names. For `make coverage`
  to name them, give each execution its own `<reportsDirectory>` there. A run
  with as many flaky tests as a module's own `<failOnFlakeCount>` refuses fails
  too, as it does under `make test`.
- A test prints one of surefire's lines itself, as one that runs a failing Maven
  build may. Set
  `<redirectTestOutputToFile>true</redirectTestOutputToFile>` in the module's
  own surefire or failsafe configuration.

In a module that inherits a devkit parent, surefire and failsafe now run every
execution its pom gives them, with the exception the
[contract](../contract.md#parent-pom) names. They could skip the second of
two, and `make test` and `make coverage` did not say so: one that repeats the
first, or one that runs the tests the first leaves out, split by group or by
JUnit engine. With the bump:

- Tests that never ran may now fail: fix them.
- Remove an execution that only repeats another, such as a failsafe one of your
  own beside the parent's `default`, or a surefire one beside Maven's
  `default-test`: its tests now run twice. The log of a bare `mvn verify` names
  each execution by its id, such as `(default-test)`.
- Two executions split by JUnit engine lists in nested elements also run every
  test twice under the targets, which ignore those lists. Lists written as one
  comma-separated string apply there.

`make lint-md` now also fails on a line that only its last word takes past
column 80, which devkit's default profile let through: MD013 runs in
markdownlint's stern mode. With the bump:

- Run `make lint-md` and wrap the lines it lists; `make format-md` cannot. Put a
  word too long for any line, such as a path in backticks, on a line of its own,
  where it passes; in a list item, below the marker's line. Break a link with a
  long address inside its text.
- A project with its own `.markdownlint.jsonc` or a `[markdown.profiles]`
  profile is affected where that file extends devkit's and does not set `MD013`
  itself: an `MD013` entry of its own replaces devkit's whole entry, so it keeps
  working as written.

`make lint-secrets`, and with it `make lint` and the git hooks, now fails while
a file has an unresolved conflict: a secret typed into the resolution went
unseen. A `git commit -a` that concludes the conflict is refused too: `git add`
the files first. It also ignores settings given with `git -c`, which an alias
hands down: put a `safe.directory` it needs into the global or system git
configuration.

Every target that asks git about the project, except those the
[contract](../contract.md#repository-gates) names, now ignores an inherited
`GIT_DIR`, `GIT_WORK_TREE` and `GIT_INDEX_FILE`, which in a git hook of another
repository could lead it there. A checkout git finds only through these
variables no longer counts as one. Give it a `.git` file that holds
`gitdir: <path of its git directory>`, and set `core.bare` to `false` there if
that directory is a bare repository. Without the file these targets fail, or,
below a repository that ignores the checkout, `lint-pins` and `lint-md` pass
without reading a file.

A Maven project's `make audit` ignores an inherited `GIT_INDEX_FILE`, and no
longer reads `.env.build` where git finds a repository but says the project is
in no work tree, as under another repository's `GIT_WORK_TREE`. If it fails
there, unset `GIT_DIR` and `GIT_WORK_TREE`, or set `NVD_API_KEY` in the
environment.

A Maven build that passed with a `PMD processing error` or `Failure executing
PMD` warning now fails. Fix the cause, or, for a source PMD cannot process, set
`<skipPmdError>true</skipPmdError>` in that module's own maven-pmd-plugin
`<configuration>` ([contract](../contract.md#parent-pom)).

Checkstyle no longer keeps a cache in `target/`. A file that had passed under a
module's `<suppressionsLocation>` kept passing on that `target/` after the
setting was removed; `make lint`, `make test` and `make coverage` now report it,
as a CI job on a fresh checkout did.

`make lint` and `make test` now fail on every main class NullAway does not
check: one outside the packages `nullaway.annotated.packages` names (by default
the groupId) that is not `@NullMarked`, generated classes and classes of an
added source root included. So far one source inside them per module was enough.
The contract's [NullAway's packages](../contract.md#nullaways-packages)
section has the rule. With the bump:

- Run `make lint`. Add each package it lists to the property
  `nullaway.annotated.packages`; a value replaces the inherited one, by default
  `${project.groupId}`, so keep its entries. Or move the classes to a package
  named there, or mark them `@NullMarked`. Then run `make clean` once and fix
  what NullAway reports in code it had not checked.
- To leave a package out while you adopt NullAway, name it there too and exclude
  it with `-XepOpt:NullAway:UnannotatedSubPackages=<package>` in
  `<error-prone.extra.args>`, several separated by commas. That also stops the
  check of every package below it, so do not exclude a package that has checked
  ones below it: `make lint` fails where the property names one of those and the
  option does not. For an application class in the root package, the contract's
  section has another option. Naming only a subpackage no longer passes.
