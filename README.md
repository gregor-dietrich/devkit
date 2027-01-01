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
comes with [upgrade steps](#upgrading)), and a cached checkout works
offline. The cache is read-only: a change to shared tooling is made and
released in devkit, never edited inside a project. The wrapper fails closed: it
never falls back to another version and refuses a fetched commit that differs
from the pin, is not on devkit's `main`, or is named by a tag devkit's release
key did not sign.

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
3. adds `/.devkit` to `.gitignore` (a uv project also `/.venv` and the
   build output `make clean` is to remove: `*.egg-info/` and `/dist/`, or
   `/<member>/dist/` for a workspace member that builds in place; a Maven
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
[repository gates](docs/contract.md#repository-gates), over the
whole repository, then, even when one failed, the language gates.
Requirements: git (2.36 or later), GNU make,
ssh-keygen (OpenSSH 8.1 or later), bash as `/bin/bash`, and python3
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
every Java target runs that Maven, never `mvn` on `PATH`. The plugins and
dependencies Maven downloads do not follow `DEVKIT_MAVEN_MIRROR`: where
Central's rate limit (429) fails a CI job, also give Maven a mirror of Central
that you trust, for example with the input `mvn-mirrors` of
`actions/setup-java` (v6.2.0 or later). `make audit` also
needs pnpm in a Maven project that commits a `pnpm-lock.yaml`, as one on the
Vaadin parent does by default, and, in every Maven project, curl and access to
`github.com` (once, for the pinned osv-scanner) and
`osv-vulnerabilities.storage.googleapis.com` (on every run), and to
`api.deps.dev` in one with a `FRONTEND_DIR`. Windows is not targeted.

On a fresh clone, run any `make` target once: a bare `mvn`, an optional
`./mvnw` or an IDE's Maven import fails until the wrapper has created
`.devkit`.
"Non-resolvable parent POM … devkit-parent" (a Quarkus consumer's message
names `devkit-quarkus-parent`) means `.devkit` is missing or points at
another pin: run `make check`.

## Upgrading

A project bumps by editing `version` and `commit` in `devkit.toml` and,
in a Maven project, the root pom's `<parent><version>` (the version without
the `v`), which is usually the whole diff. The commit is the one the tag
points at, which for an annotated tag is the peeled `^{}` entry. The line to
take is the one named exactly `refs/tags/vX.Y.Z^{}`, since a ref such as
`refs/tags/x/refs/tags/vX.Y.Z^{}` matches the pattern too:

```sh
git ls-remote <url> 'refs/tags/vX.Y.Z^{}'
```

If the release changed `devkitw`, the project also copies the new wrapper;
`make lint` fails until it does.

A release whose contract changes comes with upgrade steps, in the file named
after the release line before it. For a bump that crosses several lines, read
every file from the project's own line up to the target, oldest first, before
acting: a later one can replace a step of an earlier one. A line without a file
has no steps of its own.

- [Upgrading from v0.16.x](docs/upgrade/from-v0.16.x.md)
- [Upgrading from v0.15.x](docs/upgrade/from-v0.15.x.md)
- [Upgrading from v0.14.x](docs/upgrade/from-v0.14.x.md)
- [Upgrading from v0.13.x](docs/upgrade/from-v0.13.x.md)
- [Upgrading from v0.12.x](docs/upgrade/from-v0.12.x.md)
- [Upgrading from v0.11.x](docs/upgrade/from-v0.11.x.md)
- [Upgrading from v0.10.x](docs/upgrade/from-v0.10.x.md)
- [Upgrading from v0.9.x](docs/upgrade/from-v0.9.x.md)
- [Upgrading from v0.8.x](docs/upgrade/from-v0.8.x.md)
- [Upgrading from v0.7.x](docs/upgrade/from-v0.7.x.md)
- [Upgrading from v0.6.x](docs/upgrade/from-v0.6.x.md)
- [Upgrading from v0.5.x](docs/upgrade/from-v0.5.x.md)
- [Upgrading from v0.4.x](docs/upgrade/from-v0.4.x.md)
- [Upgrading from v0.2.x](docs/upgrade/from-v0.2.x.md)
- [Upgrading from v0.1.x](docs/upgrade/from-v0.1.x.md)

## Working on devkit

- [docs/gating-devkit.md](docs/gating-devkit.md): how devkit gates itself, and
  what each dependency bump takes. The gates it gives its consumers are in
  [docs/contract.md](docs/contract.md).
- [docs/releasing.md](docs/releasing.md): the release procedure, patch releases
  included.
