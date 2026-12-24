# Upgrading from v0.6.x

After the bump, copy the wrapper the old one has just fetched and verified,
and commit it with the bump: `cp .devkit/devkitw devkitw`. `make lint` fails
until the copy is committed (`lint-devkitw`), so a bump that edits only
`devkit.toml`, as Renovate's does, needs that one commit on its pull
request. The new wrapper refuses a tag devkit's release key did not sign or
that names another version. It needs ssh-keygen (OpenSSH 8.1 or later), which
macOS and most Linux installs carry; a CI image without it installs it
(`openssh-client` on Debian and Ubuntu) before the first make target. On a
cache miss ssh-keygen also needs the running UID to have a passwd entry: a
container run with an arbitrary `-u` UID fails with "ssh-keygen failed
verifying tag", naming ssh-keygen's own message.

Maven now verifies the plugins and annotation processors devkit's parent pins
against `.devkit/java/checksums/checksums.sha256` on every build the targets run
([Plugin checksums](../contract.md#plugin-checksums)). No action is needed. A
build that fails with a checksum error naming the summaryFile for a plugin or
dependency means the bytes Maven got, from a repository, a mirror or the local
repository, are not the ones devkit recorded: delete that artifact's directory
from the local repository and retry, and treat a repeat as a tampered mirror or
proxy. Artifacts the file does not list are not checked: a project's own
artifact, unless it shares a recorded coordinate; a gate plugin a project
switches to another version through a `-D<tool>.version` in `MAVEN_ARGS` or
`.mvn/maven.config` (the file records the pinned versions); a version
resolved through repository metadata (a range, `LATEST`, `RELEASE`). A
project that sets its own aether `trustedChecksums` (`record` included) or
`summaryFile` keys has them overridden for devkit's Maven calls (see the
first bullet of the contract's
[Plugin checksums](../contract.md#plugin-checksums)). The hashes are trust
on first use: they detect a later substitution, not an artifact already
malicious on Central. `MVN_CMD` now names devkit's checked wrapper; the
pinned launcher is in `MVN_LAUNCHER`, which matters to a project script
that sources `get_maven.sh` and inspects `MVN_CMD`.

Every Java target now runs the Maven 3.10.0 that devkit pins, never `mvn` on
`PATH` or `./mvnw`:

- The first target on a machine downloads it from Maven Central into
  devkit's tools cache, checks its sha256 and needs curl, tar, and `sha256sum`
  or `shasum`; later runs need no network for it. A network that reaches
  Central only through a mirror sets `DEVKIT_MAVEN_MIRROR` to the mirror's
  base URL: `https://`, a host and an optional path, with no `@`, `?`, `#` or
  whitespace anywhere, which every Java target refuses without printing it,
  since devkit prints the URL on a download and a path token would show.
  Authenticated mirrors and air-gapped seeding are unsupported (#134). The
  download uses curl, so a proxy comes from `https_proxy` or `HTTPS_PROXY`,
  not from Maven's `settings.xml`.
- A CI image drops a Maven install that served only devkit's targets, but only
  once the bump has landed: v0.6.x needs a Maven on `PATH`, so a rollback
  before then fails without it. A cache hit is not re-verified, so the tools
  directory is not restored from a shared CI cache; each fresh job downloads
  the roughly 9 MB once.
- Under make, the pinned Maven reads its own `conf/`, so a previously
  installed Maven's global `settings.xml` (mirrors, proxies, `<servers>`
  credentials) and its `lib/ext` no longer apply. Move them to
  `~/.m2/settings.xml`, or pass `-gs <file>` in `.mvn/maven.config`.
- An IDE or bare `mvn` lifecycle build now needs Maven 3.9.9 or later
  (`requireMavenVersion`): Maven 3.9.8 built Quarkus projects that passed the
  build and failed at runtime. `devkit.maven.range` can move that floor; a
  project that lowers it takes that risk back on itself.
- A project that does not pin maven-clean-plugin, maven-install-plugin or
  maven-jar-plugin itself now gets the versions the pinned Maven binds: 3.5.0,
  3.2.0 and 3.5.1.
- `./mvnw` stays optional, for an IDE or a bare build, and no target runs it.
  The refusal of a maven-wrapper jar (exit 15) is gone.
- `JAVA_VERSION` must be a plain JDK major number (`25`), and a trailing
  `# comment` on its line is fine; `make check` and `make install` exit 11
  otherwise, the other targets 1. A script of the project's own that calls
  `MVN_CMD` outside make exports it.
- The JDK check now runs in `make check` and in every lifecycle target
  (`install`, `lint`, `test`, `coverage`), through maven-enforcer-plugin, on
  the JDK Maven runs on: point `JAVA_HOME` at it, in CI too. `java` on `PATH`
  is no longer checked, and `make check` exits 11 when the enforcer fails.
  The check no longer obeys `enforcer.skip`, `enforcer.fail`,
  `enforcer.skipRules` or `enforcer.rules`, for a project that set them for
  its own executions.
- A pom that already declares maven-enforcer-plugin keeps its own
  executions; the parent's `environment` execution merges in by id. The
  parent also pins the plugin: a project removes any `enforcer-plugin.version`
  property of its own, which the parent check rejects, and any literal
  `<version>` on its declaration, so the parent's recorded 3.6.3 applies.

A remote that mirrors devkit must re-sync its `v*` tags with force (`git fetch
--force --tags` or equivalent), since v0.1.0 through v0.6.0 were re-signed as
new tag objects at the same commits; the new wrapper refuses a mirror still
serving the old unsigned objects.

In a Maven project ([Parent POM](../contract.md#parent-pom)), the shared PMD
ruleset no longer accepts the old helper list as assertions, REST Assured's
`statusCode` included: a test whose only check is `.then().statusCode(...)`
now fails UnitTestShouldIncludeAssert too. Such a project sets
`pmd.extraAssertMethodNames`, as a comma-separated list of method names, in
the `<properties>` of each pom that inherits devkit's parent: the root pom,
and any module that inherits it directly. It can copy the old value from
`java/config/pmd-ruleset.xml` at the v0.6.0 tag. Without it, every target that
runs PMD fails; the console says only "PMD … has found N violations", and the
rule and file are in `target/pmd.xml`. The parent now runs PMD on a filtered
copy of the ruleset, made at `initialize`, so a script of the project's own or
a CI step that runs `pmd:check` without a lifecycle phase runs `mvn initialize
pmd:check`; `pmd:cpd-check` reads no ruleset and needs no `initialize`. The
parent also pins maven-resources-plugin: a project removes any
`resources-plugin.version` property of its own, which the parent check
rejects, and its own resource processing (default-resources and
default-testResources) moves from Maven's default 3.3.1 to 3.5.0.

The license check now allows only the licenses the parent lists in
`includedLicenses` ([Parent POM](../contract.md#parent-pom)): a dependency
under any other name fails the build, among them FSL-1.1-ALv2, vendor license
agreements and GPL with the Universal FOSS Exception, which only a FOSS project
appends. After the bump `make test` shows only "There are some forbidden
licenses used"; `mvn verify` without `-q` shows each license and its
dependencies. Add another spelling of an allowed license to `<includedLicenses
combine.children="append">` in `add-third-party`, one `<includedLicense>` per
name. Declare a dependency whose pom misstates its license in the module's
`src/license/override-THIRD-PARTY.properties`, under a name the parent lists or
the project appended.

The parent no longer sets `excludedLicenses`, so every name it does not list
fails, and a project's own `excludedLicenses` now applies at any level: one at
plugin level or as the `license.excludedLicenses` property, which the parent's
used to replace, takes effect again. While a project keeps one, plugin 2.7.1 can
fail with a `ConcurrentModificationException` on dependencies declaring an
allowed and an excluded name. Such a project, including one that set its own in
`add-third-party` as earlier upgrade notes suggested, deletes it and appends to
`includedLicenses` any name it let through, such as "Commercial" for an accepted
vendor dependency.

A project that set its own `includedLicenses` at plugin level or as the
`license.includedLicenses` property has it silently replaced by the parent's: it
moves the list into `add-third-party`, with `combine.children="append"` to
extend the parent's list. Without the attribute its list replaces the parent's,
so it also keeps "Unknown license" and every name its dependencies need. A
project that turned `failOnBlacklist` off has no allowlist check either: it
turns the option back on and exempts the dependency it was turned off for,
through `excludedGroups`, an override-file declaration, or by appending its
license.

The parent now formats Java with Eclipse 4.41 rather than 4.40, and runs
spotbugs-maven-plugin 4.10.5.0 rather than 4.10.4.1. Where the newer
formatter lays code out differently, `make lint`, `make test` and `make
install` fail on code that passed before: run `make format` and commit its
result with the bump. A new SpotBugs finding is fixed, or excluded in the
module's `spotbugs-exclude.xml`.

The duplication gate now runs jscpd 5.4.1 rather than 5.1.2, which reports
some clones differently: in a uv project `make lint` can name a file pair it
did not find before, or an accepted pair it no longer finds. The first is
fixed or accepted with a `[[python.duplication.accepted]]` entry; the
second's entry is deleted.

In a uv project, `make lint` now fails on an anchored `.match()`, or a
`.search()` anchored at both ends, since `$` also matches before a trailing
newline ([uv projects](../contract.md#uv-projects)). Fix it with
`re.fullmatch` on an unanchored pattern or with `\A…\Z`; a line parser over
input that cannot carry a newline is accepted with a
`[[python.anchored-match.accepted]]` entry (`file`, `function`, `reason`).
A tracked `.py` that is not meant to parse (a fixture, a template) or
vendored code is excluded file by file with a
`[[python.anchored-match.excluded]]` entry (`file`, `reason`).
The gate checks the call shapes the contract lists and skips the rest, so a
project that keeps its own stricter check compares coverage before retiring
it. It parses with the system `python3`, not the project's interpreter, and
fails on a file it cannot parse: a project using syntax newer than its CI's
`python3` (`type X = …`, `def f[T]()` or `f"{d["k"]}"`, 3.12 and later, on
a 3.11 image) puts a newer `python3` on `PATH` there.

In a Maven project, `make check` now fails on a `FRONTEND_DIR` that is
neither one of `MODULES` nor `.` in a monolith, which only an empty `ONLY`
could select: set it to the frontend module's directory as `MODULES`
spells it, to `.` when a monolith's root is the frontend, or empty.

`make tag` now tags only the tip of origin's default branch, from a clean
tree, and only a tag shaped `X.Y.Z`, optionally prefixed `v` and followed by
`rcN` or `-rcN`. `REVISION` is checked the same way, so a
`REVISION=1.0.0-SNAPSHOT` left in the environment is refused rather than
tagged. Tags are ordered by git's version sort of the whole name, so a
`v`-prefixed tag ranks above any bare one: where both exist, type the next
tag instead of accepting the suggestion. A project that tags
release branches or uses another scheme tags by hand: `git tag -a -s <tag>`,
then `git push origin <tag>`.

Run `make hooks` to refresh the git hooks, so `pre-push` also warns on
`MAVEN_BASEDIR` and `MAVEN_DEBUG_OPTS` whenever they are set, and on a `-D`
option in `OPENJ9_JAVA_OPTIONS` or `IBM_JAVA_OPTIONS`, which the launcher of
devkit's Maven or its JVM reads; `make check` warns until then. `make gate`
no longer records under any of them; unsetting them restores the record.
Both also count more JVM options in any of the six JVM options variables:
`@argfile`, `-XX:VMOptionsFile=`, `-Xoptionsfile=` and `-XX:Flags=` (they
read options from a file), and options that end java before Maven runs or
run another main class (`-version`, `-fullversion`, `--help`, `--dry-run`,
`--list-modules`, `-Xshare:dump`, `-XX:AOTMode=create`,
`-XX:+PrintFlagsInitial`, `-jar`, `--module` and the like; the contract
lists them), options that load code (`-javaagent:`, `-agentpath:`,
`-agentlib:`, `-Xrun`) and help words such as `-Xlog:help`, with every quote
removed first. `pre-push` also warns,
and `make gate` no longer records, while git ignores `.mvn/maven.config`,
`.mvn/extensions.xml` or `.mvn/jvm.config`, which Maven reads whether git
tracks them or not; committing the file or removing it restores the record.
Both likewise count a `~/.m2/extensions.xml` that is a regular file, whatever
it holds and whether or not `MAVEN_SKIP_RC` is set: Maven loads its core
extensions, which can skip tests; removing the file restores the record. They
also count a `~/.m2/settings.xml` `<activeProfile>` naming a profile that file
does not define, since Maven then activates a profile of that id from the
project's POM, which can skip tests; removing it restores the record.
Both count a project POM that depends on ambient state: a POM the build
reads that git does not track, or a profile whose activation depends on an
environment variable (`env.X`, `!env.X`) that is set, or on an `<exists>`
or `<missing>` file that exists untracked or whose path uses a set variable
(the contract lists the forms). Unsetting the variable, removing the file or
committing it restores the record. A form the scan does not resolve always
counts until the POM changes: a module or an activation property name or
value that uses a property, or a path that uses one other than `${env.X}`,
`${basedir}`, `${project.basedir}`, `${project.rootDirectory}` and
`${user.home}`; a path with a `\`, a `..` part or a trailing `/`; an
environment variable name that is not a shell identifier; a processing
instruction; and a `-f` in `.mvn/maven.config`.
