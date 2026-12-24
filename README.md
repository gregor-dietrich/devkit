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

[docs/gating-devkit.md](docs/gating-devkit.md) describes how devkit gates
itself and what each dependency bump takes. The gates it gives its consumers are
in [docs/contract.md](docs/contract.md).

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
in the file that names the release before it (`docs/upgrade/from-v0.13.x.md` for
v0.14.0): a pull request merged while the release was being prepared can have
filed its steps under the new release's own name, where a consumer bumping to it
does not look, and a tagged file cannot be corrected.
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
`devkit.toml` does not pin the release yet
([Gating devkit itself](docs/gating-devkit.md)).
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
the tag, `commit` the peeled commit the tag names (as for a
[consumer's bump](#upgrading)). The forge's weekly Renovate run opens that
pull request (`renovate.json`); the snippet makes the same change by hand when
it should not wait. It takes the highest release-shaped `vX.Y.Z` tag on the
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

### A patch release from an older tag

When consumers need a fix without what else `main` holds by then, the release is
built on the last tag rather than on `main`'s tip. Where the section above says
the merged `main`, this route means the release commit:

1. Land the fix on `main`, as any change.
2. Branch from the tag (`git switch --no-track -c release-X.Y.Z vX.Y.W`),
   cherry-pick the fix, re-record the checksums if it needs that
   ([Gating devkit itself](docs/gating-devkit.md)), and check that its upgrade
   steps are in the file that names the tag's release line. The release commit
   comes last.
3. On the release commit, run `make gate`, which includes the java part there,
   `make audit` and `make check-versions`, and review all of
   `git diff vX.Y.W HEAD`. Do it here: with `main` merged in, CI no longer tests
   the tree that ships, and the pull request no longer shows this diff. Amend
   the release commit with what this finds, since a commit on top would not be
   tagged, and repeat the step. Then note the commit's full hash.
4. Merge `main` into the branch, never rebase it: a rebase replaces the release
   commit. The result is `main` with the release's version. In that merge
   commit, say in that upgrade file which steps this release already brought.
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
