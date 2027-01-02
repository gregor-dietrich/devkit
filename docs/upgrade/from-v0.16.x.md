# Upgrading from v0.16.x

- `devkitw` changed (revision 7). Copy it with the bump
  (`cp .devkit/devkitw devkitw`) and commit it; `make lint` fails until then. It
  refuses a `url` or `mirror` in `devkit.toml` with a character outside
  printable ASCII: percent-encode it, or use an address without one.
- The git hooks changed. Run `make hooks` once per clone after the bump;
  `make check` warns that they are stale until then.
- The upgrade steps moved out of `.devkit/README.md` into one file per release
  line, `.devkit/docs/upgrade/from-vX.Y.x.md`, which the README links under
  "Upgrading". Correct a reference to one of the old sections in the project's
  own docs.
- `make lint-repo`, and with it `make lint`, `make gate` and the hooks, now
  fails when the project's `Makefile` replaces the recipe of a devkit target,
  which make allowed with only a warning. Give the project's target another
  name, and where devkit's should run it too, add it as a prerequisite (`test:
  my-tests`; `.devkit/docs/contract.md`, "Make").
- `lint-code`, `lint-recipes` and `gate-makefiles` are now devkit's: rename a
  target of the project's with one of these names.
- `make lint` now goes on to the other repository gates and the language gates
  after a repository gate failed, and fails at the end. A CI step that ran
  `make -o lint-repo lint` to skip the repository gates still works; `make
  lint-code` is its replacement.
- A prerequisite the project adds to `lint` no longer runs before the language
  gates, nor stops them. One they need, such as generated sources, moves to
  `lint-code` (`lint-code: my-sources`).
- `make gate` records nothing, and `pre-push` warns, while `.mvn`,
  `.mvn/maven.config`, `.mvn/extensions.xml` or `.mvn/jvm.config` is a symlink.
  Commit a regular file, or directory, in its place.
- The same holds while `.mvn/maven.config` names a settings file (`-s`, `-gs`)
  that defines profile properties or activates a profile it does not define,
  unless it is a regular file committed in the project. Keep such a file to
  mirrors, proxies and servers, or commit it. Name it without a property other
  than `${user.home}` and `${session.rootDirectory}`.
- The same holds while make reads a makefile that is not a regular file
  committed in the project, such as an ignored `local.mk` or `.env` the
  `Makefile` includes, or that has a space in its name (rename it). Commit it,
  or include it only for the targets that need it (`.devkit/docs/contract.md`,
  "Git hooks", shows how), the only way for a generated one. A condition that
  filters out the gate's goals, or a list of the goals the project allows, has
  to name `gate-makefiles` too; replace one that compares the whole list with
  one that uses `filter`. A `Makefile` that hands its goals to another make no
  longer gets a record: include devkit's files in it directly.
- `make lint-secrets` no longer follows `git replace`. A project that hid a
  committed token behind a replace ref now fails, as a push still sends the
  original commit. Rotate the token, then record the finding's `Fingerprint` in
  `.gitleaksignore`.
- `make lint-repo`'s `lint-pins` now also reads a `.yml`/`.yaml` file with
  `compose` set off by `.`, `-` or `_` in its name, such as
  `deploy.compose.yml`, as a compose file. Pin its images, or list the
  namespace of those the project publishes itself in `[pins] first-party`, and
  meet the other compose rules (`.devkit/docs/contract.md`, "Repository
  gates"), among them for `include:` and `extends:` (the file each names needs
  a compose file's name too), `dockerfile:` and `pull_policy: build`.
  Renovate's default patterns read only names that start with `compose` or
  `docker-compose`: for it to bump the digests of a compose file named
  otherwise, rename that file or extend the patterns. Rename a YAML file so
  named that is no compose file, if it fails; a pattern in `[pins] extra` that
  declares it then has to match the new name.
- `make branch`, `rebase`, `tag` and `untag` now ignore an inherited `GIT_DIR`,
  `GIT_WORK_TREE` and `GIT_INDEX_FILE`. A checkout git finds only through them
  needs the `.git` file that [the notes for v0.15.x](from-v0.15.x.md) describe.
- The targets' Maven calls no longer read a mavenrc file (`/etc/mavenrc`,
  `/usr/local/etc/mavenrc`, `~/.mavenrc`), and a target that then fails does not
  name the file. Before the bump, on each machine and in CI, set what one sets
  (`JAVA_HOME`, `-Xmx` in `MAVEN_OPTS`) in the environment, and a proxy in
  `<proxies>` in `~/.m2/settings.xml`. Then remove the file, or set
  `MAVEN_SKIP_RC=1`. `make gate` records nothing while a plain `mvn` would read
  a mavenrc, or while `MAVEN_ARGS` is set or `MAVEN_OPTS` holds a `-D`.
- `MAVEN_ARGS` and `.mvn/maven.config` may no longer set `java.home` or
  `maven.ext.class.path`: every target that runs Maven fails and names the
  property. Remove a `-Djava.home` and set `JAVA_HOME`; declare an extension in
  `.mvn/extensions.xml`, by the coordinates it has in a repository.
- `make clean` now leaves a directory in place, and names it, when a git
  checkout is nested in it or when it cannot search the directory: a `dist` or
  `*.egg-info` in a uv project, `logs`, `node_modules` or the generated frontend
  in a Maven one. Move the checkout out or, once nothing in it is unpushed,
  delete the directory by hand.
- In a uv project, `make clean` now removes a `dist` or `*.egg-info` directory
  only when git ignores the directory, not just the files in it, and it holds
  neither a file git tracks nor a checkout. It names each one it leaves. Add
  those that hold only build output to `.gitignore`: `*.egg-info/`, and each
  `dist` by its path (`/dist/`, or `/<member>/dist/` for a workspace member that
  builds in place), since a bare `dist/` would also have `make clean` delete a
  `dist` of your own elsewhere. Outside a git work tree it leaves all of them.
- In a Maven project, `make kill` no longer runs `docker compose down` when the
  compose project also has containers started from another directory, as another
  checkout with the same directory name has. It names the directory, and fails
  when the compose project has this checkout's containers too. A project whose
  `COMPOSE_FILE` starts with a file in another directory is skipped too: run
  `docker compose down --remove-orphans` by hand instead.
- In a Maven project, run `make clean` once after the bump: the parent now
  ignores `maven.compiler.proc` from a `-D`, `.mvn/maven.config` or a project
  property, and classes compiled with a value stay until then. A module that
  needs one sets `<proc>` in its own maven-compiler-plugin `<configuration>`.
- In a Maven project, `make lint`, `make test`, `make coverage` and `make
  format` now ignore Spotless' `ratchetFrom`, from a `-D`, `.mvn/maven.config`
  or the pom's own `<ratchetFrom>`, and read every file, where they read only
  those that differ from a git ref. A project that set it runs `make format`
  once over the whole tree and commits the result. To list that commit in
  `.git-blame-ignore-revs`, merge its pull request with a merge commit: a squash
  or rebase merge replaces the hash. A bare `mvn` and `make install` still read
  the setting, so while it is there `mvn spotless:apply` skips files `make lint`
  reports. With a `licenseHeader` step, `make format` no longer updates the year
  in a changed file, as Spotless does under a `ratchetFrom`.
- In a Maven project, the parent now ignores `jacoco.skip` from a `-D`,
  `.mvn/maven.config` or a project property: the tests run under JaCoCo's agent,
  and `make test` and `make coverage` fail on a missed minimum, or on a module
  with classes and no tests, without naming the property. It can go unless a
  plugin configuration of your own reads it. Where the minimum is meant to be
  off, set `jacoco.check.skip` to `true` in its place; a module meant to have no
  tests sets it in its own `<properties>`. A module whose tests must not run
  under the agent also sets `<skip>true</skip>` in its jacoco-maven-plugin
  `<configuration>`; a monolith that does so fails `make coverage`, as no module
  writes a report.
- PMD's PublicMemberInNonPublicType no longer reports a `QuarkusTestProfile` or
  a `QuarkusTestResourceLifecycleManager` nested in a package-private test
  class. A `@SuppressWarnings` for it can go.
- In a project with a `FRONTEND_DIR`, `make test` now fails when it changed,
  added or deleted `package.json`, `pnpm-workspace.yaml` or a lockfile there.
  Regenerate and commit them ([contract](../contract.md#vaadin-parent) has the
  steps, among them deleting `node_modules`).
- The tests of a module on devkit's Vaadin parent now build their dev bundle,
  where they need one, on the Node of `vaadin.node.version` in the user's home,
  no longer on one of `PATH`. A job that runs such tests without that Node
  downloads it. A module that wants the Node of `PATH`, for its build too, sets
  `vaadin.require.home.node` to `false`.
- In a project with a `FRONTEND_DIR`, `make audit` now fails on an npm package
  whose license devkit's list does not hold, commercial ones included. Run it
  with the bump. Replace each package it names, add its SPDX license to
  `allowed` under `[frontend.licenses]` in `devkit.toml`, or accept it with a
  `[[frontend.licenses.accepted]]` entry (`.devkit/docs/contract.md`,
  "Scripts").
- The job that runs `make audit` in such a project needs access to
  `api.deps.dev` (port 443), which gets the names and versions of the frontend's
  packages, private ones included.
- The license allowlist gains `0BSD`. A project that appended an
  `<includedLicense>` for it can drop that entry.
- In a Maven project, `make lint` and `make test` can report new Checkstyle
  findings, in test sources too. `MatchXpath.DefaultTimeZoneReference` reports a
  method reference that reads the system's time zone: `now` of `LocalTime`,
  `OffsetDateTime`, `OffsetTime`, `ZonedDateTime`, `Year`, `YearMonth`,
  `MonthDay` or a `java.time.chrono` date, and `Clock::systemDefaultZone`. Use a
  lambda that passes the zone or the clock. `RegexpMultiline.LogConcatenation`
  now reads the `logf` and `log` overloads that take the caller's class name
  first, and it and `RegexpMultiline.LogPlaceholder` a level written as a call
  (`LOG.logf(getLevel(), …)`): pass a printf-style `%s` template and the values
  as arguments. A suppression entry with `checks="MatchXpath"` and no `id`
  covers the new rule too, so key such an entry on the `id` it means.
- In a Maven project, `make lint` and `make test` now fail on an import of
  `io.quarkus.logging.Log` or `io.quarkus.logging.*`, in test sources too
  (`IllegalImport.QuarkusLog`). Quarkus rewrites calls on `Log` only in the
  classes it transforms: in any other class they throw
  `UnsupportedOperationException` at run time, yet log with JUnit on the class
  path, so a test does not find it. Log through a field,
  `private static final Logger LOG = Logger.getLogger(X.class);`, with
  `org.jboss.logging.Logger`. A project that keeps `Log` suppresses the id in
  its `checkstyle-suppressions.xml`
  (`<suppress id="IllegalImport.QuarkusLog" files="…"/>`); the other log rules
  still read its calls. An existing entry with `checks="IllegalImport"` and no
  `id` already covers the new rule, so the files it names are not reported: key
  such an entry on the `id` it means. An entry for
  `IllegalImport.QuarkusLogStatic` hides the same failure: remove it too, unless
  the project keeps `Log`.
