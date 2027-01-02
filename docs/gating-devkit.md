# Gating devkit itself

devkit is its own consumer: `make lint-repo`, `make hooks` and `make gate`
work here as in a project. `make test`, the push gate's second stage, runs
the shell, python and floor parts of `tests/run.sh` and needs what they need.
It leaves the java part, which takes longer than the others together, to CI,
which runs it on every pull request and every push to `main`, and whose
checks `main` requires. A release's tree is the exception:
while the version in `java/parent/pom.xml` is not the one `devkit.toml` pins,
from the release commit until the pin follows, `make test` runs the java part
too. `make test-all` always runs all four, and `tests/run.sh --only REGEX
java` the java checks whose label matches `REGEX`, with those they build on;
`tests/run.sh --changed BASE java` picks them from what the working tree
changed since its merge base with `BASE`. CI splits the java part into shards,
one job each: `tests/run.sh --shard I/N java` runs every `N`-th check of
`--list java` from the `I`-th on, plus the fixtures' own targets and whatever
these build on.

By default (`GATES=tree`, which `make check` and `make check-devkit` are the
exceptions to) the targets run the working tree's own scripts, so each change
is gated by itself. With `GATES=release` they run the release `devkit.toml`
pins, fetched by `devkitw` as a consumer's is, so a change that accidentally
breaks a gate script does not pass on that gate alone; `devkitw`, the
`Makefile` and the targets it defines itself, the `hooks.sh` its
`check-hooks` runs, `devkit.toml` and the workflow stay the change's own. CI
runs `make lint-repo` both ways. `make gate` records HEAD whichever way it
ran, and `pre-push` then skips either.

Here `make lint-repo` also runs `make lint-python`, which no consumer has:
ruff's checks and its format check (`ruff.toml`) and pyright's type checks
(`pyrightconfig.json`) over devkit's own Python. The first run fetches the
pinned ruff from GitHub and pyright from the npm registry. The Python embedded
in shell scripts is not covered, nor are the fixtures, which are consumer
projects with a style of their own. `.git-blame-ignore-revs` lists the commit
that first formatted the tree; `make hooks` has `git blame` skip it.

`make check` applies to `GATES=release` only, since it requires `.devkit`
to resolve to the pin, so run on its own (or with `check-devkit`) it
defaults to that mode; run it once per clone, which also quiets the hooks'
notice that `.devkit` points at nothing. Its hook check runs the working
tree's `scripts/hooks.sh`, which `make hooks` installs from, so it warns only
when the installed hooks differ from what this tree installs. It also runs
`make check-versions`, which reports newer releases of the pins of every
parent POM in `java/`, and of the two Maven plugins `check_frontend_deps.py`
runs, with the working tree's `version_check.py`, whichever `GATES` is set
(advisory, needs the network).
`GATES=release` `lint-repo` fails when `./devkitw` differs from the pinned
release's copy without a higher `# devkitw revision` line, so a change to
`devkitw` raises the line once per release. Never copy the old wrapper over
devkit's own.

`make audit` runs `npm audit` over the lockfiles of the closures in `markdown/`
and `jscpd/`, so consumers need not audit them themselves, and in
`tests/pnpm-yaml/` and `tests/pyright/`, which only devkit itself runs: any
advisory fails it. It runs the working tree's scripts whichever `GATES` is set,
needs the network and fails closed without it; it asks `registry.npmjs.org`
whatever npm's own configuration says. Neither `lint-repo`, `test` nor `gate`
runs it. CI runs it on every pull request and every push to `main`, as a
required check, so a new advisory fails every pull request until it is dealt
with; the `audit` workflow also runs it weekly. Every directory at the top or
one below it that holds a `package-lock.json` must be in its list, which
`tests/closure_audit_test.sh` checks. An advisory the closure's gate never
reaches goes in the closure's `audit-ignore`, one per line: the GHSA id, the
package npm reports it against, then why. An entry without a package or a reason
fails, and so does one that matches no advisory, so a bump that fixes it forces
its removal. Otherwise the fix is a bump of the closure, except for the
`@zkochan/js-yaml` of `tests/pnpm-yaml/`, whose version follows Vaadin's pnpm:
an advisory against it goes in `audit-ignore` until that moves. One against
`js-yaml` itself is not reported for that fork, as npm matches advisories by
package name.

When a plugin's version, `eclipse-formatter.version`,
`quarkus.platform.version`, `vaadin.version`, a library version pinned ahead
of those two, or parent configuration that changes what a plugin resolves,
changes in `java/parent/pom.xml`, `java/quarkus/pom.xml` or
`java/vaadin/pom.xml`, run `make maven-checksums` and
commit `java/checksums/checksums.sha256` with the change; so does a bump of the
Maven `scripts/lib/pinned_maven.sh` pins or of a plugin
`scripts/java/check_frontend_deps.py` pins, and a change to a `java-*` fixture's
dependencies. It records under that Maven, so it needs JDK 25, curl, tar,
`sha256sum` or `shasum`, a direct route to Maven Central and a machine on a
platform devkit supports (Linux or macOS, x86-64 or arm64), but no Maven on
`PATH`.
`tests/run.sh shell` fails on a pinned jar, every imported BOM's `.pom` or a
build extension jar, the two Vaadin jars `check_frontend_deps` reads, or the
pinned Maven distribution's line, that the file lacks, and when it lists a
per-platform native (brotli4j's `native-<os>-<arch>`) for fewer platforms than
devkit supports (the recording resolves the others by name) or lists none, or a
PMD module at another version than `pmd.version`, but not on a
changed transitive closure, which only the re-record catches. The hashes are
trust on first use: whatever Central served over https when the target ran.
They detect a later substitution by a mirror, a proxy or the local
repository, not an artifact already malicious on Central; a re-record fails
when it would change the hash of a path already in the file (release paths
on Central are immutable), naming each path, and deleting that line and
re-running is the escape hatch.

`make maven-checksums` also refuses a run whose spotless-lib-extra embeds no
lockfile for the parent's `eclipse-formatter.version` (Spotless would then
provision the formatter from P2, outside the trusted checksums), or whose
lockfile names a coordinate the recording did not list. Pick a formatter
version the Spotless release has a lockfile for, or wait for a release that
embeds one. `tests/run.sh java` fails when the committed file lacks the
coordinates of the formatter version, so a bump of `eclipse-formatter.version`
without a re-record cannot land.

A dependency pin bump in devkit takes only a release published at least 24
hours before the bump's commit (the cutoff), so a compromised release is
likelier to be caught and withdrawn before it ships: a plugin or tool version in
`java/parent/pom.xml`, `quarkus.platform.version` and the library versions in
`java/quarkus/pom.xml`, `vaadin.version`, `vaadin.node.version` and
`jackson3.version` in `java/vaadin/pom.xml`, maven-help-plugin and
maven-dependency-plugin in `scripts/java/check_frontend_deps.py`, the Maven
`scripts/lib/pinned_maven.sh` pins, gitleaks in `scripts/secrets.sh`,
osv-scanner in `scripts/lib/get_osv_scanner.sh`, ruff in
`scripts/lint_python.sh`, a closure in `markdown/`, `jscpd/`, `tests/pnpm-yaml/`
or `tests/pyright/`, an action's commit, the jobs' image or the java jobs' JDK
in `.gitea/workflows/`, and a fixture's `junit.version`, `assertj.version` or
`uv.lock` in `tests/fixtures/`.
A release staged and voted on before it reaches Maven Central, as Apache's are,
is published when it reaches Central, not when its files were uploaded for the
vote or when the vote passed: Central's `maven-metadata.xml` `lastUpdated` gives
that time while it is the last version deployed, and an upper bound once a later
deploy has moved it.
`quarkus.platform.version` stays on a Quarkus LTS line, so a consumer's Quarkus
moves only between LTS releases: a bump takes that line's newest release, and
moving to the next LTS line is a change of its own. A closure's lockfile is
deleted and regenerated with
`npm install --package-lock-only --registry=https://registry.npmjs.org/
--before=<cutoff>`, since over an existing lockfile `--before` filters
nothing. A fixture's `uv.lock` is regenerated with `uv lock --upgrade
--exclude-newer <cutoff>`, then a plain `uv lock`, which keeps the versions
and drops the cutoff the first one records (`uv sync --locked` fails while it
is there), both with a uv at devkit's minimum or later. Either way the
transitive versions are as old. uv itself stays at devkit's minimum: the
fixtures' dev groups pin it exactly, so a relock keeps it, and raising the
minimum (`UV_FLOOR` in `scripts/python/uv_project.py`) raises both pins and
the `uv_build` ranges (the workspace fixture's and `tests/run.sh`'s
packaged-root case) with it, which `tests/uv_project_test.sh` checks. The
fixtures also lock certifi at or above `CERTIFI_FLOOR`, which that test checks.
`version_check.py` reports a newer release whatever its age; a younger one
waits, and a Quarkus release off the LTS line stays out.

A bump of the java jobs' JDK first checks the new build's signature, as the
comment above its download in `.gitea/workflows/ci.yml` describes.

A plugin bump regenerates `tests/gate_properties.txt`, the user properties the
descriptors of the pinned plugins declare for the gate goals, with `python3 -I
tests/gate_properties_current.py --write java/checksums/checksums.sha256
~/.m2/repository tests/gate_properties.txt`. It reads the new jars from `~/.m2`,
where the java part of `tests/run.sh` puts them before it checks the file and
fails when the file is stale. No check notices a new property that a plugin's
code reads by itself, as Spotless does `ratchetFrom`. Each row carries its
parameter's name, so a renamed parameter makes the file stale too. Each added or
re-defaulted name, and each renamed parameter, is classified: a pin in
`java/parent/pom.xml`, a forced `-D` in `scripts/lib/forced_args.sh` (a name
without a default takes both, or an exception in `pins_forced` of
`tests/run.sh`) or another class [Parent POM](contract.md#parent-pom) gives, and
its row gets a line with that class in `tests/gate_properties_classified.txt`
(the shell part fails without it).

A bump of `pmd.version`, or a change to the rules in
`java/config/pmd-ruleset.xml`, can leave `tests/pmd_rules.txt`, the rules that
ruleset leaves on, stale; the java part of `tests/run.sh` then fails and names
the rules that left and joined. It fails first on a rule the ruleset excludes or
configures that PMD renamed or dropped: correct that name in the ruleset. A rule
that left gets its replacement, or its loss is accepted on purpose; a new one
that Checkstyle already enforces is excluded. Then regenerate the list with
`python3 -I tests/pmd_rules.py --write java/config/pmd-ruleset.xml
java/checksums/checksums.sha256 ~/.m2/repository java/parent/pom.xml
tests/pmd_rules.txt`; its diff is what the upgrade note lists. A rule that keeps
its name but reports less is out of this check's reach.

A bump of `nullaway.version` compares the types NullAway honours by qualified
name under the old and the new version, which nothing else does: its default
initializer, excluded-field, excluded-class and external-init annotations, its
known initializer superclasses and its handlers. An added one joins the list of
the rule in `java/config/checkstyle.xml` that fits it
(`MatchXpath.NullAwayPackage`, `MatchXpath.TestAnnotationInMain` or, for a type
the JDK ships, `MatchXpath.AnnotationProcessorInMain`). So does a name added to
the parent's `nullaway.excluded.field.annotations`.

A bump of `quarkus.platform.version` also regenerates
`java/config/findsecbugs-crlf-jboss-logging.txt`, as the comment in
`java/parent/pom.xml` beside the sinks property describes, whenever the log
types gained methods; the java part of `tests/run.sh` fails when the file is
not what the jboss-logging and quarkus-core jars
`java/checksums/checksums.sha256` lists generate. A bump of
`vaadin.version` also moves `vaadin.node.version` to the new release's
`FrontendTools.DEFAULT_NODE_VERSION`; the java part of `tests/run.sh` fails
when the two disagree.

The java part fails too when `FrontendTools.DEFAULT_PNPM_VERSION` is not the
`devkit.vaadinPnpm` that `tests/pnpm-yaml/package.json` records. That closure
pins the YAML parser pnpm bundles, `@zkochan/js-yaml`, which
`tests/pnpm_readers_test.sh` compares with the readers of
`check_frontend_deps.py`. When the recorded pnpm is another one, read the new
pnpm's `dist/pnpm.mjs`, in its npm package:

1. Its paths `@zkochan/js-yaml/<version>/` name the parser version it bundles.
   When that moved, pin it in `tests/pnpm-yaml/package.json` and regenerate the
   lockfile.
2. Compare the functions `tests/pnpm_readers_truth.js` names, and the settings
   and fields in `REFUSED` of `tests/pnpm_readers.py`, with the new source: both
   are written by hand, and no test notices when pnpm moves away from them.
3. Set `devkit.vaadinPnpm`.

After a change to a reader, run `tests/pnpm_readers.py` by hand with other seeds
and a larger count as well; its header says how.

The Quarkus and Vaadin parents pin a few libraries ahead of their platform,
because the version it brings has published advisories. A bump of
`quarkus.platform.version` or `vaadin.version` deletes each of these pins whose
version the new platform has reached, since it would hold the platform back;
the java part of `tests/run.sh` fails while one is left. Each pin stays on the
release line its comment in the pom names. `version_check.py` compares it with
the library's newest release, whatever its line, so look up the newest release
of that line on Maven Central.

A bump of the `jscpd/` closure can change the tokens jscpd counts for a
clone, and so push a consumer's accepted pair past its `max-tokens` without
a code change: the release that ships it says so in its upgrade steps, so
consumers re-measure their ceilings with the bump.
