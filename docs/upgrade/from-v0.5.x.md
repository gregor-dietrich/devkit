# Upgrading from v0.5.x

After the bump, copy the wrapper the old one has just fetched and verified,
and commit it with the bump: `cp .devkit/devkitw devkitw`. The new wrapper
refuses a pinned commit that is not on devkit's `main`, and only a copied
wrapper does. `make lint` now fails until the copy is committed
(`lint-devkitw`), for this and every later release that changes `devkitw`,
so a bump that edits only `devkit.toml`, as Renovate's does, needs that one
commit on its pull request. `./devkitw self-check` is gone; `make check` no
longer warns about the wrapper. The new wrapper never asks an askpass
program (`GIT_ASKPASS`, `core.askPass`, `SSH_ASKPASS`), so a project whose
devkit fetch authenticated through one moves the credential into git
configuration, such as `http.<url>.extraHeader`, or into `~/.netrc`.

A module pom that inherits devkit's parent directly now gets the root pom's
checks: its `<relativePath>` must be the path from its directory to
`.devkit/java/parent/pom.xml` (`../.devkit/java/parent/pom.xml` for
`app-api/pom.xml`), its parent `<version>` the pin's, and it needs a
`<groupId>` of its own. A module that inherits the project's root pom is
unaffected.

devkit's caches (`~/.cache/devkit`, or `$XDG_CACHE_HOME/devkit`) are now
read-only directories as well as files, so a plain `rm -rf` of one fails:
a job or script that clears them runs `chmod -R u+w` on them first. An
entry cached before the bump keeps writable directories until removed.

A Maven project whose `./mvnw` launches a maven-wrapper jar
(any `distributionType` but `only-script`) regenerates it script-only when
it upgrades to v0.6.x, since every target that runs Maven fails on it there:
that launcher ignores `MAVEN_ARGS`, so a profile such as
`MAVEN_ARGS=-Pproduction` was silently dropped wherever `./mvnw` ran instead
of `mvn`. From v0.7.0 no target runs `./mvnw` (see
[Upgrading from v0.6.x](from-v0.6.x.md)), so a project upgrading straight to
v0.7.0 or later may keep the jar; the step still helps where its own scripts
run `./mvnw` with `MAVEN_ARGS`. Run

```sh
./mvnw -N org.apache.maven.plugins:maven-wrapper-plugin:3.3.4:wrapper -Dtype=only-script
```

which keeps the wrapper's Maven version and removes `maven-wrapper.jar`
and `MavenWrapperDownloader.java`, then restore a `distributionSha256Sum`
line in `.mvn/wrapper/maven-wrapper.properties` if the old one had it, and
commit the result.

Recipes, and every `$(shell ...)` expanded after the includes, now run
under `/bin/bash` instead of `/bin/sh` (dash on Debian and Ubuntu), so the
project's own targets need `/bin/bash` too, as devkit's always did. A POSIX
recipe behaves the same unless it relies on dash's `echo` escapes (use
`printf`) or the environment sets `BASH_ENV`, which bash sources before
each recipe line and `$(shell ...)`. A `Makefile` that sets `SHELL` before
the includes moves the line directly after them, before any `$(shell ...)`,
to keep its own shell; `make SHELL=/bin/sh <target>` runs one target under
the old shell.

Run `make hooks` to refresh the git hooks, so `pre-push` ignores an `ONLY`
left in the shell, `pre-commit` and `pre-push` keep an outer make's flags (a
commit or push from inside a make recipe, or an exported `MAKEFILES` or
`GNUMAKEFLAGS`) from reaching their gates, and `pre-push` warns on variables
that can deselect tests (`MAVEN_ARGS`, `PYTEST_ADDOPTS`, a `-D` option in a
JVM options variable; a negated `-XX:-D…` flag no longer counts, for
`make gate` either); `make check` warns until then. `pre-push` also warns
on, and `make gate` no longer records under, a mavenrc file Maven runs
(`/usr/local/etc/mavenrc`, `/etc/mavenrc`, `~/.mavenrc`) or a
`~/.m2/settings.xml` with profile properties. Setting `MAVEN_SKIP_RC=1`
(for the mavenrc files) or moving those properties out of the settings file
restores the record.

A Maven project's installed and deployed poms are now flattened: no
`<parent>`, `${revision}` resolved, only the elements
[Parent POM](../contract.md#parent-pom) lists, so a downstream project,
and `ONLY` on a module that depends on a sibling, resolve them. A project
that configures flatten-maven-plugin itself first removes that
configuration, and any `flatten-plugin.version` property, which the parent
check now rejects: the configuration merges into devkit's, and Maven's
CI-friendly-versions setup then fails every build that reaches `verify`.
Then run `make install` once: poms installed before it still name devkit's
parent, and a downstream project needs the artifacts published again,
under a new version where the repository refuses to redeploy a release.

The license check no longer counts a module's own groupId as third party. A
project that set `excludedGroups` (in `add-third-party`, at plugin level or as
the `license.excludedGroups` property) sets it in `add-third-party` as
`^\Q${project.groupId}\E(?=:)|<its own groups>`, each written as
`^\Q<groupId>\E(?=:)` to match exactly that groupId: anywhere else devkit's
value replaces it. The license check also runs on every build now: a
dependency without license metadata, or under a blacklisted license, used to
fail only the first build after a clean and pass the next, and now fails every
one. Declare a missing license in the module's
`src/license/override-THIRD-PARTY.properties`
(`groupId--artifactId--version=License name`), not the
`THIRD-PARTY.properties` the error message names; exempt a blacklisted one
through `excludedGroups` as above, or override `failOnBlacklist` or
`excludedLicenses` in `add-third-party` ([Parent
POM](../contract.md#parent-pom)). Building again no longer helps.
A dependency under "Business Source License" or "Server Side Public License"
now fails the license check too: the parent's list wrapped inside those two
names, so they never matched.
