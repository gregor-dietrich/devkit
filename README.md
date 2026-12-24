# devkit

devkit is the build and quality-gate tooling that Maven and uv (Python)
projects would otherwise copy between each other: shared Make targets
(`make/`), the scripts behind them (`scripts/`), the shared Maven gate
configurations (`java/config/`) and a parent POM that applies them
(`java/parent/`), with a parent derived from it for Quarkus projects
(`java/quarkus/`) and one derived from that for Vaadin UI modules
(`java/vaadin/`).
A project consumes one pinned release of it through a small committed
wrapper, `devkitw`, on the pattern of the Maven wrapper: the wrapper fetches
the pinned commit once per machine into a cache and links it into the
project as `.devkit`. devkit was extracted from a Maven monolith and a Maven
multi-module project that had kept the same tooling byte-identical by hand.

## Why it looks like this

**Three repositories, one job each.** devkit holds build and gate tooling,
and is pinned per project. Agent tooling (a Claude Code plugin) and personal
configuration (a private repository) are per machine and live elsewhere.
Only devkit decides whether a build passes, so only devkit is pinned.

**Why a wrapper.** A consumer commits `devkitw` and a text pin,
`devkit.toml`. Nothing is installed globally, a bump is usually a
text diff of `version` and `commit` in `devkit.toml`, plus the root pom's
`<parent><version>` in a Maven project (a release whose contract changes
lists its upgrade steps under [Releasing](#releasing)), and a cached
checkout works offline. The cache is
read-only: a change to shared tooling is made and released in devkit, never
edited inside a project. The wrapper fails closed: it never falls back to
another version and refuses a fetched commit that differs from the pin, is
not on devkit's `main`, or is named by a tag devkit's release key did not
sign.

**Why a parent POM.** The Maven gate configuration lives in one place,
`java/parent/pom.xml`, which a consumer's root pom inherits through the
link. It activates the gate plugins, not just manages them, so a consumer
cannot drop a gate without noticing. It also carries the gate tools'
versions, because the shared configs depend on them: the formatter
version decides the formatting, the PMD and Checkstyle versions decide
which rules exist. Error Prone with NullAway is always on, not an opt-in
profile, so the fixtures test what consumers run. Its version is literal,
the release tag without the `v`, so a consumer's `-Drevision` never
touches it. Once consumers adopt it, some things are hard to change: its
coordinates, its path, the tag-to-version mapping, and the property names
and execution ids consumers override, since a renamed one silently
ignores the override.
Its two derivatives, `java/quarkus/pom.xml` and `java/vaadin/pom.xml`,
also carry the framework versions, Quarkus' platform and Vaadin's with its
Node: in one place, a version moves with a devkit release under the same
24-hour rule as the tools, and what devkit loads from them (the Quarkus
build extension and BOM, Vaadin's BOM, `vaadin-quarkus-extension` with its
deployment modules, and `vaadin-maven-plugin`) is checked against the plugin
checksums at exactly the version every consumer that inherits it runs. The
cost is accepted: a framework patch reaches a consumer
only through a devkit release and a bump, ahead of one only through the
unchecked command-line hatch (for a Vaadin module with a frontend, `make lint`,
`make test` and `make install` fail on it)
([Quarkus parent](docs/contract.md#quarkus-parent),
[Vaadin parent](docs/contract.md#vaadin-parent)).

**Rejected options:**

- _Keep the Makefile and scripts in each project._ The two source projects
  drifted under a written by-hand sync policy; the same Quarkus/JaCoCo
  change had to land twice in one day.
- _git submodule._ Needs `git submodule update` after every checkout and
  rebase, recursive clones, and a dedicated submodule manager in dependency
  bots instead of a text edit. (The per-bump commit in the consumer is common
  to every pinned option and did not decide.)
- _A project template (Copier)._ It allows local edits, which is the drift
  path, and turns scripts into templates tested only through rendered
  samples.
- _An installed CLI._ `uv tool` is Python tooling and an odd prerequisite for
  a Java build; a custom CLI is a product with a publish step per change.
- _A Claude Code plugin for everything._ Plugins update themselves per
  machine, but gates must be pinned per project for reproducible CI. A
  plugin carries agent tooling only.

## Adopting devkit

The interface is [docs/contract.md](docs/contract.md); every file here is
written against it. In short, a project:

1. copies `devkitw` from the release tag into its root, verbatim and
   executable, and never edits it;
2. adds `devkit.toml` with the pin (`url`, optional `mirror`, `version`,
   `commit`); when it has a frontend, its npm minimums in
   `[frontend.min-pins]`, which a project with a frontend requires (an
   empty table when it has no minimums); a Maven project, the unused methods it
   accepts, in `[[java.unused-methods.accepted]]` entries; a uv project, what
   its copy-paste gate scans in `[python.duplication] paths`, the duplicated
   file pairs it accepts, each with its `max-tokens` ceiling, the anchored regex
   matches it accepts in
   `[[python.anchored-match.accepted]]` entries and the files that gate skips
   in `[[python.anchored-match.excluded]]` entries; and, optionally, the image
   namespaces it publishes itself in `[pins] first-party` and further YAML
   files `lint-pins` reads as workflows in `[pins] extra`;
3. adds `/.devkit` to `.gitignore` (a uv project also `/.venv`; a Maven
   project also the directories `make clean` is to remove: `/logs/` (in a
   multi-module project `/<module>/logs/`), `node_modules/` and
   `**/src/main/frontend/generated/`, and, when it keeps its NVD key in
   `.env.build`, `/.env.build`);
4. shapes its `Makefile` as the contract shows: profile variables,
   `DEVKIT := $(shell ./devkitw path)` and its empty-result guard,
   `include .devkit/make/common.mk` and one language file,
   `.devkit/make/java-maven.mk` or `.devkit/make/python-uv.mk`, then its
   own targets; a rule line ending in `## description` is listed by
   `make help`;
5. for Maven, inherits devkit's parent POM (or a parent derived from it) in its
   root pom, as
   [the contract](docs/contract.md#parent-pom) shows, with a `<groupId>` of
   its own, and keeps only its own values there: overrides of the parent's
   properties, exclusions and its own plugins. The parent configures every
   gate, with the project's `checkstyle-project.xml` as checkstyle execution
   `project`.

Then run `make hooks` once per clone: it installs the
[git hooks](docs/contract.md#git-hooks) that run `make lint-repo` before a
commit and `make lint-repo test` before a push, and configures
`blame.ignoreRevsFile` when the project root holds `.git-blame-ignore-revs`.
`make gate` runs that push gate and records a clean, passing HEAD, so the
next push skips it.

`make check` then fails when `.devkit` does not resolve to the pinned
checkout, warns when a git hook is missing or stale, notes an unconfigured
`.git-blame-ignore-revs`, and runs the language checks (`make lint`, not
`make check`, fails on a committed `devkitw` older than the pin's); every
target that runs Maven fails while the root pom does not inherit the parent as
the contract requires. `make lint` runs the
[repository gates](docs/contract.md#repository-gates) first, over the
whole repository, then the language gates. Requirements: git (2.36 or later),
GNU make, ssh-keygen (OpenSSH 8.1 or later), bash as `/bin/bash`, and python3
(3.11 or later); fetching a devkit release on a cache miss also needs the
running UID to have a passwd entry, which ssh-keygen requires (a container run
with an arbitrary `-u` UID needs one added); `make lint` and `make test` in
a Maven project need a `JAVA_VERSION` of 24 or later; a uv project pins
CPython 3.11 or later in `.python-version` and uv 0.13.10 or later in
`uv.lock` (and, for `make audit`, certifi 2026.10.18 or later), needs
`sha256sum` or `shasum`, and, for the first
`make install` of each uv `uv.lock` pins, python3's venv and pip and the
index pip is configured for (PyPI by default). `make lint` also needs node
(22.22.2 or later) with npm, for markdownlint and a uv project's copy-paste
gate (jscpd), `make test` needs them for that gate, and `make format` for
`format-md`, which fixes the Markdown.
`make lint` also needs curl, tar and `sha256sum` or `shasum`, which fetch
and verify the pinned gitleaks once. So does the first target of a Maven
project on a machine, which fetches and verifies the pinned Maven the same
way (`DEVKIT_MAVEN_MIRROR`: [Parent POM](docs/contract.md#parent-pom));
every Java target runs that Maven, never `mvn` on `PATH`. `make audit` also
needs pnpm in a Maven project that commits a `pnpm-lock.yaml`, as one on the
Vaadin parent does by default, and, in every Maven project, curl and access to
`github.com` (once, for the pinned osv-scanner) and
`osv-vulnerabilities.storage.googleapis.com` (on every run). Windows is not
targeted.

On a fresh clone, run any `make` target once: a bare `mvn`, an optional
`./mvnw` or an IDE's Maven import fails until the wrapper has created
`.devkit`.
"Non-resolvable parent POM … devkit-parent" (a Quarkus consumer's message
names `devkit-quarkus-parent`) means `.devkit` is missing or points at
another pin: run `make check`.

## Gating devkit itself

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
osv-scanner in `scripts/java/osv.sh`, ruff in `scripts/lint_python.sh`, a
closure in `markdown/`, `jscpd/`, `tests/pnpm-yaml/` or `tests/pyright/`, an
action's commit, the jobs' image or the java jobs' JDK in `.gitea/workflows/`,
and a fixture's `junit.version`, `assertj.version` or `uv.lock` in
`tests/fixtures/`.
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

A plugin bump regenerates `tests/gate_properties.txt`, the user properties of
the gate goals in the pinned plugin jars, with `python3 -I
tests/gate_properties_current.py --write java/checksums/checksums.sha256
~/.m2/repository tests/gate_properties.txt`. It reads the new jars from `~/.m2`,
where the java part of `tests/run.sh` puts them before it checks the file and
fails when the file is stale. Each row carries its parameter's name, so a
renamed parameter makes the file stale too. Each added or re-defaulted name,
and each renamed parameter, is classified: a pin in `java/parent/pom.xml`,
a forced `-D` in `scripts/lib/forced_args.sh` (a name without a default takes
both, or an exception in `pins_forced` of `tests/run.sh`) or another class
[Parent POM](docs/contract.md#parent-pom) gives, and its row gets a line with
that class in `tests/gate_properties_classified.txt` (the shell part fails
without it).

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
the library's newest release, or, for Netty, with none, so look up the newest
release of that line on Maven Central.

A bump of the `jscpd/` closure can change the tokens jscpd counts for a
clone, and so push a consumer's accepted pair past its `max-tokens` without
a code change: the release that ships it says so in its upgrade steps, so
consumers re-measure their ceilings with the bump.

## Releasing

A release is an annotated tag on `main`, signed with devkit's SSH release
key, whose allowed-signers line `devkitw` carries. `devkitw` refuses a tag
that key did not sign, one named other than the pinned version, and one whose
commit is not on `main`. The last check relies on every commit on `main` having
been reviewed, on devkit's remote and on the mirror a consumer may pin: `main`
protected, and pull requests squash-merged, but for one that carries a commit
`.git-blame-ignore-revs` lists and a [patch release from an older
tag](#a-patch-release-from-an-older-tag). The release commit sets the
version in `java/parent/pom.xml`, the `<parent><version>` of
`java/quarkus/pom.xml` and of `java/vaadin/pom.xml`, the `<parent>` versions of
the fixtures in `tests/fixtures/` (the `ui` module of `java-quarkus` included),
and in `docs/contract.md` the header, the TOML example's `version`, the version
of the three `<parent>` snippets and the tag-to-version example
below it; the tag is `v` + that version, and `tests/run.sh` tags the tree
under test under the same name.
A release whose `devkitw` changed since the previous release has raised its
`# devkitw revision` line.
Before tagging, check on the merged `main` that the release's upgrade steps are
under the heading that names the release before it (`Upgrading from v0.13.x` for
v0.14.0): a pull request merged while the release was being prepared can have
filed its steps under the new release's own name, where a consumer bumping to it
does not look, and a tagged README cannot be corrected.
Before tagging, review the pins of every parent POM and of
`check_frontend_deps.py` against the repositories `DEVKIT_MAVEN_MIRROR` lists,
devkit's default list when it is unset, empty or blank, with
`make check-versions` (advisory, needs the network; `make check` runs it too).

Run `make audit` as well; unlike that check, it must pass: a release ships
its closures to every consumer that bumps to it, so a failing advisory is
fixed or justified in the closure's `audit-ignore`, in a pull request of its
own, first.

Where the git hooks are not installed, run `make gate` on the merged `main`
too, since the tag's push then runs no gate.

Then tag with this snippet rather than `make tag`. It needs git 2.36 or later
(older git reads `core.fsmonitor=false` as the path of a hook named `false`),
python3, ssh-keygen (OpenSSH 8.1 or later), and the release key's private key
file (`SHA256:YJ2Fd7DJs457P73/i3q0Q5uHKM9z6X2wcz/pbj14+/8`) at
`~/.ssh/id_devkit`, or at the path `DEVKIT_RELEASE_KEY` names; no ssh-agent is
involved. Tag from a clone only you can write: the snippet runs that clone's git
configuration and hooks as you, its `gpg.ssh.program` included, which is handed
the key file's path. It switches to `main`, fast-forwards it to the remote's,
refuses when the two still differ, and signs with that file only when its public
key is the one on the allowed-signers line of `HEAD`'s `devkitw`. It takes no
version: it tags the one `HEAD`'s `java/parent/pom.xml` declares, so it runs
only once the release commit is on `main`, and refuses when this clone already
holds that tag. It also refuses a working tree that is not clean (untracked
files included) or where `git status` fails or prints anything on stderr (it
then repeats git's lines, with each control character but the line end, and each
byte 0x80-0x9F with the UTF-8 character it is part of, dropped; of a submodule
whose working tree git cannot read, or whose object store lacks a blob,
`git status` says nothing, both accepted limits, and only `git fsck` in the
submodule finds the latter). Its `git status` runs without an fsmonitor hook,
untracked cache, optional index lock and replace refs, as `make gate`'s clean
check does. It leaves out that check's other screens: assume-unchanged and
skip-worktree entries, the clean-filter and `ident` screen and the
throwaway-index read, and the unset of git's local environment variables. The
tag binds the commit checked against `FETCH_HEAD`, which a hidden edit is not
in, and the status and the tag run in the same environment; the tests pin that a
hidden edit is still tagged.
When `DEVKIT_RELEASE_COMMIT` is set, the snippet checks out the commit it names,
detached, once `main` is up to date and before it reads anything from `HEAD`,
which is that commit from then on. It refuses an empty value, a commit that is
not on `main`, and one that does not itself change the version in
`java/parent/pom.xml`, as a release commit does. Set or not, it refuses to tag a
merge commit: right after a patch release `main`'s tip is one, and holds all of
`main` rather than what the release ships.
Right after `git tag` it refuses a tag whose object has no SSH signature block
(a signer that exited 0 without signing, or a git that keeps the tag when its
signer fails, as Alpine 3.18's git 2.40.4 does; the block is checked for, not
verified, which the `devkitw` check below does). Before the push it runs
`HEAD`'s `devkitw` as a project pinning the new tag would, with an empty cache,
from a temporary directory whose `devkit.toml` pins this clone (`file://`), the
tag and its commit. When either check fails, it deletes the local tag and pushes
nothing; when the push fails, it deletes the local tag too and says to check
origin before retrying; when it cannot delete the tag, it says to delete it
before any other push. It pushes that tag alone (`--no-follow-tags`). Where the
git hooks are installed, that push runs the `pre-push` gate unless `make gate`
passed on this `main`. Either way the gate includes the java part, since
`devkit.toml` does not pin the release yet ("Gating devkit itself").
Interrupted with Ctrl-C, the snippet may leave the local tag, which the next
run names (delete it before any other push: `push.followTags` would send it
along), and, during the `devkitw` check, its temporary directory under `$TMPDIR`
(`/tmp` when unset; `chmod -R u+w` it before removing it, since the cache in it
may be read-only). A tag only the remote holds is not seen before the push,
which the remote then rejects.
`tests/release_snippet_test.sh` runs the snippet as printed here, the first `sh`
block of this section, non-interactively:

```sh
git switch -q main && git pull -q --ff-only origin refs/heads/main &&
  { [ "$(git rev-parse HEAD)" = "$(git rev-parse FETCH_HEAD)" ] ||
    { echo "main differs from origin's main" >&2; false; }; } &&
  { [ -z "${DEVKIT_RELEASE_COMMIT+x}" ] ||
    { git --no-replace-objects merge-base --is-ancestor "$DEVKIT_RELEASE_COMMIT" HEAD && git switch -q --detach "$DEVKIT_RELEASE_COMMIT^0"; } ||
    { echo "DEVKIT_RELEASE_COMMIT ($DEVKIT_RELEASE_COMMIT) is not on origin's main, or cannot be checked out" >&2; false; }; } &&
  { ! git --no-replace-objects rev-parse --verify --quiet 'HEAD^2' >/dev/null ||
    { echo "HEAD is a merge commit: set DEVKIT_RELEASE_COMMIT to the release commit" >&2; false; }; } &&
  { [ -z "${DEVKIT_RELEASE_COMMIT+x}" ] ||
    git --no-replace-objects diff-tree -r --name-only -G'^  <version>' 'HEAD^' HEAD | grep -qxF java/parent/pom.xml ||
    { echo "DEVKIT_RELEASE_COMMIT ($DEVKIT_RELEASE_COMMIT) does not change the version in java/parent/pom.xml: it is not the release commit" >&2; false; }; } &&
  { st=$(git --no-replace-objects -c core.useReplaceRefs=false --no-optional-locks -c core.fsmonitor=false -c core.untrackedCache=false -c core.quotePath=true status --porcelain --untracked-files=all --ignore-submodules=none 2>&1) ||
    { printf '%s\n' "$st" | LC_ALL=C tr -d '\000-\011\013-\037\177' | LC_ALL=C sed "$(printf 's/[\300-\377]*[\200-\277]*[\200-\237][\200-\277]*//g')" >&2; echo "cannot read the working tree's status (git status failed)" >&2; false; }; } &&
  { [ -z "$st" ] || { printf '%s\n' "$st" | LC_ALL=C tr -d '\000-\011\013-\037\177' | LC_ALL=C sed "$(printf 's/[\300-\377]*[\200-\277]*[\200-\237][\200-\277]*//g')" >&2; echo "working tree is not clean, or git status cannot read all of it (above)" >&2; false; }; } &&
key=$(git --no-replace-objects -c core.useReplaceRefs=false show HEAD:devkitw | sed -n "s/^signers='devkit-release namespaces=\"git\" \(.*\)'$/\1/p") &&
  : "${key:?devkitw carries no one-line allowed-signers value}" &&
file=${DEVKIT_RELEASE_KEY:-$HOME/.ssh/id_devkit} &&
  { [ "$(ssh-keygen -y -f "$file" | cut -d' ' -f1,2)" = "$key" ] ||
    { echo "$file is not the release key devkitw trusts" >&2; false; }; } &&
tag=v$(git --no-replace-objects -c core.useReplaceRefs=false show HEAD:java/parent/pom.xml | python3 -I -c 'import sys, xml.etree.ElementTree as ET; v = ET.parse(sys.stdin.buffer).getroot().findtext("{http://maven.apache.org/POM/4.0.0}version"); print((v or "").strip() or sys.exit("java/parent/pom.xml declares no <version>"))') &&
  { ! git rev-parse --verify --quiet "refs/tags/$tag" >/dev/null ||
    { echo "tag $tag already exists in this clone: land the release commit first if java/parent/pom.xml (${tag#v}) still names the last release, or delete the tag (git tag -d $tag) if a failed run left it" >&2; false; }; } &&
  git -c gpg.format=ssh -c user.signingKey="$file" tag -a -s "$tag" -m "devkit $tag" &&
  { obj=$(git --no-replace-objects -c core.useReplaceRefs=false cat-file tag "refs/tags/$tag") &&
      printf '%s\n' "$obj" | grep -qxF -e '-----BEGIN SSH SIGNATURE-----' ||
    { git tag -d "$tag" >/dev/null &&
      echo "tag $tag carries no signature; deleted local $tag, nothing pushed" >&2 ||
      echo "tag $tag carries no signature, and deleting local $tag failed: run git tag -d $tag before any other push" >&2
    false; }; } &&
  { (d=$(mktemp -d) || exit; git --no-replace-objects -c core.useReplaceRefs=false show HEAD:devkitw >"$d/devkitw" &&
      printf '[devkit]\nurl = "file://%s"\nversion = "%s"\ncommit = "%s"\n' "$(git rev-parse --show-toplevel)" "$tag" "$(git rev-parse "refs/tags/$tag^{commit}")" >"$d/devkit.toml" &&
      (cd "$d" && XDG_CACHE_HOME="$d/cache" sh ./devkitw path >/dev/null); rc=$?; chmod -R u+w "$d"; rm -rf "$d"; exit "$rc") ||
    { git tag -d "$tag" >/dev/null &&
      echo "devkitw check of $tag failed (above); deleted local $tag, nothing pushed" >&2 ||
      echo "devkitw check of $tag failed (above), and deleting local $tag failed: run git tag -d $tag before any other push" >&2
    false; }; } &&
  { git push --no-follow-tags origin "refs/tags/$tag" ||
    { git tag -d "$tag" >/dev/null &&
      echo "tag push failed; deleted local $tag (check git ls-remote origin refs/tags/$tag before retrying)" >&2 ||
      echo "tag push failed, and deleting local $tag failed: run git tag -d $tag before any other push" >&2
    false; }; }
```

The release key signs devkit's release tags and nothing else: a signature
binds the commit, type, tag name and namespace, not the repository.

Then, in a pull request of its own, point `devkit.toml` at the new release,
so that CI's `GATES=release` run gates the next changes with it: `version`
the tag, `commit` the peeled commit the tag names (as for a consumer's bump,
below). The forge's weekly Renovate run opens that pull request
(`renovate.json`); the snippet makes the same change by hand when it should
not wait. It takes the highest release-shaped `vX.Y.Z` tag on the
remote (an `-rc`/`rc` name sorts before its final, so the final is taken
when both exist; a name such as `vfoo` is never taken), comparing ref names
whole (a ref such as `refs/tags/x/refs/tags/v9.0.0` is not a tag `v9.0.0`).
It stops when `git ls-remote` fails, and says so when no such tag exists or
when the highest one has no peeled commit (a lightweight tag);
`tests/release_snippet_test.sh` runs it too:

```sh
refs=$(git -c versionsort.suffix=-rc -c versionsort.suffix=rc ls-remote --tags --refs --sort=-v:refname origin 'refs/tags/v*') &&
  tag=$(printf '%s\n' "$refs" | awk -F '\t' '!n && $2 ~ /^refs\/tags\/v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)((-?rc)(0|[1-9][0-9]*))?$/ { n = 1; sub("^refs/tags/", "", $2); print $2 }') &&
  peeled=$(git ls-remote origin "refs/tags/${tag:?no release tag (vX.Y.Z) on origin}^{}") &&
  commit=$(printf '%s\n' "$peeled" | awk -v r="refs/tags/$tag^{}" '$2 == r { print $1 }') &&
  { [ -n "$commit" ] || { echo "tag $tag has no peeled commit (a lightweight tag?)" >&2; false; }; } &&
  sed -i.bak -e "/^\[devkit\]/,/^\[/s/^version = .*/version = \"$tag\"/" \
    -e "/^\[devkit\]/,/^\[/s/^commit = .*/commit = \"$commit\"/" devkit.toml &&
  rm devkit.toml.bak && make lint-repo GATES=release
```

Tags are never moved to another commit, and never reused. Were one moved,
the wrapper would refuse the fetched commit rather than build with it.
Every release tag is signed with the release key; v0.1.0 through v0.7.0 were
re-signed with it at their same commits.

On devkit's forge, and on any mirror a consumer pins, only the maintainer may
create, move or delete `v*` tags. A signature does not stop anyone deleting a
pinned tag, and then every project without a cached copy fails closed.

A new release key ships in `devkitw` as a second allowed-signers line (the
single-quoted `signers` value may span lines; the rotation release loosens the
one-line guards of `swap_signers`, in `tests/swap_signers.sh`, and has the
tagging snippet take the key that signs, and `tests/release_snippet_test.sh`
with it), in a release the old key signs. Every existing `v*` tag is re-signed
with the new key at its same commit, so a newer wrapper still fetches older
releases, and later releases are signed with the new key. A consumer bumps
through the release that carries both lines: a wrapper that knows only the old
key, bumped straight past it, refuses the tag as "not signed by devkit's release
key". The old line goes once every tag is re-signed and that release has
shipped.

A consumer bumps by editing `version` and `commit` in `devkit.toml` and,
in a Maven project, the root pom's `<parent><version>` (the version without
the `v`), which is usually the whole diff; a release whose contract changes
lists its upgrade steps below. The commit is the one the tag points at,
which for an annotated tag is the peeled `^{}` entry. The line to take is the
one named exactly `refs/tags/vX.Y.Z^{}`, since a ref such as
`refs/tags/x/refs/tags/vX.Y.Z^{}` matches the pattern too:

```sh
git ls-remote <url> 'refs/tags/vX.Y.Z^{}'
```

If the release changed `devkitw`, the consumer also copies the new wrapper;
`make lint` fails until it does.

### A patch release from an older tag

When consumers need a fix without what else `main` holds by then, the release is
built on the last tag rather than on `main`'s tip. Where the section above says
the merged `main`, this route means the release commit:

1. Land the fix on `main`, as any change.
2. Branch from the tag (`git switch --no-track -c release-X.Y.Z vX.Y.W`),
   cherry-pick the fix, re-record the checksums if it needs that ("Gating devkit
   itself"), and check that its upgrade steps are under the heading naming the
   tag. The release commit comes last.
3. On the release commit, run `make gate`, which includes the java part there,
   `make audit` and `make check-versions`, and review all of
   `git diff vX.Y.W HEAD`. Do it here: with `main` merged in, CI no longer tests
   the tree that ships, and the pull request no longer shows this diff. Amend
   the release commit with what this finds, since a commit on top would not be
   tagged, and repeat the step. Then note the commit's full hash.
4. Merge `main` into the branch, never rebase it: a rebase replaces the release
   commit. The result is `main` with the release's version. In that merge
   commit, say under the upgrade heading which steps this release already
   brought.
5. Merge the pull request with a **merge commit**. A squash leaves the release
   commit off `main`, where its tag is refused, and puts one there that looks
   like it but holds all of `main`: never tag that one. Tag before anything else
   lands: without the variable below the snippet tags `main`'s tip, and
   refuses that only while it is this merge commit.
6. Export `DEVKIT_RELEASE_COMMIT` with the release commit's hash, not the
   branch's tip, and run the tagging snippet as `main`'s README has it: the
   release commit's README can hold an older one that ignores the variable. The
   tag's push gates that commit's tree, unless the last `make gate` in that
   checkout passed on it. The clone stays on the commit: unset the variable and
   run `git switch main`.

### Upgrading from v0.15.x

In a Maven project, the parent now also pins most of the filters and selectors
that `make lint`, `make test` and `make coverage` empty with a `-D`
([contract](docs/contract.md#parent-pom) lists them). With the bump:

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
  The contract's [Vaadin parent](docs/contract.md#vaadin-parent) section has the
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

- Once the other steps of this section are done, run `make lint` and fix or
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
[Adopting devkit](#adopting-devkit); one that holds a tracked file, such as a
`logs/.gitkeep`, stays until that file goes. Outside a git work tree it leaves
all of them.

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
contract's [Scripts](docs/contract.md#scripts) section has the details.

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
[contract](docs/contract.md#parent-pom) names. They could skip the second of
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
[contract](docs/contract.md#repository-gates) names, now ignores an inherited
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
`<configuration>` ([contract](docs/contract.md#parent-pom)).

Checkstyle no longer keeps a cache in `target/`. A file that had passed under a
module's `<suppressionsLocation>` kept passing on that `target/` after the
setting was removed; `make lint`, `make test` and `make coverage` now report it,
as a CI job on a fresh checkout did.

`make lint` and `make test` now fail on every main class NullAway does not
check: one outside the packages `nullaway.annotated.packages` names (by default
the groupId) that is not `@NullMarked`, generated classes and classes of an
added source root included. So far one source inside them per module was enough.
The contract's [NullAway's packages](docs/contract.md#nullaways-packages)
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

### Upgrading from v0.14.x

`devkitw` is now revision 6. Copy it with the bump
(`cp .devkit/devkitw devkitw`) and commit it; `make lint` fails until then
(`lint-devkitw`). What changes once it is copied:

- Its fetch over ssh now uses the ssh command set in `GIT_SSH` or in the user's
  or system's git configuration (`core.sshCommand`), as it already did
  `GIT_SSH_COMMAND`. One in the project's own `.git/config` is still not read.
  Such a command no longer gets the wrapper's batch mode and timeouts: where
  nobody can answer a prompt, as in CI, set `BatchMode yes`,
  `ConnectTimeout 10`, `ServerAliveInterval 10` and `ServerAliveCountMax 2` in
  its ssh configuration.
- It refuses a `version` in `devkit.toml` that is not a release tag's form,
  before it fetches anything. Every devkit release tag has that form.
- It replaces the `.devkit` link in one step, so a parallel `make` no longer
  finds none during a bump where `ln -sfn` removes the old link first, as
  busybox's does.

The Vaadin parent has a new property, `vaadin.react.enable`, which reaches the
production build, the Quarkus build step, dev mode and the tests' JVMs. It
defaults to `true`, which is what Vaadin does on its own unless the module's
`index.ts` uses `@vaadin/router`. With the bump, such a module sets
`<vaadin.react.enable>false</vaadin.react.enable>` in its `<properties>`. So
does a module that already switches React off another way; it then deletes its
old setting. `vaadin.build.react-enabled` in `application.properties` or the
environment now loses to the parent's `true`, which can bring React back without
failing the build.

Any other module without React views, and without components built on
`ReactAdapterComponent`, can set it to `false` too. Its installs then leave out
the commercially licensed packages and Highcharts that Vaadin 25.4.0 adds only
for React. Then:

- Run the command in the contract's
  [Vaadin parent](docs/contract.md#vaadin-parent) section and commit the
  frontend files it names; one run covers this and a new Vaadin version. Until
  then `make install` fails, under pnpm with
  `ERR_PNPM_LOCKFILE_CONFIG_MISMATCH`.
- A module that commits no frontend files today is also named in `FRONTEND_DIR`,
  and its builds then need Node and the npm registry.
- Drop from `[frontend.min-pins]` each package the new files no longer declare,
  such as `react`, `react-dom` and `react-router`: the check fails on it.

The parent now runs PMD and CPD 7.30.0, pinned as `pmd.version`, rather than the
7.17.0 that maven-pmd-plugin 3.28.0 brings. `make lint`, `make test`,
`make coverage` and `make install` can fail on code that passed before: a PMD
finding is fixed with the bump, or silenced at its place with
`@SuppressWarnings("PMD.<RuleName>")`.

- These rules are new: AssertEqualsArgumentOrder, AssertStatementInTest,
  EnumComparison, IdenticalConditionalBranches, InternalApiUsage,
  JUnitJupiterTestNoPrivateModifier, LabeledStatement, OverridingThreadRun,
  PublicMemberInNonPublicType, UnnecessaryBlock,
  UnnecessaryInterfaceDeclaration, UnusedLabel and WrongTestAnnotation. Rules
  that were on before can find more too, such as NonSerializableClass and
  SimplifiableTestAssertion.
- PMD renamed or merged the rules below. Replace the old name in each
  `@SuppressWarnings("PMD.<RuleName>")` and in a module's own
  `pmd-ruleset.xml`. Delete an annotation that no longer silences anything: PMD
  reports it as UnnecessaryWarningSuppression, which cannot be silenced.

  | Old name | New name |
  | -------- | -------- |
  | `AvoidCatchingNPE`, `AvoidCatchingThrowable` | `AvoidCatchingGenericException`, which devkit limits to those two types |
  | `AvoidProtectedFieldInFinalClass`, `AvoidProtectedMethodInFinalClassNotExtending` | `ProtectedMemberInFinalClass` |
  | `CheckSkipResult`, `UselessPureMethodCall` | `UnusedReturnValue` |
  | `DontImportSun` | `UnsupportedJdkApiUsage` |
  | `UseUtilityClass` | `InstantiableUtilityClass` |

  A new name can cover more than the old one, so a module's ruleset that
  excludes it can drop more than before.

- A project property named `pmd.version` must go: the parent owns that name, and
  `parent_check` fails on it. So must PMD dependencies a project gives
  maven-pmd-plugin, which would replace the parent's engine and which no check
  reports.

`make lint` now fails on non-private methods no production code calls. The
contract's [Unused methods](docs/contract.md#unused-methods) section has the
rules. With the bump:

- A project on a JDK below 24 raises `JAVA_VERSION` in its `Makefile` and points
  `JAVA_HOME` at that JDK, in CI and build images too. Its tests then run on
  that JDK; `maven.compiler.release` can stay where it is.
- Run `make lint` and delete each method it lists, together with the tests that
  only call it. Accept what stays on purpose with a
  `[[java.unused-methods.accepted]]` entry in `devkit.toml` that gives `method`,
  as the error prints it, and a `reason`; what an accepted method calls needs no
  entry ("Upgrading from v0.15.x"). Deleting one method can uncover the next, so
  repeat until it passes.
- A few failures take another remedy than an entry, such as two modules that
  hold a class of the same name; that section lists them.

`make lint` now also reads the compiled main classes for annotations that
SpotBugs, NullAway or JaCoCo honours by name and Checkstyle cannot see: a
dependency's `SuppressWarnings` that the source reaches as plain
`@SuppressWarnings`, a dependency's `SuppressFBWarnings` whose `value` is not an
array, and a repeated annotation whose container is named after a tool. The
contract's
[Tool-named annotations](docs/contract.md#tool-named-annotations) section has
the rules. With the bump:

- A reported annotation is removed, or a repeated one used only once; in a
  class an annotation processor generated, through the processor's
  configuration. A single SpotBugs finding is suppressed with SpotBugs' own
  `@SuppressFBWarnings` and its bug type.
- A project that exempts a `*SuppressWarnings` annotation, or a
  `*SuppressFBWarnings` whose `value` is not an array, from
  `IllegalImport.SpotBugsSuppressWarnings` or
  `MatchXpath.SpotBugsSuppressWarnings` in main sources now fails on it where
  its retention is `CLASS` or `RUNTIME`: the exemption does not reach this
  check.
- A symbolic link to a directory at `target/classes` or below it now fails
  `make lint`, which did not read the classes behind one: make it a real
  directory. A `target` that is a link keeps working.
- `make lint ONLY=<module>` needs a `JAVA_VERSION` of 24 or later too.

`make audit` (Maven) now runs `pnpm --help` before Maven when a module has a
`pnpm-lock.yaml`, and fails when that command does. Until now a pnpm that does
not start, such as pnpm 11 on Node.js 20, left the lockfile unchecked and the
target passed. If it fails with the bump, fix what pnpm's output names, such as
an old Node.js. A project that names its pnpm in the plugin's `pathToPnpm`,
switches the pnpm analyzer off, or has the file beside a pom Maven does not
build now needs one on `PATH` too.

`make audit` (Maven) no longer passes while part of the project goes unaudited.
With the bump:

- A module that sets `dependency-check.skip` or the plugin's `<skip>` to `true`,
  or inherits it, now fails the target, which names it. Remove the setting and
  deal with what the audit then finds, or accept the module with a
  `[[java.audit.skipped]]` entry in `devkit.toml` that gives its `module`
  (`groupId:artifactId`) and a `reason`.
- A module that does not skip but that dependency-check leaves out fails too:
  one whose parent is neither the root nor an audited module, and that neither
  lists in `<modules>` by its directory. List it in the root, or move the skip
  into the modules that need it.
- `failOnError`, `skipRuntimeScope`, `skipProvidedScope`, `skipSystemScope`,
  `skipArtifactType`, `jarAnalyzerEnabled`, `odc.dependencies.scan` and
  `odc.excludes` no longer have an effect as properties or in `MAVEN_ARGS`. In
  the root pom's dependency-check `<configuration>`, where the last two are
  `<scanDependencies>` and `<excludes>`, anything but the plain default fails
  the target, and so do `<project>`, `<reactorProjects>` and `<session>`.
  Remove them. A project that left out its provided dependencies this way now
  sees their findings: fix them, or suppress them in
  `dependency-check-suppression.xml`. The contract lists the internal keys
  (`analyzer.cpe.enabled` and others) that `MAVEN_ARGS` no longer changes
  either.
- A project pom that gives maven-help-plugin a `<configuration>` or
  `<dependencies>` fails every Maven target, as `make audit` relies on what that
  plugin writes. Pass such settings on the command line instead.
- Two modules with the same `groupId:artifactId` fail `make audit`, even when
  no build holds both, as with two profiles that each list one. Give one another
  artifactId. A `${...}` in a module's groupId or artifactId, or a groupId
  inherited from a parent that is not in the project, fails it too where it
  could stand for another module: write the names literally.

`make audit` (Maven) now also checks the dependencies against the OSV database,
which has advisories dependency-check does not find. With the bump:

- Let the machines that run `make audit`, CI included, reach `github.com` and
  `osv-vulnerabilities.storage.googleapis.com`. The target fails without them.
- Run `make audit` once. Upgrade a package it newly reports, or accept the
  advisory with a `[[java.audit.accepted]]` entry in `devkit.toml` (`package`,
  `id`, `reason`). The entry also suppresses the advisory in dependency-check,
  on that package; its report does not list the advisory as suppressed, and
  `make audit` prints it with its reason instead. An OSV finding without a
  score fails whatever `dependency-check.failBuildOnCVSS` is, up to `10`. A
  module that declares a relocated dependency beside its new coordinates fails
  too, as both resolve to one artifact: remove the redundant declaration.
- An advisory that both sources report and `dependency-check-suppression.xml`
  already suppresses needs such an entry too. The suppression can then go,
  unless dependency-check reports the advisory on another package as well. That
  file stays for findings only dependency-check reports.
- `-DsuppressionFile` in `MAVEN_ARGS` or `.mvn/maven.config` no longer has an
  effect, and `make audit` fails until it is gone. Move its rules into
  `dependency-check-suppression.xml` at the root.
- A project pom that gives `org.cyclonedx:cyclonedx-maven-plugin` a `<version>`,
  `<configuration>` or `<dependencies>` fails every Maven target, as the parent
  now pins that plugin. Remove them, and a property `cyclonedx-plugin.version`.
  A project that publishes an SBOM of its own passes the output settings on the
  command line of that build; the scopes (all but test) are fixed.

The shared Checkstyle config has three new rules against code that silences
NullAway through a type it knows by its qualified name, so `make lint` can fail
on it:

- `MatchXpath.NullAwayPackage` reports a source placed in a third-party package
  NullAway recognises by qualified name (`jakarta.annotation`, `jakarta.inject`,
  `jakarta.persistence`, `javax.annotation`, `javax.inject`,
  `javax.persistence`, `org.junit`, `org.mockito`, `org.springframework`,
  `org.assertj`, `org.hamcrest`, `org.wiremock`, `org.apache.maven`,
  `org.apache.flink`, `com.google.errorprone`, `com.google.common`,
  `io.quarkus.test`, `android`, `androidx`, `lombok`, and their subpackages), in
  test sources as in main ones. Move the source to a package of the project's
  own. A stub or a test that has to stay there suppresses this id for its path
  in `checkstyle-suppressions.xml`.
- `MatchXpath.TestAnnotationInMain` reports importing or applying a test-only
  NullAway initializer or excluded-field annotation, or a wildcard import of its
  package (JUnit `@Before`, `@BeforeClass`, `@BeforeEach`, `@BeforeAll`,
  `@TempDir`; Mockito `@Mock`, `@Spy`, `@Captor`, `@InjectMocks`; AssertJ
  `@InjectSoftAssertions`; Spring test `@MockBean`, `@SpyBean`, `@MockitoBean`,
  `@MockitoSpyBean`; WireMock `@InjectWireMock`; Quarkus test `@InjectMock`,
  `@InjectSpy`, `@TestHTTPResource`), outside `src/test`. Assign the field in
  the constructor, or declare it `@Nullable`. A test-support module whose main
  sources need one suppresses this id in its `checkstyle-suppressions.xml`.
- `MatchXpath.AnnotationProcessorInMain` reports importing, extending,
  implementing or instantiating `javax.annotation.processing.Processor` or
  `AbstractProcessor`, or a wildcard import of their package, outside
  `src/test`, because NullAway treats `Processor.init` as an initializer. A
  module that implements or runs annotation processors suppresses this id in
  its `checkstyle-suppressions.xml`.

The last two exempt only the path `src/test`. A project with another test source
root, such as `src/it/java`, suppresses both ids for that path.

The shared config's `src/test` exemptions no longer reach a main source below
`src/main/java` whose package path holds `src/test`, such as
`com.acme.src.test`. With the bump:

- A project that copied the pattern
  `[\\/]src[\\/]test[\\/](?!.*[\\/]src[\\/](main|test)[\\/])` into its
  `checkstyle-suppressions.xml` replaces it with the one in the contract's
  [Maven configuration](docs/contract.md#maven-configuration) section. The old
  one keeps working, with that gap, and it exempts every main source where the
  checkout or the module is itself a directory `src/test`.
- A checkout below a directory `src/main/java` loses the exemptions, so its
  tests can fail `make lint`: move the checkout.

Checkstyle now reads every `module-info.java`, also the one at the top of
`src/main/java` or `src/test/java`, so `make lint` can fail on it. Import a type
it names by its qualified name, in a directive, an annotation such as
`@NullMarked` or Javadoc (`RegexpSinglelineJava.FullyQualifiedName`). Fix any
other finding as in any source.

The shared naming checks report names that passed before. Rename them, or
suppress the check by its name, as none has an id:

- `ClassTypeParameterName`, `RecordTypeParameterName`,
  `MethodTypeParameterName` and `InterfaceTypeParameterName` now anchor the
  `*T` alternative at the start of the name
  (`^([A-Z][0-9]?|[A-Z][a-zA-Z0-9]*T)$`), so names such as `fooBarT` are
  reported.
- `LocalFinalVariableName` is now enabled with `LocalVariableName`'s pattern
  (`^(_|[a-z]([a-z0-9][a-zA-Z0-9]*)?)$`) on `VARIABLE_DEF` and `RESOURCE`
  tokens, so `final` local variables and `try`-with-resources declarations are
  checked alongside non-final locals (catch parameters stay with
  `CatchParameterName`).

The rest of this section shipped in v0.14.1 already: a project coming from that
release skips it.

The Quarkus parent now pins Quarkus 3.40.2.1 (LTS) rather than 3.40.2, which
fixes two critical authorization bypasses in path-based HTTP security,
CVE-2026-121844 and CVE-2026-121840. An application with a Quarkus security
extension now answers 400 to a request whose path is ambiguous, for example one
with a backslash, encoded or not, or with an encoded slash (`%2F`) next to a
matrix parameter. This cannot be switched off. Quarkus' [Ambiguous request
paths](https://quarkus.io/version/3.40/guides/security-authorize-web-endpoints-reference#ambiguous-paths)
has the full list. A client that sends such a value in the path moves it to a
query parameter or the body.

The Quarkus parent also pins security releases of four libraries ahead of that
platform: Netty 4.1.142.Final, Vert.x 4.5.38, the PostgreSQL driver 42.7.15 and
Jackson 2.21.10. The Vaadin parent does the same for Jackson 3, at 3.1.10. The
Netty one matters most: with the platform's own version, a client that is not
signed in can run the server out of memory with one short HTTP/2 header
(CVE-2026-147423). With the bump:

- Delete the project's own pins of these libraries, unless one is newer. An
  imported BOM is such a pin too: an older Netty or Jackson BOM wins over the
  parent's version. A newer Vert.x module or driver needs an entry of its own in
  `<dependencyManagement>`, since an imported BOM does not win over those.
- Delete or rename a project property named `netty.version`, `vertx.version`,
  `postgresql.version`, `jackson.version` or, on the Vaadin parent,
  `jackson3.version`. The parent owns the name, so every Maven target fails
  until then.
- A Vert.x module that the contract's [Quarkus
  parent](docs/contract.md#quarkus-parent) section does not list stays at the
  platform's 4.5.36, next to the pinned ones.

### Upgrading from v0.13.x

The Vaadin parent now installs the frontend with pnpm rather than npm: its new
property `vaadin.pnpm.enable` defaults to `true` and reaches the production
build, the Quarkus build step, dev mode and the tests' JVMs alike.
`check_frontend_deps` reads the property and checks `pnpm-lock.yaml` and the
`overrides` of `pnpm-workspace.yaml`, where it used to pass a pnpm project
without reading its lockfile. A project whose frontend module inherits the
Vaadin parent does one of two things with the bump. Until then `make lint` and
`make install` fail while its frontend directory holds a `package-lock.json`,
and a build that installs the frontend's packages deletes that file and fails.

- To stay on npm, set `<vaadin.pnpm.enable>false</vaadin.pnpm.enable>` in the
  frontend module's `<properties>`.
- To move to pnpm, commit the bump, then follow the contract's
  [Vaadin parent](docs/contract.md#vaadin-parent) section, which has the command
  that writes the pnpm files. Scripts, CI caches and container builds that name
  `package-lock.json` or run `npm ci` in that directory move to the pnpm files
  too.

A frontend module that does not inherit the Vaadin parent and turns pnpm on
itself (`vaadin.build.pnpm-enable`, or `<pnpmEnable>` in its
vaadin-maven-plugin) also defines
`<vaadin.pnpm.enable>true</vaadin.pnpm.enable>` in its `<properties>`: without
it the check takes the module for an npm one and fails on its `pnpm-lock.yaml`.
It passes the property to the tests' JVMs as the Vaadin parent does, or a
`@QuarkusTest` can delete that lockfile.

A project already on pnpm removes from `pnpm-workspace.yaml` the settings the
check now refuses; the [contract](docs/contract.md) ("Scripts") lists them,
and says which `overrides` of an `@vaadin/*` or listed package pass. A project
whose only `pnpm-workspace.yaml` is in a directory above the frontend's gives
the frontend directory one of its own.

Vaadin fetches its own pnpm through npx, so the frontend build needs none
installed. `make audit` does: dependency-check runs `pnpm audit` on a
`pnpm-lock.yaml`, so install `pnpm` where `make audit` runs. On pnpm it matches
fewer frontend packages against the NVD than on npm; the
[contract](docs/contract.md#scripts) says what is checked. A project that
already set `vaadin.build.pnpm-enable` or `vaadin.pnpm.enable` in the
quarkus-maven-plugin's `<systemProperties>` deletes them there once its module
inherits the Vaadin parent.

The Vaadin parent now pins Vaadin 25.4.0 rather than 25.3.10 and Node v26.15.0
rather than v24.22.3: Vaadin 25.4 needs Node 26 or newer. With the parent's
`vaadin.require.home.node` the frontend build downloads that Node into
`~/.vaadin` on its first run, so a CI cache or image that carries the old one
is refreshed. A project inheriting the Vaadin parent does this with the bump:

- Regenerate the committed frontend files (the move to pnpm above already does),
  or `check_frontend_deps` fails on the `@vaadin/*` versions. The contract's
  [Vaadin parent](docs/contract.md#vaadin-parent) section has the command.
- Go through Vaadin's own upgrade guide for 25.4. Among its breaking changes,
  custom CSS and tests that reach into Date Picker calendar or Grid body cells
  meet a new DOM, and Hilla's TypeScript generator drops its plugin
  configuration, the `nodeCommand` option and `hilla-openapi.json`.

The parent now runs Error Prone 2.54.0 rather than 2.53.0. Under `-Werror`, a
check it adds or tightens can fail compilation on code that passed before: a new
finding is fixed with the bump, or suppressed where the contract allows it. Its
release removes the flags `LoopConditionChecker:ParenthesizedConditions`,
`ImpossibleNullComparison:CheckObjectsMethods` and
`TruthIncompatibleType:CheckTableSubject`: drop them from
`error-prone.extra.args`, whose severity flags now apply in the order they are
written. Run `make clean` once after the bump so stale classes are recompiled.

`make audit` (Maven) no longer shows what `.env.build` writes to stderr, since
the shell's message for a malformed line could quote the NVD key. A file that
fails or exits now ends the target before Maven with a fixed message.

- Remove an `exit` from the file. Until now an `exit 0` there ended
  `make audit` with success and no audit.
- A file that prompts for the key on stderr, as `read -p` does, now waits with
  nothing on screen. Have it prompt on `/dev/tty`, or pass the key as
  `NVD_API_KEY` in the environment.
- An EXIT trap the file sets no longer runs once the file has run through:
  clean up in the file itself.

If a malformed line may have put the key into a CI log, request a new one.

Every Maven call of the Java targets now screens the environment variables
that carry JVM options: `MAVEN_OPTS`, `MAVEN_DEBUG_OPTS`, `JAVA_TOOL_OPTIONS`,
`JDK_JAVA_OPTIONS`, `_JAVA_OPTIONS`, `OPENJ9_JAVA_OPTIONS` and
`IBM_JAVA_OPTIONS`. It refuses in them the options it refuses in
`.mvn/jvm.config` (listed under "Upgrading from v0.12.x" below): one that ends
java or replaces Maven's main class (`MAVEN_OPTS=-version` made `make test`
pass without running Maven), reads options from a file, loads an agent
(`-javaagent:`) or loads classes ahead of Maven's, a help word, an option that
unlocks diagnostic or experimental ones, an option missing its value, and a
bare word. The two `MAVEN_` variables also get that list's glob rule
(`-Xlog:gc*:stdout` passes), a backslash outside a `-D` value is refused there,
and a quote groups nothing (`MAVEN_OPTS='-Dx="a b"'` is refused for its bare
word `b"`). `-Xmx`, `--add-exports` and `-D` system properties (other than
`maven.conf`, `maven.ext.class.path` and the ones below) stay allowed.

Check the CI workflow and the runner's environment for these variables before
the bump: a tool that adds itself to the build through `-javaagent:` in one of
them now fails it, and so does debugging Maven through `MAVEN_DEBUG_OPTS`.

New in both places, the variables and `.mvn/jvm.config`, is the refusal of:

- `-XXaltjvm=` and `-J-XXaltjvm=`, which make java load another JVM library;
- `-Djava.home`, which picks the java that runs the tests, and `-Duser.dir`,
  which makes Maven build another project.

In `_JAVA_OPTIONS`, `OPENJ9_JAVA_OPTIONS` and `IBM_JAVA_OPTIONS` it also
refuses `-Djava.class.path`, `-Dclassworlds.conf`, `-Dmaven.home` and
`-Dmaven.multiModuleProjectDirectory`, which there can override what Maven's
launcher passes. `JDK_ALTERNATE_VM`, the variable form of `-XXaltjvm=`, fails
every Maven call when it is set. `make gate` records nothing under it or under
`-XXaltjvm=` in a JVM options variable, in a uv project too. Run `make hooks`,
so `pre-push` warns on both; `make check` warns until then.

`make test` and `make coverage` no longer pass `JAVA_TOOL_OPTIONS`,
`JDK_JAVA_OPTIONS`, `_JAVA_OPTIONS`, `OPENJ9_JAVA_OPTIONS` and
`IBM_JAVA_OPTIONS` on to the forked test JVMs, where a `-D` in one could
deactivate JUnit's conditions and timeouts and turn a red test green. Maven's
own JVM still reads them. If the tests rely on a setting from one (a trust
store, a proxy, a memory limit), set it in the pom's `<argLine>` property (in
`<properties>`), which reaches surefire's and failsafe's forks beside JaCoCo's
agent. A module that sets its own `<excludedEnvironmentVariables>` writes it as
one comma-separated string and adds these five names to it, since its value
replaces devkit's.

### Upgrading from v0.12.x

`devkitw` is now revision 5. Its fetch no longer starts git's automatic
maintenance, which can detach a process that stays a zombie under a PID 1
that does not reap (a CI job container's). A fetch failure's line replaces
each byte 0x80-0x9F (a control to an 8-bit terminal) in git's message along
with the UTF-8 character it is part of, so printable ones such as `€` or `ß`
go too. Copy the wrapper with the bump (`cp .devkit/devkitw devkitw`) and
commit it; `make lint` fails until then (`lint-devkitw`).

Run `make hooks` to refresh the git hooks, so `pre-push` also warns, and no
longer skips its gate, when `git status` fails or prints anything on stderr
(it cannot read all of the tree), and counts untracked files that
`status.showUntrackedFiles=no` hides as dirt, and the stale-base notice is
no longer silenced by a local tag or branch called `origin/main`. `make check`
warns until then. The refreshed hooks, like `make gate`, also follow a
`<module>` or `<relativePath>` that holds a `\` (Maven reads it as `/`), ends
in a separator or has non-ASCII whitespace at its edges, reading each as Maven
does, and scan the pom it reaches for ambient profiles, so `make gate` can now
decline to record a HEAD it recorded before; fix what its note names.
Work-tree text and the ref names read from git that the hooks, `make gate`,
`make tag`, `make branch` and `make rebase` print have each byte 0x80-0x9F, with
the UTF-8 character it is part of, dropped or replaced by `?`, whatever the
locale: the bytes the wrapper's fetch failure line filters. The stale-base
notice prints no ref name holding them: it names such a base `origin/HEAD`
(advising `refs/remotes/origin/HEAD`) and such a branch "the checked-out
branch". Its advice now names every base by its full ref, such as
`refs/remotes/origin/main`, which a tag fetched from the remote cannot shadow.
Like Maven, the refreshed hooks and `make gate` read a `.mvn/maven.config` for
a `-f` only when it is a regular file or a link to one: a FIFO there no longer
blocks them, and a directory there no longer counts, where bash fails to read
it, as naming another root POM. The refreshed hooks turn `nocasematch` off,
as `pre-push` and `make gate` already did, so an exported
`BASHOPTS=nocasematch` no longer folds case in `pre-commit`'s
`make lint-repo` or in the notices, where it gave a branch such as `Main`
the stale-base notice's fast-forward advice meant for the default branch
`main`. The refreshed `post-checkout`, `post-merge` and `post-rewrite` hooks
also leave bash's POSIX mode (an exported `POSIXLY_CORRECT`; under `-p` an
exported `SHELLOPTS` no longer reaches them) right after their preamble,
since bash older than 5.1, macOS's `/bin/bash` 3.2 among them, cannot parse
the process substitution of their parts in POSIX mode, so a `git switch` or
`git checkout` failed there. `make hooks` and `make check` now run there too.
`pre-commit` and `pre-push` still fail to parse there and refuse every commit
and push. An exported
`BASHOPTS=failglob` or `SHELLOPTS=noglob` no longer stops the stale-base
notice's fetch-age warning or makes it miss a fetch in a sibling worktree.

Under an exported `POSIXLY_CORRECT` or a `SHELLOPTS` holding `posix`,
`make lint-md`, and so `make lint-repo` and `make lint`, no longer passes on
bash 3.2 without running markdownlint, nor fails to parse on bash 4.4 or
5.0; fix what it now reports.

`make tag` now refuses a tree that `git status` cannot read all of: anything
it prints on stderr (an unreadable directory, a failing clean filter, an
unreadable exclude file). Fix what it names. `make branch` refuses the same
before a reset, but reads only tracked files, so it names an unreadable tracked
directory, and it now refuses the push when `git ls-remote` fails, after the
local checkout or reset has happened. `make gate` declines to record HEAD
("the tree was not clean at the start") when `git status`, run with fsmonitor
off, prints anything on stderr.

`make gate` now also compares the size of the HEAD reflog at the start and
the end of its run, so a HEAD that git moves away and back in the checkout's
worktree within one timestamp tick of the run's start (a whole second where
`find` is busybox's, a few milliseconds on Linux before 6.13) no longer gets
recorded. A HEAD reflog that cannot be read now also refuses the record.

`make untag` now refuses a name that is not a release tag (X.Y.Z, optionally
prefixed `v` and followed by `rcN` or `-rcN`, no leading zeros), and refuses,
deleting nothing, when `git ls-remote` cannot read origin's tags. Delete any
other tag with git directly (`git tag -d <name>` and
`git push origin :refs/tags/<name>`). `make tag` and `make untag` no longer
fail with a syntax error under an exported `POSIXLY_CORRECT` or `SHELLOPTS`
holding `posix` on bash older than 5.1.

`make branch` now resolves its source before it checks out the target: a
relative source such as `HEAD~1` names the parent of the commit you are on,
where resetting an existing target used to take the target's own `HEAD~1`,
and a detached `HEAD` is the commit you are on. `make branch` and
`make rebase` refuse a name that names no commit or that git warns about,
printing any warning git gives and "no branch changed"; type one that names
more than one ref (a local tag or branch called `origin/main`) in full, e.g.
`refs/remotes/origin/main`.

The parent now pins its gates' thresholds and selectors, and `make lint`, `make
test` and `make coverage` force the selectors empty, so a module,
`.mvn/maven.config` or `MAVEN_ARGS` that sets one of those names no longer
changes the gate (the names are listed in [Parent
POM](docs/contract.md#parent-pom)). Such a setting moves into the plugin's own
`<configuration>` in the module's pom, which review sees: license's inside
`add-third-party`, JaCoCo's `haltOnFailure` inside `check`. `MAVEN_ARGS=-Dtest=…
make test` no longer narrows (use a bare `mvn -Dtest=… test`, or `ONLY=` to
narrow by module), and `-Dmaven.test.failure.ignore=true` no longer lets
`make test` pass a red test. The three targets also force
`maven.multiModuleProjectDirectory` to the project directory, so setting it no
longer moves where the parent reads devkit's configuration. A
`license.overrideFile` or `license.missingFile` property is ignored, and
`license.overrideUrl` or `license.licenseMergesUrl` fails the build. A module
that set license's `<overrideUrl>`, `<licenseMergesUrl>` or inline
`<licenseMerges>`, or any of those settings at plugin level, moves it into
`add-third-party` in the file form (`<overrideFile>`, `<licenseMergesFile>`
naming its own file); a build without `-q` now logs that `overrideFile` "was
configured but doesn't exist" for a module without the file. A project that
forks javac sets `<fork>true</fork>` in its own compiler configuration, and
`<executable>` beside it, since a forked javac takes
`maven.compiler.executable` from every route again. A `-Ddevkit.pmd.ruleset`
or `-Ddevkit.spotbugs.filters` that is neither the base parent's value nor the
Vaadin parent's fails at `validate`, and so does a value of
`pmd.extraAssertMethodNames` holding anything but ASCII letters, digits, `_`,
`$`, commas and white space: a method name with any other character fails too.

Surefire and failsafe now pin `promoteUserPropertiesToSystemProperties` to
`false`, so `-D` user properties passed via `MAVEN_ARGS`, `.mvn/maven.config`
or a bare `mvn test` are no longer promoted into the test JVM's system
properties. `make test` and `make coverage` also pass an empty
`-Dmaven.surefire.debug=` and `-Dmaven.failsafe.debug=`, and both plugins pin
`forkCount` to `1`, so a `-D` user property no longer reaches the test JVM by
promotion, through those two properties (which append any value but `true` to
the forked JVM's command line) or in-process under `-DforkCount=0`: a JUnit
Platform parameter such as `junit.jupiter.conditions.deactivate` is closed on
each of these routes. A `junit-platform.properties` in the test resources is
the project's own code and still applies, and so does a pom's
`<properties><argLine>` (docs/contract.md, Parent POM). A module whose tests
read a `-D` property forwards it explicitly in its own
`<systemPropertyVariables>` (or re-enables
`<promoteUserPropertiesToSystemProperties>true</…>` in its pom). A project
that sets `forkCount`, `maven.surefire.debug` or `maven.failsafe.debug`
by any route moves it into the plugin's `<configuration>` (`<forkCount>` 1
or more, `<debugForkedProcess>`). The parent also pins Checkstyle's
`outputFile`, SpotBugs' `spotbugsXmlOutputFilename` and PMD's
`rulesetsTargetDirectory` to their defaults, so a project that sets
`checkstyle.output.file`, `spotbugs.outputXmlFilename` or
`pmd.rulesetsTargetDirectory` moves it into the plugin's `<configuration>`
too. `make test` and `make coverage` also pass an empty
`-Dmaven.test.additionalClasspath=`, which overrides a module's own
`<additionalClasspathElements>`: such a module adds a test-scoped dependency
instead.
Quarkus' `quarkus.log.console.enabled=false` and
`quarkus.log.file.enabled=false` moved from `make test` and `make coverage`
into the parent's `<systemPropertyVariables>`, so bare `mvn test` inherits them
too unless overridden there. A module that opts into license's
`<useMissingFile>true</useMissingFile>` and wants repository missing files now
sets `<useRepositoryMissingFiles>true</useRepositoryMissingFiles>` beside it in
`add-third-party`. Every Java target also refuses a project path containing
`#`, `?` or `%` (`license-maven-plugin`'s `artifactFiltersUrl` is a `file://`
URI built from it). Move such a checkout to a path without one.

A script that calls `MVN_CMD` can no longer set the resolver's
trusted-checksums keys or `devkit.jdk.range` with its own arguments: the
wrapper's now come last and win. Drop any such argument it passes. `MVN_CMD`
also refuses a `--` among its arguments or in `MAVEN_ARGS`, in any
spelling Maven reads as one (`-B--`, `--quiet=--`). Builds on Linux
arm64 and on Intel macOS now verify brotli4j's per-platform native too.

Every Maven call of the Java targets now refuses, before Maven starts, a Maven
option in `MAVEN_ARGS` or `.mvn/maven.config` that let a target pass while a
gate failed: `--fail-never` (`-fn`), `--non-recursive` (`-N`), `--projects`
(`-pl`), `--resume-from` (`-rf`), `--version` (`-v`), `--help` (`-h`),
`--encrypt-master-password` (`-emp`) and `--encrypt-password` (`-ep`), in any
spelling Maven accepts (`--v`, `--projects=core`, `-vx`), and a word or line
that starts or ends with a double quote. Remove such an option from a
committed `.mvn/maven.config`, and write a quoted line without its quotes:
each line is one argument as it stands (`-Dk=v w`, not `-Dk="v w"`). Narrow a
target with `ONLY` instead, and use `MAVEN_ARGS=--fail-at-end` to see every
failing module in one run. A script that calls `MVN_CMD` passes such an option
as its own argument.

Every Maven call of the Java targets also now screens a committed
`.mvn/jvm.config` before Maven starts, and refuses one holding:

- a JVM exit or main-class option (`-version`, `--dry-run`, `-jar`,
  `--module`, `-XX:+ReplayCompiles` and the rest), `--source`, or a help word
  (`-Xlog:help`);
- an option that reads options from a file or loads an agent (`@argfile`,
  `-XX:VMOptionsFile=`, `-XX:Flags=`, `-Xoptionsfile=`, `-javaagent:`,
  `-agentpath:`, `-agentlib:`, `-Xrun`), or loads classes from a path ahead of
  Maven's own (`-Xbootclasspath...`, `--patch-module`,
  `--upgrade-module-path`, `--module-path`, `-p`), or unlocks HotSpot's
  diagnostic or experimental options (`-XX:+UnlockDiagnosticVMOptions`,
  `-XX:+UnlockExperimentalVMOptions`);
- the `-D` properties `maven.conf` and `maven.ext.class.path`;
- a `#` comment: Maven 3.10.3's `bin/mvn` does not strip it, so `#` and the
  words after it are bare words;
- a bare word (one not starting with `-`) other than the single value after
  `--add-exports`, `--add-opens`, `--add-reads`, `--add-modules`,
  `--limit-modules`, `--enable-native-access`, `-cp`, `-classpath` or
  `--class-path`, and one of those options with no value;
- a NUL byte or a backslash anywhere, and a glob character (`*`, `?`, `[`)
  outside a `-D` value, except in a `-Xlog:` word whose text before its first
  glob character is not a start of `-Xlog:help` (`-Xlog:gc*:stdout` passes;
  `-Xlog:*` and `-Xlog:h*` do not);
- an unreadable `.mvn/jvm.config`, which v0.12.x ran with no options.

When the project has a `.mvn/jvm.config` (a regular file or a link to one), it
also refuses a project path holding `|`, `\` or a newline, and one holding `&`
when the file references `$MAVEN_PROJECTBASEDIR`: `bin/mvn` builds a `sed`
command from the path, which drops or rewrites the file's options. Inline any
`@argfile` options directly into `.mvn/jvm.config` and remove `#` comment
lines. The `jdk.compiler` `--add-exports` and `--add-opens` lines, `-Xmx` and
other `-D` system properties stay allowed.

Every Java target now refuses a project path that contains a backslash,
before Maven runs: the Java build read it as a path separator, so it
compiled nothing, ran no test and still passed. Move such a checkout to a
path without one.

`parent_check` refuses more before Maven runs:

- a pom that inherits a devkit parent from a directory behind a symlink
  that changes the depth, from which no `<relativePath>` reaches the parent
  for Maven, so it looked the parent up remotely and the project did not
  build anyway. Reach the pom only by its real path, in `<modules>` and in
  any `<relativePath>`. A link at the same depth as its target still passes
  this rule;
- a module listed a second time through a symlink, which Maven fails on when
  both listings are built, possibly after a remote lookup. List it once, by
  its real path;
- one parent that two poms' `<parent>` elements write with the same groupId,
  artifactId and version and reach by two paths (through a symlink, or as two
  files, in the project or outside it): when both are built, Maven reads it
  locally by the first path only and looks it up in a repository for the other.
  Point every `<relativePath>` asking for it at one file, by its real path;
- a broken rule in a pom `parent_check` did not read: one only a
  `<parent><relativePath>` reaches, such as an intermediate parent that no
  `<modules>` lists, or one a `<module>` names with a backslash, which Maven
  reads as a slash. Every rule for project poms now applies to it, and
  through a parent only a `<relativePath>` reaches, no project pom may set a
  version that a derived parent inherited through it owns. Fix what the
  message names, as for any other project pom;
- a module whose main sources lie in none of the packages
  `nullaway.annotated.packages` names (by default the groupId), so that
  NullAway checked none of its code. "Upgrading from v0.15.x" has the rule that
  replaced this one, and its steps;
- whitespace in `nullaway.annotated.packages` or
  `nullaway.excluded.field.annotations`, which Error Prone read as flags of
  its own, in a pom's value or a profile's (active or not, the message naming
  the profile). Separate the names by commas only;
- a `<module>` holding a property (`${…}`), which Maven expands but
  `parent_check` skipped, with every pom below it. Name the module's
  directory literally;
- a project pom with a DOCTYPE: Maven applies none of its entities or
  attribute defaults, but the XML reader `parent_check` used did, so the two
  read different poms. Remove the DOCTYPE. A namespace prefix is now read as
  Maven reads it, part of the tag's name, so a devkit `<parent>` whose
  `<x:relativePath>` is prefixed fails as having none: write the pom's tags
  unprefixed. HTML entities such as `&nbsp;` are read as Maven reads them;
- a `<module>` or `<relativePath>` whose `..` segments climb above `/`, which
  Maven reads at a second path (a module) or by the file system's rule (a
  relativePath), so what it reads depends on the checkout's depth. Remove the
  extra `..` segments;
- a `<systemPropertyVariables>` that sets the sinks property
  `findsecbugs.injection.customconfigfile.CrlfLogInjectionDetector` more
  than once, where any entry drops the parent's value: Maven uses the last,
  and the check does not rely on which one wins. Keep the parent's entry in
  every one, or remove the duplicate;
- a project pom whose non-devkit `<parent>` names a groupId and artifactId that
  another project pom holds, where Maven does not read that pom as the parent: a
  version that differs, is a property or is empty, an empty `<groupId/>`, an
  excluded version range, or an empty, wrong or unreachable `<relativePath>` (a
  wrong one outside the project included). Maven looks the parent up in a
  repository instead, and that copy can look a devkit parent up remotely. Point
  the `<relativePath>` at the project's pom and ask for the version it declares,
  as a literal (`${revision}` asked of `${revision}` is fine); if Maven skips
  that pom because its own groupId is empty or its groupId or artifactId holds
  `${`, write them literally, and give it a version if its `<version/>` is
  empty. A parent a project takes from a repository on purpose, though a pom of
  the project has its coordinates, is refused too: rename the project's pom or
  the coordinates;
- a `<parent>` asking for a version range the check cannot compare (several
  intervals, a bound or a parent version that is not dotted integers, such as
  `1.0-SNAPSHOT`, or holds a number of over 4300 digits, or a non-breaking space
  in it) of the pom its `<relativePath>` reaches with the asked groupId and
  artifactId, where a project pom holds those coordinates, as the pom it reaches
  does in the project: whether Maven reads that pom is unknown, and if it skips
  it, it looks a copy up in a repository. Ask for the literal version, or give
  the pom a version where its `<version/>` is empty. Such a pom is also walked
  as read, in the project or outside it, so the rules on reading a parent (two
  paths, a devkit parent above it) apply to it and its chain, an over-refusal
  where Maven skips it;
- a project pom whose non-devkit `<parent>` Maven reads from a pom outside the
  project (a `<relativePath>` leaving it, also through a link inside it), or
  reaches with a range the check cannot compare, when that pom, or any pom
  further up its chain of parents, in the project or not, inherits one of
  devkit's parents: `parent_check` cannot tell which devkit copy Maven reads
  through it, and one that lacks the `.devkit` path makes Maven look the parent
  up remotely. A chain that comes back into the project is refused too, even
  where the pom it comes back to reads devkit's parent from the project's own
  `.devkit`, as the root does (an over-refusal). Inherit devkit's parent through
  the project's own `.devkit/java/parent/pom.xml`, with no pom outside the
  project in between. Every pom along such a chain is now read, and so is any
  pom a `<relativePath>` leaving the project or on a chain reaches, even one
  Maven does not read there: one that cannot be read or parsed (a DOCTYPE,
  malformed XML) fails, and so does a chain pom whose own `<parent>` breaks a
  rule above on reading a parent. The message names the project pom it starts
  from: fix the pom it names, or point that project pom's `<relativePath>` at a
  pom in the project;
- a `<parent>` asking for a groupId and artifactId that a project pom writes
  with `${` (a property, `${project.parent.groupId}`): Maven compares the text,
  skips the pom and looks the parent up in a repository. Such a pom now counts
  as holding any parent whose other coordinate matches, so the rule above
  refuses such a `<parent>`. Write the pom's groupId and artifactId literally.

`parent_check` now trims a pom's text as Maven does, removing only spaces,
tabs and line breaks, so a non-breaking space in a devkit `<parent>` (before
its `<relativePath>`, which made Maven look the parent up remotely) or in a
NullAway value now fails. Delete it. Of a duplicated `<properties>` entry it
now reads the last, as Maven does.

Quarkus' `@TestHTTPResource` (`io.quarkus.test.common.http.TestHTTPResource`)
joins the default `nullaway.excluded.field.annotations`, so NullAway treats a
field it injects as initialized. A test may drop its workaround, a `@Nullable`
field read through `Objects.requireNonNull` or
`@SuppressWarnings("NullAway.Init")`; a project that overrides the property
adds the name to its own value. Run `make clean` once after the bump: the
compiler arguments changed.

The shared Checkstyle config's annotation bans now read the syntax tree rather
than the source text. A comment between the `@` and the name, or inside a
qualified name, no longer gets past them, and a comment, Javadoc or string
literal that mentions `@SuppressWarnings`, `@SuppressFBWarnings`,
`@NullUnmarked` or an `@interface` no longer fails them. Seven of their ids are
renamed. A suppression entry keyed on an old id silently stops matching, so the
finding it suppressed fails the build until the entry is renamed; an entry that
only covered such a mention can go instead:

| Old id | New id |
| ------ | ------ |
| `RegexpMultiline.SuppressWarningsPmd` | `MatchXpath.SuppressWarningsPmd` |
| `RegexpMultiline.SuppressWarningsAll` | `MatchXpath.SuppressWarningsAll` |
| `RegexpMultiline.SuppressWarningsLiteral` | `MatchXpath.SuppressWarningsLiteral` |
| `RegexpMultiline.SuppressFbWarningsPattern` | `MatchXpath.SuppressFbWarningsPattern` |
| `RegexpMultiline.NullUnmarked` | `MatchXpath.NullUnmarked` |
| `RegexpMultiline.ToolNamedAnnotation` | `MatchXpath.ToolNamedAnnotation` |
| `RegexpMultiline.NullableAnnotation` | `MatchXpath.NullableAnnotation` |

The annotation bans, `SuppressWarningsNullAway` included, and the new
`MatchXpath` rules below run in Checkstyle's TreeWalker. Check a project's
suppression files for entries that now reach them:

- An entry in `checkstyle-xpath-suppressions.xml` reaches them when its
  query selects the node the rule reports, and one without a `query`
  silences every finding of the checks it names. That file is optional and
  may be untracked: a git-ignored one silences a ban locally while the tree
  reads as clean.
- An entry keyed on a check name rather than an id, `checks="MatchXpath"`,
  now covers every one of them, also when it was written for a rule of the
  project's own `checkstyle-project.xml`: key it on the id it means.
- An entry keyed `checks="RegexpMultiline"` no longer covers the annotation
  bans. It still covers the other `RegexpMultiline` rules,
  `RegexpMultiline.NoPmd`, `RegexpMultiline.CpdSuppression` and
  `RegexpMultiline.SuppressMatchType` among them, and now covers
  `RegexpMultiline.UnicodeEscapedAscii` below, which every rule that reads code
  relies on: key it on the id it means.

`SuppressWarningsNullAway` keeps its id and its `src/test` exemption, and in
main sources now also reports a NullAway sub-key such as
`@SuppressWarnings("NullAway.Init")`. No longer reported: a comment between the
name and the parentheses of `@SuppressWarnings` or `@SuppressFBWarnings` or
inside them, a closing parenthesis inside a `@SuppressWarnings` literal, and bug
types that follow `justification`.

New rules:

- `RegexpMultiline.UnicodeEscapedAscii`: a printable ASCII character, a tab,
  a form feed or a line break written as a Unicode escape (`\u0053`,
  `\u000a`), anywhere in a file, comments and literals included. javac
  reads the character and Checkstyle the text, so an escaped letter hides a
  name or a `NOPMD` marker from every rule, and an escaped quote or comment
  end hides code. Write the character, or its escape sequence in a literal
  (`\n`, `\"`). Every rule that reads code relies on this one: suppressing
  it for a file lets those forms past them there.
- `MatchXpath.InvisibleCharacterInName`: a name holding a character that is no
  letter, digit, mark, connector (`_`) or currency sign (`$`), such as a
  zero-width space. javac ignores such a character, so the name compiles as one
  that no rule reads; suppressing this rule for a file lets such a name past the
  rules that match names there. A raw ASCII control character, or an escape of a
  character javac ignores (`\u0001`, `\u200b`), is not reported: it splits the
  name for Checkstyle, whose parse then fails in most positions. A known limit
  remains: where the parse does not fail, such as in a constructor's own name,
  the name goes unreported, except in the name of an annotation on a
  constructor, which `MatchXpath.SplitName` reports.
- `MatchXpath.SplitName`: a method named like the class, enum or record that
  declares it. An escape or a raw ASCII control character that splits the name
  of an annotation on a constructor makes Checkstyle read an annotation, a
  return type and such a method, while javac gives the constructor the whole
  annotation: the annotation got past the annotation bans, and a suppression
  entry for `MethodName` silenced the only report. Remove that character. A
  method so named without one already fails `MethodName`: rename it.
  Suppressing it as well as `MethodName` for a file lets such an annotation
  past the annotation bans there.
- `MatchXpath.SpotBugsSuppressWarnings`: an annotation SpotBugs honours as its
  own suppression by the end of its name: any `SuppressWarnings` but
  `java.lang`'s used by a qualified name, also with a comment or a line break
  inside it (SpotBugs' deprecated
  `edu.umd.cs.findbugs.annotations.SuppressWarnings`, a dependency's), any name
  that only ends in `SuppressWarnings` or `SuppressFBWarnings`
  (`MySuppressWarnings`), and a source placed in
  `edu.umd.cs.findbugs.annotations`. Use `@SuppressFBWarnings` with a bug type.
- `MatchXpath.GeneratedAnnotation`: an annotation whose name contains
  `Generated` anywhere but directly on a field, or on a local variable other
  than a resource or a pattern variable, so `jakarta.annotation.Generated` and
  `@GeneratedValue` on a getter as well. JaCoCo leaves the code that one with
  CLASS or RUNTIME retention marks out of the coverage minimum, so removing
  one may fail `make test` and `make coverage` next. An entity that uses JPA
  property access (`@Id` on the getter) cannot just drop a mapping annotation
  there, such as JPA's `@GeneratedValue` or Hibernate's `@Generated`: move
  the entity to field access, its mapping annotations onto the fields, or
  exempt that node in `checkstyle-xpath-suppressions.xml`.
- `MatchXpath.SuppressLint`: `@SuppressLint`, which Error Prone reads as
  `@SuppressWarnings`.
- `MatchXpath.Initializer`: an annotation named `Initializer`, from any package,
  which NullAway reads as marking an initializer method, so the fields it
  assigns count as initialized even if nothing calls it. Assign the field in the
  constructor, or declare it `@Nullable`.
- `RegexpMultiline.LogPlaceholder`: a conversion other than `%s`, `%n` and
  `%%` in the template literal of a `*f` call or of `logf` on `LOG` or
  Quarkus' `Log` (`%d`, `%,d`, `%.2f`, `%x`, `%S`, `%tY`). JBoss Logging
  formats it with the JVM's default locale, so under `ar-EG` a `%d` prints
  Arabic-Indic digits, which breaks grep and alerting on the line. Write `%s`
  where the value's `toString` is what the line should show: an `int` or
  `long` prints the same digits. Format any other value (`%.2f`, `%,d`, `%x`,
  `%S`, `%tY`) before passing it, with an explicit locale where the formatting
  takes one. Among the forms the rule does not read: a template held in a
  constant or a variable, or written as a text block; the rule's comment lists
  the rest.
- `IllegalImport.QuarkusLogStatic`: a static import of Quarkus' `Log`
  methods (`import static io.quarkus.logging.Log.infof;`), the wildcard
  included. `RegexpMultiline.LogConcatenation` and
  `RegexpMultiline.LogPlaceholder` read a call on `LOG` or on `Log`, so a
  call through such an import got past them. Import
  `io.quarkus.logging.Log` and call `Log.infof(…)`. An entry keyed
  `checks="IllegalImport"` covers this rule too: key it on the id it means.

`RegexpSinglelineJava.SystemLogger` now also reports `System::getLogger` and
whitespace around the dot. A file whose name only ends in `module-info.java`
(`Xmodule-info.java`) is now checked like any other.

`IllegalImport.SpotBugsSuppressWarnings` now reports the import of any
`SuppressWarnings` but `java.lang`'s, where it reported SpotBugs' deprecated
one only, so a suppression entry keyed on that id now exempts every such import
in the files it names: narrow it or drop it.
`MatchXpath.SuppressWarningsLiteral` now also reports `@SuppressWarnings("")`.
`MatchXpath.ToolNamedAnnotation` now also reports a project-declared annotation
named `NullUnmarked` or `Initializer`, which NullAway honours by its simple
name, also as the container of a repeatable annotation (measured for
`NullUnmarked`). A suppression entry keyed on that id now exempts those
declarations too in the files it names: narrow it or drop it.
A generated source directory Checkstyle reads, such as
`target/generated-sources/annotations`, may now fail `make lint`, `test`,
`coverage` and `install`, as generated code commonly carries a `*Generated*`
annotation; excluding it is the project's (docs/contract.md, Parent POM).

`RegexpSinglelineJava.LogMessageFormat`, `RegexpSinglelineJava.LocalDateNow` and
`RegexpSinglelineJava.LocalDateTimeNow` now also report a method reference
(`LOG::infov`, `LocalDate::now`) and whitespace around the dot.
`RegexpSinglelineJava.LogMessageFormat` also reports a static import of one of
Quarkus' `Log` `*v` methods (`import static io.quarkus.logging.Log.infov;`,
which `IllegalImport.QuarkusLogStatic` reports too) and a call with a comment
before its parenthesis. `LocalDate::now` and
`LocalDateTime::now` are reported wherever they stand, also where the reference
would take a zone or a clock: pass the argument in a lambda there. A type whose
name only ends in `LocalDate` or `LocalDateTime` (`OwnLocalDate.now()`) is no
longer reported by the two date rules.
`NoWhitespaceAfter` is new and reports whitespace after the dot of a qualified
name or a member select, which the formatter removes except after
`@formatter:off`.

`RegexpSinglelineJava.SystemLogger`, `RegexpSinglelineJava.ConsoleOutput`,
`RegexpSinglelineJava.LogMessageFormat`, `RegexpSinglelineJava.LocalDateNow`,
`RegexpSinglelineJava.LocalDateTimeNow`, `RegexpMultiline.LogConcatenation` and
`RegexpMultiline.LogPlaceholder` now also report type arguments between the dot
or `::` and the method name (`System::<Object>getLogger`,
`System.<Object>console()`, `IO.<Object>println(…)`,
`Throwable::<Object>printStackTrace`, `LOG::<Object>infov`,
`LocalDate::<Object>now`, `LOG.<Object>infof(…)`), which javac compiles
although the methods are not generic. Drop the type arguments and follow the
rule's message.

`make audit` (Maven) hands dependency-check the name of the variable that
holds the NVD key, `NVD_API_KEY`, instead of the key, so the Maven model, and
with it `help:effective-pom` and debug output, no longer carries it. In a git
work tree it now reads `.env.build` only when git ignores the file, and fails
before Maven otherwise: add `.env.build` to `.gitignore`; if the file is
tracked, also run `git rm --cached .env.build`, treat the committed key as
exposed and request a new one. Where git cannot answer (it refuses the
repository for its ownership, as in a container that runs as another user, or
it is not installed, whether or not the directory is a checkout), `make audit`
fails rather than read the file: pass the key as `NVD_API_KEY` there. A
`.env.build` with CRLF line endings now works whole, blank lines included. A
project that sets `<nvdApiKey>` in its own dependency-check configuration
deletes it: it takes precedence over the variable and puts the key back into
the model.

`dependency-check-suppression.xml` is optional: a project without
suppressions may delete an empty one. `make audit` passes the file as
`-DsuppressionFile` whenever it exists, in addition to the project's own
`<suppressionFiles>`; a run of the plugin outside `make audit` no longer
reads it unless given that argument. A project whose `<suppressionFiles>`
lists the root file drops that entry. One that sets the top-level
`<suppressionFile>` moves its file into `<suppressionFiles>`, since its
setting replaces the one `make audit` passes. A `-DsuppressionFile` in
`MAVEN_ARGS` no longer counts where the root file exists.

`make audit` now fails on every finding, scored or not, where it failed only
at a CVSS score of 7 or above (`dependency-check.failBuildOnCVSS`, default
`0`); so does a run of the plugin outside `make audit`. A project with a
backlog suppresses each finding with a reason in
`dependency-check-suppression.xml`, or sets
`dependency-check.failBuildOnCVSS` to `7` in the root pom's `<properties>`
while it works through them.

`make audit` runs dependency-check's `aggregate` goal: one report at the
root's `target/dependency-check-report.html` instead of one per module, every
module's findings in one run where a finding in one module used to skip the
modules after it, and no `make install` first for a module that depends on a
sibling. Repoint whatever collects the per-module reports, such as a CI
artifact path. The goal runs at the root with the root pom's
dependency-check configuration: a module's own
`dependency-check.failBuildOnCVSS` is no longer read, so move what a module sets
for the plugin to the root where it has a root equivalent. At the root,
`dependency-check.skip` now fails `make audit` (below); "Upgrading from v0.14.x"
covers it in a module.

`pmd-cpd.minTokens` must now be a whole number: a blank one fails `make lint`,
`test`, `coverage` and `install` at `validate`, naming the property.
maven-pmd-plugin fell back to its own default of 100 tokens on a blank value,
so CPD passed duplicates of 65 to 99 tokens. A blank value comes from an unset
shell variable behind `-Dpmd-cpd.minTokens=` in `MAVEN_ARGS`, an empty `-D` in
`.mvn/maven.config`, or an empty element in a pom; set the value, or drop the
override to keep the default 65.

A project's plugin-level `maven-enforcer-plugin` configuration no longer
reaches devkit's `environment` and `coverage-data` executions, nor the new
`cpd-tokens`, `devkit-pmd-ruleset`, `devkit-spotbugs-filters` and
`devkit-pmd-assert-names`; a project that relied on that redeclares the
execution by id.

`make coverage` (Java) now fails when it cannot search the project tree for
test reports (`node_modules` and `.git` aside), as a directory below the root
that you cannot read (a container's bind-mounted data directory, say) could
hide failing tests, and when a module's JaCoCo report exists but cannot be read
or reached. Move such a directory out of the project tree or make it readable.
`make kill` (Java) now fails, still running its compose step, when `pgrep`
fails or `ps` cannot read process commands at all, and no longer stops the JVMs
of a sibling checkout whose path is this one's plus a space (`app copy`). It
needs a procps or BSD `ps`: under busybox's, which takes no `-p`, it used to
find nothing, stop nothing and pass, and now fails every run.

The parent pins the gates' own skip switches: a module, `.mvn/maven.config`,
`MAVEN_ARGS` or CI job that sets `checkstyle.skip`, `checkstyle.skipExec`,
`spotbugs.skip`, `pmd.skip`, `cpd.skip`, `spotless.skip`,
`spotless.check.skip`, `license.skipAddThirdParty` or `maven.main.skip` (the
compiler's `skipMain`) now runs that gate. Exclude generated sources as
docs/contract.md's Parent POM section describes, or redeclare the plugin in
that module's pom with `<configuration><skip>true</skip></configuration>`
(Checkstyle, SpotBugs, Spotless, and PMD, which switches CPD off with it); that
section also has the route for license and for the compiler.

`make test` and `make coverage` now run the tests even when `skipTests`,
`maven.test.skip` or `maven.test.skip.exec` is set in `MAVEN_ARGS`,
`.mvn/maven.config` or a pom property, and `make lint` compiles the tests
even when `maven.test.skip` is. A module whose tests must not run sets
`<skipTests>true</skipTests>` in its own surefire `<configuration>` and
`jacoco.check.skip` to `true` in its `<properties>`; one whose integration
tests must not run sets `<skipITs>true</skipITs>` in its failsafe
`<configuration>`. A monolith that runs no test at all this way fails
`make coverage`. A module with classes and no tests that relied on
`skipTests` or `maven.test.skip` to pass `coverage-data` now fails it: it
sets `jacoco.check.skip` to `true` in its own `<properties>`, as
docs/contract.md's `coverage-data` describes. A module that opts its
integration tests in with `<skipITs>false</skipITs>` in its `<properties>`
moves that into its failsafe `<configuration>`, as a `-DskipITs=true` in
`MAVEN_ARGS` or `.mvn/maven.config` beats the property.

`make audit` now removes the reports of earlier runs and fails when
dependency-check writes none under `target/`, as under `dependency-check.skip`,
`<skip>`, a report template or an `outputDirectory` moved elsewhere. It counts
`dependency-check-report.<ext>` (HTML, XML, JSON, CSV or SARIF),
`dependency-check-jenkins.html`, `dependency-check-junit.xml` and
`dependency-check-gitlab.json`. A project that moved the output keeps the
report under `target/` and collects it from there.

`make gate`, `make hooks` and every git hook that `make hooks` (above)
refreshes now run under bash's privileged mode (`#!/bin/bash -p`): their own
shell imports no exported shell function and sources no `BASH_ENV`, and when
a function is exported each starts itself again without it before anything
else. An exported function named after a builtin the old removal called
(`declare`, `read`, `unset`) no longer keeps the others, nor ends a hook with
success before its gate. A readonly `git` function that `BASH_ENV` defines no
longer
reaches `pre-push`'s own shell either, so `pre-push` runs its gate there and
warns on `BASH_ENV`, where it used to stop. Each now refuses to run when a
shell starts it without that mode (`bash .git/hooks/pre-push`, or a hook
manager that runs a `.legacy` or `.old` copy through `bash`): run it by its
path, as git does and as the lines `make hooks` prints for a hook of your own
do, or with `bash -p`. That refusal catches an honest run without `-p`, not a
crafted environment (`docs/contract.md`, "Git hooks").

The parent now pins, and `make test` and `make coverage` force, gate
properties that each left a planted break passing. A project that sets
`surefire.rerunFailingTestsCount`, `failsafe.rerunFailingTestsCount`,
`surefire.timeout`, `failsafe.timeout`, `maven.compiler.outputDirectory`,
`license.fileTemplate`, `maven.compiler.debuglevel` or `cpd.ignoreAnnotations`
by any route (`MAVEN_ARGS`, `.mvn/maven.config` or a pom property) moves it
into the plugin's own `<configuration>`: `<rerunFailingTestsCount>` in
surefire's or failsafe's, `<forkedProcessTimeoutInSeconds>` in surefire's or
failsafe's, `<outputDirectory>` on the compiler's `default-compile` execution,
`<fileTemplate>` on license's `add-third-party` execution, `<debuglevel>` in
the compiler's own configuration (one without `lines` voids the line minimum's
check) and `<ignoreAnnotations>` in PMD's. A
module's own plugin-level `<fileTemplate>` (license) or compiler
`<outputDirectory>` is now beaten by the parent's execution-level literal: set
them inside `add-third-party` and `default-compile` (a license goal named on
the command line, and `aggregate-add-third-party`, read only a plugin-level
`<fileTemplate>`, where the module's own still applies).
`surefire.excludedEnvironmentVariables` and
`failsafe.excludedEnvironmentVariables` are forced empty by `make test` and
`make coverage`, so a module that needs one sets
`<excludedEnvironmentVariables>` in its plugin's `<configuration>`. Run
`make clean` once after the bump (as asked above): the compiler's output
directory and debug level are compiler arguments, and maven-compiler-plugin
does not recompile up-to-date classes for a changed argument, so a stale
`target/` passes what a clean build fails.

Every Java target now runs Maven 3.10.3 rather than 3.10.2; the first target on
a machine downloads and verifies it into the tools cache. Its launcher is
unchanged. The parent now runs maven-surefire-plugin and maven-failsafe-plugin
3.7.0 rather than 3.6.1, which start the forked test JVM directly rather than
through a shell and count disabled nested classes, aborted parameterized tests
and failing nested `@BeforeAll` methods differently, so a module's test totals
can change. A module that sets its own `<forkCount>0</forkCount>` now fails once
it has tests to run, since 3.7.0 refuses a non-blank `argLine` without a fork,
and the parent's is never blank: it forks instead (`<forkCount>` 1 or more). An
`argLine` that relied on shell expansion (`$VAR`, backticks) now reaches the JVM
literally, and one with unbalanced quotes fails. The parent pins their new
`runLastFailed` to `false`, so `-Dsurefire.runLastFailed` and
`-Dfailsafe.runLastFailed` change nothing. It also runs license-maven-plugin
2.10.1 rather than 2.10.0, and dependency-check-maven 13.1.0 rather than 13.0.0.
That release no longer fails on a Yarn v1 (Classic) `yarn.lock`: it skips it
with a log message, so such a project's JavaScript dependencies pass
`make audit` without a Yarn audit. It also no longer reads
`nvd.api.datafeed.startyear`. The Vaadin parent now pins Vaadin 25.3.10 rather
than 25.3.7, and its default Node stays v24.22.3; projects inheriting the
Vaadin parent regenerate their committed frontend files so
`check_frontend_deps` stays in step.

### Upgrading from v0.11.x

The Quarkus parent now pins Quarkus 3.40.2 (LTS) rather than 3.40.1.2. Its
platform BOM manages guava 33.7.2-jre rather than 33.6.0-jre, which fixes
CVE-2026-102554.

### Upgrading from v0.10.x

`check_frontend_deps` now verifies the SHA-256 of the two Vaadin jars it
reads, against `.devkit/java/checksums/checksums.sha256`, before parsing
them. On a mismatch, delete the jar from the local repository and rerun
`make install`; a repeat points at a tampered mirror or proxy. It also fails
on a frontend module whose `vaadin.version` is not the one devkit's Vaadin
parent pins, however it is set, because the file does not list that version's
jars. Inherit that parent and define no `vaadin.version`, or, off it, set
`vaadin.version` where the project sets it to the one the parent pins;
regenerate the frontend files, and drop any `-Dvaadin.version` from
`MAVEN_ARGS` and `.mvn/maven.config`.

`make tag` now refuses a git older than 2.36, devkit's stated requirement,
which it did not check before, and refuses a tag created without a signature
instead of pushing it. A consumer whose release machine runs an older git
upgrades it.

When `.git-blame-ignore-revs` at the project root is a regular file (not a
symlink), `make hooks` now sets `blame.ignoreRevsFile` to
`.git-blame-ignore-revs` in the clone's git config (leaving any existing
clone-local setting alone), and `make check` prints a `NOTE` when it is
unconfigured. Projects that keep `.git-blame-ignore-revs` run `make hooks`
once per clone after the bump. Once configured, `git blame` fails on checkouts
without `.git-blame-ignore-revs`; pass `git blame --no-ignore-revs-file`
there.

The parent now runs Checkstyle 14.5.0 rather than 14.4.0 and
flatten-maven-plugin 1.10.1 rather than 1.10.0. A check Checkstyle
14.5.0 changes can fail the build on code that passed before: a new
finding is fixed with the bump, or suppressed where the contract allows
it. The Vaadin parent now pins Vaadin 25.3.7 rather than 25.3.6, and its
default Node stays v24.22.3; projects inheriting the Vaadin parent
regenerate their committed frontend files so `check_frontend_deps`
stays in step.

### Upgrading from v0.9.x

Every Java target now runs Maven 3.10.2 rather than 3.10.0; the first target on
a machine downloads and verifies it into the tools cache. Its launcher now
parses `MAVEN_ARGS` itself: quotes group words and are removed, and wildcards
are no longer expanded, where 3.10.0's split it on whitespace and kept quotes
as they were. The parent now runs
Error Prone 2.53.0 rather than 2.51.0, NullAway 0.14.4 rather than 0.14.3,
flatten-maven-plugin 1.10.0 rather than 1.8.0, license-maven-plugin 2.10.0
rather than 2.7.1, and spotless-maven-plugin 3.12.0 rather than 3.10.4 (the
Eclipse formatter stays 4.41). Under `-Werror`, a check Error Prone 2.53.0 or
NullAway 0.14.4 adds or tightens can fail compilation on code that passed
before: a new finding is fixed with the bump, or suppressed where the contract
allows it. Run `make clean` once after the bump so stale classes are
recompiled.

The shared Checkstyle config now requires `final` on parameters and on local
variables that are never reassigned, and bans reassigning a parameter, so `make
lint`, `make test`, `make coverage` and `make install` fail on each form these
checks report:

- `ParameterAssignment`: reassigning a method, constructor or lambda parameter
  (a record's compact constructor may reassign its parameters).
- `FinalParameters`: no `final` on a method, constructor or `catch` parameter,
  a multi-catch's included. Methods without a body (abstract, native, and
  interface methods without one) and Java 22+ `_` parameters are skipped;
  lambda parameters and pattern variables are not checked.
- `FinalLocalVariable`: no `final` on a local or enhanced-for variable that is
  never reassigned. The variables of a classic `for` loop's initializer,
  try-with-resources resources, pattern variables and Java 22+ `_` variables
  are skipped.

None of the three has an id, so a suppression names the check in `checks`, a
regular expression searched in the check's class name, its package included:
write the check's name in full (`Final` alone also matches `NoFinalizer`). For
the same reason an entry the project already has whose `checks` expression
matches part of one of the three names (`Parameter`, `Variable` or `Final`, for
example) now exempts its files from the new checks it matches too: narrow it.

A parameter the code reassigns takes a local variable in its place, by hand:
`final` on it would not compile. Then add `final` across the repository in a
commit of its own, once the rest of this note's steps pass (for example with
the IDE's batch clean-up, then `make format` and `make lint`), list that
commit in `.git-blame-ignore-revs`, merge its pull request with a merge
commit (never squash or rebase: git silently ignores a hash missing from the
clone), and run `make hooks` per clone (from v0.11.0; run
`git config blame.ignoreRevsFile .git-blame-ignore-revs` in earlier releases)
so `blame.ignoreRevsFile` points at it. A project that wants to exempt its test
sources from `FinalLocalVariable` (or `FinalParameters`) adds an entry to its
`checkstyle-suppressions.xml` (each module's, on the parent's default), with
the lookaheads from [Maven configuration](docs/contract.md#maven-configuration):

```xml
<suppress checks="FinalLocalVariable"
          files="(?s)^(?!.*[\\/]src[\\/]main[\\/]java[\\/]).*[\\/]src[\\/]test(?!.*[\\/]src[\\/]main[\\/])[\\/]" />
```

With license-maven-plugin 2.10.0, a project's own `excludedLicenses` beside the
parent's allowlist no longer ends in the `ConcurrentModificationException`
2.7.1 threw, so the v0.6.x step that deleted it no longer applies. Excluding a
name the allowlist does not hold leaves a dependency that also has an allowed
name passing, and excluding an allowed name fails one under that name alone.

The Quarkus parent now pins Quarkus 3.40.1.2 (LTS) rather than 3.40.1.1. The
Vaadin parent now pins Vaadin 25.3.6 rather than 25.3.4 and Node v24.22.3
rather than v24.22.1; projects inheriting the Vaadin parent regenerate their
committed frontend files so `check_frontend_deps` stays in step.

`lint-md` now runs markdownlint 0.42 (from markdownlint-cli 0.50.1) rather than
0.41 (0.49.1), which can report new Markdown findings. The Python duplication
gate now runs jscpd 5.4.3 rather than 5.4.1; if clone token counts shift for an
accepted pair in `devkit.toml`, re-measure its `max-tokens` ceiling with the
bump.

In a uv project, devkit now requires uv 0.13.10 or later (fixing
GHSA-vjvj-3m3f-fgmm and updating the CPython 3.11 to 3.15 builds): `make
check`, `make install`, `make test` and `make audit` fail, naming that minimum,
on a `uv.lock` pinning an older uv or a pre-release of it. Require
`uv>=0.13.10` in the dev group and run `uv lock --upgrade-package uv` with uv
0.13.10 or later, then `make install`.

`make test`, `make coverage` and a bare `mvn verify` now fail on a module that
has classes but whose test run wrote no `target/jacoco.exec`, which used to
pass the coverage minimum unchecked
([Parent POM](docs/contract.md#parent-pom)). Run
`make clean` once after the bump: an execution-data file left by an earlier
run hides the failure locally that CI then shows. `make test` stops at the
first such module; `MAVEN_ARGS=--fail-at-end make test` lists, in one run,
those that do not depend on one another. The remedy depends on the module:

- no tests: add one, or set `<jacoco.check.skip>true</jacoco.check.skip>` in
  its own `<properties>` when it is meant to have none;
- tests that ran without the agent: put `@{argLine}` in the `argLine` or
  repair the surefire configuration;
- tests that are integration tests only: set `<skipITs>false</skipITs>` in
  its own maven-failsafe-plugin `<configuration>` (its integration tests then
  run in every `make test`), or redeclare the enforcer execution
  `coverage-data` in the module with `<skip>true</skip>`; `jacoco.check.skip`
  would also end its `make coverage` check;
- a `<skip>` on JaCoCo's `check` execution or plugin no longer exempts a
  module: set the `jacoco.check.skip` property instead.

`devkitw` is now revision 4: its fetch failures carry git's own message, and
where `PATH` holds a `timeout` command no later than git's directory it stops
a git command that runs past 300 seconds. Copy it with the bump
(`cp .devkit/devkitw devkitw`) and commit it; `make lint` fails until then
(`lint-devkitw`).

### Upgrading from v0.8.x

A Quarkus project can now inherit `devkit-quarkus-parent` instead of
`devkit-parent` ([Quarkus parent](docs/contract.md#quarkus-parent)): set the
root pom's `<parent>` artifactId and `<relativePath>`
(`.devkit/java/quarkus/pom.xml`), and keep the `<version>` in step with
`devkit.toml` as before. A module whose `<parent>` is the root then inherits
the Quarkus parent too; one that must not names `devkit-parent` itself
(contract, Quarkus parent). Before pinning a release older than this one,
move the project's poms back to `devkit-parent`: an older release's parent
check ignores a module on the Quarkus parent, and Maven would look it up
remotely. Adopting it, delete from the project:

- `quarkus.platform.version`, and the other `quarkus.platform.*` properties
  once nothing references them, and the import of `quarkus-bom`; a module on
  `devkit-parent` that needs the BOM moves to the Quarkus parent instead
  (contract, Quarkus parent);
- the quarkus-maven-plugin block, its `<executions>` included, and the
  `native` profile. Each application module sets
  `<packaging>quarkus</packaging>`, which binds the goals: a `jar` module that
  deleted its executions would silently lose the Quarkus build, so it keeps
  them. Aggregator roots stay `pom`;
- a pom-level `<skipITs>`: a module's own `<skipITs>true</skipITs>` beats the
  parent profile's `false`, so `-Dnative` would silently skip the integration
  tests.

Move the quarkus-maven-plugin's app-specific `<jvmArgs>` into the property
`jvm.args`, drop a module's own `quarkus-junit` test dependency (the parent
declares it), and remove the Quarkus entries from the project's dependency
update bot, which would propose a version the parent owns. Run `make clean`
once after the bump.

`make coverage` now fails on a failing or erroring test, which it used to pass,
and reports only what the run measured: a module the build did not reach is
left out, with a warning, instead of contributing its last report
([Scripts](docs/contract.md#scripts)).

A Vaadin UI module can now inherit `devkit-vaadin-parent`, which derives from
the Quarkus parent ([Vaadin parent](docs/contract.md#vaadin-parent)). Adopting
it:

1. Inherit it: set the pom's `<parent>` artifactId and `<relativePath>`
   (`.devkit/java/vaadin/pom.xml`, or `../.devkit/java/vaadin/pom.xml` in a
   module one directory below the root), and keep the `<version>` in step with
   `devkit.toml`.
2. A UI module of a multi-module project inherits it directly, not through the
   root: it declares its own `<groupId>` and restates the root's properties it
   needs (contract, Vaadin parent). Before pinning a release older than this
   one, move the project's poms back to `devkit-parent`, for the reason given
   above.
3. Delete from the project: the `vaadin.*` version properties, the
   `vaadin-bom` import, `vaadin-quarkus-extension`, the
   `-Xlint:-serial` and `-Xlint:-this-escape` appends, the Vaadin section
   of `spotbugs-exclude.xml`, and a module `pmd-ruleset.xml` that only dropped
   `ConstructorCallsOverridableMethod` together with the module pom's
   `maven-pmd-plugin` `<rulesets>` redeclaration that names it. Delete the
   `vaadin-maven-plugin` block of the `production` profile (the profile too if
   nothing else is left in it). Adoption may silence more than the project's
   own Vaadin section did: the parent's filter silences four patterns
   (`SE_NO_SERIALVERSIONID`, `SE_BAD_FIELD`, `SE_TRANSIENT_FIELD_NOT_RESTORED`
   and `MC_OVERRIDABLE_METHOD_CALL_IN_CONSTRUCTOR`), module-wide. A module
   whose sessions are serialized sets `excludeFilterFile` itself.
4. Remove the Vaadin entries from the project's dependency update bot, which
   would propose a version the parent owns.
5. Run `make clean` once after the bump: the compiler arguments changed.

`check_frontend_deps` reads the parent's `vaadin.version` and compares the
`@vaadin/*` versions of the frontend files with it, so a bump of devkit that
moves it fails the check when they drift, until the project regenerates its
frontend files.

devkit's parent check now also refuses a pom that sets
`devkit.spotbugs.filters` or `devkit.pmd.ruleset`, hooks of the derived
parents, and a project path containing `&`, `<` or `"`, which the Vaadin
parent's filtered PMD ruleset would carry unescaped into its XML (refused for
every project, so a module that adopts the Vaadin parent later does not
break): a consumer whose checkout path holds
one of those characters moves it, and a pom that sets either hook drops it.

`DEVKIT_MAVEN_MIRROR` is now an ordered list of base URLs, tried in turn
([Parent POM](docs/contract.md#parent-pom)). Unset, empty or blank, it no longer
means Maven Central only: the pinned Maven's download and `make check`'s pin
report try `https://maven.vptr.de/central`, then Google's mirror of Central,
then `https://repo.maven.apache.org/maven2`. A project whose network reaches one
of them changes nothing. To ask Central only, set
`DEVKIT_MAVEN_MIRROR=https://repo.maven.apache.org/maven2`; a network with its
own mirror keeps setting it, now optionally followed by fallbacks. A machine
that cannot reach `maven.vptr.de` pays up to about 10 seconds on the first Java
target of a fresh tools cache and about 15 seconds, at most 60, per
`make check`. A single-URL value works as before, except that `make check` skips
that mirror for the rest of its run once a lookup times out or gets no answer,
so the remaining pins land under "Could not check" at once.

SpotBugs now also runs find-sec-bugs 1.14.0 (`findsecbugs.version`), whose
security detectors report XML parsers open to external entities, path traversal,
server-side request forgery, weak cryptography and predictable randomness,
command and SQL injection, unsafe deserialization and log injection, at
SpotBugs' threshold (Low). `make lint`, `make test`, `make coverage` and `make
install` can fail on code that passed before. Each new finding is fixed, or
excluded as narrowly as it stands: in the module's `spotbugs-exclude.xml` by
pattern and class or method, or with `@SuppressFBWarnings` and a
`justification`. An exclusion of a whole pattern turns that check off for the
module, and one of the `SECURITY` category all of them. devkit's baseline
excludes `JAXRS_ENDPOINT`, which marks every JAX-RS method annotated `@Path` for
review rather than reporting a defect; a project that sets `excludeFilterFile`
itself adds `JAXRS_ENDPOINT` to its own filter. Expect `CRLF_INJECTION_LOGS` on
a call on `org.jboss.logging.Logger`, `org.jboss.logging.BasicLogger` or
Quarkus' `io.quarkus.logging.Log` that logs a value the analysis cannot trace to
a constant (devkit adds their methods as sinks), and `IMPROPER_UNICODE` on
`equalsIgnoreCase` and case conversions without a locale. The taint analysis
takes more heap and time: a project that hits the plugin's limits raises
`<maxHeap>` (512 MB by default) or `<timeout>`. A project that added
find-sec-bugs to its own SpotBugs configuration removes that declaration and any
`findsecbugs.version` property, which every Java target now refuses as a partial
migration; one that declares another detector in SpotBugs' `<plugins>` adds
`combine.children="append"` to that list; one that sets find-sec-bugs' sink
property `findsecbugs.injection.customconfigfile.CrlfLogInjectionDetector`
itself keeps the parent's value in it, joined with `:`. The parent check refuses
each otherwise, and says what to keep. It also refuses `combine.self="override"`
on the compiler's `<compilerArgs>` and `<annotationProcessorPaths>` and on
SpotBugs' `<plugins>` and `<configuration>`, which drops the parent's gates
whatever `combine.children` says, and a project path containing `:`, where
find-sec-bugs would silently not load: such a project drops the override, or
moves its checkout.

javac now also reports its `serial` and `this-escape` lint, which `-Werror`
turns into failures of the targets that compile (`make lint`, `make test`,
`make coverage` and `make install`, and an IDE build or a bare `mvn`): a
`Serializable` class without a `serialVersionUID` (an exception class included)
or with a non-transient field of a non-serializable type such as `List`, and a
constructor of a class open to subclasses that calls an overridable method or
hands `this` out. What newly fails:

- Test sources: SpotBugs does not analyse them and PMD's
  MissingSerialVersionUID is excluded. A package-private class gets no
  `this-escape`, which spares most JUnit classes; PMD's
  ConstructorCallsOverridableMethod still applies to test sources, and fires on
  a package-private test class whose constructor calls an overridable method.
- Code that passes only because SpotBugs is told to skip it: a
  `spotbugs-exclude.xml` entry or `@SuppressFBWarnings` for
  `SE_NO_SERIALVERSIONID`, `SE_BAD_FIELD` or
  `MC_OVERRIDABLE_METHOD_CALL_IN_CONSTRUCTOR`.
- A constructor that hands `this` to other code (`registry.add(this)`), which
  SpotBugs does not report.

Each is fixed, or suppressed at the site with `@SuppressWarnings("serial")` or
`@SuppressWarnings("this-escape")`, which devkit's Checkstyle allows. Only where
the construct is pervasive, as in a framework such as Vaadin (components are
`Serializable` by inheritance, and their constructors build the UI), or the code
cannot be annotated (generated sources: javac has no path exclusion), does the
module turn the lint off in its maven-compiler-plugin `<configuration>`, for the
lint it needs and no other. A module on devkit-parent or the Quarkus parent that
already excludes those SpotBugs patterns keeps them. A Vaadin module inherits
the [Vaadin parent](docs/contract.md#vaadin-parent), which appends both flags
(below) and excludes the patterns; any other module appends them itself:

```xml
<compilerArgs combine.children="append">
  <arg>-Xlint:-serial</arg>
  <arg>-Xlint:-this-escape</arg>
</compilerArgs>
```

Under `-Werror`, javac reports `serial` before `this-escape`: a class with both
fails on `serial` alone, and `this-escape` shows once that is clean, so expect
another round. The compiler does not recompile up-to-date classes for a changed
argument, so a `make lint` on an existing `target/` passes until `make clean`
runs once after the bump. The targets now print javac's warning with its file
and line.

A failing PMD or CPD check now prints each violation (rule, class and line;
each place of a duplicate) instead of a count and the report path. No consumer
action; a project script that calls `MVN_CMD` without `-q` now sees those two
plugins at WARN, which [Plugin checksums](docs/contract.md#plugin-checksums)
describes.

PMD now enforces more of its own rules, so `make lint`, `make test`, `make
coverage` and `make install` can fail on code that passed before, each violation
named by rule, class and line. Five excludes are gone, so
ConstructorCallsOverridableMethod, EmptyCatchBlock, CompareObjectsWithEquals and
PreserveStackTrace (a catch that throws a new exception without the caught one
as its cause) report again, and UnnecessaryLocalBeforeReturn is no longer
excluded (PMD 7 deprecates it for VariableCanBeInlined, which was already on;
PMD skips the deprecated rule, so dropping its exclude changes nothing, and
VariableCanBeInlined reports the construct).
The ruleset also no longer raises the thresholds of CognitiveComplexity,
CyclomaticComplexity and NPathComplexity, which now use PMD's defaults:
cognitive complexity 15, cyclomatic complexity 10 per method and 80 per class,
NPath 200 (PMD 7.17.0's defaults); TooManyMethods and TooManyFields keep their
40. A violation is fixed, or silenced at its place with
`@SuppressWarnings("PMD.<RuleName>")`. A Vaadin module, which calls setters
while building a view in its constructor, inherits the [Vaadin
parent](docs/contract.md#vaadin-parent), whose PMD ruleset drops
ConstructorCallsOverridableMethod beside the `-Xlint:-this-escape` it appends
(above). Any other module that must drop a rule uses the recipe in the
[Parent POM](docs/contract.md#parent-pom) section: its own `pmd-ruleset.xml`
references the parent's filtered copy of the kit's and excludes the rule, so
every other rule stays.

`make rebase` no longer pushes: after it, review the rebase (and run the gates)
and push with `git push --force-with-lease --force-if-includes` (if git
refuses it, fetch and integrate the remote branch, then push again). `make
branch` onto an existing branch now refuses when tracked files have uncommitted
changes, which the reset could discard. Where an untracked file is in the way
of the reset, it stops with the target checked out and nothing discarded (git
names the file): move or delete the file and run it again.

The import order now puts `jakarta.*` after `javax.*` (static imports first,
then java, javax, jakarta, org, com, the rest). A file importing `jakarta`
together with `org`, `com` or other packages outside `java` and `javax` changes
under `make format`, so `make lint`, `make test`, `make coverage` and `make
install` (Spotless checks at `verify`) fail on it until `make format` has run
once. Run it in a commit of its own, list that commit in
`.git-blame-ignore-revs`, merge its pull request with a merge commit (never
squash or rebase: git silently ignores a hash missing from the clone), and run
`make hooks` per clone (from v0.11.0; run
`git config blame.ignoreRevsFile .git-blame-ignore-revs` in earlier releases)
so `blame.ignoreRevsFile` points at it.

The shared Checkstyle config reports findings it did not before, so `make
lint` can fail on code that passed. Its rules are in
`java/config/checkstyle.xml`, and a `checkstyle-suppressions.xml` entry names
one by its id. Grep for what these report first.

New rules:

- `RegexpSinglelineJava.ConsoleOutput`: `System.out` and `System.err`,
  `FileDescriptor.out` and `err`, `System.console`, `IO.print`, `IO.println`
  and `IO.readln` (method references and static imports included), the
  no-argument `printStackTrace` and `dumpStack`. Log through
  `org.jboss.logging.Logger`, an exception as the Throwable argument.
- `RegexpSinglelineJava.SystemLogger`: `System.getLogger`, `System.Logger` and
  `System.LoggerFinder`, which need no import.
- `RegexpMultiline.NullableAnnotation`: a project-declared annotation named
  `Nullable` or `CheckForNull`.
- `IllegalImport.LogManager`: `java.util.logging.LogManager` and
  the JBoss `LogManager` and `Logger`, static and wildcard imports included.
- `IllegalImport.SpotBugsSuppressWarnings`: SpotBugs' own
  `SuppressWarnings`; use `@SuppressFBWarnings` with a bug type.
- `IllegalToken.ModuleImport`: `import module`.
- `AvoidStarImport` (it has no id): any wildcard import.
- `RegexpMultiline.SuppressWarningsAll`: `@SuppressWarnings("all")`;
  `RegexpMultiline.SuppressWarningsLiteral`: an argument that is not plain
  string literals (a constant, a concatenation, a comment inside).
- `RegexpMultiline.SuppressFbWarningsPattern`: `@SuppressFBWarnings` without a
  full bug type first; `RegexpMultiline.SuppressMatchType`: `SuppressMatchType`.
- `RegexpMultiline.NullUnmarked`: `@NullUnmarked`.
- `RegexpMultiline.NoPmd`: `NOPMD`.
- `RegexpMultiline.ToolNamedAnnotation`: a project-declared annotation named
  `*Generated*`, `*SuppressWarnings` or `*SuppressFBWarnings`, which JaCoCo or
  SpotBugs would honour.

Rules that report more than they did, the first three renamed (see the table
below):

- `RegexpMultiline.SuppressWarningsPmd`: besides `@SuppressWarnings("PMD")`,
  `"PMD.UnusedImports"` and `"PMD.DuplicatedCode"`, also
  `"PMD.UnnecessaryImport"`, an array wrapped over lines, a qualified name and
  an `@` followed by a space.
- `RegexpMultiline.CpdSuppression`: besides `CPD-OFF` and `CPD-ON`, also
  `CPD-START` and `CPD-END`.
- `IllegalImport.Nullable`: every `Nullable` or `CheckForNull` import but
  `jakarta.annotation.Nullable`, not only javax's.

- `IllegalImport.Logging`: besides `java.util.logging.Logger` and SLF4J, the
  whole Commons Logging package, `java.lang.System.Logger` and
  `java.lang.System.LoggerFinder`, static and wildcard imports included.
  Quarkus' `io.quarkus.logging.Log` is not banned.
- `RegexpMultiline.LogConcatenation`: also a message that follows the
  Throwable, chained literals, `.concat`, `MessageFormat.format`, text blocks,
  the `log` and `logf` methods with a level, and calls on Quarkus' static
  `Log`.
- `RegexpSinglelineJava.LogMessageFormat`: also `fatalv` and `logv`, and
  Quarkus' static `Log`.
- `SuppressWarningsNullAway`: also the alias `CheckNullabilityTypes`, an array
  wrapped over lines, a qualified name and an `@` followed by a space.
- `RegexpSinglelineJava.FullyQualifiedName`: also `tools.jackson`. It no
  longer reports a package-like name that never reaches a type (`java.io.tmpdir`
  in a string, a variable named `org`).

`_` is accepted as the name of an unused lambda parameter, catch parameter,
local or pattern variable. A Javadoc or comment that mentions
`@SuppressWarnings`, `@SuppressFBWarnings` or `@NullUnmarked` fails the
suppression rules, which read comments too: write the name without the `@`.
Removing a project's own JaCoCo-excluding annotation (`*Generated*`) that
`ToolNamedAnnotation` now reports puts the code it marked back into the
coverage check, so `make coverage` may fail next. `jakarta.annotation.Nullable`
has no `@Target`, so it sits on declarations only: a type-use `@Nullable`, such
as `List<@Nullable String>`, has no equivalent. Drop it, and annotate a
declaration only where the declaration itself may be null. A main class that
must print (a command-mode or CLI entry point) takes a per-file `ConsoleOutput`
suppression. A project whose tests print, or capture log output through a log
manager, may exempt its test sources from the console-output rule or from
`IllegalImport.LogManager` in its `checkstyle-suppressions.xml` (each module's,
on the parent's default); the lookaheads keep a package path or an ancestor
directory of the checkout named `src/test` from exempting a main source below
`src/main/java` (the comment in `java/config/checkstyle.xml` lists the limits):

```xml
<suppress id="RegexpSinglelineJava.ConsoleOutput"
          files="(?s)^(?!.*[\\/]src[\\/]main[\\/]java[\\/]).*[\\/]src[\\/]test(?!.*[\\/]src[\\/]main[\\/])[\\/]" />
<suppress id="IllegalImport.LogManager"
          files="(?s)^(?!.*[\\/]src[\\/]main[\\/]java[\\/]).*[\\/]src[\\/]test(?!.*[\\/]src[\\/]main[\\/])[\\/]" />
```

These rule ids are renamed. A suppression entry keyed on an old id silently
stops matching, so the finding it suppressed fails the build until the entry is
renamed:

| Old id | New id |
| ------ | ------ |
| `RegexpSinglelineJava.SuppressWarningsPmd` | `RegexpMultiline.SuppressWarningsPmd` |
| `RegexpSinglelineJava.SuppressWarningsPmdUnusedImports` | `RegexpMultiline.SuppressWarningsPmd` |
| `RegexpSinglelineJava.SuppressWarningsPmdDuplicatedCode` | `RegexpMultiline.SuppressWarningsPmd` |
| `RegexpSinglelineJava.CpdOff` | `RegexpMultiline.CpdSuppression` |
| `RegexpSinglelineJava.CpdOn` | `RegexpMultiline.CpdSuppression` |
| `IllegalImport.Javax.Annotation.Nullable` | `IllegalImport.Nullable` |

A renamed entry can cover more than before: one renamed from any of the three
PMD ids now covers all four PMD forms, one from `CpdOff` or `CpdOn` all four
CPD markers, and `IllegalImport.Nullable` every `Nullable` or `CheckForNull`
import.
Check that each is still needed, and keep its `files` narrow. A `sun.*` import
that the old `IllegalImport.Javax.Annotation.Nullable` reported now reports
`IllegalImport.Sun`. An entry keyed on a check name rather than an id,
`checks="RegexpMultiline"`, now also covers every suppression ban (an entry like
that lets `@SuppressWarnings("PMD")` pass): re-key it on the id it meant, e.g.
`id="RegexpMultiline.LogConcatenation"`. The suppression bans run at Checker
level, so an entry in `checkstyle-xpath-suppressions.xml` cannot reach them;
such an entry moves to `checkstyle-suppressions.xml`.

`SuppressWarningsNullAway` keeps its id and its `src/test` exemption (its
pattern now also catches the alias, wrapped arrays, a qualified name and an `@`
followed by a space).

In a uv project, devkit now requires uv 0.13.6 or later, which includes the
security floor for the eMudhra emSign CA incident ([PSF
advisory](https://discuss.python.org/t/information-for-python-users-regarding-emudhra-emsign-ca-certificate-security-incident/109576)):
uv embeds its own CA bundle, which certifi does not reach; 0.13.4 drops the
affected root, emSign ECC Root CA - G3, from it (GHSA-hq85-5cpj-mr62), and
0.13.5 also rejects a chain through the compromised intermediate keys. `make
check`, `make install`, `make test` and `make audit` fail, naming that minimum,
on a `uv.lock` pinning an older uv or a pre-release of it. The floor covers
uv's own downloads only, and only while uv uses its embedded bundle (not a
system store or `SSL_CERT_FILE`): `make audit`'s pip-audit trusts the `certifi`
`uv.lock` pins, and certifi 2026.10.18 and later lack that root, so `make audit`
now also fails on a `uv.lock` pinning an older certifi (or a pre-release of
2026.10.18), and on a `.venv` that does not match `uv.lock`. The certifi floor
protects only while neither `REQUESTS_CA_BUNDLE` nor `CURL_CA_BUNDLE` is set
(either replaces certifi's bundle; `docs/contract.md`, "make audit", names the
other limits). First, raise a
`[build-system]` cap of `uv_build` below 0.13, which now warns, to `<0.14`.
Then require `uv>=0.13.6` in the dev group (0.13.6 is also the first uv that
downloads CPython 3.14.10, 3.15.2, 3.13.18, 3.12.16 and 3.11.18) and run `uv
lock --upgrade-package certifi` and `make install`, with that uv or later (`uv
--version`): one older than 0.13.5 lacks some or all of uv's CA protections
above, and that one relock answers both the uv floor and the certifi floor.

The parent now runs Checkstyle 14.4.0 rather than 14.3.0,
maven-enforcer-plugin 3.7.0 rather than 3.6.3, JaCoCo 0.8.16 rather than
0.8.15, and Surefire and Failsafe 3.6.1 rather than 3.6.0. A check Checkstyle
14.4.0 tightens fails the build on code that passed before: a new finding is
fixed with the bump, or suppressed where the contract allows it. The Vaadin
parent pins Vaadin 25.3.4 and its default Node, v24.22.1, so a project that
generated its frontend files at 25.3.3 regenerates them (`check_frontend_deps`
fails until it does), and its frontend build installs that Node.

### Upgrading from v0.7.x

`devkitw` (revision 3) carries devkit's release key,
`SHA256:YJ2Fd7DJs457P73/i3q0Q5uHKM9z6X2wcz/pbj14+/8`, which signs every
release tag; v0.1.0 through v0.7.0 were re-signed with it at their same
commits. Copy `devkitw` with the bump: a wrapper of revision 2 refuses
every tag on a cache miss, whichever version it pins, so a project that stays
on an older release copies it too; a checkout already in the cache keeps
working. A remote that mirrors devkit re-syncs its `v*` tags with force (`git
fetch --force --tags` or equivalent).

In a uv project, devkit now runs only its own copy of the uv `uv.lock`
pins, never a `uv` on `PATH`, and keeps a copy per platform and set of
hashes the lock records for that uv (and per libc and pointer width of
`python3`), not per version ([uv
projects](docs/contract.md#uv-projects)). After the bump, run `make install`
once on each machine: `make check`, `make test` and `make audit` fail,
naming it, until then, and a CI job that runs any of them on a restored
`.venv` runs `make install` first. `make test` also fails, with uv's report, on
a `.venv` that drifted from `uv.lock` (a package installed or removed behind
uv's back, a `uv.lock` changed since `make install`, or a workspace member's
or a packaged root's `pyproject.toml` touched, as uv then rebuilds the editable
member): run `make install`. A project whose `[tool.uv] cache-keys` name a git
commit or a source-file glob has uv rebuild it after every new commit or
matching edit, so `make test`, `make gate` (which runs on the commit) and CI's
test step fail until `make install`: run it after each commit or edit, or drop
the cache key. The check judges `.venv` against `uv.lock`, not `uv.lock`
against `pyproject.toml`; `make install` and CI's install step catch a stale
lock. The install needs python3's venv and pip even where a uv of the pinned
version is on `PATH`: a CI image that provided only uv adds them (`python3-venv`
on Debian and Ubuntu). pip still fetches the uv wheel from the index its own
configuration names, and installs only a wheel whose sha256 `uv.lock` lists: a
network that reaches PyPI only through a mirror, or has uv only on a private
index, sets `index-url` in `pip.conf` or `PIP_INDEX_URL`; putting uv on `PATH`
no longer works around it. Behind a TLS-inspecting proxy, pip also needs its own
`cert` setting (`pip.conf` or `PIP_CERT`): a uv on `PATH` may have had its own
trust configuration. The old copies in
`${XDG_CACHE_HOME:-$HOME/.cache}/devkit/uv` are unused by v0.8.x: once no
project on the machine pins an older devkit, and while no devkit run is in
progress, `chmod -R u+w "$d" && rm -rf "$d"` removes them, with `d` set to that
directory. A cache hit is not re-verified, so `devkit/tools` is not restored
from a shared CI cache.

The anchored-match gate now parses with `.venv`'s Python, the CPython
`.python-version` pins, so a newer `python3` put first on `PATH` only for
that gate can go. A file that only a Python newer than the pin parses now
fails `make lint`: fix it, or exclude it with a
`[[python.anchored-match.excluded]]` entry. `make check` now fails on a
`.python-version` older than 3.11, and `make lint` on a `.venv` whose
Python is: raise it with `requires-python`, then `uv lock` and `make
install`.

devkit now requires uv 0.12.23 or later, the version its fixtures prove:
`make check`, `make install`, `make test` and `make audit` fail, naming that
minimum, on a `uv.lock` pinning an older uv or a pre-release of it. Require
`uv>=0.12.23` in the dev group, then `uv lock` and `make install`.

Every `[[python.duplication.accepted]]` entry now needs `max-tokens`, a
ceiling on the tokens jscpd reports for the pair's clones, so duplication
that grows between an accepted pair fails `make lint` instead of passing
under the old entry ([uv projects](docs/contract.md#uv-projects)). `make
check` fails on an entry without it; `make lint`, once its earlier gates
pass, names each pair's total: copy it in, and check that the entry's
`reason` still describes what that figure covers. A pair later measuring
below its ceiling passes with a note to lower it.

`make audit` in a uv project now also queries OSV (api.osv.dev), which a
network allowing only PyPI must open. It takes longer (about half a minute
on a 100-pin lock) and can now fail on advisories PyPI did not list. An
advisory with no fixed release, or one that does not apply, is accepted in
`devkit.toml` with a `[[python.audit.accepted]]` entry (package, advisory id
or alias and a reason; the contract has the details).
`make audit` needs a pip-audit with `--locked`, `--format json` and `--aliases`
in the dev group (devkit's fixtures pin 2.10.1): a project pinning an older one
that lacks one of them fails both runs with exit status 2, and upgrades it with
`uv lock --upgrade-package pip-audit`, then `make install`. It also needs a uv
whose `uv export` has `--format pylock.toml`, as the minimum above does.
`make audit` now
audits every package `uv.lock` pins for the runtime dependencies, whatever its
environment marker says about the auditing machine: an advisory against a
dependency only another platform installs (e.g. one restricted by
`sys_platform == "win32"`) now fails a Linux run too until it is upgraded or
accepted, and the same `devkit.toml` passes or fails alike on every machine.

`make test` in a uv project now runs every pytest session with
`--cache-clear` and a temporary `COVERAGE_FILE`, so a stale `.pytest_cache`
(`--lf`, `--sw`, `config.cache` values, `.pytest_cache/d/`) or `.coverage`
(`--cov-append`) steers no run, and it writes no `.coverage`: a project that
wants a report adds `--cov-report=html` (or `xml`) to its pytest `addopts`.
Every make target now ignores a `MODULES`, `COVERAGE_FLOOR`,
`FRONTEND_DIR` or `JAVA_VERSION` inherited from the environment (a uv
project still passes an inherited `JAVA_VERSION` to its recipes), as it
already did `PROJECT_ROOT`: CI or a project that supplied one that way sets
it in the Makefile with `:=`, never reading the variable's earlier value
(`?=` leaves it empty when the environment sets the variable; `+=` and
`MODULES := $(MODULES) x` take the environment's). An empty `COVERAGE_FLOOR`
fails `check` and `test`, an empty `JAVA_VERSION` fails every Maven target,
an empty `FRONTEND_DIR` skips the frontend pin check silently, and a
`MODULES` left empty in a workspace is caught by `make check` only. A
`MAKEFLAGS` or `GNUMAKEFLAGS` in the environment carrying `MODULES=x` counts
as a command-line value, and a `MAKEFILES` file's assignment as a makefile
one; `make gate` clears all three. A command-line `make VAR=value` still
counts, except under `make gate` and `pre-push`: `gate.sh` clears
`MAKEFLAGS`, so `make gate MODULES=x` or `make -e gate` reaches the inner
make as inherited and is ignored there.

`make gate` now refuses to record HEAD from the bump on. Run `make hooks` to
refresh the git hooks, so `pre-push` also warns; `make check` warns that the
hooks are stale until then. Both act when git ignores a file pytest reads in a
project with a tracked root `pyproject.toml`: `pytest.toml`, `.pytest.toml`,
`pytest.ini`, `.pytest.ini`, `pyproject.toml`, `tox.ini`, `setup.cfg`,
`.coveragerc` or `.coveragerc.toml` in a directory holding a tracked
`pyproject.toml` or above one, a `conftest.py` in or above such a directory,
or below one outside `.venv`, other virtual environments and the directories
pytest skips by default, a test module (`test_*.py`, `*_test.py`) below one
under the same exceptions, or a `pyvenv.cfg` or `conda-meta/history` in a
directory that holds tracked files. Committing or removing the file restores
the record. Both also count `PYTEST_PLUGINS`, `PYTHONOPTIMIZE`,
`COVERAGE_RCFILE` and `COVERAGE_FORCE_CONFIG` being set; unsetting them
restores it. The exact rule is in [Git hooks](docs/contract.md#git-hooks).
A clean filter on a tracked file stops the record too: a `filter` attribute
naming a driver with `filter.<driver>.clean` or `.process` configured, git-lfs
included, because git reads such a file through the filter and the filter can
hide an edit; so does the `ident` attribute, which collapses `$Id: ... $` to
`$Id$`. `pre-push` then runs its gate. A gitlink without a `.gitmodules`
entry (an embedded repository added with `git add`) stops it as well, because
git cannot list its filters: add the `.gitmodules` entry or run
`git rm --cached <path>`. A replace ref (`refs/replace/`) no longer hides an
edit from the record. `make gate` also unsets git's local environment
variables for the stages, `GIT_CONFIG_COUNT` and its keys and values
included: a `safe.directory` supplied only that way is lost to them, and a
stage such as `lint-secrets` can fail on dubious ownership under `make gate`
where `make lint-repo` passes. Set it in the global or system git config.

`make gate` and every git hook now remove every shell function they inherit
before they run anything, so an exported function (`export -f`, or a
distribution's profile script) no longer replaces git in their screens or a
command in a recipe they run. A recipe that calls an exported function fails
under `make gate`, `pre-commit` and `pre-push` where `make test` still finds
it: source the file that defines it in the recipe, or put a command on `PATH`.
`make gate` also no longer records HEAD while `BASH_ENV` is set, since bash
sources it in every recipe: `env -u BASH_ENV make gate` records. Once
`make hooks` (above) has run, the hooks remove the functions too, and
`pre-push` warns on `BASH_ENV` and runs its gate under a function it could not
remove.

The parent now manages `com.github.spotbugs:spotbugs-annotations` at the
SpotBugs version it runs (`spotbugs.version`), in scope `provided`. A
consumer that depends on it drops the `<version>` (and any property behind
it) and the `<scope>` from that dependency; a literal version or scope it
keeps, or one behind a property of another name, overrides the parent's. A
property of its own named `spotbugs.version` must go: the parent owns that
name now, and `parent_check` fails every Maven target, naming it, until the
property is removed. The managed scope also reaches a declaration that keeps
its `<version>` but has no `<scope>`, and copies other dependencies bring in.
The annotations and their `jsr305` leave the runtime classpath and the
packaged artifacts with no edit, but `provided` is not transitive: a module
(or a downstream user) that got `@SuppressFBWarnings` through another module
stops compiling with "package edu.umd.cs.findbugs.annotations does not
exist". Each module that uses the annotations declares the artifact itself
(no version, no scope), or the root pom declares it once in its
`<dependencies>` so every module inherits it.

A multi-module project that kept one `checkstyle-xpath-suppressions.xml` at
the root, which was read from Maven's working directory, moves its entries
into each module's own file: each module now reads it from its own
directory. A project that overrides the checkstyle plugin's
`<propertyExpansion>` sets
`org.checkstyle.google.suppressionxpathfilter.config=${maven.multiModuleProjectDirectory}/checkstyle-xpath-suppressions.xml`
beside its suppression key to keep the root file, as
`tests/fixtures/java-multimodule/pom.xml` does for
`checkstyle-suppressions.xml`; leaving the key out falls back to Maven's
working directory, the old behaviour.

The license allowlist gains these names, so a consumer's own appended
`<includedLicense>` entries for them become redundant and may be dropped:
`Apache License Version 2.0`, `Apache 2.0`, `Apache 2`,
`Eclipse Public License 2.0`, `Eclipse Public License, Version 2.0`,
`GNU General Public License, version 2 with the GNU Classpath Exception`,
`GNU General Public License, version 2, with the Classpath Exception`,
`GNU LESSER GENERAL PUBLIC LICENSE, Version 2.1`,
`CDDL + GPLv2 with classpath exception`,
`Universal Permissive License, Version 1.0` and `UPL-1.0`.

These entries in a project's own files are now redundant and can go:
`project.build.sourceEncoding` and `project.reporting.outputEncoding` in the
root pom (the parent sets both to `UTF-8`); a `<suppress
checks="AbbreviationAsWordInName" files=".*IT\.java$"/>` in
`checkstyle-suppressions.xml`, if it covered nothing but the `*IT` class
names (the shared Checkstyle accepts them); the line exempting test sources
from the `@SuppressWarnings("NullAway")` ban (the shared config exempts
`src/test` itself); a class-level `@SuppressWarnings("NullAway")` on a test
class, if it covered nothing but fields Mockito, JUnit's `@TempDir`,
`@Inject` or Quarkus' `@InjectMock` and `@InjectSpy` inject; a
`THROWS_METHOD_THROWS_RUNTIMEEXCEPTION` match in `spotbugs-exclude.xml`,
unless the project sets `excludeFilterFile` itself (devkit's
`java/config/spotbugs-baseline.xml` excludes it, read before the module's
own); and `%test.quarkus.jacoco.report=false` in `application.properties`
(surefire and failsafe set it). A removal that was hiding something else
fails the build loudly. The parent's system property outranks
`application.properties`, so a project that relies on quarkus-jacoco's own
report sets `quarkus.jacoco.report` to `true` in its own
`<systemPropertyVariables>`.

`lint-secrets` now reads the whole history of files `.gitattributes` marks
`-diff` or `binary` (their text content; a path gitleaks' default allowlist
names, such as `*.png`, is still skipped, and gitleaks may still skip content
it detects as binary) and what merge commits change against git's re-merge
(not octopus merges), ignores textconv drivers in that history scan, and
needs git 2.36 or later. Developer machines (the `pre-commit` and `pre-push`
hooks run `lint-secrets` through `make lint-repo`) and CI images (Ubuntu 22.04
ships git 2.34.1) with an older git fail it with
`ERR [git] fatal: unknown value for --diff-merges: remerge`. Once the history
holds a merge, the scan also needs write access to `.git/objects`: git writes
the re-merge's objects there, and a read-only object store fails the gate with
`ERR [git]`. Run [`make lint-secrets`](docs/contract.md#repository-gates)
after the bump and triage new findings as before, recording the fingerprint
exactly as printed: a file that conflicted in a merge carries `b/` before its
path, which a path pattern in `.gitleaks.toml` also sees, and some merge
findings print no commit (the contract lists when, #189). Re-anchor existing
`^`-anchored path patterns there, allowlist `paths` and rule `path`s alike, to
`^(b/)?`.

The parent now runs Error Prone 2.51.0 rather than 2.50.0, and NullAway
0.14.3 rather than 0.14.2. Under `-Werror`, a check either release adds or
tightens fails the build on code that passed before: a new finding is fixed
with the bump, or suppressed where the contract allows it.

### Upgrading from v0.6.x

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
([Plugin checksums](docs/contract.md#plugin-checksums)). No action is needed. A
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
[Plugin checksums](docs/contract.md#plugin-checksums)). The hashes are trust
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

In a Maven project ([Parent POM](docs/contract.md#parent-pom)), the shared PMD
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
`includedLicenses` ([Parent POM](docs/contract.md#parent-pom)): a dependency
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
newline ([uv projects](docs/contract.md#uv-projects)). Fix it with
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

### Upgrading from v0.5.x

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
of `mvn`. From v0.7.0 no target runs `./mvnw` (see "Upgrading from v0.6.x"),
so a project upgrading straight to v0.7.0 or later may keep the jar; the
step still helps where its own scripts run `./mvnw` with `MAVEN_ARGS`. Run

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
[Parent POM](docs/contract.md#parent-pom) lists, so a downstream project,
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
POM](docs/contract.md#parent-pom)). Building again no longer helps.
A dependency under "Business Source License" or "Server Side Public License"
now fails the license check too: the parent's list wrapped inside those two
names, so they never matched.

### Upgrading from v0.4.x

v0.5.0 has `lint-md` read exactly one markdownlint configuration per file
and its `extends` chain (see
[Repository gates](docs/contract.md#repository-gates)). Besides the version
bump:

1. Move markdownlint settings kept anywhere else into the project's
   `.markdownlint.jsonc` or a `[markdown.profiles]` profile. v0.4.x merged
   beneath the configuration a `.markdownlintrc` in the project root or
   above it, `/etc/markdownlintrc`, `/etc/markdownlint/config` and, without
   a `.markdownlint.jsonc`, a root `.markdownlint.json`, `.yaml` or `.yml`;
   v0.5.0 ignores them. A file a configuration `extends` must be JSONC too.
2. Run `make hooks` to refresh the git hooks, so `pre-push` skips a HEAD
   that `make gate` verified; `make check` warns until then.

### Upgrading from v0.2.x

v0.3.0 adds the repository gates `lint-pins`, `lint-decisions`,
`lint-secrets` and `lint-md` to `make lint`, and `format-md` to `make format`
(see [Repository gates](docs/contract.md#repository-gates)). Besides the
version bump, make `make lint` pass them:

1. Add a digest to every container image the project names, as
   `<repository>:<tag>@sha256:<64 hex>`. To find one, run
   `docker buildx imagetools inspect <image>:<tag>`, or `docker pull
   <image>:<tag>` and then
   `docker inspect --format '{{index .RepoDigests 0}}' <image>:<tag>`.
2. Pin every workflow action to its full commit SHA with the release as a
   comment: `uses: owner/repo[/path]@<40 lowercase hex> # vX.Y.Z`. An
   action with no `vX.Y.Z` release is vendored as a `./` action or
   pinned through a tagged fork.
3. Declare the namespaces of the images the project publishes itself in
   `devkit.toml`, as `[pins] first-party = ["<namespace>", ...]`; their
   tags may stay unpinned.
4. A project that keeps `docs/decisions.md` now has to follow its entry
   format: `## ADR-<digits>` headings, one `**Status:** Accepted` or
   `Proposed` per active entry, retired entries under `## Superseded`, and
   a `**Guard:**` for every `**Premise:**`. Once an active `cascade` guard
   names a `trigger: tag:<tag>`, CI checks out the full history with its
   tags (`fetch-depth: 0`), since a shallow clone fails.
5. Check out with full history in every CI job that runs `make lint`
   (`actions/checkout` with `fetch-depth: 0`): `lint-secrets` fails on a
   shallow clone.
6. Run `make lint-secrets` and triage what it finds in the history: remove
   and rotate a real secret, then record its fingerprint, like a false
   positive's, in `.gitleaksignore`.
7. Make `make lint-md` pass: `make format-md` fixes what markdownlint can;
   wrap long lines by hand, exclude files in `.markdownlintignore`, add
   a `.markdownlint.jsonc` that extends devkit's profile, or give a subtree
   its own profile in `devkit.toml` (`[markdown.profiles]`).
8. Provide Node.js 22.22.2 or later with npm in CI, e.g.
   `actions/setup-node` with `node-version: "22"` and `check-latest: true`
   (without it, an older cached 22.x can win), pinned like every other
   action.

It also adds the [git hooks](docs/contract.md#git-hooks): run `make hooks`
once per clone; `make check` notes it until then.

### Upgrading from v0.1.x

v0.2.0 moves the values v0.1.x hardcoded for its first consumers into the
project, and the Maven gate configuration into devkit's parent POM.
Following only the error messages can turn CI green with those values
silently dropped, so take every step:

1. Bump `version` and `commit` in `devkit.toml`; the root pom's
   `<parent><version>` follows in step 4.
2. A project with a frontend adds `[frontend.min-pins]` to `devkit.toml`.
   v0.1.x enforced `react-router = "7.15.0"` and `dompurify = "3.4.16"`
   itself; carry those over unless the project has decided otherwise. An
   empty table declares none.
3. Add `checkstyle-project.xml` at the project root. v0.1.x's shared config
   carried the rules `IllegalImport.UlidCreator`, `IllegalImport.RestAssured`
   and `RegexpSinglelineJava.JoinFetchCollection`. A project that relied on
   them copies them in from the v0.1.x tag's `java/config/checkstyle.xml`
   with their ids unchanged, so its existing suppressions keep applying, and
   trims JoinFetchCollection's field list to its own entities. For those
   suppressions to apply, the file carries the `SuppressionFilter` on
   `${org.checkstyle.google.suppressionfilter.config}`, as
   `tests/fixtures/java-monolith/checkstyle-project.xml` does. A project
   without such rules commits an empty `<module name="Checker"/>`.
4. Adopt the [parent POM](docs/contract.md#parent-pom); v0.2.0 requires
   it, and every target that runs Maven fails until the root pom inherits
   it as the contract shows.
   - Root pom: add the `<parent>` block and keep the pom's own `<groupId>`.
     Delete the gate plugins' configuration and activation (compiler,
     surefire, failsafe, license, dependency-check, SpotBugs, PMD,
     Checkstyle, JaCoCo, Spotless), their tool-version properties (the
     parent check fails while any remain), `pmd-cpd.minTokens` if it is
     65, and the four `org.jacoco` entries in `<dependencyManagement>`.
     Keep the project's own plugins, BOMs, profiles and dependencies.
   - Modules: JaCoCo keeps only its `<excludes>`; its executions come from
     the parent, and coverage minima other than the defaults become
     `jacoco.check.lineMinimum` and `jacoco.check.branchMinimum`. Keep
     `nullaway.annotated.packages`.
   - An Error Prone exclusion inside the old `<compilerArgs>` (e.g.
     `-XepExcludedPaths:.*/generated-sources/.*`) moves to
     `<error-prone.extra.args>`; checkstyle `<sourceDirectories>` and PMD
     `<excludeRoots>` stay as they are.
   - Keep `checkstyle-suppressions.xml` in every module, the root included,
     and `spotbugs-exclude.xml` in every module with classes; or, for one
     suppressions file at the root, override checkstyle's
     `<propertyExpansion>` as `tests/fixtures/java-multimodule/pom.xml`
     does.
   - Add the `jdk.compiler` lines to `.mvn/jvm.config` if they are missing.

   The parent runs `checkstyle-project.xml` as execution `project`, so the
   pom declares none. Checkstyle's `failsOnError` is gone, so `make lint`
   now prints the violation itself.
5. Diff `mvn help:effective-pom` before and after, with `NVD_API_KEY` not
   exported: the effective pom would print it. Besides path spellings,
   expect only these differences: the `<parent>`; the parent's new
   properties; the checkstyle execution `project`; SpotBugs' execution id
   `default` → `spotbugs-check` (both present means a partial migration);
   no `failsOnError`; dependency-check no longer under `<build><plugins>`;
   the JaCoCo executions also on a pom-packaged root; and surefire's
   `<includes>` gone, so its defaults (`Test*`, `*Test`, `*Tests`,
   `*TestCase`) apply.
6. Make sure `python3` is 3.11 or later.

To roll back, restore the previous `version` and `commit`, and the poms'
previous build configuration, since v0.1.x has no parent POM for Maven to
read: the cached old checkout is relinked offline, and v0.1.x ignores the
extra TOML table.
