# devkit consumer contract (v0.16.0)

The interface between devkit and a project that uses it. Every file in
devkit is written against this page; change it here first.

## What a consumer commits

| File | Role |
| --- | --- |
| `devkitw` | Verbatim copy of devkit's `devkitw`; never edited in the project |
| `devkit.toml` | The pin (`[devkit]`) and the project values devkit's scripts read (below) |
| `Makefile` | Profile variables, the two includes, project-only targets |
| `pom.xml` | Maven: the root pom inherits devkit's parent POM or a parent derived from it (Quarkus, Vaadin), with a `<groupId>` of its own and `maven.compiler.release` (see Parent POM) |
| `.mvn/jvm.config` | Maven: the `jdk.compiler` exports and opens Error Prone needs (see Parent POM) |
| `mvnw`, `.mvn/wrapper/maven-wrapper.properties` | Maven, optional: the Maven wrapper, of any distribution type, for an IDE or a bare build; no devkit target runs it (see Parent POM) |
| `checkstyle-project.xml` | Maven: the project's own Checkstyle rules, at the root (see Maven configuration) |
| `checkstyle-suppressions.xml` | Maven: the project's Checkstyle exemptions, in every module, the root included; required (`<suppressions/>` when none) |
| `spotbugs-exclude.xml` | Maven: the project's SpotBugs exclusions, in every module with classes; required (an empty `<FindBugsFilter/>` when none) |
| `pmd-ruleset.xml` | Maven, optional: a module's own PMD ruleset that drops a rule of devkit's, beside the module's pom (see Parent POM) |
| `checkstyle-xpath-suppressions.xml` | Maven, optional: the project's Checkstyle XPath exemptions, in any module, read from that module's directory (see Parent POM) |
| `dependency-check-suppression.xml` | Maven, optional: the project's dependency-check suppressions, at the root, for findings only dependency-check reports; `make audit` passes it on when it exists (see Scripts) |
| `pyproject.toml` | uv: the package, or a virtual workspace root (no `[project]` table) whose members are the packages; its `dev` dependency group lists ruff, pytest, pytest-cov, vulture, pip-audit and uv, and `[tool.vulture]` sets `paths` (see uv projects) |
| `.python-version` | uv: the CPython version, `major.minor` or `major.minor.patch`, 3.11 or later |
| `uv.lock` | uv: committed; `make install` syncs `.venv` from it and never rewrites it |
| `.gitignore` entry `/.devkit` | The link `devkitw` creates; a uv project also ignores `/.venv`, and a Maven project that keeps its NVD key in `.env.build` ignores that file (see Scripts); `make clean` removes a Maven project's `logs`, `node_modules` and `src/main/frontend/generated`, and a uv project's `dist` and `*.egg-info`, only when git ignores these directories (see Scripts and uv projects) |
| `docs/decisions.md` | Optional: the project's decisions log, whose entry format `lint-decisions` checks (see Repository gates) |
| `.gitleaks.toml` | Optional: the project's gitleaks configuration, read by `lint-secrets` (see Repository gates) |
| `.gitleaksignore` | Optional: the fingerprints of gitleaks findings the project has triaged, read by `lint-secrets` |
| `.markdownlint.jsonc` | Optional: the project's markdownlint configuration, at the root; a `[markdown.profiles]` entry names another one per subtree (see Repository gates) |
| `.markdownlintignore` | Optional: the Markdown files `lint-md` skips, at the root |
| `.git-blame-ignore-revs` | Optional: revisions for `git blame` to ignore, configured per clone by `make hooks` (see [Git hooks](#git-hooks)) |

```toml
[devkit]
url = "https://git.vptr.de/gregor/devkit.git"
# mirror = "https://github.com/<owner>/devkit.git"   # optional, when url is unreachable
version = "v0.16.0"
commit = "<40-hex commit the tag resolves to>"

# Required when FRONTEND_DIR is set; an empty table declares none.
[frontend.min-pins]
"some-package" = "1.2.3"
# quote names containing @, / or .: "@scope/name" = "1.2.3"

# Optional: SPDX licenses npm packages may have beyond devkit's list (Scripts).
[frontend.licenses]
allowed = ["Python-2.0"]

# Optional, one per npm package accepted under another license.
[[frontend.licenses.accepted]]
package = "@example/forms"             # package and license as make audit prints them
license = "UNKNOWN"
reason = "our own package, from a private registry"

# Optional, one per unused method a Maven project accepts (Unused methods).
[[java.unused-methods.accepted]]
method = "com.example.Clock#fixedForTests(java.time.Instant)"   # as the error line prints it
reason = "tests set the clock through it"

# Optional, one per module of a Maven project that make audit leaves out.
[[java.audit.skipped]]
module = "com.example:test-fixtures"   # groupId:artifactId, as the error line prints it
reason = "test data only, never shipped"

# Optional, one per advisory a Maven project accepts on a package.
[[java.audit.accepted]]
package = "com.example:lib"            # groupId:artifactId
id = "GHSA-xxxx-xxxx-xxxx"             # or the CVE id, as make audit prints them
reason = "why it does not apply"

# Optional: the image namespaces the project publishes, and further YAML
# files lint-pins reads as workflows (Repository gates).
[pins]
first-party = ["registry.example/my-team"]
# extra = ["docs/probes/*.yml"]

# Optional: subtrees lint-md checks with a markdownlint configuration of
# their own instead of the project's (Repository gates).
[markdown.profiles]
".claude" = ".claude/.markdownlint.jsonc"
".agents" = ".claude/.markdownlint.jsonc"

# Required in a uv project: what the copy-paste gate scans (uv projects).
[python.duplication]
paths = ["src", "tests"]          # the Python files git lists under these
# min-tokens = 50                 # optional, a positive integer
# ignore = ["**/migrations/**"]   # optional jscpd --ignore globs, no commas

# Optional, one per duplicated file pair the project accepts.
[[python.duplication.accepted]]
files = ["src/a.py", "src/b.py"]   # the same file twice for a clone within one file
max-tokens = 120                   # ceiling on the pair's clone tokens
reason = "why this duplication is deliberate"

# Optional, one per function the project accepts an anchored regex match in.
[[python.anchored-match.accepted]]
file = "src/a.py"                  # project-relative
function = "parse_line"            # as the error line names it, or "<module>"
reason = "why the input cannot carry a newline"

# Optional, one per Python file the gate neither parses nor scans.
[[python.anchored-match.excluded]]
file = "src/fixtures/py2.py"       # project-relative, one file
reason = "why the file is not scanned"

# Optional, one per pip-audit advisory the project accepts (make audit).
[[python.audit.accepted]]
package = "some-package"           # as pip-audit reports it (uv.lock names it), any PEP 503 spelling
id = "GHSA-xxxx-xxxx-xxxx"         # the advisory's id or one of its aliases
reason = "why the advisory does not apply, or has no fix"
```

```make
PROJECT      := my-app
JAVA_VERSION := 25
MODULES      := app-api app-gui       # empty for a monolith
FRONTEND_DIR := app-gui               # optional; empty when there is none
DEVKIT := $(shell ./devkitw path)
ifeq ($(DEVKIT),)
$(error devkitw failed; see its message above)
endif
include .devkit/make/common.mk
include .devkit/make/java-maven.mk
# project-only targets follow (dev, build, release, password, ...)
```

## `devkitw`

- `./devkitw path` (also the default with no argument) prints the absolute
  path of the pinned devkit checkout, fetching it on first use into
  `${XDG_CACHE_HOME:-$HOME/.cache}/devkit/<commit>/`, and points the
  project's `./.devkit` symlink at it. No network when cached. A changed pin
  renames a new link, made in a temporary `.devkit.XXXXXX/` beside it, over the
  old one, so a parallel `make` always finds one; where `mv` has neither `-T`
  nor `-h`, `ln -sfn` replaces it, which on some systems leaves a moment
  without a link. The cached checkout is read-only, and the pinned `version` is
  recorded with it. The fetch starts no automatic git maintenance or gc,
  whatever git's configuration says.
- `devkitw` carries a `# devkitw revision N` line; devkit raises N, once
  per release, whenever the file changes, and `lint-devkitw` fails while a
  project's copy is older than the pinned commit's.
- It fails closed, with one line naming the cause, on: missing or malformed
  `devkit.toml`, a `url` or `mirror` with a character outside printable ASCII
  (messages name both, and an escape in one must not reach a terminal or a CI
  log; the line does not show the value), a `version` that is not a release
  tag's form (`X.Y.Z`, optionally prefixed `v` and followed by `rcN` or `-rcN`,
  without leading zeros), fetched commit ≠ `commit`, a `commit` that is not an
  ancestor of the same remote's `main`, a tag that is not an annotated tag
  of `commit`, named `version` and signed by devkit's release key, a cache
  hit whose recorded version ≠ `version`, a reachable `url` that serves no
  tag `version` or no `main` (it does not fall back to the mirror then), a
  reachable `url` that serves both but whose fetch fails ("fetch from … failed",
  no mirror fallback either), every remote unreachable or without them, no
  `ssh-keygen` of OpenSSH 8.1 or later, a `.devkit` that exists and is not
  a symlink, a `.devkit` link it cannot create or replace, and a cache it cannot
  create or write ("cannot write the cache …", with the last 2000 bytes of the
  failing command's own message, or its exit status; "cannot move the fetched
  devkit into …" for the last step). Where the cache fills up earlier, during
  the fetch or the signature check, the line may instead name a failed fetch, or
  be the failing command's own. It never falls back to another version. A fetch
  failure's line carries git's own message for it: at most the last 2000 bytes
  of what git wrote to stderr, on that one line, each run of ASCII control
  characters (line ends included) and spaces becoming one space, each byte
  0x80-0x9F (a C1 control to an 8-bit terminal) replaced too, along with the
  rest of the UTF-8 character it is part of (U+0080-U+009F, but also printable
  ones such as `€`, `ß` or a curly quote; outside valid UTF-8, non-ASCII bytes
  next to it may go too), trimmed, and `git fetch exited N` when nothing is
  left. A fetch that GNU's or uutils' `timeout` stopped (below) reads `timed out
  after 300 seconds` first, in place of `git fetch exited 124`; one that
  busybox's stopped carries the shell's own note (such as `Terminated`) after
  what git wrote. When every remote tried failed, the line names each with its
  own message, separated by semicolons. A fetched tag that is not a tag of a
  commit is named as such, with its remote. Where `ssh-keygen` fails for another
  reason than a bad signature, the line is "ssh-keygen failed verifying tag …"
  with its first message.
- A cache miss verifies the tag with `ssh-keygen -Y verify` (principal
  `devkit-release`, namespace `git`) against the allowed-signers line
  `devkitw` carries. It reads no git signing configuration and needs no gpg.
  A cache miss needs the running UID to have a passwd entry, which
  `ssh-keygen` requires (a container run with an arbitrary `-u` UID); a hit
  does not.
- git never prompts, and runs no credential helper or askpass program: an
  HTTPS remote's credentials come from git configuration such as
  `http.<url>.extraHeader`, or from `~/.netrc`, and a remote that rejects
  them counts as unreachable. ssh runs in batch mode unless the
  environment sets `GIT_SSH_COMMAND` or `GIT_SSH`, or the user's or system's
  git configuration sets `core.sshCommand`. The one git picks then brings its
  own prompting and timeouts, within the 300 seconds below. An empty variable
  counts as unset, and with an empty `core.sshCommand` the default stands. The
  fetch runs in a repository under the cache, so it does not read a
  `core.sshCommand` in the project's own `.git/config` or one included for the
  project's directory (`includeIf "gitdir:…"`). It also drops git configuration
  passed through the environment (`GIT_CONFIG_COUNT`, `git -c`).
- A dead connection does not hang a fetch: HTTPS aborts below 1000
  bytes/s for 20 seconds, and the default ssh command gives up on a connect
  after 10 seconds and on a server that stops answering its keepalives
  within about half a minute. A server that keeps answering while git
  stalls, or keeps sending at 1000 bytes/s or more, is bounded only where
  `PATH` holds a `timeout` command (GNU coreutils, uutils, busybox) no later
  than the directory `git` comes from: `devkitw` then stops each git command
  of the fetch after 300 seconds, whatever ssh command runs and the
  time at its prompt included. A miss whose `url` and `mirror` both stall
  then fails within about 15 minutes: a fetch and an `ls-remote` from `url`,
  then a fetch from `mirror`. The stop ends git alone: a process git started
  (its ssh, its HTTPS helper and what they run) may outlive it, and a server
  may keep sending to that process. busybox's `timeout` does not stop a git
  that ignores SIGTERM, as one does when `devkitw` was started with that
  signal ignored. Without such a `timeout` command the fetch is not bounded.
- Two things are trusted. The release key decides which tags are releases;
  `main` on the remote that answers (`url`, or `mirror` when `url` is
  unreachable) decides which commits may be. A pinned commit needs both. The
  release key signs devkit's release tags and nothing else: a signature binds
  commit, type, tag name and namespace, not the repository. Past the first
  copy at adoption, which is trusted on first copy, a new release key reaches
  a project only in a `devkitw` that a release signed by the previous key
  delivered; a rotation release carries both keys' lines, every existing
  `v*` tag is re-signed with the new key at its same commit (so pinning back
  keeps working), and a consumer bumps through that release: a wrapper that
  knows only the old key refuses a tag signed only by the new one. Limits: a
  checkout cached by an older `devkitw` is not re-checked; a project's copy
  of `devkitw` predating the signature check accepts any tag on `main`, and
  one predating the `main` check accepts any tagged commit; a project's copy at
  a higher revision than the pinned one's passes `lint-devkitw` whatever else it
  holds, the release key it trusts included, because a project pinned back to an
  older release keeps its newer wrapper and devkit's own tree runs ahead of its
  pin, so only the project's review guards against an edited copy; a signature
  does not stop a tag's deletion; the tools `devkitw` runs (`git`, `ssh-keygen`,
  `timeout`, `sed`, `grep`, `head`, `tail`, `cut`, …) come from `PATH`; the
  user's own ssh command runs against the host `devkit.toml` names; and a pin
  chosen to evade `lint-devkitw` brings its own gates, so only the wrapper's own
  checks hold against it.
- Every cache devkit fills under `${XDG_CACHE_HOME:-$HOME/.cache}/devkit/`
  (the checkout, and the tools below) is read-only, its directories
  included, so that an edit through `.devkit` or the cache fails instead of
  changing every project's gates. To remove one, as a message may ask, make
  it writable first: `chmod -R u+w '<dir>'; rm -rf '<dir>'`. Limits: this stops
  an accident, not a process of the same user, which can make an entry writable
  again, nor root (a root container, say), which a mode does not stop, and a
  cache hit is not re-verified. On a CI runner whose `HOME` persists between
  jobs (on the host rather than in a fresh container per job), any job can
  change what a later job's gates run, through these caches as through `~/.m2`
  or the user's git configuration; give each job its own `HOME`, and `chmod -R
  u+w` it before removing it. An entry cached by an older devkit keeps writable
  directories until it is removed. Nothing removes an entry a bump supersedes,
  nor the `.tmp.*` stage a fetch leaves when it is killed outright (SIGKILL, an
  OOM kill, a power loss); such a kill, or a signal `devkitw` does not catch
  (SIGQUIT), can also leave a `.devkit.XXXXXX/` in the project, which `/.devkit`
  does not ignore and which can be deleted. To reclaim the space, remove the
  whole cache with the recipe above, applied to
  `${XDG_CACHE_HOME:-$HOME/.cache}/devkit`, while no devkit run on the machine
  is in progress; each project's next run fetches what it pins again, the
  checkout needing the network and `ssh-keygen`. Removing a single entry is safe
  on the same terms, but "not pinned here" is not "unused": another project on
  the machine may pin it. A backslash in the
  cache's path fails `make lint` and `make format`, as Node refuses it in the
  markdownlint closure's module path; one that `/bin/sh`'s `echo` reads as an
  escape (dash's `\c`, `\t`, …) also fails every Maven run, as the pinned
  Maven's `bin/mvn` passes its own path through `echo`.
- It reads only the `[devkit]` table, one `key = "value"` per line; every
  other table in `devkit.toml` belongs to devkit's scripts.

## Make

A uv project's `Makefile` has the same shape as the Maven one under
[What a consumer commits](#what-a-consumer-commits):

```make
PROJECT        := my-tool
MODULES        := packages/core packages/app   # uv workspace members; empty for a single package
COVERAGE_FLOOR := 90                           # percent, required
DEVKIT := $(shell ./devkitw path)
ifeq ($(DEVKIT),)
$(error devkitw failed; see its message above)
endif
include .devkit/make/common.mk
include .devkit/make/python-uv.mk
# project-only targets follow
```

- The consumer includes `common.mk` and exactly one language file,
  `java-maven.mk` or `python-uv.mk`, through the link, `.devkit/make/...`,
  never as `$(DEVKIT)/make/...`: `include` splits on spaces, so a cache
  path containing one would break. The `ifeq ($(DEVKIT),)` guard stays,
  since it is what reports a failed `devkitw`.
- `make/common.mk` sets `PROJECT_ROOT` to `$(CURDIR)`, so an inherited
  environment value never wins, not even under `make -e` (a command-line
  `PROJECT_ROOT=...` still does, and so does a project's own line after the
  include). Likewise a `MODULES`, `FRONTEND_DIR` or
  `JAVA_VERSION` inherited from the environment does not count as such
  (`python-uv.mk` does the same for `COVERAGE_FLOOR`, `java-maven.mk` for
  `FRONTEND_DIR` and `JAVA_VERSION`, so a uv project's recipes still see an
  inherited `JAVA_VERSION`): a project that omits one gets it empty, while a
  command-line value and `make -e` still count (not under `make gate`,
  below). A `MAKEFLAGS` or `GNUMAKEFLAGS` in the environment that carries
  `MODULES=x` counts as a command-line value, and a `MAKEFILES` file's
  assignment as a makefile one; `make gate` clears all three. Write the
  profile lines with `:=`, as the skeletons do, and never read the variable's
  earlier value: `?=` leaves the value empty when the environment sets the
  variable, and `+=` or `MODULES := $(MODULES) x` take the environment's
  value (`MODULES += a` with `MODULES=b` inherited yields `b a`). An empty
  `COVERAGE_FLOOR` fails `check` and `test`; an empty `JAVA_VERSION` fails
  every Maven target (`scripts/lib/mvn_checked.sh`); an empty `FRONTEND_DIR`
  means no frontend, so its checks are skipped and nothing fails: set it in
  the Makefile with `:=`; a `MODULES` left empty in a workspace is caught by
  `make check` only. `common.mk` strips `MODULES` of the
  blanks a trailing comment leaves (`java-maven.mk` strips `FRONTEND_DIR` and
  `JAVA_VERSION`), and exports `PROJECT_ROOT PROJECT JAVA_VERSION MODULES
  FRONTEND_DIR COVERAGE_FLOOR ONLY DEVKIT` to every recipe. In a Maven project
  `JAVA_VERSION` is the JDK major Maven must run on, exactly, a plain number
  (`25`): `check` and every lifecycle build enforce it (see Parent POM).
- `make/common.mk` sets `SHELL := /bin/bash`, so recipes (devkit's and the
  project's) and every `$(shell ...)` expanded after the includes run under
  non-interactive bash on every machine: bash 3.2 on macOS, and it sources
  `$BASH_ENV` first. A plain `SHELL` assignment before the includes is
  replaced; a project that needs another shell sets it directly after the
  includes, before any `$(shell ...)` it affects, or on the command line. A
  sub-make whose `Makefile` does not include `common.mk` keeps `/bin/sh`.
  `.SHELLFLAGS` stays make's default. `make gate` and every installed git
  hook import no exported shell function and pass none on, so an exported one
  reaches none of the recipes they run (see [Git hooks](#git-hooks)).
- Targets: `common.mk` owns `help`, `check`, `check-devkit`, `check-hooks`,
  `hooks`, `gate`, `gate-makefiles`, `lint-repo`, `lint-devkitw`,
  `lint-recipes`, `lint-pins`, `lint-decisions`, `lint-secrets`, `lint-md`,
  `format-md`, `branch`, `rebase`, `tag`, `untag`. `gate-makefiles` is internal:
  it prints the makefiles make read, for `make gate` and `pre-push`.
  `java-maven.mk` owns `check-java`, `install`, `lint`, `lint-code`, `format`,
  `test`, `coverage`, `audit`, `clean`, `kill`. `python-uv.mk` owns
  `check-python`, `install`, `lint`, `lint-code`, `format`, `test`, `audit`,
  `clean`.
  None defines project-only targets.
- `tag` signs and pushes a release tag at the tip of origin's default branch.
  A tag is `X.Y.Z`, optionally prefixed `v` and followed by `rcN` or `-rcN` (no
  leading zeros); anything else, `REVISION` included, is refused. `REVISION`,
  when set, is the tag, and there is no prompt. The suggestion is the highest
  such tag with its rc number, or else its patch, incremented, and none without
  one. Tags are ordered by git's version sort of the whole name, so a
  `v`-prefixed tag ranks above any bare one: a project keeps to one prefix.
  Before the prompt, and under `REVISION` too, it refuses unless HEAD is the tip
  as the remote reports it now and the working tree is clean, untracked files
  included, and refuses when `git status` fails or prints anything on stderr (a
  directory it cannot read, a failing filter, an unreadable exclude file),
  repeating what it printed with each control character but the line end, and
  each byte 0x80-0x9F with the UTF-8 character it is part of, replaced by `?`;
  of a submodule whose working tree it cannot read, or whose object store lacks
  a blob, `git status` says nothing (only `git fsck` in the submodule finds the
  latter), both accepted limits. Its `git status` takes `make gate`'s overrides:
  no fsmonitor hook and no untracked cache (either can hide an edit or a new
  file), no optional index lock and no replace refs. It leaves out the rest of
  that check on purpose: the assume-unchanged and skip-worktree screen and the
  clean-filter and `ident` screen and the throwaway-index read (the tag binds
  committed objects, the tip of origin's default branch, so an edit they would
  find is not in it), and the unset of all of git's local environment variables
  (the status and the tag run in the same environment, and no fetch sets them;
  three are dropped, see [Repository gates](#repository-gates)). First
  of all, before touching the network, it refuses a git older than 2.36 or whose
  version it cannot read. Once tagged, it refuses a tag without a signature
  block (a signer that exited 0 without signing; the block is checked for, not
  verified): that tag is deleted again where git can delete it, and nothing is
  pushed. The push sends only that tag, by its full ref, so a branch of the same
  name does not matter and no followed tags go along; after a failed push the
  local tag is deleted again too, and `make tag` says origin may hold the tag
  anyway. Where the local tag cannot be deleted, `make tag` says so and names
  the command. `untag` offers the highest such tag, an rc before its final, and
  no default without one; it refuses a name that is not release-shaped, and
  refuses ("nothing deleted") when `git ls-remote` cannot read origin's tags,
  before it deletes anything; it compares the names `git ls-remote` returns
  whole, so a ref ending in `refs/tags/<tag>` is not that tag. It deletes the
  tag on origin first, sending no followed tags along and whatever
  `push.recurseSubmodules` says, and then the local one, which it keeps when the
  push fails. Where the local tag cannot be deleted, it says so and names the
  command.
- `branch` prompts for a target and a source (default
  `refs/remotes/origin/main`, offered as `origin/main`), fetches, and creates
  the target at the source, or resets an existing one (local or only on origin)
  to it. A source naming a ref is used by its full name; one naming more than
  one ref (a local tag or branch `origin/main` beside the remote-tracking
  branch), a ref or name that is no commit (a tag of a tree, `^main`), a name
  that names nothing and one git prints any other warning about (a reflog date
  older than the log) are refused ("Refusing the source X; no branch changed."),
  before any branch changes and with any warning git prints shown first (with
  the same replacement as `tag`'s), whatever `core.warnAmbiguousRefs` says, so
  type a name in full; an exact `refs/...` ref is taken as it is (by its commit
  where a tag of that full name exists). Any other source (a SHA, `HEAD~1`,
  `:/text`, a detached `HEAD`) is resolved to its commit where you stand, before
  `branch` checks out the target, so `HEAD~1` is the parent of the commit you
  are on, not of the target's tip. Before a reset it refuses while tracked files
  have uncommitted changes, or `git status` (run with `--untracked-files=no`,
  and with `make gate`'s overrides: no fsmonitor hook, no untracked cache, no
  optional index lock, no replace refs) fails or prints anything on stderr (a
  tracked directory it cannot read, a failing clean filter, an unreadable
  exclude file; it repeats git's lines with the same replacement as `tag`'s),
  and, through `git reset --keep`, where an untracked file is in the way; of a
  submodule whose working tree it cannot read, or whose object store lacks a
  blob, `git status` says nothing, both accepted limits. An edit an
  assume-unchanged or skip-worktree entry hides passes that check; measured with
  git 2.47.3, `git checkout` or `git reset --keep` then refuses to overwrite it,
  but the checkout of an existing target may already have moved HEAD to it,
  leaving you on the target with the edit intact and nothing pushed, an accepted
  limit, as for an untracked file in the reset's way. `make branch` does not
  screen such entries (a sparse checkout, or a local file marked skip-worktree,
  would be refused). It leaves out `make gate`'s clean-filter and `ident` screen
  and throwaway-index read: an edit a clean filter maps back to the committed
  content is no change to git, so it passes the check, and, measured with git
  2.47.3, where the source differs in that file `git reset --keep` overwrites
  it, as a plain `git checkout` would; an accepted limit. It also leaves out the
  unset of all of git's local environment variables (three are dropped, see
  [Repository gates](#repository-gates)): the status, the checkout and the
  reset run in the same environment. It then pushes the target by its
  full ref, sending no followed tags along, with `--force-with-lease` when
  origin has a branch of exactly that name (the names `git ls-remote` returns
  are compared whole), and refuses the push ("nothing pushed") when `git
  ls-remote` fails, after the local checkout or reset has happened; a local tag
  of the target's name changes neither the reset nor the push. `rebase` fetches,
  prompts for a target (default `refs/remotes/origin/main`, offered as
  `origin/main`), resolves it as `branch` resolves its source, rebases the
  current branch onto it, and pushes nothing.
- `check`, `lint` and `format` are composed by prerequisites, never by two
  recipes: `common.mk` declares `check: check-devkit check-hooks`,
  `lint: lint-repo` and `format: format-md`; the language file adds
  `check: check-java` or `check: check-python` and `lint: lint-code`, and
  carries the `format` recipe, which runs after the prerequisites. Only one
  rule line per target carries a `## description`.
- `make lint` runs the repository gates (`lint-repo`), then the language gates
  (`lint-code`); `make -j` may run them together. `common.mk` turns on make's
  `--keep-going` when `lint` is the only goal, so a failing repository gate
  hides neither the other repository gates nor the language gates, and `make
  lint` fails at the end. The language gates are one target, which still stops
  at its own first failure. A project's recipe that `make lint` reaches and that
  calls `$(MAKE)` inherits the flag. `make lint-code` runs the language gates
  alone. With further goals (`make lint test`), and for every other target,
  `make lint-repo`, `make gate` and the hooks included, make stops at the first
  failure.
- A project may add prerequisites to devkit's targets on a rule line of its
  own after the includes, without a `## description`:
  `install: frontend-manifest`, `test: test-scripts`, each declared
  `.PHONY` (a file of the same name would otherwise satisfy it without its
  recipe). Make runs them before the target's recipe, and a
  failing one fails the target before devkit's recipe runs. They are
  unordered relative to devkit's own prerequisites (`install: check` in
  `java-maven.mk`), which `make -j` may run alongside them. `lint` has no
  recipe, so a prerequisite that the language gates need (generated sources)
  goes on `lint-code`, not on `lint`, where it would neither run before them nor
  stop them.
- A project never gives a devkit target a recipe: make keeps the last recipe
  with only a warning, so it would silently replace devkit's. `lint-recipes`
  fails on one that does ([Repository gates](#repository-gates)).
- `check-devkit` fails when `.devkit` does not resolve to `$(DEVKIT)`.
- `help` lists every target that carries a `## description` comment on its
  rule line, the consumer's own targets included.
- Every target is `.PHONY`. Recipes call scripts as
  `"$(DEVKIT)/scripts/<name>.sh"` (language-neutral),
  `"$(DEVKIT)/scripts/java/<name>.sh"` or
  `"$(DEVKIT)/scripts/python/<name>.sh"`.

## Scripts

- Bash, `set -euo pipefail`, shellcheck-clean. Python helpers are
  stdlib-only and run under `python3` 3.11 or later; a script checks that
  floor with `python3_floor` from `scripts/lib/python.sh` before it runs one.
  The anchored-match gate's scan runs under `.venv`'s Python instead (see uv
  projects). Every Python helper runs with `python3 -I`; one
  that imports a sibling module puts its own directory first on `sys.path`, so
  `-I` or `PYTHONSAFEPATH` does not break it. Three helpers are Java programs
  that the project's JDK runs from source: `scripts/java/UnusedMethods.java`,
  `scripts/java/ToolNamedAnnotations.java` and
  `scripts/java/UnmarkedClasses.java`, each with `scripts/java/ClassFiles.java`
  beside it.
- They act on the project, never on devkit: `cd "$PROJECT_ROOT"` first, and
  resolve project files from `$PROJECT_ROOT`, devkit files from `$DEVKIT`.
- `make test` runs every check of `make lint` but the repository gates, so
  `make lint-repo test`, which `make gate` and `pre-push` run, misses none. In
  a Maven project `mvn verify` runs the plugins' gates, and `make test` then
  runs the frontend pin check, the tool-named annotations check, the check of
  [NullAway's packages](#nullaways-packages) and the unused-method check; in a
  uv project it runs ruff, vulture, the anchored-match gate and the copy-paste
  gate. They run after the tests, so a red test shows first.
- `make test` fails when a run that selects the frontend changed, added or
  deleted `package.json`, `pnpm-lock.yaml`, `pnpm-workspace.yaml` or
  `package-lock.json` in `FRONTEND_DIR`, before the frontend pin check reads
  them. A `@QuarkusTest` that starts Vaadin's dev mode rewrites them when they
  do not match what the build needs, and the Quarkus build step then skips its
  own frozen install and passes. Regenerate the files and commit them
  ([Vaadin parent](#vaadin-parent)). Accepted: a run compares the files only
  with what it found itself, and Vaadin installs nothing while `node_modules` or
  a bundle matches `package.json`, so a run can pass on stale files. `make
  coverage` does not compare the files, and a red test ends `make test` before
  it does. A Vaadin module that `FRONTEND_DIR` does not name is not compared.
- To get every check, a project's CI runs, without `ONLY`, `make check`, `make
  lint-repo` and `make test`, and `make audit`, which needs the network, in a
  job of its own. A Maven project runs `make install` in place of `make check`:
  it runs that first, and with it the Quarkus build step's frozen install, where
  the frontend needs one, and the frontend pin check on the committed files,
  before any test can rewrite them. Vaadin skips that install while a cached
  `node_modules` or a bundle matches `package.json`. `make test` skips a Maven
  project's integration tests unless it opts in ([Parent POM](#parent-pom));
  `make coverage` runs them, but does not replace `make test`.
- Shared helpers live in `scripts/lib/` and are sourced as
  `"$DEVKIT/scripts/lib/<name>.sh"`; the exception is `fetch.sh` and
  `pinned_maven.sh`, which source their siblings relative to themselves,
  because they also run without `DEVKIT` (`maven_checksums.sh`, the tests).
  `node_closure.sh` checks `node` against a devkit directory's `package.json`
  `engines.node` and installs that directory's `package-lock.json` closure
  once (see `lint-md`), for markdownlint-cli (`markdown/`) and jscpd
  (`jscpd/`).
- `MODULES` empty means a single module or package at the root (a Maven
  monolith, a single uv package); otherwise Maven module selection maps
  each listed module to `-pl` as the Java scripts document. For uv,
  `MODULES` lists the workspace member directories as `uv.lock` records
  them (e.g. `packages/core`), and `make check` fails when they differ.
  For Maven, `FRONTEND_DIR` is the directory holding the Vaadin frontend
  (its `pom.xml`, `package.json` and, when committed, `pnpm-lock.yaml` and
  `pnpm-workspace.yaml`, or `package-lock.json` under npm): one of `MODULES`,
  or `.` in a monolith whose frontend is the project root; empty when there is
  none. `make check` fails on any other value.
- `ONLY` is read through `scripts/lib/select_modules.sh`, never parsed by
  hand. It normalizes each entry to its `MODULES` spelling (`./<dir>`,
  `<dir>/` and `:<dir>` as Maven's `-pl` accepts them) and keeps each module
  once, fails on an entry that names no module and on whitespace anywhere in
  `ONLY` (entries are separated by commas only), and exports the normalized
  `ONLY`, `SELECTED` and `FRONTEND_SELECTED`. A consumer's own scripts that
  act on `ONLY` source it the same way.
- `check_frontend_deps.py` reads the project's npm minimums from
  `[frontend.min-pins]` in `$PROJECT_ROOT/devkit.toml`. Each
  `"<package>" = "<x.y.z>"` requires the project to declare the package, the
  lockfile, when there is one, to hold it, and every version of it in those
  files to be stable and at or above the minimum. It fails when the table is
  absent, when a minimum is not a stable `x.y.z`, and on any key under
  `[frontend]` other than `min-pins` and `licenses`, which `make audit` reads;
  an empty table checks nothing. devkit itself names no package.
  It also checks every `@vaadin/*` version in those files against the Vaadin
  release's manifests (the core manifest, gaps filled from the dev bundle).
  - The frontend module's `vaadin.pnpm.enable`, which it asks Maven for, says
    which files those are. At `true`, a version is declared in `package.json`
    or in the `overrides` of `pnpm-workspace.yaml`, and the lockfile is
    `pnpm-lock.yaml`. Otherwise, also when nothing defines the property, they
    are `package.json` and `package-lock.json`, and a `pnpm-workspace.yaml` is
    not read. The other package manager's lockfile fails the check: that
    build ignores and deletes it. A module off the Vaadin parent that turns
    pnpm on another way defines the property as well.
  - It asks Maven (`MVN_CMD`, which `scripts/lib/get_maven.sh` exports, with
    the keys of [Plugin checksums](#plugin-checksums)) also for the local
    repository and the frontend module's `vaadin.version`, and resolves the dev
    bundle. It fails without `MVN_CMD`. It verifies the SHA-256 of the two jars
    it reads (`vaadin-core-internal` and the dev bundle) against the
    `java/checksums/checksums.sha256` of the devkit tree it runs from, before
    parsing them, and fails on a mismatch. The file lists them only at the
    `vaadin.version` devkit's Vaadin parent pins, so any other version fails
    wherever it is set.
  - It reads the two pnpm files with a reader of its own, which takes the shapes
    pnpm and Vaadin write (lockfile version 9.0) and fails, naming the line,
    on any other in the parts that decide what pnpm installs. It does not
    interpret the other sections, but every line of them must close the quotes
    and brackets it opens. Write a hand-edited `overrides` block as one
    `<key>: <version>` per line.
  - An `@vaadin/*` or listed package that `pnpm-lock.yaml` resolves to another
    package (an alias), a link or a patched copy (`patchedDependencies`) fails
    as a wrong version. Its entry in `overrides` is an exact version, a
    reference to `package.json` as Vaadin writes it (`$<the same package>`) or,
    when the project commits a `pnpm-lock.yaml`, a range, as
    `pnpm audit --fix` writes one: the lockfile then holds the version that
    counts. A range is no declaration of a listed package. Any other value
    fails.
  - These settings in `pnpm-workspace.yaml` fail the check, since they make
    pnpm use another lockfile or skip its own checks: `gitBranchLockfile`,
    `mergeGitBranchLockfiles`, `lockfileDir`, `trustLockfile`,
    `excludeLinksFromLockfile`, `cacheDir`, `storeDir`, `configDependencies`
    and `pnpmfile`. So does a `pnpm-workspace.yaml` in a directory above
    `FRONTEND_DIR`, up to the project root, when `FRONTEND_DIR` has none.
  - In a project that uses pnpm, a `packageManager` or a
    `devEngines.packageManager` in `package.json` fails the check: either can
    make pnpm run another version than the one Vaadin runs, without a message.
  - Accepted: it checks names and versions, not where a package comes from. A
    `.pnpmfile.cjs`, which runs during the install, a registry set in `.npmrc`
    or `pnpm-workspace.yaml`, a pnpm setting the list above lacks, and a
    `<pnpmEnable>` in the project's own vaadin-maven-plugin configuration are
    left to whoever reviews those files, and so are `catalog:` versions in a
    project that commits no lockfile.
  - Accepted: it does not know bun, which Vaadin also supports
    (`vaadin.bun.enable`), so a project on bun passes with its lockfile unread;
    no devkit parent sets that property.
- A Maven project's `make clean` runs `mvn clean` on the selection, then removes
  each selected module's `logs` and, when the frontend is selected,
  `FRONTEND_DIR`'s `node_modules` and `src/main/frontend/generated`, each only
  when git ignores the directory, not just the files in it, and it holds neither
  a file git tracks nor a checkout (anything named `.git`). Otherwise, when it
  cannot search the directory (find's own message shows why), and always outside
  a git work tree, it leaves the directory in place and says so in one line: it
  may hold more than build output. `mvn clean` asks none of this: it deletes
  `target/` whole, with any checkout nested in it. devkit never removes
  `package.json`, `package-lock.json`, `pnpm-lock.yaml` or
  `pnpm-workspace.yaml`; what a clean goal bound in the project's own POM
  removes is the project's.
- A Maven project's `make kill` stops the project's own Quarkus and Maven JVMs,
  then, where the root holds a compose file and docker runs, runs
  `docker compose down --remove-orphans`. Compose names a project after its
  directory unless told otherwise, so another checkout can share the name, and
  `down` would remove its containers too. When a container of the compose
  project, running or not, was started from another directory (its
  `com.docker.compose.project.working_dir` label), `make kill` therefore skips
  `down`, names that directory and the command that removes them all, and fails
  when the compose project has containers of this checkout too. A container
  without the label counts as another directory's. When it cannot list the
  containers, it skips `down` and fails. Accepted: a `COMPOSE_FILE` whose first
  file is in another directory counts as another checkout.
- A Maven project's `make coverage` runs `mvn verify` on the selection with
  the integration tests on, under `--fail-at-end`, and fails, naming the
  classes, even when Maven passes, on a failing or erroring test that a
  surefire or failsafe report this run wrote below the project root
  (`target/*-reports/TEST-*.xml`, the default report directories) records, or
  on such a report it cannot read. It also fails when it cannot search the
  tree below the project root for those reports (a directory it cannot read;
  it skips `node_modules` and `.git`), showing find's message. It removes
  `.coverage.md` first and builds it only from the `jacoco.csv` each selected
  module wrote this run: an earlier run's is ignored, with a warning per
  module without one, and a module whose report exists but cannot be read or
  reached fails the target, naming it; the target also fails when none wrote
  one. When Maven failed, it still reports the modules Maven reached, says so,
  and exits with Maven's status.
  - It also fails, naming the report directory, on a test run that did not
    finish: a test JVM crashed or did not start, or the module's own
    `<forkedProcessTimeoutInSeconds>` killed it. The tests it had not finished
    have no report, and Maven, which this target tells to ignore test failures,
    only logs the timeout. The sign is the marker surefire and failsafe leave
    beside the report directory (`target/.surefire-reports-run-in-progress`,
    `target/.failsafe-reports-run-in-progress`), found by the same search as
    the reports.
  - A report or marker can be gone by then, or was never there: a later
    execution on the same report directory removes the marker and writes over
    the report of a class it runs again, a `<reportsDirectory>` that holds a
    fork number has no marker, and a report is found only in a real
    `target/<name>-reports`, not in a directory elsewhere or behind a `target`
    that is a symbolic link. So where the search shows no failure, the target
    reads Maven's output, and fails when surefire or failsafe logged failing
    tests, as many flaky ones as a module's own `<failOnFlakeCount>` refuses, or
    a timeout. The message cannot name the tests; Maven's output above it names
    the ones that failed. Give each execution its own `<reportsDirectory>`, a
    real `target/<name>-reports`, and the target names its failing tests. A
    module's own `<testFailureIgnore>` exempts no test from this target.
  - A test that itself prints a line ending in `for the individual test
    results.` or `There was a timeout in the fork`, as one that runs a failing
    Maven build may, fails the target too. Set
    `<redirectTestOutputToFile>true</redirectTestOutputToFile>` in the module's
    own configuration of the plugin.
  - Accepted: a failure no report shows passes when Maven's output does not hold
    it, as with `--log-file` or a logger setting (its `logFile`, a plugin's
    level set to `off`).
- A Maven project's `make audit` checks the dependencies against two sources, as
  each misses advisories the other has: the OSV database, by Maven coordinates,
  and the NVD, by matching names. Both look at the build one set of Maven
  arguments gives. OSV comes before dependency-check, which still runs when OSV
  reports a finding; the target then fails at the end. Accepted: `make audit` is
  for mistakes, not for a project that sets out to deceive it, for example with
  a parent published under other coordinates than its pom holds.
  - For OSV, cyclonedx-maven-plugin's `makeAggregateBom` writes a list of every
    module's dependencies (an SBOM) to a temporary directory, and a pinned
    osv-scanner compares it, without a network, with the database of Maven
    advisories that `make audit` downloads each time from
    `osv-vulnerabilities.storage.googleapis.com`. It prints the date of that
    database. The list of Maven dependencies does not leave the machine.
  - A finding with a score at or above the root pom's
    `dependency-check.failBuildOnCVSS` fails, and so does one without a score.
    Above `10` none does.
  - A `[[java.audit.accepted]]` entry in `devkit.toml` accepts one advisory on
    one `package` (`groupId:artifactId`), by its GHSA or CVE id, with a
    non-blank `reason`. It covers both sources: devkit writes the matching
    suppressions for dependency-check to a temporary file, beside those of the
    project's own `dependency-check-suppression.xml`. They are base rules, so
    dependency-check's report does not list what they suppress; `make audit`
    prints each accepted advisory with its reason instead. An entry that
    matches no OSV finding fails, and so does a finding two entries accept. A
    finding only dependency-check reports is suppressed in
    `dependency-check-suppression.xml`; so is an advisory it reports on another
    package too, as an entry covers its own package only, in every version. An
    `osv-scanner.toml` in the project is not read.
  - An OSV check that cannot be made stops the target before dependency-check
    runs, for example when the scanner or the database cannot be downloaded, or
    when the SBOM lacks a module or some of its dependencies because Maven could
    not resolve them. A module that declares a relocated dependency beside its
    new coordinates fails the same way, as both resolve to one artifact; the
    redundant declaration has to go.
  - A module that `[[java.audit.skipped]]` accepts (below) is left out of the
    SBOM too. The plugin leaves modules out by artifactId, so another module
    with the same artifactId fails.
  - Dependencies in test scope are left out, as for dependency-check. So is one
    with a scope of its own that is not Maven's; dependency-check sees that one.
- Where `FRONTEND_DIR` is set, `make audit` also checks the license of every npm
  package that directory's `pnpm-lock.yaml`, or else its `package-lock.json`,
  lists, for every platform. The pinned osv-scanner asks `api.deps.dev` for the
  licenses, which gets the names and versions of these packages, private ones
  included. Allowed are `0BSD`, `Apache-2.0`, `BlueOak-1.0.0`, `BSD-2-Clause`,
  `BSD-3-Clause`, `CC-BY-4.0`, `CC0-1.0`, `ISC`, `MIT`, `MIT-0`, `MPL-2.0` and
  `Zlib`, and the SPDX ids in `allowed` under `[frontend.licenses]`; of an `OR`
  one side is enough, of an `AND` both are needed.
  - Any other package fails, also one under a text of its own (`non-standard`,
    as commercial licenses are) or whose license deps.dev does not know
    (`UNKNOWN`: a private, git or just published package), unless a
    `[[frontend.licenses.accepted]]` entry accepts it with its `package` and
    `license` as printed and a non-blank `reason`. An entry covers every
    version, and one that matches nothing fails, also where there is no
    lockfile.
  - The check runs before OSV. A failure, or a check that cannot be made, does
    not stop the target, which goes on to OSV and fails at the end. A lockfile
    that lists no package cannot be checked.
  - It goes by the license the package declares, also where a license file it
    ships says otherwise. A script the pages load from another site at run time
    is not seen.
  - Accepted: a package from the project's own files (`link:`, `file:`), a
    module `FRONTEND_DIR` does not name and a frontend with neither lockfile are
    not checked. `make audit` says so for the last, and where `FRONTEND_DIR` is
    empty while a module has a `pnpm-lock.yaml`. A package from a private
    registry is judged by the npmjs package of the same name and version, where
    there is one. A change from one license text of its own to another is not
    seen.
- For the NVD, `make audit` runs OWASP dependency-check's `aggregate`
  goal once over the whole project, writing one report, by default
  `target/dependency-check-report.html` at the root. The goal runs at the
  root, with the root pom's dependency-check configuration: a module's own
  `dependency-check.failBuildOnCVSS` is not read. `make audit` first removes the
  reports of earlier runs from `target/`, and counts only a report this run
  writes there under one of dependency-check's names:
  `dependency-check-report.<ext>` (HTML, XML, JSON, CSV or SARIF),
  `dependency-check-jenkins.html`, `dependency-check-junit.xml` or
  `dependency-check-gitlab.json`. It fails when it finds none, naming the
  causes: a `-Ddependency-check.skip`, an `outputDirectory`
  (`odc.outputDirectory`) other than `target`, or a report template. A project
  that moves the output keeps the report under `target/` and collects it from
  there.
  - dependency-check leaves a module out when its pom sets
    `dependency-check.skip` or the plugin's `<skip>` to `true`, itself, through
    a parent or in an active profile. `make audit` reads Maven's effective POM
    of every module the build holds and fails on each such module, unless a
    `[[java.audit.skipped]]` entry in `devkit.toml` accepts it with its `module`
    and a non-blank `reason`. An entry whose module does not skip fails, and so
    does another key or a repeated module. A passing run prints the accepted
    modules. It judges the effective POM twice: before the analysis, and again
    as the Maven run that analyses wrote it, so that nothing can differ between
    the build it judged and the one it audited. Two modules with one
    `groupId:artifactId` fail, as the entries tell modules apart by it. Each
    module must match exactly one pom of the project by its groupId and
    artifactId, which gives the check the module's directory. A `${...}` in
    either stands for any text, and so does a groupId inherited from a parent
    that is not in the project, so such a pom fails `make audit` where it could
    stand for another module too: write the names literally. The poms of
    profiles that are not active count as well, so two alternative poms of one
    module need different names.
  - dependency-check audits a module that does not skip only when its parent is
    the root or another audited module, or when one of those lists it in
    `<modules>` by its directory (not by its pom file or through a symbolic
    link). `make audit` fails on any other module, and no entry accepts it: list
    it by its directory in the root, or set the skip in the modules that need it
    rather than in a pom that leads to others. The root cannot be accepted
    either, as nothing would be audited.
  - `make audit` overrides the settings that leave a project's Maven
    dependencies unchecked while a report is still written, or that let a failed
    analysis pass. After `MAVEN_ARGS` it passes the plugin's defaults, which
    beat `MAVEN_ARGS`, `.mvn/maven.config` and a pom's `<properties>`:
    `-DfailOnError=true`, `-DskipRuntimeScope=false`,
    `-DskipProvidedScope=false`, `-DskipSystemScope=false`,
    `-DskipArtifactType=`, `-DjarAnalyzerEnabled=true`,
    `-Dodc.dependencies.scan=true` and `-Dodc.excludes=`. With them go the
    defaults of the internal keys dependency-check reads as system properties
    and that would leave jars unmatched: `analyzer.jar.enabled`,
    `analyzer.nvdcve.enabled`, `analyzer.cpe.enabled`,
    `ecosystem.skip.cpeanalyzer`, `cve.cpe.startswith.filter` and
    `odc.ecosystem.maxquerylimit` (`.default` and `.java`). The plugin's
    `<configuration>` can override the eight settings, so `make audit` fails
    when the root pom's, or that of its execution `default-cli`, sets one of
    them to anything but its default as plain text (there
    `odc.dependencies.scan` is `<scanDependencies>` and `odc.excludes`
    `<excludes>`), or sets `<project>`, `<reactorProjects>` or `<session>`,
    which decide what the plugin audits. No entry accepts one: a finding that
    does not matter gets a suppression. Not checked: `<dependencies>` a project
    gives dependency-check-maven, which can replace the engine these defaults
    belong to.
  - The key: `NVD_API_KEY` in the environment, else `.env.build` at the root;
    without one the target fails before Maven runs. With the key in the
    environment the file is neither read nor checked.
  - In a git work tree it reads `.env.build` only when git ignores it
    (`git check-ignore`: `.gitignore` or `.git/info/exclude`, which hold for
    every git on the checkout, or the user's own excludes file, which holds
    for that user's git alone) and fails otherwise, with a message of its own
    for a file git tracks, which is never ignored. Where git reports no
    repository it reads the file unchecked. Where git cannot answer (it
    refuses the repository for its ownership, or is not installed, in a
    directory that is no checkout too), or finds a repository but says the
    directory is in no work tree (as when `GIT_DIR`, `GIT_WORK_TREE`,
    `core.worktree` or `core.bare` leads it elsewhere), it fails without
    reading the file.
    An accepted limit: under an inherited `GIT_DIR` or `GIT_WORK_TREE` git
    answers for what the variable names, not for the directory. A `GIT_DIR`
    naming a missing path reads as no repository, so the file is read
    unchecked; one naming another repository has that repository's index and
    excludes decide, and under a `GIT_WORK_TREE` naming a directory above the
    project git looks for the file by another path, so a file git tracks here
    can be read. The check leaves both variables alone, because a checkout
    found only through `GIT_DIR`, with or without `GIT_WORK_TREE`, would
    otherwise read as no repository.
  - It drops every CR from the file and runs the rest as shell code, so
    `export`, quotes and comments behave as in a shell script. Where a script
    under `set -euo pipefail` would end, or the file itself exits, the target
    fails with a fixed message. Nothing the file writes to stderr is shown,
    as the shell's message for a malformed line can quote the key. An
    accepted limit, as the file is the user's own code: an EXIT trap or an
    `exec` in it replaces that message and the failure, so the target can end
    with success and no audit, and what such a trap writes to stderr can be
    shown. Once the file has run through, its trap is dropped.
  - `make audit` passes one suppression file as `-DsuppressionFile`: the rules
    of `dependency-check-suppression.xml`, when it exists at the root, and those
    of the accepted OSV findings. The plugin adds it to the `<suppressionFiles>`
    the project configures and to a `-DsuppressionFiles` on the command line. It
    would replace a `-DsuppressionFile` in `MAVEN_ARGS` or `.mvn/maven.config`,
    so the target fails on one, and a project's own top-level
    `<suppressionFile>` replaces it: such a project lists its files in
    `<suppressionFiles>` instead.
  - Not detected: a `-DsuppressionFile` that Maven reads in a form this check
    does not: quoted, written as `-D suppressionFile=` or `--define`, or in a
    `.mvn/maven.config` outside the project directory, which Maven finds in a
    directory above it or in `MAVEN_BASEDIR`. Its rules are then dropped, and
    the findings they suppressed come back.
  - It passes `-DfailBuildOnCVSS=0`, the plugin's fallback for an emptied
    `dependency-check.failBuildOnCVSS`, which would otherwise fail on no
    finding; a value the project sets still counts.
  - Accepted: dependency-check leaves dependencies in test scope out by default
    (`skipTestScope`), and `make audit` keeps that.
  - Not detected: a profile that is active in every build but this one, for
    example on `!env.NVD_API_KEY`, and adds modules or dependencies. Both
    judgements and the analysis then see the build without them.
  - Accepted: dependency-check-maven has many more user properties (the other
    analyzers, data sources and mirrors, suppression sources) that operators
    legitimately set, and `make audit` needs the network and the NVD key, so no
    pin could be tested. The parent pins only
    `nvdApiKeyEnvironmentVariable`, to `NVD_API_KEY` literally, which keeps the
    key out of the Maven model. A value set in a pom, `.mvn/maven.config` or a
    CI job's `MAVEN_ARGS` is left to whoever reviews that file or job.
  - Accepted: dependency-check skips a Yarn v1 (Classic) `yarn.lock` with a
    log message, so such a project's JavaScript dependencies pass `make audit`
    unaudited. The release before failed on one, so no project passing
    `make audit` was relying on that audit; a project on Yarn v1 moves to a
    lockfile dependency-check audits (Yarn 2 or later, pnpm, npm) to have its
    JavaScript dependencies checked.
  - dependency-check audits the `pnpm-lock.yaml` beside a module's pom by
    running `pnpm audit`, so a project that commits one needs `pnpm` on `PATH`
    for `make audit`; Vaadin's own frontend build does not.
  - dependency-check first tries `pnpm --help`. When that exits non-zero, as
    with pnpm 11 on Node.js 20, it only logs a warning and leaves every lockfile
    unchecked. So `make audit` runs the command itself before Maven when a
    `pom*.xml` below the root or in a `MODULES` directory has the file beside
    it, and fails with pnpm's output when the command does. A module in a Git
    checkout of its own, outside the root or behind a symbolic link counts only
    when `MODULES` lists it. The check reads neither the plugin's configuration
    nor the reactor, so a project also needs `pnpm` on `PATH` when it names its
    own in `pathToPnpm`, switches the pnpm analyzer off, or has the file beside
    a pom Maven does not build.
  - Accepted, since dependency-check decides which files it reads: a lockfile in
    a directory that is no module, such as `frontend/` below one, is not
    audited, and the target passes. One below a module's `src/main/resources`,
    `src/main/filters` or `src/main/webapp` is audited, but the check above does
    not look there. It does not try a pnpm named in `pathToPnpm` either. In both
    cases a pnpm that does not start still leaves the lockfile unchecked.
  - Accepted: on pnpm, fewer frontend packages are matched against the NVD than
    on npm. `pnpm audit` checks every package in the lockfile, development ones
    included, against npm's advisories. The NVD matching covers only those under
    `dependencies` in `package.json`, where on npm it covers every installed
    package of `package-lock.json`; on either it needs `node_modules`, and on
    pnpm a `name` in `package.json`. A CVE of any other locked package goes
    unreported when npm's advisories do not list it. On three projects measured
    with both, the wider matching flagged one more package, a doubtful match,
    and a few more CVEs of packages `pnpm audit` flags anyway, such as lodash's
    CVE-2026-2950. It would take a `package-lock.json` in the frontend
    directory, which `check_frontend_deps.py` refuses on pnpm: ignore
    dependency-check's warning that suggests creating one.
  - Accepted: `pnpm audit` reports what pnpm is configured to report. A setting
    in `pnpm-workspace.yaml` (`audit.level`, say), a `pnpm_config_*` variable or
    a `.pnpmfile.cjs` can leave out advisories or whole dependency groups. They
    are left to whoever reviews those files and the CI job.
  - A run of the plugin outside `make audit` reads neither `.env.build` nor
    the root file unless told to.

## Repository gates

`lint-repo` runs the language-neutral gates over the whole repository;
`ONLY` does not narrow it.
`lint-pins`, like every gate that reads a family of files, reads the files
git lists in `$PROJECT_ROOT` (tracked, plus untracked files that are not
ignored), fails when git cannot list them, and passes when none match.
`lint-devkitw` reads `devkitw` and `lint-decisions` reads
`docs/decisions.md` directly; `lint-recipes` has make read the makefiles, and
`lint-secrets` reads git's history and changes instead.

Every target that asks git about the project does so without an inherited
`GIT_DIR`, `GIT_WORK_TREE` or `GIT_INDEX_FILE` (`lint-secrets` keeps one index,
see below), except a Maven project's `make audit`, which drops the index alone.
git can set them for its hooks, and in a hook of another repository they would
make it answer for that one, or change it. A checkout git finds only through
them therefore counts as none, or as part of a repository it lies in.

- `lint-devkitw` passes when the project's `devkitw` is byte-identical to
  `$DEVKIT/devkitw`, or its `# devkitw revision` line names a greater
  number (a project pinned back to an older release keeps its newer
  wrapper), whatever else that copy holds: an accepted limit, see
  [`devkitw`](#devkitw). Otherwise it fails with one `ERROR` line whose remedy
  is `cp .devkit/devkitw devkitw`, the wrapper the project's own has just
  verified. A copy without the line is revision 0. It reads both files as
  data and runs neither. Like every gate it is the pinned commit's own: it
  makes an honest bump deliver the wrapper, and cannot hold against a pin
  chosen to evade it; only the wrapper's own checks do.
- `lint-recipes` fails when the project's `Makefile`, or a file it includes,
  replaces the recipe of any devkit target, `clean` or `help` as much as a gate,
  and prints make's own warnings, which name the file and line of both recipes.
  It has make read the makefiles in the project root without the outer make's
  flags; a file given with `-f` is not read. No goal's recipe runs, but make
  rebuilds an out-of-date included makefile that has a rule, as on every call.
  The makefiles are read as for `make lint-repo test`, the goals of `make gate`
  and `pre-push`, so a rule inside a condition on `MAKECMDGOALS` counts as it
  does there, and an `$(error)` that such a condition guards fails `lint-repo`
  on its own too. It also fails when make cannot read the makefiles, and when
  make words the warning in a way it does not know. A recipe before the includes
  passes, as devkit's then replaces it, and so does one on a target devkit gives
  none (`lint-repo`, `lint`, `check`), whose prerequisites still run. Accepted:
  a recipe on `lint-recipes` itself, which replaces the check, and one that a
  condition adds only for other goals.
- `lint-pins` reads four families of files; a file belongs to the first
  that matches:
  - workflows: `.yml`/`.yaml` files under `.gitea/workflows/` or
    `.github/workflows/`, at any depth;
  - actions: every `action.yml` and `action.yaml`;
  - compose files: a `.yml`/`.yaml` file whose basename starts with
    `compose` or `docker-compose`, or has `compose` as a whole part set off by
    `.`, `-` or `_` (`deploy.compose.yml`, `prod_compose.yaml`; not
    `decompose.yml`), in lower case only;
  - Dockerfiles: a basename, in any case, that is `Dockerfile` or
    `Containerfile`, alone or followed by `.`, `-` or `_` and a suffix,
    or that ends in `.dockerfile` or `.containerfile`; the
    `.dockerignore` and `.containerignore` files are not.

  A file in none of them that a `devkit.toml` `[pins] extra` pattern
  matches is read as a workflow. A pattern is a git glob pathspec
  relative to `$PROJECT_ROOT` (`*` stops at `/`, `**/` crosses
  directories) ending in `.yml` or `.yaml`, and matches the `.yml` and
  `.yaml` files among those git lists.

  It requires every action as
  `owner/repo[/path]@<40 lowercase hex> # vX.Y.Z`, and every container
  image (Dockerfile `FROM`, `COPY --from=` and `# syntax=`; YAML `image:`,
  `container:` and a service's scalar value; `docker://`) as
  `<repository>:<tag>@sha256:<64 hex>`. Exempt: build stages and
  `scratch`; a `./` action whose `action.y{a,}ml`, or the reusable
  workflow it names, is a file it reads itself (a workflow outside the
  workflow directories is declared in `[pins] extra`); an action's
  `image:` that is a relative path to a Dockerfile, read itself too; and
  images under a namespace listed in `devkit.toml`'s optional
  `[pins] first-party = ["<namespace>", ...]`.

  Files a file names must be ones it reads: an action's Dockerfile
  `image:`, resolved against the action's directory, must be a Dockerfile
  git lists; a compose `include:` path and an `extends:` `file:`,
  resolved against the compose file's directory, must be compose files
  git lists, so a remote `include:` fails; a compose `dockerfile:` must be
  named as a Dockerfile (never a `.y{a,}ml` name) and stay inside the
  repository. It resolves against the build context, which is not
  followed.

  A reference it cannot read fails:
  - in YAML, a key in a position or spelling it cannot place (`services`
    included, unless a plain `services:` line), a value continued on a
    deeper line, a quoted value that does not close on its own line, a
    flow collection over several lines that holds anything but scalars
    in sequences, a backslash escape in a double-quoted value, and a line
    holding a U+0085, U+2028 or U+2029 line break;
  - in compose, `dockerfile_inline:`, `BUILDKIT_SYNTAX`,
    `additional_contexts`, a build argument whose list-form name holds
    `${`, a flow or aliased `args:`, `include:` or `extends:`, and an
    `include:` or `extends:` entry other than a path, `path:`, `file:`
    or `service:`;
  - in a Dockerfile, a line that is not a plain instruction (a heredoc,
    another frontend's syntax, `# escape=`, a lone trailing `\`); a
    `FROM` it cannot place, such as one with a bare `--flag` or extra
    words, and a `FROM` continued across lines, even one whose keyword a
    continuation splits; a `COPY --from=` value holding a `\`; and any
    other `from=` build source, such as a `RUN --mount`'s `from=`.
- A `first-party` entry is a lowercase image name without tag or digest,
  and a prefix: every image under `<entry>/` is exempt. It names a
  namespace (`acme`, `ghcr.io/team`), never a registry host alone:
  `ghcr.io`, or `docker.io/ghcr.io`, which is read as `ghcr.io`, would
  exempt every image on that registry, anyone's included. Name the images
  the project builds itself under a declared, host-qualified namespace.
- A compose service with `build:` and a first-party `image:` carries
  `pull_policy: build`, or `lint-pins` fails: without any `pull_policy`,
  `docker compose create` and `docker compose pull` take the image from the
  registry when the name exists there, instead of building it (measured
  with Docker Compose v5.8.1). With it, `docker compose pull` fetches
  nothing and `docker stack` rejects the file, so where the image is meant
  to be pulled, move `build:` to another compose file instead. Only keys
  written in the service itself count, and `build: !reset` is no `build:`.
  A `build:`, `image:` or `pull_policy:` that reaches it through
  `extends:`, a merge key (`<<:`) or another compose file is not followed:
  such a split is not checked, and a service with its own `build:` and
  first-party `image:` needs its own `pull_policy: build` even where a
  merge would supply it.
- It stops with one `ERROR` line when `devkit.toml` is not valid TOML,
  `pins` is not a table, `[pins]` holds another key, `first-party` is not
  a list or holds an entry that is not such a name or is only a registry
  host, `extra` is not a list or holds an entry that is not such a
  pattern, and when git cannot list `$PROJECT_ROOT` (not a work tree, such
  as an unpacked source archive, or one git refuses for dubious
  ownership). An `extra` entry that is not
  a string, is absolute, has a `..` component, holds a NUL or does not
  end in `.yml` or `.yaml` is not such a pattern; one that matches no
  file stops it too, so a typo cannot drop the files it meant. A file it
  reads that is a symlink, or is not UTF-8, is a violation.
- An action with no exact `vX.Y.Z` release (only `v1`, `1.2.3`, a
  prerelease or a branch) cannot pass: vendor it as a `./` action, or tag
  a fork and pin that.
- Limits: the check is one level deep. Images pulled by `run:` steps, by
  the commands a `RUN` runs or by code, and the references inside a
  pinned action or reusable workflow, are not read. Remote build contexts
  are not read, nor are files named only through `COMPOSE_FILE` or `-f`.
  Submodule content, and anything above `$PROJECT_ROOT`, is not listed.
- `lint-decisions` checks `docs/decisions.md` when it exists. An entry is
  a `## ADR-<digits>` heading and the lines up to the next heading starting
  with `##` followed by a space
  (a `###` heading does not end it); entries below a `## Superseded`
  heading are retired. Any other `##`-or-deeper heading naming `ADR-<digit>`
  fails, so a malformed heading cannot hide an entry. Fenced code blocks
  are not read, and a fence that never closes fails. Each entry carries
  exactly one `**Status:**` marker followed by a space, whose value is
  `Accepted` or `Proposed` on an active entry. An entry with a line starting
  `**Premise:**` carries one line starting `**Guard:**` whose first word is
  `watcher`, `cascade` or `memory-only`; an entry has at most
  one of each, and a line leading with `-` followed by a space quotes
  either label without being read as one. A `cascade` guard names
  `trigger: tag:<tag>`, read
  from the guard's paragraph up to the next blank line (backticks around
  the value are dropped; one left inside it fails), and an active entry
  whose tag exists fails as spent. It reads the repository's tags, so a
  shallow clone fails when an active cascade names a trigger. It stops
  with one `ERROR` line when the log cannot be read or is not UTF-8, and
  when git fails. Limit: a full clone made with `--no-tags` is not
  shallow, so it reads every trigger as unfired.
- `lint-secrets` runs gitleaks, at the version and per-platform sha256
  `scripts/secrets.sh` pins (downloaded once into the tools cache, verified
  before it is unpacked), over the history reachable from HEAD and over
  staged and unstaged changes to tracked files; it never scans ignored
  files. A shallow clone fails: CI checks out with full history. gitleaks
  reads the project's `.gitleaks.toml` and `.gitleaksignore`.
  - All three scans run, and the gate fails at the end if any failed. A
    scan also fails unless the `git log` or `git diff` gitleaks runs for it is
    recorded as ending with status 0: gitleaks itself passes over what a git
    that fails or is killed left out. The record comes from devkit's `git`
    wrapper (`scripts/lib/git_status/`), first on gitleaks' `PATH`, which runs
    the next `git` there. A `:` in the cache's path fails every scan, as no
    `PATH` entry can hold one.
  - A scan fails too when gitleaks logs git's stderr at level `ERR` with
    `[git]`, whatever git's status; the few git warnings it logs through its
    own warning path without `[git]` (rename limit, automatic packing; from a
    reading of v8.30.1's sources) do not fail it. A line-ending warning (`LF
    will be replaced by CRLF`) does: normalize the file's line endings, or
    commit it. gitleaks, git and whatever git starts run with `LC_ALL=C`, as
    gitleaks knows git's warnings in English only.
  - It stops with one `ERROR` line, before any scan, when `$PROJECT_ROOT`
    is not a git work tree, while a file in it has an unresolved conflict
    (below), on a shallow clone, on a platform devkit pins no gitleaks build
    for (Linux and macOS, x86-64 and arm64 are pinned),
    when the download fails, when its sha256 differs from the pin and when
    git cannot list the files in conflict or tell whether there is a commit.
    Before the first commit it skips the history scan, and so it does on a
    damaged branch ref, which git reports the same way.
  - `GITLEAKS_CONFIG` and `GITLEAKS_CONFIG_TOML` are ignored. git runs with
    `log.showRoot=true`, `color.ui=never`, `color.diff=never`,
    `diff.noprefix=false`, `core.quotePath=true`, `format.pretty=medium`,
    `log.date=default`, `log.abbrevCommit=false`, `diff.renames=true`,
    `core.useReplaceRefs=false` and `core.fsmonitor=false` over the user's and
    the repository's configuration, which could otherwise hide the root commit
    or every line from gitleaks, or change the fingerprints `.gitleaksignore` is
    matched against. Without `core.useReplaceRefs=false`, git would show what
    `git replace` put in place of a commit that a push still sends; without
    `core.fsmonitor=false`, an fsmonitor hook that misses an edit would hide it
    until it is committed. git before 2.31 ignores these overrides, which
    matters only before the first commit. Settings given with `git -c`, which an
    alias hands down, are dropped, a `safe.directory` among them: set that in
    the global or system configuration, whose other settings apply, as the
    repository's do. A `GIT_INDEX_FILE` is kept only where it names a file
    directly in the git directory of `$PROJECT_ROOT`: the index `git commit -a`
    or `git commit <path>` hands a project's own hook is read; devkit's
    `pre-commit` drops it.
  - While git lists a file as unmerged, the gate fails and names it: gitleaks
    finds nothing in what `git diff` prints of a file both sides changed, and
    git prints nothing of one this side deleted. devkit's `pre-commit`
    therefore refuses a `git commit -a` that would conclude the conflict (`git
    add` the files first), and `pre-push` a push from such a tree.
  - It needs curl (7.52 or later, which added `--retry-connrefused`), tar,
    `sha256sum` or `shasum`, and git 2.36 or later for the history scan; a
    failed download is retried up to three times, none decided later than 300
    seconds after the first attempt (the pause before it and the attempt
    itself come on top; with curl before 7.71 only a timeout, a refused
    connect or a transient HTTP error, not a dropped connection); the
    download is capped at 100M on any curl, like the pinned Maven's; the
    binary lands, read-only, in `gitleaks-<version>-<platform>/` under
    `${XDG_CACHE_HOME:-$HOME/.cache}/devkit/tools/`.
  - The history scan runs `git log` with `--text` (a file `.gitattributes` marks
    `-diff` or `binary` is read as text), `--diff-merges=remerge` (it reads what
    a merge commit changes against git's own re-merge of its parents: a conflict
    resolution, or a change a clean merge adds) and `--no-textconv` (a textconv
    driver in any configuration does not rewrite what it reads); it needs git
    2.36 or later, and older git fails it, as does a read-only
    `.git/objects` once the history holds a merge (git writes the re-merge's
    objects to a temporary directory there; a merge-free history needs no write
    access). With gitleaks' default configuration a path its default allowlist
    names is skipped whatever its content, binary-marked or not (8.30.1 skips
    `*.png`, `*.pdf` and a path through `gitleaks.toml`, though not `*.zip`).
    Limits: staged and unstaged changes are read as `git diff` shows them, so
    a change to a file git treats as binary, or one a textconv driver
    rewrites, is scanned only once committed; gitleaks may still skip content
    it detects as binary (a NUL byte alone does not make it); untracked files
    are not scanned until they are staged; an unstaged edit to a file marked
    assume-unchanged or skip-worktree is not read, as `git diff` does not show
    it (not a failure, since a sparse checkout marks files so on purpose); an
    octopus merge's (three or more parents) own lines are not read, as git skips
    it with a warning on stdout that the gate does not see; commit messages are
    not scanned, only the changes (#187).
  - A finding is either a secret, which is removed and rotated, or a false
    positive. History keeps a committed secret: once it is rotated, or for a
    false positive, copy the finding's `Fingerprint` from the gate's output into
    `.gitleaksignore`, one per line. A history finding's is
    `<commit>:<path>:<rule>:<line>`, except that the finding of a file that
    conflicted in a merge carries `b/` before its path,
    `<merge>:b/<path>:<rule>:<line>`, while any other change in a merge has the
    usual form, with one exception (#189): once a line of the merge's re-merge
    output contains the text `commit` (a conflicted path such as `commit.cfg`,
    or a parent subject a modify/delete conflict message quotes), gitleaks
    drops the commit from that finding and every later one in that merge's
    diff, which print `b/<path>:<rule>:<line>`, or `<path>:<rule>:<line>` for a
    file the merge adds after it; earlier findings keep the merge's form.
    Record either exactly as printed. gitleaks matches path rules and
    allowlist paths (`[allowlist]` and `[[allowlists]]` alike) in
    `.gitleaks.toml` against that same `b/<path>`, so anchor a path pattern
    with `^(b/)?`, e.g. `^(b/)?fixtures/`, not `^`; it also admits a real
    top-level `b/fixtures/`, and `(^|/)` would widen it to any depth
    (`(^|/)fixtures/` also suppresses `src/deep/fixtures/x`). A pattern that
    needs a directory before the name (`.+/fixtures/`) also matches a
    top-level conflicted file, and a real top-level `b/` directory makes the
    prefix ambiguous: a conflicted `f` and a change to `b/f` in one merge print
    the same fingerprint. A staged or unstaged finding's has no commit,
    `<path>:<rule>:<line>`. A fingerprint with a commit matches that one
    finding only, and a rewritten commit no longer matches it, so the finding
    comes back for triage; one without a commit (the staged and unstaged form,
    and #189's) matches that path, rule and line in every commit of history,
    later ones included. Prefer a fingerprint with a commit to a path allowlist
    in `.gitleaks.toml`, which applies to every commit in history as well.
- `lint-md` checks every listed `*.md` file that is not a symlink with
  markdownlint, from the closure `markdown/package-lock.json` pins (that of
  markdownlint-cli, which brings the library), installed with
  `npm ci --ignore-scripts` into
  `${XDG_CACHE_HOME:-$HOME/.cache}/devkit/tools/` on first use (the only
  run that needs the network). devkit runs `npm audit` over that lockfile
  weekly and before each release, so a project need not audit the closure
  itself. `format-md`, part of `make format`, runs its `--fix` over the
  same files and rewrites without judging: it prints what
  markdownlint cannot fix with a `NOTE`, since `make lint` fails on those,
  and passes, so `make format` goes on to the language formatter (an error
  of markdownlint's own still fails it). Both need `node` at or above
  `engines.node` in `markdown/package.json` and `npm` on `PATH`. The
  configuration is per file: its subtree's profile from
  `[markdown.profiles]` in `devkit.toml` (the longest subtree that holds the
  file wins), else the project's `.markdownlint.jsonc`, else
  `markdown/markdownlint.jsonc`, devkit's default profile, whose MD013 runs in
  markdownlint's stern mode at 80 columns, with tables, code blocks and headings
  exempt. Each file is JSONC, and its `extends` chain is followed, each path
  relative to the file that names it: the project's file may start with
  `"extends": ".devkit/markdown/markdownlint.jsonc"`, a profile at
  `.claude/.markdownlint.jsonc` with
  `"extends": "../.devkit/markdown/markdownlint.jsonc"`. A subtree and a
  profile are relative, normalized paths without `..`, a profile an existing
  `.jsonc` file; `lint-md` stops with one `ERROR` line when `devkit.toml` is
  not valid TOML, `[markdown]` holds a key other than `profiles`,
  `profiles` is not a table, a path is not valid or a profile is missing, or
  a subtree holds no Markdown file `lint-md` checks, so a typo cannot send its
  files to the default profile. `.markdownlintignore` excludes files. Each
  first runs markdownlint on devkit's control files and fails unless they
  pass and fail as expected.

  `lint-md` lints with markdownlint's library through `markdown/lint.mjs`,
  which reads exactly that one configuration file and its `extends` chain: no
  `.markdownlintrc`, `/etc` file, `HOME` file, `markdownlint_*` variable or
  other `.markdownlint.*` file applies.

## Git hooks

`make hooks` installs, into the clone's own hooks directory, `pre-commit`
(`make lint-repo`), `pre-push` (`make lint-repo test`) and notices on
checkout, merge and rewrite (the devkit pin moved; the branch is behind its
base). Each hook is a self-contained copy of the pinned devkit's
`scripts/hooks/`, never a call into the work tree; `make check` warns when
one is missing or stale. A hook it did not write is never overwritten.

- The project must be the git top level: the hooks act only where
  `devkit.toml` and the `Makefile` sit there, so `make hooks` refuses a
  project in a subdirectory, and `make check` says so once.
- The hooks directory is `git rev-parse --git-path hooks`, so
  `core.hooksPath` is honoured, but only inside the clone's git directory:
  `make hooks` refuses one in a work tree, where a branch could supply the
  hooks, or outside the clone, where other repositories would run them, and
  prints the `git config core.hooksPath` that points the clone back. A
  symlinked hooks directory is judged by where it leads.
- Beside a hook of someone else's, the copy is written as `<hook>.devkit`
  and `make hooks` prints the line that runs it from that hook; it refuses
  a `<hook>.devkit` it did not write. A copy that a hook manager moved to
  `<hook>.legacy` or `<hook>.old` is refreshed there. A copy is always a
  regular file: a symlink in its place is replaced, never written through,
  and `make check` reports it as stale.
- When `.git-blame-ignore-revs` at the project root is a regular file (not
  a symlink), `make hooks` sets `blame.ignoreRevsFile` to
  `.git-blame-ignore-revs` in this clone's git config (`--worktree` when
  `extensions.worktreeConfig` is enabled, writing the worktree config;
  `--local` otherwise, writing the shared `.git/config`). When the file is
  absent, nothing is written; when `.git-blame-ignore-revs` is already active
  in local or worktree config (not cleared by a later `""`), `make hooks`
  leaves it alone and reports it as already configured without warning; when
  the file is not a regular file (a symlink or directory, for example,
  checked at `make hooks` time only) or local or worktree config sets
  something else (another path, multiple paths without
  `.git-blame-ignore-revs`, or `""`), `make hooks` warns and leaves the
  config alone. `make hooks` fails when it cannot read or write
  `blame.ignoreRevsFile` or `extensions.worktreeConfig`. Once configured,
  `git blame` fails on any checkout lacking `.git-blame-ignore-revs` (older
  commits, `git bisect`, or a sibling worktree without
  `extensions.worktreeConfig`); pass `git blame --no-ignore-revs-file` there.
  Git silently ignores hashes absent from the clone, so a pull request
  carrying a commit listed in `.git-blame-ignore-revs` must be merged with a
  merge commit, never squashed or rebased.
- The notices run no make target and nothing the work tree supplies: they
  read `devkit.toml` as data, and of `.devkit` only the link, so a
  checkout, merge or rewrite runs no code the branch brings. The gates run
  the work tree's make targets, as a `make` there would. `pre-push` gates
  the work tree at HEAD, not the pushed commits, and says so when they
  differ, when the tree is dirty or `git status` cannot read all of it, and
  when `git status` fails or prints anything on stderr. Of a submodule whose
  working tree git cannot read, or whose object store lacks a blob,
  `git status` says nothing, both accepted limits. Whatever the locale, the pin
  notice drops, and `pre-push` and `make gate` replace with `?`, each ASCII
  control character and each byte 0x80-0x9F along with the UTF-8 character it is
  part of (the bytes `devkitw` filters from git's message, above), in the
  work-tree text they print (such as the pinned version, the link, file names,
  POM text) and in the ref names `pre-push` prints (the refs it says it pushes
  besides HEAD). The stale-base notice prints no ref name the filter would
  change: it names such a base `origin/HEAD`, advising
  `refs/remotes/origin/HEAD`, which resolves to the tip it checked, and such a
  branch "the checked-out branch". Its advice names every other base by its
  full ref too (`refs/remotes/origin/main`), which no tag can shadow.
  It does not call a branch stale when the base's tip has the content of its
  only merge base with the branch and every commit the branch lacks has the
  content of one of its parents. That is so after a merge commit brought a
  branch the checked-out one fully contains into an unmoved `main`, but not
  after a squash merge.
- `pre-commit` runs `make lint-repo` with `MAKEFLAGS`, `MFLAGS`,
  `GNUMAKEFLAGS`, `MAKELEVEL` and `MAKEFILES` cleared, so a commit from inside
  a make recipe cannot let a failing stage pass.
- Neither `ONLY` nor an outer make's flags narrow `pre-push`'s gate: it runs
  `make lint-repo test` with `ONLY` unset (it says so) and `MAKEFLAGS`,
  `MFLAGS`, `GNUMAKEFLAGS`, `MAKELEVEL` and `MAKEFILES` cleared, as
  `make gate` does. It warns on, but still runs under, `MAVEN_ARGS`,
  `MAVEN_BASEDIR` (Maven's project directory, where `.mvn/` and the
  parent's gate configurations are read from), `MAVEN_DEBUG_OPTS` (any
  value counts: it is for mvnDebug's debugger, and the launcher hands it
  to java), `JDK_ALTERNATE_VM` (any value counts: java loads the JVM
  library it names), `PYTEST_ADDOPTS`, `PYTEST_PLUGINS`, `PYTHONOPTIMIZE`,
  `COVERAGE_RCFILE`, `COVERAGE_FORCE_CONFIG`, `BASH_ENV`, a JVM option that
  can skip tests (see below) in `MAVEN_OPTS`,
  `JAVA_TOOL_OPTIONS`, `JDK_JAVA_OPTIONS`, `_JAVA_OPTIONS`,
  `OPENJ9_JAVA_OPTIONS` or `IBM_JAVA_OPTIONS`, a mavenrc file a plain `mvn` runs
  (`/usr/local/etc/mavenrc`, `/etc/mavenrc` or `~/.mavenrc`, unless
  `MAVEN_SKIP_RC` is set), a
  `~/.m2/settings.xml` that defines profile properties (`<properties>`
  outside XML comments) or an `<activeProfile>` naming no profile that
  file defines (Maven activates a profile of that id from the project's
  POM; every `<id>` in its `<profiles>` section counts as defined, and
  without one every `<activeProfile>` counts), a `~/.m2/extensions.xml`
  (a regular file or a link to one, not a directory: Maven loads its core
  extensions, code in its JVM, whatever `MAVEN_SKIP_RC` says) and
  an ignored `.mvn/maven.config`, `.mvn/extensions.xml` or `.mvn/jvm.config`
  (Maven reads them whether git tracks them or not; `.mvn/wrapper/` does
  not count), a symlink at one of the three or at `.mvn` itself, wherever it
  leads (git tracks the link, so its target can differ per machine while the
  tree stays clean), a makefile that is not a regular file of the project git
  tracks (see below), a file pytest reads that git ignores (see below), and a
  committed POM profile or a settings file named in `.mvn/maven.config` that
  depends on ambient state (see below), which are often set on purpose.
  A JVM option that can skip tests is a word of the variable, found after
  every `"` and `'` is removed, at its start or after whitespace. Java strips
  quotes inside the JVM's own variables (`JDK_JAVA_OPTIONS`,
  `JAVA_TOOL_OPTIONS` ...); in `MAVEN_OPTS`, which the launcher word-splits,
  a quote stays literal, so removing every quote first can only over-count.
  The launcher of devkit's Maven or its JVM reads these variables. A word
  counts when it:
  - starts with `-D` or `@` (an `@argfile`), `-XX:VMOptionsFile=` or
    `-Xoptionsfile=` (OpenJ9) (an options file, which can set a `-D`),
    `-XX:Flags=` (a flags file), `-javaagent:`, `-agentpath:`,
    `-agentlib:` or `-Xrun` (they load code into Maven's JVM, like the
    user-level core extensions), or `-XXaltjvm=` or `-J-XXaltjvm=` (java
    loads another JVM library);
  - is one of the options that end java without running its main class
    or run another one instead, alone or followed by `=` (as `--module=x`
    is): `-version`, `--version`,
    `-fullversion`, `--full-version`, `-Xinternalversion`, `-help`,
    `--help`, `-h`, `-?`, `-X`, `--help-extra`, `--dry-run`,
    `--list-modules`, `-d`, `--describe-module`, `--validate-modules`,
    `-Xshare:dump`, `-XX:AOTMode=create`, `-XX:+PrintFlagsInitial`,
    `-XX:+PrintSharedArchiveAndExit`, `-XX:+JVMCIPrintProperties`,
    `-XX:+ReplayCompiles`, `-jar`, `-m` and `--module` (checked against
    JDK 25; nothing re-checks the list for a newer JDK, #399);
  - or, when it is none of those, has the form `-...:help` or `-...=help`
    (`-Xlog:help`, `-XX:StartFlightRecording:help`), which prints help and
    exits. A `-D...=help` is reported as `-D`.

  The message names the option without a trailing `:` or `=`, never the
  value; a help word is named whole, as its value is the literal `help`.
  `-showversion`, `-Xmx`, `-Xshare:auto`, `-XX:AOTMode=auto`,
  `-XX:+PrintFlagsFinal`, `-XshowSettings`, `-Xlog:gc`, `-verbose:gc`,
  `--add-opens`, `-ea` and a `-D` inside a word (`-XX:-DisableExplicitGC`)
  do not count, and neither do `--source` or a bare word, which would run a
  file or a class instead of Maven (#397). The Maven call itself refuses both,
  and every option above except most `-D` words, whatever runs it (see
  [Parent POM](#parent-pom)). The match runs under `LC_ALL=C`
  (the stages keep their locale), and a bash that cannot compile the patterns
  is detected before the check: `pre-push` says so and `make gate` records
  nothing.

  The POMs in scope are the root `pom.xml`, every POM a `<module>` names
  (in a profile, too) and every parent a `<parent>` reaches through its
  `<relativePath>` (default `../pom.xml`) inside the project, each followed
  transitively, read as Maven reads it: a `\` is a `/`, a trailing one is
  dropped, and only the whitespace XML allows is trimmed, whatever the
  locale. A parent outside the project is not read. They depend on
  ambient state when:
  - a POM in scope is not tracked by git (untracked or ignored);
  - a `<module>` uses a property (`${...}`), or names an existing directory
    outside the project;
  - `.mvn/maven.config` selects another root POM (`-f`, `--file`) or cannot
    be read; like Maven, the scan reads that file only when it is a regular
    file or a link to one;
  - `.mvn/maven.config` names a settings file (`-s`, `--settings`, `-gs`,
    `--global-settings`) that defines profile properties or activates a profile
    it does not define, as for `~/.m2/settings.xml` above, and that is not a
    regular file of the project git tracks: it is ignored, untracked, outside
    the project, below `.git`, or a symlink or reached through one. One that
    holds only mirrors, proxies or servers does not count, nor does one
    committed in the project or in a submodule. What a committed one takes from
    the machine, in a profile's `<activation>` or a `${env.X}`, is not looked
    at, unlike a POM's `<activation>`. A path counts unread when it uses a
    property other than `${user.home}` and `${session.rootDirectory}` or names
    no readable file. An option joined to another one (`-B-s`) is not looked
    for;
  - a POM holds a processing instruction other than its XML declaration;
  - an `<activation>` names an environment variable (`env.X` or `!env.X`)
    that is set and not empty (Maven reads an empty one as unset here), a
    name that is not a shell identifier, or a property `<name>` or `<value>`
    that uses a property (Maven interpolates both);
  - or an `<activation>` has an `<exists>` or `<missing>` path that uses
    `${env.X}` while X is set, even empty (Maven substitutes an empty value
    in a path); that uses a property other than `${env.X}`, `${basedir}`,
    `${project.basedir}`, `${project.rootDirectory}` and `${user.home}`;
    that holds a `\`, a `..` part or a trailing `/` (Maven normalises
    them); or that exists and git does not track (outside the project, or
    untracked or ignored inside it, but never the work tree's `.git`; `*`
    and `?` are literal, as they are to Maven). Maven resolves a relative
    path, `${basedir}` and `${project.rootDirectory}` per project it
    evaluates the profile for, which for a parent's profile is each module,
    so the path is tried against the directory of every POM in scope.

  Whitespace and attributes in the tags are read as Maven reads them. The
  scan is a static reading, not Maven's model builder: forms only a
  deliberate setup reaches are accepted misses (#150): a symlinked POM or
  activation path, XML
  entities and CDATA, an attribute value holding `>`, a POM reached only
  through a parent outside the project, a variable whose value is only
  newlines, a non-UTF-8 POM naming a non-ASCII path and a path with an
  internal newline. A scan that cannot read a POM or ask git
  fails closed: `make gate` records nothing and `pre-push` warns.

  The message names the POM and the variable, module or path as written,
  never a value. The JDK, the operating system and the JVM's own system
  properties are the machine's, which `pre-push` runs on too, not ambient: a
  profile they activate does not count, and a `-D` one is a JVM option
  above.

  The makefiles are those the gate's own `make lint-repo test` reads: the
  `Makefile`, or the `GNUmakefile` or `makefile` make prefers to it, and every
  file they include. One counts when git ignores it or does not track it, when
  it lies outside the project or below `.git`, and when it is a symlink,
  wherever it leads, or is reached through one: it can set a profile variable or
  add a prerequisite on one machine only. Devkit's own, included through
  `.devkit/make/`, do not count, nor does a file tracked in a submodule or an
  `-include` of a file that does not exist. An ignored `.env` included as a
  makefile counts too; include one that only some targets need under a condition
  on the goal, so that the gate does not read it:

  ```make
  ifneq ($(filter dev,$(MAKECMDGOALS)),)
  -include .env
  endif
  ```

  Both ask make for the list, with the goals `lint-repo test gate-makefiles`.
  Only a condition that tests for a goal with `filter`, as above, reads as in
  the gate. One that filters the gate's goals out, or a list of the goals the
  project allows, has to name `gate-makefiles` as well, and one that compares
  the whole list can hide a makefile. A name with a space usually counts, as
  make's list cannot be split at it. Accepted, as not seen: a makefile that only
  a recursive make or a recipe (`$(eval include .env)`) reads, one that hands
  its goals to a make started with a cleared environment, such as in a
  container, and those read before a makefile sets `MAKEFILE_LIST`. When make
  gives no list, `make gate` records nothing and `pre-push` warns: for example
  in a checkout whose pin is older than the installed hook, or where a
  `GNUmakefile` includes none of devkit's files or hands its goals to another
  make.

  The files pytest reads whether git tracks them or not count only in a project
  with a tracked root `pyproject.toml`. A pyproject directory is the nearest
  directory holding a tracked `pyproject.toml`. In every pyproject directory and
  each directory above it up to the top level (`make test` starts a session in
  each member's directory, and pytest searches upward) these count: the
  configuration files `pytest.toml`, `.pytest.toml`, `pytest.ini`,
  `.pytest.ini`, `pyproject.toml`, `tox.ini` and `setup.cfg`, and coverage's
  `.coveragerc` and `.coveragerc.toml`; and a `conftest.py`, whatever its path
  components are, because pytest loads every ancestor `conftest.py` of the
  session directory at startup. Below a pyproject directory, every `conftest.py`
  and every test module matching pytest's default `python_files` (`test_*.py`,
  `*_test.py`) counts, except one below a directory pytest does not enter: one
  its default `norecursedirs` skips (`.*`, `venv`, `build`, `dist`,
  `node_modules`, `*.egg`, `_darcs`, `CVS`, `{arch}`), `__pycache__`, or a
  virtual environment (a directory holding a regular file `pyvenv.cfg` or
  `conda-meta/history`). A pyproject directory's `test*/conftest.py` always
  counts, as pytest loads it at startup; a test module has no ancestor or
  `test*/` rule, since pytest collects it (an ignored one can patch the code
  under test by its import, and its tests lift coverage). A `pyvenv.cfg` or
  `conda-meta/history` counts too when the directory it makes a virtual
  environment is not the top level, is not below a directory pytest does not
  enter (nor named like one) and holds a tracked file, which a real environment
  never does: pytest skips any directory holding either file, so an ignored one
  deselects the tracked tests inside it. The project's own `norecursedirs`,
  `testpaths`, `python_files` and `collect_ignore` are not read, so a
  `conftest.py` they skip still counts. Accepted misses (#157): a `conftest.py`
  in a directory only a project setting makes pytest collect, a committed
  setting that names an ignored file (`--cov-config`, `-p`, `pythonpath` or a
  data path in `addopts`), which the screen does not parse, a test module
  matching only the project's own `python_files`, configuration above the top
  level, a path through a symlink or inside a nested repository (an ignored
  nested repository does not count), an ignored module that tests, a
  `conftest.py` or a plugin imports, a `sitecustomize.py` in a `PYTHONPATH`
  entry, a crafted `.pyc` whose recorded source mtime and size match, or one
  under `PYTHONPYCACHEPREFIX`, a pytest older than 8.3.2 (before 8.3.0 its
  virtual-environment test looks for `bin/activate*`, and 8.3.0 and 8.3.1 read
  only `pyvenv.cfg`, so it enters a directory holding only a marker it does not
  read, whose `conftest.py` the screen drops), and, on a case-insensitive
  filesystem or under `core.ignoreCase`, a name that differs from a screened one
  only in case. A screen that cannot ask git, or meets a tracked
  `pyproject.toml` path holding a newline, fails closed: `make gate` records
  nothing and `pre-push` stays silent (the `.mvn/` screen above fails the same
  way when git cannot list its files). Both screens neutralise the four
  `GIT_*_PATHSPECS` variables for the git calls that rely on pathspec magic, and
  an exported `BASHOPTS=nocasematch` does not fold their matches.
- Accepted: the screens above miss some machine-local input of the checks `make
  test` shares with `make lint`, so `make gate` can record a HEAD that CI
  rejects. An ignored `ruff.toml` or `.ruff.toml`, or, in a project that does
  not configure ruff, the user's own changes ruff's rules, and ruff skips even a
  tracked file that `.git/info/exclude` or the global excludes match. An ignored
  `.py` under vulture's paths or `.java` under `src/main/java` can hide an
  unused function or method, and an ignored `package-info.java` or
  `module-info.java` with `@NullMarked` a class outside NullAway's packages. The
  frontend pin check reads an ignored `pnpm-workspace.yaml` or lockfile.

- `make gate`, `make hooks` and every installed hook run under bash's
  privileged mode (`#!/bin/bash -p`), so their own shell imports no exported
  shell function (`export -f`, which bash passes on as a `BASH_FUNC_<name>%%`
  variable that every bash it starts imports) and sources no `$BASH_ENV`.
  When one is exported, each starts itself again before anything else, through
  `env` without every `BASH_FUNC_*` variable. Each refuses to run when it
  cannot list them, when one is left after that restart, or when
  `DEVKIT_UNEXPORTED`, the restart's marker, is already set while one is
  exported. So no exported
  function replaces git or another command in their screens or in a recipe
  they run: a recipe that calls an exported function fails under `make gate`,
  `pre-commit` and `pre-push` where a plain `make` finds it. Each also refuses
  to run when a shell starts it without privileged mode (`bash <script>`): run
  it by its path, as `make` and git do, or with `bash -p`. That refusal catches
  an honest run without `-p`, not a crafted environment: in such a start
  `$BASH_ENV` has already run, and an exported `SHELLOPTS` naming `privileged`
  passes it. `$BASH_ENV` still applies to every recipe, so `make gate` records
  nothing while it is set (any value counts: bash expands it before sourcing
  it) and `pre-push` warns on it when it runs its gate. After the strip (and,
  for the notices, the POSIX step below), each installed hook turns
  `nocasematch` off, as `make gate` does, so an exported
  `BASHOPTS=nocasematch` folds no comparison in a gate, a notice or a recipe
  they run, where a plain `make` keeps it.
  Right after the strip, the notices leave bash's POSIX mode (it comes from an
  exported `POSIXLY_CORRECT`; an exported `SHELLOPTS` no longer reaches the
  hooks' own shell under `-p`), since bash older than 5.1 cannot parse their
  process substitutions in it; the step is guarded so that no function named
  `set` runs; `make hooks` and `make check-hooks` (`scripts/hooks.sh`) leave it
  the same guarded way. `pre-commit` and `pre-push` keep POSIX mode, as a plain
  `make` does, so bash older than 5.1 cannot parse them and they refuse every
  commit and push there. An exported `BASHOPTS=failglob` or `SHELLOPTS=noglob`
  neither ends the stale-base notice nor changes which fetches it counts.

- `make gate` runs the push gate, `make lint-repo test` with `MAKEFLAGS`,
  `MFLAGS`, `GNUMAKEFLAGS`, `MAKELEVEL` and `MAKEFILES` cleared, so an outer
  `make -i`, `-k`, `-n` or `-o` cannot reach a stage (a command-line
  `VAR=value` still reaches the stages' environment, except that a profile
  variable (`MODULES`, `FRONTEND_DIR`, `JAVA_VERSION`, `COVERAGE_FLOOR`)
  counts under `make gate` only from the Makefile: with `MAKEFLAGS` cleared,
  a command-line `make gate MODULES=x` or `make -e gate` reaches the inner
  make as inherited and is ignored), and refuses `ONLY`.
  Before the stages it removes the old record. When they pass, it records HEAD
  in `git rev-parse --git-path devkit-verified-head` (per worktree), but only
  if the project is the git top level, HEAD has a commit, the tree was
  strictly clean at the start and at the end (no change, no untracked file, no
  dirty submodule, no assume-unchanged or skip-worktree entry; ignored files
  are fine; `git status` prints nothing on stderr either, and says nothing of
  a submodule whose working tree it cannot read, or whose object store lacks
  a blob (only `git fsck` in the submodule finds that), both accepted limits;
  `git status` runs with `core.fsmonitor` and `core.untrackedCache`
  off, without the optional index lock and with replace refs
  (`refs/replace/`, in a submodule too) off, and a second time against a
  throwaway index read from HEAD (kept in the git directory, and read without
  hooks), so git hashes every tracked file anew and a stat that a
  since-removed clean filter validated hides no edit; a submodule's own index
  is not re-read that way; `make gate` unsets git's local environment
  variables, as `pre-push` does, so neither an fsmonitor hook nor injected
  `GIT_CONFIG_PARAMETERS` can hide a change; the unset reaches the stages too,
  so a `safe.directory` or other setting supplied only through
  `GIT_CONFIG_COUNT`, `GIT_CONFIG_KEY_<n>` and `GIT_CONFIG_VALUE_<n>` is lost
  to them, and a stage such as `lint-secrets` can fail on dubious ownership
  under `make gate` where `make lint-repo` passes: set it in the global or
  system git config), no tracked file's `filter` attribute names a driver with
  `filter.<driver>.clean` or `.process` configured and none has the `ident`
  attribute set (git reads such a file through the filter, or collapses
  `$Id: ... $` to `$Id$`, which can make an edit read as clean, in an
  initialized submodule against its own configuration too; a project that
  tracks files through git-lfs therefore gets no record, and `pre-push` runs
  its gate; checked at both ends too), no gitlink lacks a `.gitmodules` entry
  (`git submodule` cannot list its filters, so an embedded repository added
  with `git add` gets no record until it has an entry or `git rm --cached
  <path>` removes it), HEAD did not move during the run (detected through the
  modification times of HEAD and its reflog and the reflog's size, so a move
  away and back by git in this worktree counts, however quickly it is made,
  though a reflog rewrite during the run that ends at its start size goes
  unseen, and no readable reflog means no record), the ref backend is not
  reftable, and none of `MAVEN_ARGS`,
  `MAVEN_BASEDIR`, `MAVEN_DEBUG_OPTS` and `JDK_ALTERNATE_VM` (any value
  counts), `PYTEST_ADDOPTS`, `PYTEST_PLUGINS`, `PYTHONOPTIMIZE`,
  `COVERAGE_RCFILE`,
  `COVERAGE_FORCE_CONFIG`, `BASH_ENV`, a JVM option `pre-push` warns on above in
  `MAVEN_OPTS`, `JAVA_TOOL_OPTIONS`, `JDK_JAVA_OPTIONS`, `_JAVA_OPTIONS`,
  `OPENJ9_JAVA_OPTIONS` or `IBM_JAVA_OPTIONS`, a mavenrc file a plain `mvn` runs
  (`/usr/local/etc/mavenrc`, `/etc/mavenrc` or `~/.mavenrc`, unless
  `MAVEN_SKIP_RC` is set) and a `~/.m2/settings.xml` that defines profile
  properties or activates a profile it does not define, or a
  `~/.m2/extensions.xml` that is a regular file or a link to one, is present,
  git ignores none of `.mvn/maven.config`,
  `.mvn/extensions.xml` and `.mvn/jvm.config`, none of the three nor `.mvn` is a
  symlink, none of the pytest files above is one git ignores, no POM in scope
  and no settings file `.mvn/maven.config` names
  depends on ambient state, as above (all four checked at the start and again at
  the end of the run, as the tree state is), and every makefile is a regular
  file of the project git tracks, as above (checked at the start only: make
  reads them all before it runs a goal's recipe). Recording never
  changes the exit status, and a passing run that records nothing says why.
  `pre-push` skips its gate only while HEAD equals the record, the tree is
  still strictly clean (read as above) and no clean filter or `ident` attribute
  applies to a tracked file.
- `check-hooks` reports without failing and is silent with `CI=true`, unless
  it refuses to run (privileged mode, above). Every worktree of
  a clone shares one hooks directory, so worktrees pinned to different
  devkit versions report each other's copies as stale. When a regular,
  non-symlink `.git-blame-ignore-revs` exists and `blame.ignoreRevsFile` is
  neither set in the clone's local or worktree config nor effective with
  `.git-blame-ignore-revs` (ignoring transient `command`-scope config), it
  prints a `NOTE` to run `make hooks`; it emits no blame `NOTE` under layout
  refusals (the project below the git top level or `core.hooksPath` outside
  the git directory) or on a git config read error.
- `git commit --no-verify` and `git push --no-verify` skip the gates once;
  CI stays the backstop. The screens in the hooks and in `make gate` guard
  against state set for another reason or by accident, not against a
  developer who evades them on purpose: `git push --no-verify` bypasses
  `pre-push`, and a hook can be edited or removed.

## Maven configuration

Shared gate configs live in `java/config/` (`checkstyle.xml`, `pmd-ruleset.xml`,
`eclipse-formatter.xml`, `spotbugs-baseline.xml`,
`findsecbugs-crlf-jboss-logging.txt`, `empty-list.txt`, the empty list file
several of the parent's pins name, `nullaway-packages.txt`, which hands
NullAway's packages and exclusions to [a check of `make lint` and
`make test`](#nullaways-packages), and for the [Vaadin parent](#vaadin-parent)
`spotbugs-vaadin.xml` and `pmd-ruleset-vaadin.xml`). devkit's [parent
POM](#parent-pom) reads them as
`${maven.multiModuleProjectDirectory}/.devkit/java/config/<file>`; PMD reads a
filtered copy of `pmd-ruleset.xml`, or of `pmd-ruleset-vaadin.xml` in a Vaadin
module (see [Parent POM](#parent-pom)). Project-specific files
(`dependency-check-suppression.xml`, `spotbugs-exclude.xml`,
`checkstyle-suppressions.xml`, `checkstyle-project.xml`, and a module's own
optional PMD ruleset) stay in the project.

SpotBugs runs at threshold `Low` with find-sec-bugs' security detectors
(`com.h3xstream.findsecbugs:findsecbugs-plugin` at `findsecbugs.version`) beside
its own, and reads devkit's `spotbugs-baseline.xml`, then a Vaadin module's
`spotbugs-vaadin.xml`, then the module's own
`spotbugs-exclude.xml`. devkit's excludes only
`THROWS_METHOD_THROWS_RUNTIMEEXCEPTION`, which reports every rethrow of a caught
`RuntimeException` (PMD's `AvoidThrowingRawExceptionTypes` still rejects a
`throw new RuntimeException(…)`), and find-sec-bugs' `JAXRS_ENDPOINT`, which
marks every JAX-RS method annotated `@Path` for a security review rather than
reporting a defect. The baseline admits a find-sec-bugs pattern only if it
reports a construct rather than a defect and fires at threshold `Low` on a
construct the stack assumes. Every other finding, find-sec-bugs' included, is
fixed, or excluded as narrowly as it stands: in the module's
`spotbugs-exclude.xml` by pattern and class or method, or with
`@SuppressFBWarnings`. A Vaadin module inherits the [Vaadin
parent](#vaadin-parent), whose filter silences four more patterns. A project
that sets `excludeFilterFile` itself replaces every file, devkit's exclusions
included. SpotBugs keeps the plugin's heap and
time limits (`maxHeap`, 512 MB, and `timeout`, 10 minutes); a project that needs
more sets `<maxHeap>` or `<timeout>`.

find-sec-bugs ships no log-injection sinks for JBoss Logging, the facade
devkit's Checkstyle prescribes, or for Quarkus' `io.quarkus.logging.Log`, so the
parent hands it `findsecbugs-crlf-jboss-logging.txt` through SpotBugs'
`<systemPropertyVariables>`, as the property
`findsecbugs.injection.customconfigfile.CrlfLogInjectionDetector`: a call on
`org.jboss.logging.Logger`, `org.jboss.logging.BasicLogger` or
`io.quarkus.logging.Log` that logs a value the analysis cannot trace to a
constant is a `CRLF_INJECTION_LOGS` finding. find-sec-bugs matches the type the
call names, so a call through any other type, a `@MessageLogger` interface for
one, is not covered. A project that adds sinks of its own sets that property to
the parent's value and its own entries, joined with `:`; the parent check
refuses a value without the parent's entry and a
`<systemPropertyVariables combine.self="override">` without it, since each drops
the sinks, and a `<jvmArgs>` that sets the property, which the parent's entry
defeats. SpotBugs splits its plugin list, and find-sec-bugs its sink files, on
`:`, so in a project path containing one find-sec-bugs would silently not load:
the parent check refuses such a path.

find-sec-bugs reads each of its options from the environment too, under the
property's name or with `_` for every `.`, and SpotBugs' forked JVM inherits
the environment. A system property set there wins over both, so the parent's
`<systemPropertyVariables>` also hold four options that can hide a finding:

- `findsecbugs.taint.customconfigfile`, whose file can declare a method's result
  safe, and `findsecbugs.jstlsafe.customregexfile`, whose file can declare a JSP
  expression safe: both devkit's empty file `java/config/empty-list.txt`;
- `findsecbugs.taint.taintedmainargument`, `true`;
- `findsecbugs.taint.workaroundvisitinvokedynamic`, `false`.

A module that needs another value sets the property in its own
`<systemPropertyVariables>`, which replaces the parent's; the parent check
refuses one in `<jvmArgs>`, where the parent's entry defeats it. Accepted: the
environment still sets find-sec-bugs' other options, the sinks files of its
other detectors included; a malformed one makes that detector fail, which is an
analysis error (below). And a module's
`<systemPropertyVariables combine.self="override">` that keeps the sinks entry
drops the four.

An analysis error, a detector failing on a class, is written to
`target/spotbugsXml.xml` but does not fail the check; devkit accepts that risk:
find-sec-bugs builds against an older SpotBugs plugin API than the analyzer
devkit pins, and devkit's own tests fail on an analysis error only for the code
shapes its two fixtures hold.

A rule that names a class, helper or field the project writes belongs to
the project, not to the shared configs: PMD's UnitTestShouldIncludeAssert runs
with its defaults, and a project names its own assertion helpers in the
`pmd.extraAssertMethodNames` property ([Parent POM](#parent-pom)). The shared
configs do keep the stack's conventions: JBoss Logging as the facade, a
static `LOG` logger field, `jakarta.annotation.Nullable`, and failsafe's `*IT`
names for integration tests, which Checkstyle's `AbbreviationAsWordInName`
accepts. The shared Checkstyle config states those conventions as rules
(`java/config/checkstyle.xml`; the [upgrade notes](upgrade/) list the rules each
release adds, renames or widens, by id, or by check name where a rule has
none): one logging facade (JBoss Logging; other logging APIs, `System.Logger`
and Quarkus' `io.quarkus.logging.Log`, which throws in a class Quarkus does not
transform, are banned; the log rules still read calls on `Log` where a project
suppresses `IllegalImport.QuarkusLog`), whose `*f` templates hold only `%s`
placeholders
(`RegexpMultiline.LogPlaceholder`: any other conversion formats with the JVM's
default locale), one `@Nullable` (every `Nullable` or `CheckForNull` annotation
but `jakarta.annotation.Nullable` is banned), no console output, no wildcard or
module imports, and no blanket or tool-switching suppressions. It requires
`final` on `catch` parameters, on the parameters of methods and constructors
that have a body, and on local and enhanced-for variables that are never
reassigned (not on a classic `for` loop's initializer variables,
try-with-resources resources or pattern variables), and bans reassigning a
method, constructor or lambda parameter, a record's compact constructor
excepted (`FinalParameters`, `FinalLocalVariable` and `ParameterAssignment`,
which have no id), in test sources as in main ones. It names `_` an acceptable
name for an unused binding. A project whose tests print, or capture log output
through a log manager, exempts its test sources from the
console-output rule or from `IllegalImport.LogManager` in its
`checkstyle-suppressions.xml`. The lookaheads keep a package path or an ancestor
directory of the checkout named `src/test` from exempting a main source below
`src/main/java`; the comment in `java/config/checkstyle.xml` lists the limits. A
checkout below a `src/main/java` directory exempts none of its tests:

```xml
<suppress id="RegexpSinglelineJava.ConsoleOutput"
          files="(?s)^(?!.*[\\/]src[\\/]main[\\/]java[\\/]).*[\\/]src[\\/]test(?!.*[\\/]src[\\/]main[\\/])[\\/]" />
<suppress id="IllegalImport.LogManager"
          files="(?s)^(?!.*[\\/]src[\\/]main[\\/]java[\\/]).*[\\/]src[\\/]test(?!.*[\\/]src[\\/]main[\\/])[\\/]" />
```

A project that wants its test sources exempt from `FinalLocalVariable` or
`FinalParameters` adds an entry of the same shape that names the check, which
has no id, in `checks`. That attribute is a regular expression searched in the
check's class name, its package included, so the entry gives the check's name
in full (`Final` alone also matches `NoFinalizer`):

```xml
<suppress checks="FinalLocalVariable"
          files="(?s)^(?!.*[\\/]src[\\/]main[\\/]java[\\/]).*[\\/]src[\\/]test(?!.*[\\/]src[\\/]main[\\/])[\\/]" />
```

A project's own Checkstyle rules live in `checkstyle-project.xml` at the
project root, a complete Checkstyle configuration (a `Checker` root). The parent
runs it as the checkstyle plugin's execution `project`, with its own
`configLocation` and `outputFile`, and the shared config at plugin level.

`make lint` runs `checkstyle:check` and `checkstyle:check@project`. The
execution's `check` goal binds to `verify` by default, so `make test`,
`make coverage` and `make install` run the project's rules too. The
execution inherits the plugin-level `propertyExpansion`, so a
`SuppressionFilter` on `${org.checkstyle.google.suppressionfilter.config}`
reuses the project's `checkstyle-suppressions.xml`; the shared config's
optional `SuppressionXpathFilter` likewise reads
`checkstyle-xpath-suppressions.xml` from each module's directory, when the
file exists. A project with no rules
of its own commits an empty `<module name="Checker"/>`; `make check` fails
when the file is missing.

Neither execution keeps a cache: the parent sets the plugin's `cacheFile` to
`/dev/null`, since a file that passed under a `suppressionsLocation` could keep
passing after that is removed. A module's own `<cacheFile>`, or a `cacheFile`
property in `checkstyle-project.xml`, can bring that back.

### Unused methods

`make lint` and `make test`, after its tests, fail on every non-private method
of the production classes that no production code reaches. A call from a test
does not count, and a method that only unused methods call is listed with them.
The check reads the compiled classes of every module Maven builds below the
project root together, whether or not `MODULES` lists it, and names the modules
it read when it passes; a module in a Git checkout of its own, such as a
submodule, is read only when `MODULES` lists it. `ONLY` skips the check, saying
so. It needs a `JAVA_VERSION` of 24 or later; that and the entries below are
checked before Maven starts.

Not reported:

- overrides and implementations of a supertype's method, `main`, enum and record
  built-ins, and the elements of an annotation type;
- classes generated under `target/generated-sources`, unless the module holds a
  source file of that package and name under `src/main/java`;
- a method with a library annotation, whatever its visibility, and a CDI
  observer or disposer method. `java.lang` annotations, `Nullable`, `Nonnull`,
  `NonNull`, `SuppressFBWarnings`, `JsonIgnore` and `Transactional` do not
  count, nor does an annotation the project declares itself or one with `SOURCE`
  retention, which is not in the class file;
- the accessors of a field with such an annotation, where `Inject` and
  `ConfigProperty` do not count either: a non-static `get` or `is` method
  without parameters, or a `set` method with one, named for the field in any
  case, with or without the field's own leading `is`.

A method kept on purpose gets a `[[java.unused-methods.accepted]]` entry in
`devkit.toml` with `method`, as the error prints it, and a non-blank `reason`.
An accepted method counts as called: what it calls, directly or further down,
needs no entry, and an entry whose method another accepted one reaches fails as
unneeded, since it would go on hiding the method once no accepted one calls it.
All entries named unneeded can go at once; of two accepted methods that call
each other, one keeps its entry. An entry that names no unused method fails too,
and so does another key, a repeated method or one not in the printed form. A
method only reached by reflection, a template or a serializer needs an entry as
well.

The check also fails on these, none of which an entry accepts:

- A supertype of a project class that is on no module's compile classpath:
  declare the dependency.
- Two modules that hold a class of the same name: rename or move one.
- A module that compiles classes for several Java releases into
  `META-INF/versions`: only a `module-info` is supported there.
- A dependency on a module the check does not read, one outside the project root
  or in a Git checkout of its own: list it in `MODULES`.
- A compile dependency on another module's `test-jar`: move what it shares to a
  module of its own.
- A symbolic link to a directory at `target/classes` or below it: make it a real
  directory. `make lint`'s SpotBugs run does not read through one either.

A module with sources but no compiled class, as `<skipMain>` leaves it
([Parent POM](#parent-pom)), is not checked, and the check says so. Run
`make clean` after adding `<skipMain>`, or the classes of the last build are
still read.

Accepted limits:

- A library annotation such as `@Retry` or `@VisibleForTesting` hides an unused
  method, and an annotated field hides its unused accessors.
- What an unused class calls in its constructors, its static initialiser and its
  overrides counts as called, and so does whatever a generated class calls.
- An override counts as called, and so does every bridge method the compiler
  adds. That hides an unused method of a project type which an override calls
  through `super`, or which is overridden with concrete types for its type
  parameters or with a narrower return type, and the public methods a public
  class inherits from a package-private one, static and final ones aside (#459).
- A call also counts for the methods the called one overrides and for those of
  the same signature its class inherits, so an interface method is not reported
  when only an implementation is called.
- An entry fails as unneeded also when a template or reflection reaches its
  method as well. Note that use at the method: it is reported again once no
  other code reaches it.
- A method only called from a module that is not read is reported. Look for
  callers there before deleting it: a build that skips a module's main classes
  does not notice the missing method.
- A call behind a constant that is false is not in the class file, so the method
  it names is reported.
- A module whose main classes only the tests of other modules call has all its
  methods reported.
- Every class under `target/classes` counts as the project's own, one that a
  plugin unpacked there included.
- Only `target/classes` is read. A module whose pom moves
  `<build><outputDirectory>` is named as not checked, or read with the classes
  an earlier build left there; review sees that in the pom. A module that
  depends on it fails the check, since its class path names another directory.

### Tool-named annotations

SpotBugs, NullAway and JaCoCo honour some annotations by their simple name, from
any package. The shared Checkstyle configuration checks such names where the
source writes them; `make lint` and `make test`, after its tests, also read the
compiled main classes, for the ones the source does not show. They fail on:

- an annotation whose name ends in `SuppressWarnings`, which SpotBugs honours as
  its own suppression. `java.lang`'s is never in a class file, so this is
  another one, usually a dependency's, which the source may reach as plain
  `@SuppressWarnings`: as a member type inherited from a dependency's class or
  interface, or from a package the project shares with a dependency;
- an annotation whose name ends in `SuppressFBWarnings` and whose `value` is not
  an array, as it is in SpotBugs' own. The source shows a bug type, but SpotBugs
  finds none and suppresses every finding;
- a repeated annotation whose container is named after a tool. javac writes
  two `@Mark` on one element as one annotation, the container type that
  `@Mark`'s `@Repeatable` names. One ending in `SuppressFBWarnings` silences
  SpotBugs, one named `NullUnmarked` or `Initializer` NullAway, and one whose
  name contains `Generated`, on a class or a method, leaves that code out of
  JaCoCo's coverage check.

It reads the annotations of classes, packages, fields, methods, parameters and
record components. A SpotBugs or NullAway name is reported on any of them, also
where the tool does not read it, such as `Initializer` on anything but a method:
the Checkstyle bans go by the name alone too.

The error names the place, the annotation and, for a container, the repeated
annotation. Remove the annotation, or use a repeated one only once; a single
SpotBugs finding is suppressed with SpotBugs' own `@SuppressFBWarnings` and its
bug type. There is no list of accepted ones, and a Checkstyle suppression does
not reach this check.

It reads the modules the unused-method check reads, and under `ONLY`, where that
check is skipped, the selected ones. It needs a `JAVA_VERSION` of 24 or later
too, under `ONLY` as well, where that is checked only after the Maven run. A
module with sources but no compiled class is not checked, and the check says
so. A symbolic link to a directory at `target/classes` or below it fails this
check as well.

Accepted limits:

- An annotation with `SOURCE` retention is in no class file. NullAway reads the
  source, so a dependency's container of that retention named `NullUnmarked` or
  `Initializer` still gets past every gate.
- Test classes are not read. SpotBugs and JaCoCo do not check them, and NullAway
  may be suppressed there.
- A class that an annotation processor generated, or that a plugin unpacked into
  `target/classes`, is read like the project's own. Its remedy is in the
  processor's or the plugin's configuration.
- A name that Checkstyle checks in the source is not reported here: a
  `*Generated*`, `NullUnmarked` or `Initializer` that is no container, and a
  `*SuppressFBWarnings` with an array or without a `value`. In code Checkstyle
  does not read, such as what Lombok generates with its `lombok.Generated`, the
  tools still honour them.
- A suppression that a dependency carries itself is not reported: one on its
  `package-info` for a package the project shares with it, which silences
  SpotBugs and NullAway in that package, and one on its method where the
  compiler copies it onto a bridge method of a project class. The project's
  source shows neither, and devkit does not vet the dependency graph.
- As for the unused-method check, only `target/classes` is read.

### NullAway's packages

Every top-level class compiled into a module's `target/classes` must lie in or
below a package `nullaway.annotated.packages` names, or be `@NullMarked`
(JSpecify's), itself or through its package or its `module-info`. `make lint`
and `make test`, after its tests, fail on any other: NullAway does not check it,
and takes what it returns for non-null. The error names the module, the package
and one of its classes. To fix it:

- add the package to the property, in the `<properties>` of the module's pom or
  of a project pom it inherits, where a value replaces the inherited one, by
  default `${project.groupId}`, so keep its entries; or move the classes to a
  package named there, or mark them `@NullMarked`;
- then run `make clean` once, since the compiler plugin does not recompile for a
  changed argument, and fix what NullAway reports in code it had not checked.

A project that adopts NullAway one package at a time names each package it
leaves out too, and excludes it with NullAway's own option in the property
`error-prone.extra.args`, several separated by commas:

```xml
<nullaway.annotated.packages>com.example</nullaway.annotated.packages>
<error-prone.extra.args>-XepOpt:NullAway:UnannotatedSubPackages=com.example.old</error-prone.extra.args>
```

The exclusion also takes every package below out of NullAway's check. So `make
lint` and `make test` also fail on a package the property names that lies below
an excluded one and is not excluded itself: stop excluding the package above and
fix its classes, or accept the loss by taking the one below off the list. Of
several `UnannotatedSubPackages` options the last counts, as for Error Prone.

To leave out only single classes of a package, such as the application class in
the root package, while the packages below stay checked, name the package and,
instead of excluding it, list the classes by their full names, separated by
commas, in `-XepOpt:NullAway:ExcludedClasses=` in the same property. NullAway
takes each name as a prefix: `com.example.App` also leaves out
`com.example.AppConfig`, and no check names that class. So give the class a name
that starts no other class's name, or leave it checked and fix what NullAway
reports in it.

The rule holds for every class in `target/classes`, whichever source root it
came from: one the pom adds beside `src/main/java`, or one an annotation
processor or a code generator fills. Generated code in the generator's default
package is configured into the project's packages, or named and excluded as
above.

An entry covers its package and the packages below it (`com.example` does not
cover `com.examples`), and none covers the unnamed package. The value is the one
Maven gives the compiler, so a `-D` and an active profile count. A mark on a
package covers the classes of that package, not those of the packages below it,
one on a class covers its nested classes, and one on a nested class or a method
covers nothing else.

It reads the modules the tool-named annotations check reads, under `ONLY` too,
with the same `JAVA_VERSION`. A module with sources but no compiled class is not
checked, and the check says so. NullAway does not run on a module whose pom
inherits none of devkit's parents. Listed in `MODULES`, it fails, here or, where
every class is `@NullMarked`, in the unused-method check, which `ONLY` skips;
one `MODULES` does not list is not read.

Accepted limits:

- A package left out through `error-prone.extra.args` is not named by this
  check, nor is one below it that is only `@NullMarked`, or whose entry in the
  property gave way to the excluded package's. An exclusion that no longer
  matches a package is not reported. Any other option there that switches
  NullAway off, wholly or in part, gets past the check too.
- A class that a plugin unpacked into `target/classes` counts as the project's
  own.
- An entry that NullAway would read as a regular expression names no package
  here.
- A `package-info` that a dependency holds for a package the project shares with
  it does not count, even where its `@NullMarked` makes NullAway check the
  project's classes.
- A project's own copy of a type that NullAway's library models trust passes
  once its package is named or it is `@NullMarked`. NullAway then checks the
  copy and still trusts it by its name: a `Validate.notNull` of commons-lang3
  that takes a `@Nullable` and checks nothing counts as a null check.
- `devkit.nullaway.packages` and `devkit.nullaway.args`, through which the
  parent hands the two properties to the check, are not for a project to set: a
  value of its own hides what NullAway does not check.

## Parent POM

`java/parent/pom.xml` is `de.vptr.devkit:devkit-parent`, the shared gate
configuration as a Maven parent. Since v0.2.0 a consumer's root pom must
inherit it, or a parent derived from it ([Quarkus parent](#quarkus-parent),
[Vaadin parent](#vaadin-parent)), and Maven reads it through the link:

```xml
<parent>
  <groupId>de.vptr.devkit</groupId>
  <artifactId>devkit-parent</artifactId>
  <version>0.16.0</version>
  <relativePath>.devkit/java/parent/pom.xml</relativePath>
</parent>
```

- Its version is the release tag without the `v` (`v0.16.0` → `0.16.0`),
  literal, never a property. A bump edits it together with `version` and
  `commit` in `devkit.toml`. The parent is published to no repository: the
  link is the only way to reach it.
- Every target that runs Maven (`check`, `install`, `lint`, `format`, `test`,
  `coverage`, `audit`, `clean`, and a consumer's own script that sources
  `scripts/lib/get_maven.sh`) runs the Maven that `scripts/lib/pinned_maven.sh`
  pins (the version and the SHA-256 of its distribution tarball live there),
  never `mvn` on `PATH` and never `./mvnw`. The first such target on a machine
  downloads it from the first entry of `DEVKIT_MAVEN_MIRROR` that serves it,
  which needs curl, tar, and `sha256sum` or `shasum`, refuses it unless the
  SHA-256 matches, and keeps it, read-only, in
  `${XDG_CACHE_HOME:-$HOME/.cache}/devkit/tools/maven-<version>/`; later runs
  need no network for it. `DEVKIT_MAVEN_MIRROR`, an environment variable, is an
  ordered list of Maven repository base URLs separated by spaces, tabs or line
  breaks. Unset, empty or blank, it is devkit's default list:
  `https://maven.vptr.de/central` (devkit's own),
  `https://maven-central.storage-download.googleapis.com/maven2` (Google's
  mirror of Central), `https://repo.maven.apache.org/maven2` (Central). A value
  replaces that list whole; `https://repo.maven.apache.org/maven2` alone asks
  Central only. Every Java target validates the value, not only a download: no
  `@` anywhere, and each entry `https://`, a non-empty host and an optional
  path, with no `?`, `#`, whitespace or control character, and it is refused
  otherwise without being printed. devkit prints the URLs on a download and in
  `make check`'s report, so they must hold no secret anywhere, a path token
  included. The download tries the entries in turn: any failed download moves to
  the next entry, a 404 included, since the SHA-256 decides whichever entry
  serves it, and a SHA-256 mismatch fails at once without trying the next. Only
  the last entry's download is retried, up to three times as for gitleaks
  (Repository gates); an earlier entry gets one attempt, which costs up to about
  10 seconds when it never answers, and up to 300 when it accepts and stalls.
  `make check`'s report of outdated version pins
  (`scripts/java/version_check.py`) reads each artifact's `maven-metadata.xml`
  from the same list, names it in its header, and validates the value at least
  as strictly (it splits on the same three separators, and its `\s` also refuses
  non-ASCII whitespace and U+001C to U+001F within an entry). A lookup moves to
  the next entry when one gives no answer, times out, breaks off its answer, or
  answers with a 5xx status or 429; any other answer, a 404 included, is final
  for that artifact, so an artifact one entry lacks is never fetched from the
  next. An entry that gave no answer, timed out or broke off its answer is
  skipped for the rest of the run, with a line naming it; with one entry, the
  remaining pins land under "Could not check" at once. A 5xx or 429 does not
  skip the entry, so one that answers slowly costs that time on every lookup.
  Each lookup gives up on an entry after 60 seconds of wall clock, or once its
  metadata passes 1 MiB, and a pin with an artifact no entry serves lands under
  "Could not check". One run's answers can come from several entries, and a
  mirror that caches metadata can delay an outdated line, or print a false
  "ahead" line, by its cache lifetime. It orders a version by its dot-separated
  numbers, trailing zeros ignored, whatever release line they belong to. A word
  after them names a release (`Final`, `GA`, `RELEASE`), a pre-release (`alpha`,
  `beta`, `a1`, `b1`, `rc`, `cr`, `m`, `milestone`, `pr`, `pre`, `preview`,
  `ea`, `snapshot`), which is never a newer version to move to and orders below
  the release of its own numbers, or a flavour: any other word, such as `-jre`
  or `-android`, even one that changes with each release (`.SP1`, `.v20141014`).
  A pin is offered releases of its own flavour or of none, its own first between
  equal numbers, so a pin whose flavour changes with each release counts as up
  to date until a release without one is newer. A pin it cannot order (`1.0-2`,
  `r09`), or one with no release to offer it, is reported as not compared; a
  published version it cannot order is passed over. It reads the root pom and
  the poms its `<modules>` name (profiles included), and theirs, recursively,
  parsed as `parent_check.py` parses a pom (below), each with the root's
  properties and its own, and follows no `<parent>`. It reads them more loosely
  than Maven does; its report is advisory, so a misread shows only as a wrong or
  missing line. By default, a download and every `make check` ask devkit's host
  first, Google's mirror only when that fails in the ways listed above, and
  Central last. `DEVKIT_MAVEN_MIRROR` steers only these two: Maven's own
  resolution of plugins and dependencies follows Maven's settings
  (`~/.m2/settings.xml`, `-s` or `-gs` in `.mvn/maven.config`). Authenticated
  mirrors and air-gapped seeding are unsupported (#134). The pinned-Maven
  download is capped at 100M per download on any curl; a larger one fails like
  any failed download. The pin and the cache path stay. A cache entry without a
  launcher fails with the command that removes it, for a retry. A project's
  `mvnw` is optional, of any distribution type, for an IDE or a bare build.
  `get_maven.sh` first adjusts `MAVEN_OPTS` for the JDK Maven runs on
  (`$JAVA_HOME/bin/java`, else `java` on `PATH`), then runs `python3_floor`,
  which exits 13 below python3 3.11, then
  `scripts/java/parent_check.py`, and only then the download, so a bad python3
  or parent fails offline. It reads the project poms: the root pom, the poms its
  `<modules>` name (profiles included), and theirs, recursively, and, from every
  project pom, the pom in the project, not outside it, that its
  `<parent><relativePath>` reaches (by default `../pom.xml`, a directory meaning
  its `pom.xml`, an empty one none) when Maven reads that pom as the parent: the
  same groupId and artifactId as the `<parent>` asks for, each as written (an
  empty `<groupId/>` is not the asked one, only an absent one is the pom's own
  `<parent>`'s), and the same version as text (so `${revision}` asked of
  `${revision}` is read), or the asked version a range containing it, which is
  compared as dotted integers, trailing zeros ignored, for one interval or
  `[v]`, and for nothing else (a range it cannot compare counts as read, and is
  refused below where a project pom holds the parent); but never one of devkit's
  own. As in Maven, the `<modules>` of a pom reached only as a parent are not
  read. A pom Maven reads as the parent from a file outside the project, or
  reaches there with a range the check cannot compare, even when reached
  through a link inside it, is read too, and so is every pom its own `<parent>`
  reaches in turn, as Maven reads it (such a range counting as read), in the
  project or not, until a path reaches nothing, Maven does not read the pom
  there, or the pom was met before on a chain. Such a chain pom gets the rules
  below on how a parent is read (two paths, a parent the project holds that
  Maven skips, a range the check cannot compare, a path climbing above `/`), but
  none of those on a project pom's content, and it may not inherit one of
  devkit's parents. In compared coordinates, a pom whose groupId or artifactId
  is written with `${` is not the one asked for, as Maven compares the text, but
  counts as holding the parent when the other coordinate matches. An in-project
  parent that no `<modules>` entry and no working `<relativePath>` reaches is
  not recognised as in-project: Maven reads it from a repository, and that copy,
  which `parent_check` cannot read, can inherit a devkit parent and look it up
  remotely. This is an accepted risk: finding such a pom takes a scan of the
  whole tree, which would also refuse the poms Maven never reads as a parent:
  those under `src/it`, `target/` or test resources, and vendored copies of
  other projects. It trims a text as Maven does, removing only the whitespace
  XML allows (space, tab, line break), takes the last of a duplicated
  `<properties>` entry, as Maven does, and reads a path as Maven does: `\` as
  `/`, an absolute one below the pom's directory, and from every location the
  pom is reached at, not where a symlink leads. A path is tested as Java's file
  system does, so a `.` segment after a file name reaches nothing and a trailing
  `/` is dropped. It reads a tag as Maven does, a namespace prefix kept as part
  of the name (`x:relativePath` is no `<relativePath>`), resolves the HTML
  entities (`&nbsp;`, `&eacute;`) that Maven's reader resolves, refuses an
  undefined one in text (one in an attribute value is dropped, where Maven fails
  to parse the pom) and a `standalone="yes"` pom that uses one (an
  over-refusal), refuses a DOCTYPE, whose entities and attribute defaults Maven
  does not apply, and refuses a path climbing above `/`. A `<relativePath>`
  holding `${` is read literally, as Maven does. Profiles count whether they are
  active or not. It fails, with one `ERROR` line (a character that is not
  printable shown escaped) and exit status 14, when
  - a project pom, `devkit.toml` or one of devkit's parent files cannot be read
    or parsed (malformed, an undefined entity in text, an encoding the XML
    reader cannot decode, such as Shift_JIS, which Maven reads: an
    over-refusal), or a path to one cannot be resolved or encoded; or a chain
    pom, or a pom a `<relativePath>` leaving the project or on a chain reaches,
    even one Maven does not read there, cannot be read or parsed, or the path a
    chain pom's `<relativePath>` names cannot be resolved or encoded: the
    `<parent>` that leads there cannot be checked. The message names the project
    pom whose `<relativePath>` leads there; the project may not own that pom:
    fix it, or point that project pom's `<relativePath>` at a pom in the
    project;
  - the root pom, or a pom file a `<modules>` names, is named again by a
    `<modules>`, at another location, through a symlink: when both are built,
    Maven fails on it, possibly after looking a devkit parent up remotely.
    List the module once, by its real path, and drop the listing through the
    link;
  - the `<parent>` of two poms the check walks, project or chain poms, writes
    one groupId, artifactId and version (as text, so `1` and `[1,2)` differ) and
    reaches it at two different paths (through a symlink, or as two files, in
    the project or outside it): when both are built, Maven reads it locally by
    the first path only and looks it up in a repository for the other. Point
    every `<relativePath>` asking for it at one file, by its real path;
  - a `<module>` of the root pom, or of a pom a `<modules>` names, holds `${`:
    Maven expands it from the pom's properties, but the check does not, so it
    would check no pom below it. Name the module's directory literally;
  - the non-devkit `<parent>` of a project pom or a chain pom names a groupId
    and artifactId that another project pom holds (one a `<modules>` names or a
    pom reached as a parent, or the file its own `<relativePath>` reaches; a pom
    whose groupId or artifactId is written with `${` counts as holding any
    parent whose other coordinate matches), but Maven does not read that pom as
    the parent: the version differs (as text, or outside the asked range), is a
    property, or is empty, the groupId is empty, or the `<relativePath>` is
    empty, reaches a pom with other coordinates (in the project or outside it)
    or reaches nothing. Maven then looks the parent up in a repository, and that
    copy can look a devkit parent up remotely. Point the `<relativePath>` at the
    project's pom and ask for the version it declares, as a literal. Where Maven
    skips that pom because its own groupId is empty or its groupId or artifactId
    is written with `${`, write them literally; where its `<version/>` is empty,
    give it a version and ask for it as a literal. A project that takes an
    intermediate parent from a repository on purpose is refused too, while a
    repository parent no project pom holds passes;
  - the `<parent>` of a project pom or a chain pom asks for a range the check
    cannot compare with the version of the pom its `<relativePath>` reaches,
    which has the asked groupId and artifactId, where a project pom holds those
    coordinates (the pom it reaches, if it lies in the project): a range other
    than one interval of dotted integers, one asked of a parent version that is
    not dotted integers (such as `1.0-SNAPSHOT`), one where a bound or the
    parent version holds a number of over 4300 digits, which Python does not
    convert, or one holding whitespace other than space, tab or line break (a
    non-breaking space, which Maven keeps). Whether Maven reads that pom is
    unknown, and if it skips it, it looks a copy up in a repository. Ask for the
    version it declares, as a literal, or, where its `<version/>` is empty, give
    it a version. Such a pom also counts as read: the check walks it, so the
    rules on reading a parent apply to it and its chain (two paths, a devkit
    parent above it, in the project or outside it), an over-refusal where Maven
    skips the pom;
  - a project pom, a chain pom, or a pom a `<relativePath>` leaving the project
    or on a chain reaches declares a DOCTYPE, whose entities and attribute
    defaults Maven does not apply, so the check and Maven would read different
    poms. Remove it, or, outside the project or on a chain, fix that pom or
    point the project pom's `<relativePath>` at a pom in the project;
  - a project pom's non-devkit `<parent>` is read by Maven from a pom outside
    the project, or reaches one with a range the check cannot compare, and that
    pom, or any chain pom further up its parents, in the project or not, has a
    `<parent>` of devkit's (`de.vptr.devkit`): the check reads no pom outside
    the project for the rules on a project pom's content and cannot tell which
    devkit copy Maven reads through one, and a `<relativePath>` that reaches no
    devkit parent there makes Maven look it up remotely. A chain that comes back
    into the project is refused too, even where the pom it comes back to reads
    devkit's parent from the project's own `.devkit`, as the root does: an
    over-refusal. Inherit devkit's parent through the project's own
    `.devkit/java/parent/pom.xml`, with no pom outside the project in between;
  - a `<module>` or `<relativePath>` of a project pom, or the `<relativePath>`
    of a chain pom, has `..` segments that climb above `/`: Maven keeps the
    extra `..` in a module's path, so it meets one pom at a second path, and
    resolves a `<relativePath>` as the file system does, so what it reads
    depends on the checkout's depth. Remove the extra `..` segments, or, for a
    chain pom, fix it or point the project pom's `<relativePath>` at a pom in
    the project;
  - the project's path contains `:`, on which SpotBugs splits its plugin list,
    so find-sec-bugs would silently not load;
  - the project's path contains `&`, `<` or `"`, which the resources
    filtering of the Vaadin parent's PMD ruleset copy would write unescaped
    into its XML (refused for every project, so a module that adopts the
    Vaadin parent later does not break);
  - the project's path contains `\`, which the Java build reads as a path
    separator, so it would compile nothing, run no test and still pass;
  - the project's path contains `#`, `?` or `%`, which `license-maven-plugin`'s
    `file://` `artifactFiltersUrl` URI built from the project directory would
    truncate or misparse;
  - any project pom sets `devkit.spotbugs.filters` or `devkit.pmd.ruleset`,
    hooks of the derived parents, not override points (a `-D` on the command
    line, in `MAVEN_ARGS` or in `.mvn/maven.config` is not refused here, as for
    the versions, but fails at `validate`: the enforcer executions
    `devkit-pmd-ruleset` and `devkit-spotbugs-filters`, see below);
  - the root pom's `<parent>` is none of devkit's parents;
  - a project pom, in a profile too, gives maven-help-plugin a `<configuration>`
    or `<dependencies>`, or cyclonedx-maven-plugin one of these or a
    `<version>`: `make audit` judges the effective POM and the SBOM those
    plugins write. Declaring either without them stays allowed;
  - a project pom that inherits one of devkit's parents, directly or through
    project poms, gives flatten-maven-plugin, in a profile too, a `<version>`,
    `<configuration>` or `<executions>`: they would change the published pom.
    Declaring it without them stays allowed;
  - a project pom inherits the Quarkus parent or the Vaadin parent, and any
    project pom, in a profile too, sets of that platform what
    [Quarkus parent](#quarkus-parent) and [Vaadin parent](#vaadin-parent) list;
  - a project pom whose `<parent>` is one of devkit's parents lies in or below
    a symlinked directory inside the project from which no `<relativePath>`
    reaches that parent: Maven reads the path from where it reaches the pom,
    but the file system follows the link, so where a link changes the depth
    neither the path from the link nor the one from the real directory works,
    and Maven would look the parent up remotely. A link at the same depth as
    its target (unless a rule above refuses it), a real directory below one,
    and a project reached through a symlinked ancestor of its root are
    fine. Reach such a pom only by its real path, in `<modules>` and in
    any `<relativePath>`;
  - the `<relativePath>` of any project pom whose `<parent>` is one of
    devkit's parents is not exactly the path from that pom's directory to
    that parent's file: `.devkit/java/parent/pom.xml`,
    `.devkit/java/quarkus/pom.xml` or `.devkit/java/vaadin/pom.xml` for the
    root pom, `../.devkit/java/vaadin/pom.xml` for an `app-ui/pom.xml` that
    inherits `devkit-vaadin-parent`;
  - any project pom's `<parent>` has the groupId `de.vptr.devkit` and an
    artifactId none of devkit's parents has: Maven would look it up remotely;
  - the `<parent><version>` of a project pom whose `<parent>` is one of
    devkit's parents is not `devkit.toml`'s `version` without the `v`;
  - the pinned checkout is a defective release: its parent POM declares
    another version, one of its parent files is missing, a derived parent
    does not inherit the one before it at the pinned version through its
    explicit `<relativePath>`, or declares a `<version>` of its own or no
    `<groupId>` of its own;
  - a project pom whose `<parent>` is one of devkit's parents has no
    `<groupId>` of its own: it would inherit `de.vptr.devkit`, for its
    artifacts and for NullAway's default packages;
  - any project pom defines one of the parent's `*.version` properties, or one
    of the derived parents' a project pom inherits: a partial migration. To try
    another tool version, pass it on the command line
    (`mvn -Dcheckstyle.version=… verify`) instead, which is unchecked as a
    bare build is; through `MAVEN_ARGS` or `.mvn/maven.config` the targets
    run it too, but the version is unrecorded and so unchecked
    ([Plugin checksums](#plugin-checksums)),
    except that `make lint`, `make test` and `make install` fail on a
    `vaadin.version` with the frontend selected
    ([Vaadin parent](#vaadin-parent));
  - any project pom sets `maven-compiler-plugin`'s `<compilerArgs>` or
    `<annotationProcessorPaths>`, or spotbugs-maven-plugin's `<plugins>`,
    without `combine.children="append"` or with `combine.self="override"`, or
    sets `combine.self="override"` on spotbugs-maven-plugin's `<configuration>`;
  - any project pom sets surefire's or failsafe's
    `<excludedEnvironmentVariables>` as nested elements without
    `combine.self="override"`: Maven ignores them beside devkit's list;
  - any project pom sets spotbugs-maven-plugin's `<systemPropertyVariables>`
    property `findsecbugs.injection.customconfigfile.CrlfLogInjectionDetector`
    to a value that does not keep the parent's entry among its `:`-separated
    parts (in every entry, where it repeats the property: Maven uses the
    last, and the check does not rely on which one wins), overrides
    `<systemPropertyVariables>` without keeping it, or sets in `<jvmArgs>` that
    property or another one the parent's `<systemPropertyVariables>` hold;
  - for any project pom that inherits one of devkit's parents, directly or
    through project poms, the value of `nullaway.annotated.packages` or of
    `nullaway.excluded.field.annotations` holds whitespace: the parent passes
    both inside Error Prone's argument, which Error Prone splits on spaces,
    reading the rest as its own flags (one can switch NullAway off); an entry
    holding another blank names nothing. The values read are the pom's own
    `<properties>` entry (the last, if duplicated) and each profile's, active or
    not, the message naming its `<id>`; whitespace in a property the value
    refers to is not seen, nor is a value set by a `-D`. Whether the packages
    hold the project's code is judged after the build
    ([NullAway's packages](#nullaways-packages));
  - devkit's base parent defines no `nullaway.annotated.packages`: a defective
    release;
  - the append, sinks and `<excludedEnvironmentVariables>` rules above fail for
    a derived parent itself (a defective release, reported as such).
- maven-enforcer-plugin (execution `environment`, goal `enforce`, at `validate`)
  checks the environment with two rules. `requireJavaVersion` holds the JDK
  Maven runs on to `devkit.jdk.range`, default `[0,)`, any JDK; make passes
  `-Ddevkit.jdk.range=[N,N+1)` for the project's `JAVA_VERSION` N, so under make
  that JDK is required exactly, and the message names `JAVA_VERSION` and
  `JAVA_HOME`. `requireMavenVersion` holds Maven to `devkit.maven.range`,
  default `[3.9.9,)`, the floor of a bare or IDE build. The default goes no
  lower because Maven 3.9.8 built Quarkus projects that passed the build and
  failed at runtime. An override is the project's call, and lowering it is at
  its own risk; it must still admit the pinned Maven, which passes at the
  default. `make check` runs the execution directly (`enforce@environment`),
  which resolves the enforcer's closure: on a cold `~/.m2` it needs Central or
  the project's mirror, and a resolution failure shows as exit 11 too, as does
  a failed rule.
  `install`, `lint`, `test` and `coverage` enforce it at `validate`; `clean`,
  `format`, `audit` and a bare goal do not. `devkit.jdk.range` is no override
  point: the command line beats the POM. Nor do `enforcer.skip`,
  `enforcer.fail`, `enforcer.skipRules` or `enforcer.rules` reach the execution,
  whatever a project set them to for its own executions. A project that declares
  the plugin itself keeps its own executions beside this one, which merges by
  id. A second execution, `coverage-data`, runs at `verify` (see JaCoCo below).
  A third, `cpd-tokens` (goal `enforce`, at `validate`), fails the build
  unless `pmd-cpd.minTokens` is a whole number: a blank one (an unset shell
  variable behind a `-D` in `MAVEN_ARGS`, an empty `-D` in `.mvn/maven.config`,
  or an empty element in a pom makes one) would make maven-pmd-plugin fall back
  to its own default of 100 tokens, and a value such as the control character
  0x1f is read as blank too. It checks the parent's `devkit.cpd.minTokens`, an
  internal property not for a project to set, which model interpolation fills
  in from `pmd-cpd.minTokens` the way it fills CPD's `<minimumTokens>`, so the
  rule sees CPD's value: a system property of `pmd-cpd.minTokens` (`MAVEN_OPTS`,
  `.mvn/jvm.config`) neither hides a blank pom value nor trips the rule with a
  blank one CPD never sees.
  `install`, `lint`, `test` and `coverage` run it; `make check` and a bare goal
  such as `mvn pmd:cpd-check` do not; `enforcer.skip`, `enforcer.fail`,
  `enforcer.skipRules` and `enforcer.rules` do not reach it. Two limits are
  accepted: a `-D` or a project property of `devkit.cpd.minTokens` itself
  masks it, a deliberate act of the kind of `-Djacoco.check.skip=true`; and
  a project that configures maven-pmd-plugin's `<minimumTokens>` itself is
  not checked, since the rule reads the property, not the plugin's
  configuration.
  A fourth and a fifth, `devkit-pmd-ruleset` and `devkit-spotbugs-filters`
  (goal `enforce`, at `validate`, one `requireProperty` rule each), fail the
  build unless the two hooks of the derived parents (see below) hold what those
  parents set: `devkit.pmd.ruleset` must be `pmd-ruleset.xml` or
  `pmd-ruleset-vaadin.xml`, and `devkit.spotbugs.filters` empty or the Vaadin
  parent's one entry, `,` and the path of its `spotbugs-vaadin.xml` under
  `.devkit/java/config`. A `-D` or a `.mvn/maven.config` value naming another
  ruleset or adding a SpotBugs filter file would replace the PMD rules or
  silence SpotBugs findings; a pom property of either name is refused earlier
  by `parent_check`. They are two executions because maven-enforcer-plugin
  3.7.0 runs only the first of two `requireProperty` rules in one. As for
  `cpd-tokens`, `install`, `lint`, `test` and `coverage` run them, `make check`
  and a bare goal such as `mvn pmd:check` do not, and `enforcer.skip`,
  `enforcer.fail`, `enforcer.skipRules` and `enforcer.rules` do not reach them.
  A sixth, `devkit-pmd-assert-names` (goal `enforce`, at `validate`, one
  `requireProperty` rule with the regex `[\w$,\s]*`), fails the build when
  `pmd.extraAssertMethodNames` holds anything but ASCII letters, digits, `_`,
  `$`, commas and white space, from any route (`-D`, `.mvn/maven.config`, pom
  property): the value goes unescaped into an attribute of devkit's PMD
  ruleset, where a quote or an angle bracket would rewrite the ruleset. Its
  literals are the two hook executions' (`enforcer.skip`, `enforcer.fail`,
  `enforcer.skipRules` and `enforcer.rules` do not reach it).
  A project's plugin-level `maven-enforcer-plugin` configuration does not
  reach the six executions (each configuration is `combine.self="override"`),
  so a `<level>WARN</level>` there does not downgrade them; a project changes
  one by redeclaring it by id.
- It pins every gate tool's version, and flatten-maven-plugin's,
  maven-dependency-plugin's, maven-enforcer-plugin's and
  maven-resources-plugin's, as a property (`checkstyle.version`,
  `checkstyle-plugin.version`, `compiler-plugin.version`,
  `cyclonedx-plugin.version`, `dependency-check-plugin.version`,
  `dependency-plugin.version`, `eclipse-formatter.version`,
  `enforcer-plugin.version`,
  `error-prone.version`, `findsecbugs.version`, `flatten-plugin.version`,
  `jacoco-plugin.version`, `license-plugin.version`, `nullaway.version`,
  `pmd-plugin.version`, `pmd.version`, `resources-plugin.version`,
  `spotbugs-plugin.version`, `spotbugs.version`, `spotless-plugin.version`,
  `surefire-plugin.version`; and the derived parents': the Quarkus parent's
  `quarkus.platform.version`, `netty.version`, `vertx.version`,
  `postgresql.version` and `jackson.version`, the Vaadin parent's
  `vaadin.version`, `vaadin.node.version` and `jackson3.version`), and
  manages the `org.jacoco` artifacts at the JaCoCo plugin's version, so
  Quarkus' own JaCoCo matches the plugin's. `pmd.version` is the PMD and CPD
  that `pmd-plugin.version` runs, in place of the ones the plugin brings.
  `spotbugs.version` is the analyzer
  `spotbugs-plugin.version` runs, which SpotBugs is told to use as a plugin
  dependency; the parent manages `com.github.spotbugs:spotbugs-annotations`
  at it, in scope `provided`, so a project that uses `@SuppressFBWarnings`
  (with a `justification`, a convention the gates do not check), the
  in-source alternative to `spotbugs-exclude.xml`, declares that artifact
  without a `<version>` or `<scope>`; a literal version or scope, or one
  behind a property of another name, overrides the parent's (a project
  property named `spotbugs.version` fails `parent_check`, as every parent
  version property does). The managed version and scope also apply to a
  declaration that keeps its `<version>` but has no `<scope>`, and where another
  dependency brings the annotations in. The annotations and their `jsr305`
  leave the runtime classpath and the packaged artifacts with no edit, but
  `provided` is not transitive: a module (or a downstream user) that got the
  annotations through another module stops compiling ("package
  edu.umd.cs.findbugs.annotations does not exist"). Each module that uses
  them declares the artifact itself (no version, no scope), or the root pom
  declares it once in its `<dependencies>` so every module inherits it.
- It sets `project.build.sourceEncoding` and `project.reporting.outputEncoding`
  to `UTF-8`, the encoding the shared configs read; a project's own
  `<properties>` override them.
- Surefire and failsafe set `quarkus.jacoco.report=false`,
  `quarkus.log.console.enabled=false` and `quarkus.log.file.enabled=false` in
  the test JVM: jacoco-maven-plugin writes the coverage report (quarkus-jacoco's
  own would show 0%), and Quarkus test runs stay quiet in every surefire and
  failsafe run without relying on user-property promotion. A project that
  wants any of them back sets it to `true` in its own
  `<systemPropertyVariables>`.
- Surefire and failsafe also hand the test JVM the id of their execution, as
  `devkit.execution`. They skip an execution whose settings match an earlier
  one's, and the id makes them differ, so every execution runs, under a bare
  `mvn` too; two that differ in nothing else run the same tests twice, also
  where one is failsafe's `default`, which the parent brings, or surefire's
  `default-test`, which Maven does. Without the id, the second of two otherwise
  alike is also skipped where one includes a JUnit engine that the other
  excludes or, under the targets, where the `<groups>` of one are the
  `<excludedGroups>` of the other. The targets do not show it. The id does not
  reach a module that inherits no devkit parent, or one whose own
  `combine.self="override"` drops it: there, give the second execution a
  `<reportsDirectory>` of its own, `target/<name>-reports`
  ([Scripts](#scripts)). Accepted: the parent check does not refuse such an
  override, which skips no execution where the module has one per plugin.
- It configures the compiler (`-Werror`, `-Xlint:all` minus `classfile`,
  Error Prone with NullAway; `@SuppressWarnings("serial")` or
  `("this-escape")` silences one site, and a module where the construct is
  pervasive (a framework such as Vaadin) or cannot be annotated (generated
  sources) appends `-Xlint:-serial` or `-Xlint:-this-escape` to its
  `<compilerArgs combine.children="append">`; a Vaadin module inherits the
  [Vaadin parent](#vaadin-parent), which does), surefire and
  failsafe, and activates failsafe, license (`add-third-party`), SpotBugs,
  PMD (with CPD; `printFailingErrors` logs each failing violation), Checkstyle
  (the shared config and the execution `project`), JaCoCo (agent, report and
  coverage check) and Spotless (the Eclipse formatter, with static imports
  first, then java, javax, jakarta, org, com, then the rest), whose checks
  run at `verify`, and resources, whose execution `pmd-ruleset` (the copy PMD
  reads, and the values [NullAway's packages](#nullaways-packages) is checked
  with) runs at `initialize`.
  Spotless keeps no index of the files that passed (`upToDateChecking`), since
  it would skip them after a bump that changes `eclipse-formatter.xml`; a
  module's own `<upToDateChecking>` with `<enabled>true</enabled>` can bring
  that back.
  JaCoCo's check skips itself without execution data, so the enforcer
  execution `coverage-data` (goal `enforce`, at `verify`) fails a module whose
  output directory (`target/classes`) holds a class file other than
  `package-info.class` and `module-info.class` while `target/jacoco.exec` does
  not exist, naming the module. It only tests that the file exists: one left by
  an earlier run counts, as it does for JaCoCo's check, so a clean build, as in
  CI, is the authoritative one. It is off when `jacoco.check.skip`,
  `skipTests` or `maven.test.skip` is `true` (so under `make install`), when no
  coverage minimum is checked either. JaCoCo's `<skip>` on the `check` execution
  or the plugin does not switch it off, and `enforcer.skip`, `enforcer.fail`,
  `enforcer.skipRules` and `enforcer.rules` do not reach it. Its script is built
  from the properties and paths it reads, so a build must not pass an untrusted
  string as one of those property values. A module without execution data:
  - has no tests: it gets one, or sets `jacoco.check.skip` to `true` in its
    own `<properties>` when it is meant to have none (interfaces, annotations
    or generated code alone);
  - has tests that do not run under the agent (surefire skipped in the
    plugin's configuration, an `argLine` without `@{argLine}`): it repairs
    the test run. A module whose tests must not run is an exception: it
    sets `<skipTests>true</skipTests>` in its own surefire `<configuration>`
    and `jacoco.check.skip` to `true` in its `<properties>`. `make coverage`
    passes `-DskipITs=false`, so a module whose integration tests must not
    run either sets `<skipITs>true</skipITs>` in its failsafe
    `<configuration>`. So is a module whose tests must run without the agent:
    it sets `<skip>true</skip>` in its own jacoco-maven-plugin
    `<configuration>`, and `jacoco.check.skip` likewise. A monolith that runs no
    test at all, or none under the agent, fails `make coverage`, no module
    having written a coverage report this run;
  - is tested only by integration tests while `skipITs` is `true`: it sets
    `<skipITs>false</skipITs>` in its own maven-failsafe-plugin
    `<configuration>`, not in its `<properties>`, where a `-DskipITs=true` in
    `MAVEN_ARGS` or `.mvn/maven.config` beats it, and its integration
    tests then run in every `make test`, or it switches only this execution
    off by redeclaring `coverage-data` by id with `<skip>true</skip>`, which
    leaves `make coverage` enforcing its minimum where `jacoco.check.skip`
    would switch that off too; a module that relocates JaCoCo's data file
    switches the execution off the same way.

  dependency-check and cyclonedx-maven-plugin are configured but not activated;
  `make audit` runs them by their coordinates (see [Scripts](#scripts)).
  dependency-check reads the NVD key from the environment variable
  `NVD_API_KEY` (`nvdApiKeyEnvironmentVariable`), so the
  parent puts no key into the Maven model that `help:effective-pom` and debug
  output print; a project's own `<nvdApiKey>` takes precedence over the
  variable and puts it back. It fails on a finding scored at or above the root
  pom's `dependency-check.failBuildOnCVSS`.
  License skips every artifact whose groupId is exactly the module's own: a
  sibling under it is not third party, and neither is any other artifact
  published under that groupId; a sibling under another groupId is. License
  allows only the names the parent lists in `includedLicenses`, compared
  exactly: a dependency under any other fails the build, and one passes when any
  one of its licenses is listed, since Maven reads a pom's licenses as
  alternatives. Three things the plugin never checks: the npm packages of a
  Vaadin frontend, whose licenses `make audit` checks ([Scripts](#scripts));
  with `failOnMissing` off, a dependency with no license, which passes (the
  plugin keys it "Unknown license", which is listed); and a system-scope
  dependency. The
  "Unknown license" entry lets `failOnMissing` report a dependency with no
  license; a project that replaces the list keeps it, or such a dependency
  fails as forbidden instead. The parent sets no `excludedLicenses`: every name
  the allowlist omits already fails, and a blacklist beside it would guard only
  a project that changes the list, and such a project can also turn
  `failOnBlacklist` off. So a name a project appends is allowed, whatever it
  is, and no blacklist remains for a project that empties the list. Since the
  parent sets none, a project's own `excludedLicenses` applies at any level,
  in the execution, at plugin level or as the `license.excludedLicenses`
  property; its names are separated by `|` and compared exactly, so none may
  wrap over a line. Excluding a name the allowlist does not hold leaves a
  dependency that also has an allowed name passing, and excluding an allowed
  name fails one under that name alone. A
  dependency whose pom names licenses that all apply,
  or misstates its license, is declared in the override file below, whose line
  replaces every license of that artifact; the check then reads the declared
  name, so it must be a listed one. A dependency whose pom declares no license
  gets one in the module's `src/license/override-THIRD-PARTY.properties`, one
  `groupId--artifactId--version=License name` line each, which the plugin
  reads by default and never writes. Its error message names
  `src/license/THIRD-PARTY.properties` instead, which the plugin reads too,
  whether `license.useMissingFile` is set or not; devkit pins both paths, so
  neither a `license.overrideFile` nor a `license.missingFile` property moves
  them. Prefer the override file: under `<useMissingFile>true</useMissingFile>`
  in `add-third-party`, `force` has the plugin rewrite the missing file, with a
  fresh timestamp, on every build.
- NullAway also checks test sources. It treats a field a test framework
  injects as initialized (`ExcludedFieldAnnotations`: NullAway's own list,
  which covers Mockito's `@Mock`, `@Spy`, `@Captor` and `@InjectMocks`,
  JUnit's `@TempDir` and `jakarta.inject.Inject`, plus the property
  `nullaway.excluded.field.annotations`, which adds Quarkus' `@InjectMock`,
  `@InjectSpy` and `@TestHTTPResource`), and an AssertJ, Truth or Hamcrest
  assertion such as `assertThat(x).isNotNull()` as a null check
  (`HandleTestAssertionLibraries`; NullAway reads JUnit's `assertNotNull` as
  one anyway). A test that passes `null` on purpose still suppresses
  NullAway on that method: the shared Checkstyle config bans
  `@SuppressWarnings("NullAway")`, a sub-key such as `"NullAway.Init"` and
  the alias `"CheckNullabilityTypes"` in main sources and allows them under
  `src/test`, so no project suppression line is needed for it. Three more rules
  ban code that silences NullAway through a type it knows by its qualified name.
  Outside `src/test`, `MatchXpath.TestAnnotationInMain` reports the
  test-framework annotations NullAway takes for initializers or injected fields,
  and `MatchXpath.AnnotationProcessorInMain` reports
  `javax.annotation.processing.Processor` and `AbstractProcessor`; each also
  reports a wildcard import of those packages. In every source,
  `MatchXpath.NullAwayPackage` reports a package declaration in one of the
  library packages it lists. A project that needs one anyway (a test-support
  module, a module that implements or runs annotation processors, another test
  source root, a stub of a library's type) suppresses the id for those files in
  its `checkstyle-suppressions.xml`.
- flatten-maven-plugin (execution `flatten`, at `verify`, after the tests
  and Quarkus' build) writes the pom a lifecycle `install` or `deploy`
  publishes (to `target/.flattened-pom.xml`), in its `ossrh` mode. It
  holds the project's coordinates; the `<name>`, `<description>`, `<url>`,
  `<licenses>`, `<developers>` and `<scm>` Maven Central requires; its
  dependencies, test-scoped ones dropped; its own
  `<dependencyManagement>`; and its `<profiles>`, not activated. Values
  are resolved at build time, `${revision}` and those in profiles
  included. It has no `<parent>`, `<build>`, `<modules>`, `<properties>`,
  `<repositories>` or other project metadata. With devkit's flatten
  configuration, an installed or published artifact never refers to
  devkit's parent, so a build outside the reactor resolves it without
  devkit: a downstream project, or `ONLY` on a module that depends on a
  sibling. That sibling comes from the local repository as the last
  `make install` left it; one never installed resolves like any other
  dependency, from the remote repositories, so `make install` comes
  first. Its configuration is not an override point: a project's own would
  merge into devkit's, so `parent_check` refuses it.
  devkit sets the modes, so no `-D` property changes them, but the skip
  properties `-Dflatten.skip=true` and `-Dflatten.flatten.skip=true`
  publish the unflattened poms again.
- The consumer sets `maven.compiler.release`, which the compiler and PMD's
  `targetJdk` read, and overrides these properties in its own
  `<properties>`:

  | Property | Default |
  | --- | --- |
  | `jacoco.check.lineMinimum` | `0.90` |
  | `jacoco.check.branchMinimum` | `0.80` |
  | `jacoco.check.skip` | `false`; also switches off the enforcer execution `coverage-data` |
  | `pmd-cpd.minTokens` | `65`; must be a whole number; a blank or non-numeric value fails the build (enforcer execution `cpd-tokens`) |
  | `dependency-check.failBuildOnCVSS` | `0`; read from the root pom only, where `make audit` runs dependency-check; `make audit` fails on a finding whose CVSS score is at or above it; `0` fails on every finding, scored or not, and above `0` a dependency-check finding with neither score nor severity passes, while an OSV finding without a score fails; `11` fails on none; like any property, a `-D` in `MAVEN_ARGS` or `.mvn/maven.config` sets it too |
  | `pmd.extraAssertMethodNames` | empty; comma-separated names, without spaces, of the project's own assertion helpers, which UnitTestShouldIncludeAssert accepts besides PMD's defaults (`assert*`, `verify*`, ...), e.g. `statusCode,greetingIs`; a value holding any character but ASCII letters, digits, `_`, `$`, commas and white space fails the build at `validate` (enforcer execution `devkit-pmd-assert-names`) |
  | `skipITs` | `true`; a module that opts its integration tests in sets `<skipITs>false</skipITs>` in its own maven-failsafe-plugin `<configuration>`, which a `-DskipITs=true` in `MAVEN_ARGS` or `.mvn/maven.config` does not beat, as it beats a property |
  | `vaadin.require.home.node` | `true`; Vaadin parent only: whether the Vaadin build, dev mode and the tests require the Node of the user's home (see [Vaadin parent](#vaadin-parent)) |
  | `vaadin.ci.build` | `true`; Vaadin parent only: Vaadin's `ci-build` for the Quarkus build step (see [Vaadin parent](#vaadin-parent)) |
  | `vaadin.pnpm.enable` | `true`; Vaadin parent only: whether the Vaadin build, dev mode and the tests install with pnpm rather than npm, and which lockfile `check_frontend_deps.py` reads (see [Vaadin parent](#vaadin-parent)) |
  | `vaadin.react.enable` | `true`; Vaadin parent only: whether the Vaadin build, dev mode and the tests include Vaadin's React integration; at `false` the module commits its frontend files (see [Vaadin parent](#vaadin-parent)) |
  | `jvm.args` | empty; Quarkus parent only: Quarkus' own property, appended, space-separated, to the quarkus-maven-plugin's `<jvmArgs>` after the shared ones (see [Quarkus parent](#quarkus-parent)) |
  | `devkit.maven.range` | `[3.9.9,)`; the enforcer's Maven range for a bare or IDE build, which the pinned Maven under make meets at the default; an override is the project's call, lowering it at its own risk (Maven 3.9.8 built Quarkus projects that failed at runtime), and must still admit the pinned Maven |
  | `nullaway.annotated.packages` | `${project.groupId}`, which an override replaces, as a module's does an inherited one; package names, comma-separated, without whitespace (`parent_check` fails otherwise); must cover every main class that is not `@NullMarked`, or `make lint` and `make test` fail ([NullAway's packages](#nullaways-packages)) |
  | `nullaway.excluded.field.annotations` | `io.quarkus.test.InjectMock,io.quarkus.test.junit.mockito.InjectSpy,io.quarkus.test.common.http.TestHTTPResource`; comma-separated, without whitespace (`parent_check` fails otherwise), added to NullAway's own `ExcludedFieldAnnotations`, which an override keeps; an override replaces this whole value, these three included, so a project adding a name repeats them |
  | `error-prone.extra.args` | empty; appended to the Error Prone argument, e.g. `-XepExcludedPaths:.*/target/generated-sources/.*`; it can also switch Error Prone and NullAway off (accepted: see "Accepted: overrides the pins leave open" below) |

- PMD does not read `pmd.extraAssertMethodNames` itself: at `initialize` the
  parent's maven-resources-plugin execution `pmd-ruleset` copies
  `pmd-ruleset.xml` and the file `devkit.pmd.ruleset` names (the same file
  unless the Vaadin parent sets it) to `target/devkit/` in each module, filling
  in `${pmd.extraAssertMethodNames}` (the only placeholder `pmd-ruleset.xml`
  carries; the Vaadin file also carries `${project.build.directory}`; any
  `${…}` added to either is expanded too), and PMD reads that copy. The value
  is filled in unescaped, which is why `devkit-pmd-assert-names` refuses
  characters other than those of names, commas and white space. Every target
  that runs PMD runs `initialize` first; a bare `mvn pmd:check` reads the
  previous build's copy, or fails after a `clean`. The CPD goals read no
  ruleset, so a bare `mvn pmd:cpd-check` needs no `initialize`. A project's
  plugin-level maven-resources-plugin configuration and its build filters do
  not reach the copy, and `maven.resources.skip` does not skip it; a project
  that redeclares the execution `pmd-ruleset` itself does reach it. The same
  execution writes `target/devkit/nullaway-packages.txt`, which holds the
  packages and `error-prone.extra.args` for the check of
  [NullAway's packages](#nullaways-packages).

- A module drops one rule of devkit's PMD ruleset, keeping every other rule and
  the filled-in `pmd.extraAssertMethodNames`, without copying the file. It
  redeclares PMD's `<rulesets>` with one entry, a `pmd-ruleset.xml` of its own,
  and that file references the filtered
  copy, `target/devkit/pmd-ruleset.xml`, and excludes the rule. The example
  drops `ConstructorCallsOverridableMethod`; a module that inherits the
  [Vaadin parent](#vaadin-parent), whose constructors call setters while
  building the UI, needs no recipe for that rule, which the parent's ruleset
  drops, and uses it only for a further one. The module's pom:

  ```xml
  <plugin>
    <artifactId>maven-pmd-plugin</artifactId>
    <configuration>
      <rulesets>
        <ruleset>${project.basedir}/pmd-ruleset.xml</ruleset>
      </rulesets>
    </configuration>
  </plugin>
  ```

  The plugin goes in the `<build>` of the module's pom. The `pmd-ruleset.xml`
  beside that pom:

  ```xml
  <?xml version="1.0" encoding="UTF-8"?>
  <ruleset name="Module PMD Rules"
      xmlns="http://pmd.sourceforge.net/ruleset/2.0.0"
      xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
      xsi:schemaLocation="http://pmd.sourceforge.net/ruleset/2.0.0 https://pmd.sourceforge.io/ruleset_2_0_0.xsd">
    <description>devkit's rules without ConstructorCallsOverridableMethod.</description>
    <rule ref="target/devkit/pmd-ruleset.xml">
      <exclude name="ConstructorCallsOverridableMethod" />
    </rule>
  </ruleset>
  ```

  PMD expands no `${…}` in the reference, and resolves a relative path against
  the directory Maven runs from, the project root under make, not against the
  file that holds it. In a module of a multi-module project the reference is
  the module's directory as `MODULES` lists it, then `/target/devkit/`:
  `app/target/devkit/pmd-ruleset.xml` for the `MODULES` entry `app`. The bare
  `target/devkit/pmd-ruleset.xml` there reads the root's copy, if the last build
  left one, which holds the root's `pmd.extraAssertMethodNames`, not the
  module's. A module on the Vaadin parent that drops a further rule references
  that parent's copy instead,
  `<module dir>/target/devkit/pmd-ruleset-vaadin.xml`
  (`target/devkit/pmd-ruleset-vaadin.xml` in a single-module application;
  `ui/target/devkit/pmd-ruleset-vaadin.xml` for the `MODULES` entry `ui`), not
  `pmd-ruleset.xml`, which would bring `ConstructorCallsOverridableMethod`
  back; only a module on the Vaadin parent has that copy. From another directory
  PMD fails where no file is at that path and reads whatever file is there
  otherwise: run a module from the root (`mvn -pl <module dir>`), not from
  inside it. The `<rulesets>` list carries no `combine.children="append"`: it
  replaces the parent's entry, where an appended one would keep the rule. One
  place is silenced with `@SuppressWarnings("PMD.<RuleName>")`.

- `MAVEN_ARGS` reaches every Maven call of the targets above:
  `MAVEN_ARGS=-Pproduction make install` applies a profile, and
  `MAVEN_ARGS=-DskipITs=false make test` runs the integration tests once.
  The exceptions include what the targets force after it: `make test` and
  `make coverage` set `skipTests`, `maven.test.skip` and
  `maven.test.skip.exec` to `false`, and `make lint` `maven.test.skip` (see
  the pins below); and the test selectors, which they empty: `-Dtest`,
  `-Dit.test`, `-Dgroups`, `-DexcludedGroups` and the includes, excludes and
  engine selectors do not narrow `make test` or `make coverage` (see the forcing
  below). A bare `mvn -Dtest=… test` still narrows, and `ONLY=` narrows by
  module.
  What `make audit` forces is listed with that target.
  The resolver keys of [Plugin checksums](#plugin-checksums) override its
  own.

- `MAVEN_ARGS` and `.mvn/maven.config` may not hold a Maven option that lets a
  target pass while a gate fails: `--fail-never` (`-fn`), which ignores every
  failure; `--non-recursive` (`-N`), `--projects` (`-pl`) and `--resume-from`
  (`-rf`), which leave modules unbuilt (`ONLY` narrows a target instead); and
  `--version` (`-v`), `--help` (`-h`), `--encrypt-master-password` (`-emp`) and
  `--encrypt-password` (`-ep`), which end Maven before any goal runs.
  `scripts/lib/mvn_checked.sh` refuses each before Maven starts, on every Maven
  call of the targets, in every spelling Maven 3.10.3 reads as that option: with
  one or two dashes (`--v`, `-version`), with a value after `=`
  (`--projects=core`), as a one-letter option with more text after it (`-vx`),
  or after another option's first letter or its `=` (`-B-v`, `--quiet=-v`). It
  names the option and where it found it, never the word or a value. It also
  refuses a word of `MAVEN_ARGS` or a line of `.mvn/maven.config` that starts or
  ends with a double quote, a `-D` word included: Maven joins such a word with
  the words after it or strips the quote, so an unterminated one in `MAVEN_ARGS`
  could take in the arguments a target forces (`-DskipTests=false` among them),
  and a quoted option would pass the check unseen. It reads `MAVEN_ARGS` as
  Maven's launcher splits it (at spaces, tabs and newlines; single or double
  quotes group a word and are removed) and `.mvn/maven.config` as Maven reads it
  (one argument per line, a line ending at a line feed or a carriage return,
  blank lines and lines starting with `#` skipped, nothing trimmed), from the
  directory Maven's launcher takes it from: `MAVEN_BASEDIR` when set and not
  empty, otherwise the nearest directory holding a `.mvn/` directory, upward
  from the working directory or from the POM or directory that the first `-f` or
  `--file` among the call's own arguments names (the working directory when the
  launcher cannot enter that directory). It reads the file only when it is a
  regular file or a link to one, as Maven does, and fails the target when it
  cannot read it. The options a target or script passes as its own arguments
  (`-N` in `make check`, `-pl` for `ONLY`) are not refused: a script that calls
  `MVN_CMD` passes such an option that way. `--file` (`-f`) is not refused
  (#314), nor is `--log-file` (`-l`), which hides from `make coverage` only what
  [Scripts](#scripts) accepts.

  In both places it also refuses two properties, set with `-D` or `--define`
  (one joined to another option, `-B-D name`, is not looked for): `java.home`,
  whose java surefire and failsafe fork (`JAVA_HOME` sets the JDK of the whole
  build), and `maven.ext.class.path`, whose extension Maven loads before any
  goal and which can end the build with 0. Every other `-D` stays allowed.

  Accepted, since each has an ordinary use:
  - a goal word in `MAVEN_ARGS` runs before the target's own goals, in every
    module, as `default-cli`: with the parent's plugin-level configuration only,
    outside the execution-level pins, and unverified when
    [Plugin checksums](#plugin-checksums) does not list its plugin. One that
    changes files (`spotless:apply`) does so before the gates read them. Maven
    itself rejects a goal word in `.mvn/maven.config`;
  - an extension that `.mvn/extensions.xml` or the user's
    `~/.m2/extensions.xml` declares runs in Maven's JVM before any goal, so it
    can change what a gate sees or end the build with 0.

- The targets' Maven calls read no mavenrc file (`/usr/local/etc/mavenrc`,
  `/etc/mavenrc`, `~/.mavenrc`): `scripts/lib/mvn_checked.sh` sets
  `MAVEN_SKIP_RC`, as such a file runs after its checks, where it could set
  what they refuse or end the call with 0. What a mavenrc sets (`JAVA_HOME`,
  say) goes into the environment instead, and a proxy into `<proxies>` in
  `~/.m2/settings.xml`. While one exists, `make gate` records nothing and
  `pre-push` warns ([Git hooks](#git-hooks)), as a plain `mvn` that a project's
  own prerequisite runs reads it; removing it or setting `MAVEN_SKIP_RC` ends
  that.

- `scripts/lib/mvn_checked.sh` screens a committed `.mvn/jvm.config` before
  Maven starts, on every Maven call of the targets, and refuses:
  - the JVM options listed under [Git hooks](#git-hooks) as ending java or
    replacing its main class (alone or followed by `=`), `-XX:+ReplayCompiles`
    among them, and `--source` (alone or followed by `=`);
  - an option that reads options from a file or loads an agent: `@argfile`,
    `-XX:VMOptionsFile=`, `-XX:Flags=`, `-Xoptionsfile=`, `-javaagent:`,
    `-agentpath:`, `-agentlib:` and `-Xrun`, and one that makes java load
    another JVM library: `-XXaltjvm=` and `-J-XXaltjvm=`;
  - an option that loads classes from a path ahead of Maven's own, which can
    replace Maven's main class: any `-Xbootclasspath...`, `--patch-module`,
    `--upgrade-module-path` and `--module-path` (each alone or followed by
    `=`), and `-p`;
  - `-XX:+UnlockDiagnosticVMOptions` and `-XX:+UnlockExperimentalVMOptions`,
    which unlock options no list here tracks (`-XX:+ReplayCompiles` ends java
    with 0 behind the first, and JVMCI loads a native library behind the
    second);
  - the `-D` properties `maven.conf` and `maven.ext.class.path`, which make
    Maven load classes from a path before any goal runs, `java.home`, whose
    java surefire and failsafe fork, and `user.dir`, whose project Maven
    builds, and a `-D` word whose property name (the text up to its first `=`)
    holds a glob character. Every other `-D` system property stays allowed:
    the gate-tuning ones are governed by "Accepted: overrides the pins leave
    open" below and #379, and no other is screened beyond those four names and
    the glob rule. `-Duser.home=<dir>` is accepted: a container user without a
    home directory needs it, though Maven then reads the settings and
    extensions of that directory's `.m2/`;
  - a help word, an option ending in `:help` or `=help` (`-Xlog:help`,
    `-XX:StartFlightRecording:help`), outside `-D` words. This refuses some
    `-Xlog:` spellings java would run (`-Xlog:all=warning:help`, which sends
    log output to a file named `help`, and `-Xlog::help`), an accepted cost:
    the rule is the same `-...:help`/`-...=help` form as the Git hooks screen,
    kept identical across the copies, and those spellings have no use;
  - a NUL byte or a backslash anywhere in the file, a `-D` value included;
  - a glob character (`*`, `?`, `[`) outside a `-D` value, because `bin/mvn`
    expands the file's words unquoted. The one exception is a `-Xlog:` word
    whose literal text before its first glob character is not a prefix of
    `-Xlog:help`: `-Xlog:gc*:stdout` stays allowed, `-Xlog:*` and `-Xlog:h*`
    do not, since an expansion keeps that literal prefix;
  - a bare word, one that does not start with `-`, unless it is the single
    value right after `--add-exports`, `--add-opens`, `--add-reads`,
    `--add-modules`, `--limit-modules`, `--enable-native-access`, `-cp`,
    `-classpath` or `--class-path` (`bin/mvn`'s own later `-classpath`
    overrides the last three, so they are harmless). One of those options with
    no value, followed by another option or at the end of the file, is refused
    too;
  - a project path holding `|`, `\` or a newline, whenever the file is
    screened, since `bin/mvn` builds a `sed` command from the project path
    every time it reads the file (a `|` silently drops every option, and a
    crafted directory name rewrites them); and a `&` in the project path, but
    only when the file references `$MAVEN_PROJECTBASEDIR` or
    `${MAVEN_PROJECTBASEDIR}`.

  The message names the option, or the class of word, and where it found the
  file; it never prints a value or a path.
  The screen reads the file as Maven 3.10.3's `bin/mvn` does. The project base
  is `MAVEN_BASEDIR` when set and not empty, otherwise the same upward `.mvn/`
  walk as the `.mvn/maven.config` bullet above; an empty base reads
  `/.mvn/jvm.config` and does not fall back to the working directory. The file
  is skipped unless it is a regular file or a link to one, and refused when it
  cannot be read. `\r` and `\n` join the lines into one, `#` is not a comment
  (`bin/mvn` does not strip it, so a `#` word is a bare word),
  `$MAVEN_PROJECTBASEDIR` and `${MAVEN_PROJECTBASEDIR}` are substituted, and
  words split on spaces and tabs. A NUL byte is refused because the launcher's
  command substitution drops it. The `jdk.compiler` `--add-exports` and
  `--add-opens` lines, `-Xmx` and the other `-D` system properties stay
  allowed. The screen is a denylist of the options listed above, not an
  allowlist, which would refuse harmless options too. The options that name an
  archive stay allowed: under `-XX:SharedArchiveFile=` and `-XX:AOTCache=`, a
  missing, corrupt or valid archive left a broken build failing (JDK 25), and a
  JDK without CRaC or OpenJ9 ends with 1 on `-XX:CRaCRestoreFrom=` and
  `-Xshareclasses`. Accepted, unmeasured: those two on a JDK that has them, and
  an archive built to replace classes.

- `scripts/lib/mvn_checked.sh` screens the environment variables that carry
  JVM options the same way, on every Maven call of the targets, whatever runs
  them (`make gate` and `pre-push` have a screen of their own, under
  [Git hooks](#git-hooks)): `MAVEN_OPTS`, `MAVEN_DEBUG_OPTS`,
  `JAVA_TOOL_OPTIONS`, `JDK_JAVA_OPTIONS`, `_JAVA_OPTIONS`,
  `OPENJ9_JAVA_OPTIONS` and `IBM_JAVA_OPTIONS`. It refuses in each every option
  and bare word it refuses in `.mvn/jvm.config`, and reads each as its own
  reader does:
  - `bin/mvn` expands the two `MAVEN_` ones unquoted, so their words split at
    spaces, tabs and newlines, a quote is a literal character, the rule on
    glob characters applies, and a backslash is refused outside a `-D` value
    (bash 5.0 as `/bin/sh` reads it as a pattern character);
  - java reads the other five itself, so their words split at any
    whitespace, a single or double quote groups a word and is removed, and a
    glob character is allowed, since nothing expands it. That split is
    unmeasured on an OpenJ9 JDK, the only one that reads the last two.

  It also refuses:
  - in `_JAVA_OPTIONS`, `OPENJ9_JAVA_OPTIONS` and `IBM_JAVA_OPTIONS`, the `-D`
    properties `java.class.path`, `classworlds.conf`, `maven.home` and
    `maven.multiModuleProjectDirectory`. java applies `_JAVA_OPTIONS` after
    its command line, so there they override what `bin/mvn` passes and replace
    Maven's main class or the `.mvn/` directory it reads (unmeasured for the
    OpenJ9 two). In the other variables and in `.mvn/jvm.config`, `bin/mvn`'s
    own values come later and win, so they stay allowed;
  - `JDK_ALTERNATE_VM`, whatever its value: java loads the JVM library in the
    directory it names.

  The message names the option, or the class of word, and the variable, never
  a value. An empty variable is skipped. `-Xmx`, `--add-exports` and every
  other `-D` system property stay allowed (`-Duser.home` among them, as above).

- It commits the files the table above lists. `.mvn/jvm.config` carries
  the `jdk.compiler` `--add-exports` and `--add-opens` lines as devkit's
  `tests/fixtures/java-monolith/.mvn/jvm.config` lists them. The parent
  reads `checkstyle-suppressions.xml`, `checkstyle-xpath-suppressions.xml`
  (optional) and `spotbugs-exclude.xml` from `${project.basedir}`; a
  multi-module project that keeps one `checkstyle-suppressions.xml` at the
  root overrides the checkstyle plugin's `<propertyExpansion>` in its own
  `<pluginManagement>`, which replaces both properties, as
  `tests/fixtures/java-multimodule/pom.xml` does; a project that also keeps
  one `checkstyle-xpath-suppressions.xml` at the root sets
  `org.checkstyle.google.suppressionxpathfilter.config=${maven.multiModuleProjectDirectory}/checkstyle-xpath-suppressions.xml`
  beside it, and an override that leaves that key out has the filter read
  `checkstyle-xpath-suppressions.xml` from Maven's working directory, the
  project root under make.
- Maven merges any list the parent sets with a consumer's redeclaration element
  by element, by position, unless the consumer's list carries
  `combine.children="append"`: a redeclared `<compilerArgs>` silently drops the
  inherited `-Werror`, Error Prone or NullAway, and the same holds for
  `<annotationProcessorPaths>`, JaCoCo's `<excludes>` and `<rules>`, PMD's
  `<rulesets>` and SpotBugs' `<plugins>`, where a project's own detector would
  take find-sec-bugs' place;
  license's `<includedLicenses>` is replaced whole by the project's names, not
  merged by position. The parent check enforces it for the compiler's two lists
  and SpotBugs' `<plugins>` only.
- Some settings live at execution level, where a plugin-level override does not
  reach them; override them inside the execution with the id below: license's
  `force` (`true`, so that every build runs the license checks, not only the
  first after a clean), `failOnMissing`, `failOnBlacklist`, `skipAddThirdParty`,
  `excludedGroups` and `includedLicenses` (`add-third-party`, which also pins
  the settings listed below; a project adds names to the allowlist as
  `<includedLicenses combine.children="append">` with one `<includedLicense>`
  per name, which replaces the parent's list
  without the attribute and belongs in the execution, as a plugin-level or
  `license.includedLicenses` value is ignored; `failOnBlacklist` governs the
  allowlist as well as any `excludedLicenses`, so turning it off disables
  both; an `excludedGroups` of
  the project's own replaces the one that skips its groupId, so it keeps
  `^\Q${project.groupId}\E(?=:)|` before its own groups: the plugin embeds the
  pattern in a regular expression over `groupId:artifactId`, so
  `^\Qcom.example\E(?=:)` matches exactly that groupId, where a bare
  `com\.example` matches any that contains it), the compiler's
  `outputDirectory` (`default-compile`, `${project.build.outputDirectory}`: the
  user property is `maven.compiler.outputDirectory`, which an extra compile
  execution of a module's own still reads; testCompile has its own
  `outputDirectory` parameter, which a plugin-level literal would set too, and
  on a built `target/` SpotBugs reads the stale classes), JaCoCo's agent
  `<excludes>` (`prepare-agent`), and its `<rules>`, `<skip>` and
  `haltOnFailure` (`check`; prefer the properties: `<skip>` there no longer
  exempts a module without execution data from `coverage-data`), and Spotless'
  `filePatterns` (`spotless-check`; `make lint` reads the plugin-level value, so
  a project that narrows Spotless sets both).
- The gates' own skip switches are literals, so `checkstyle.skip`,
  `checkstyle.skipExec`, `spotbugs.skip`, `pmd.skip`, `cpd.skip`,
  `spotless.skip`, `spotless.check.skip`, `license.skipAddThirdParty`,
  `jacoco.skip` and `maven.main.skip` (the compiler's `skipMain`, so a main
  source is always compiled under `-Werror`, Error Prone and NullAway) reach no
  gate, whether set with `-D`, in `.mvn/maven.config` or as a project property.
  The literals sit at plugin level, except license's `skipAddThirdParty`, which
  sits in the `add-third-party` execution. A module that must not run one
  redeclares that plugin in its own pom, which review sees: `<skip>true</skip>`
  in the plugin's `<configuration>`, `<skipMain>true</skipMain>` for the
  compiler, and for license `<skipAddThirdParty>true</skipAddThirdParty>` in the
  `add-third-party` execution. JaCoCo's `<skip>` only keeps its agent off the
  tests; `jacoco.check.skip` is what exempts a module from the coverage minimum
  (see `coverage-data` above). One PMD `<skip>` switches PMD and CPD off
  together; a module that wants CPD alone off raises `pmd-cpd.minTokens` in its
  own `<properties>` to a value no duplicate reaches.
- The gates' thresholds and selectors are literals too, so the user property
  of each of these parameters is ignored, whether set with `-D`, in
  `.mvn/maven.config` or as a project property. At plugin level, each the
  plugin's own default, its widest or strictest setting or an empty list (except
  `promoteUserPropertiesToSystemProperties`, last below):
  - compiler: `failOnError` `true`, `showWarnings` `true`, `fork` `false` (a
    forked javac runs whatever `maven.compiler.executable` names, so a wrapper
    that drops `-Werror` and Error Prone would pass; a project that forks javac
    sets `<fork>` and `<executable>` in its own compiler configuration, since a
    forked javac takes `maven.compiler.executable` from every route again),
    `useIncrementalCompilation` `true`, `staleMillis` `0` (user property
    `lastModGranularityMs`; so a stale `target/` still recompiles modified
    sources and their dependents), and `debuglevel` `lines,vars,source` (what
    an unset `maven.compiler.debuglevel` gives; `source` drops the line number
    table, so the line minimum would have nothing to check. A literal binds
    `make install` and a bare `mvn` too, where a forced `-D` would not, and a
    stale `target/` keeps what an earlier call compiled; a module that needs
    another sets `<debuglevel>` in its own compiler configuration (one without
    `lines` voids the line minimum's check));
  - Checkstyle: `failOnViolation` `true`, `maxAllowedViolations` `0`,
    `violationSeverity` `error`, `includes` `**\/*.java`, `includeResources`
    `true`, `includeTestResources` `true`, `resourceIncludes` `**/*.properties`,
    `excludeGeneratedSources` `false`, `outputFileFormat` `xml` (an empty
    `checkstyle.output.format` otherwise leaves both executions passing with no
    output file), `outputFile`
    `${project.build.directory}/checkstyle-result.xml` (the `project` execution
    keeps its own; an absolute or `../` value could make modules share one file
    under a parallel `-T` build);
  - SpotBugs: `failOnError` `true`, `failThreshold` `Low`,
    `maxAllowedViolations` `0`, `maxRank` `20`, `spotbugsXmlOutputFilename`
    `spotbugsXml.xml` (the user property is `spotbugs.outputXmlFilename`; an
    absolute or `../` value could make modules share one file under `-T`);
  - PMD, which CPD shares: `failurePriority` `5`, `maxAllowedViolations` `0`,
    `minimumPriority` `5`, `suppressMarker` `NOPMD`, `analysisCache` `false`,
    `analysisCacheLocation` `${project.build.directory}/pmd/pmd.cache`,
    `aggregate` `false`, `ignoreAnnotations` `false`
    (`-Dcpd.ignoreAnnotations=true` drops annotation tokens from CPD's count,
    which turned a duplicate that annotations bring over the minimum green),
    `skipPmdError` `false` (the plugin's default `true` passes a build although
    PMD could not process a file, losing that file's findings with only a
    warning. A module with a source PMD cannot process, such as one using a
    preview feature, sets `<skipPmdError>true</skipPmdError>` in its own
    maven-pmd-plugin `<configuration>`; that gives up PMD's findings in such a
    file and lets later errors of PMD's in the module, a failed run included,
    pass with a warning, so drop it once PMD reads the source),
    `rulesetsTargetDirectory`
    `${project.build.directory}/pmd/rulesets` (an absolute or `../` value could
    make modules share one directory under `-T`);
  - surefire and failsafe: `disableXmlReport` `false`, `enableAssertions`
    `true`, `forkCount` `1` (with a module's own blank `<argLine>`,
    `-DforkCount=0` would run the tests inside Maven's JVM, where every `-D`
    that JVM gets is a system property JUnit Platform reads; a project that
    wants other forks sets `<forkCount>`, 1 or more, in its own configuration:
    surefire and failsafe fail a `0` beside the parent's `argLine`),
    `rerunFailingTestsCount` `0` (a test that passes on a rerun counts as a
    flake the build accepts; a module that wants reruns sets it in its own
    `<configuration>`), `runLastFailed` `false` (after a green run it would run
    no test, so a test that has turned red would pass), and
    `excludesFile`, `includesFile` and `systemPropertiesFile` all the empty file
    `java/config/empty-list.txt` of devkit (an empty `-D` of `excludesFile` or
    `includesFile` fails the build reading the project directory, and an empty
    `systemPropertiesFile` warns on every run; a nonexistent
    `systemPropertiesFile` only warns, which `-q` hides); surefire and failsafe
    also `forkedProcessTimeoutInSeconds` `0` (user properties
    `surefire.timeout` and `failsafe.timeout`; the unfinished tests of a killed
    fork have no report, so the failure names none of them; an empty `-D` fails
    int parsing, so it is pinned, not forced);
  - `promoteUserPropertiesToSystemProperties`, which has no user property and
    is `false` there, not its default, so that `-D` user properties in
    `MAVEN_ARGS` or `.mvn/maven.config`, such as JUnit Platform configuration
    parameters, are not copied into the test JVM's system properties; a module
    that needs one forwards it in its own `<systemPropertyVariables>`.

  In license's `add-third-party` execution: `excludedScopes` `system`,
  `useMissingFile` `false`, `useRepositoryMissingFiles` `false` (so missing-file
  entries from repository artifacts cannot bypass the missing-license checks),
  `missingFile`
  `${project.basedir}/src/license/THIRD-PARTY.properties`, `includedScopes`
  `compile,provided,runtime,test,system`, `excludedArtifacts` `^$` (an empty
  value of either of these two excludes every dependency),
  `includeTransitiveDependencies` `true`, `excludeTransitiveDependencies`
  `false`, `includeOptional` `true`, `licenseMergesFile` the empty file
  `java/config/empty-list.txt`, `artifactFiltersUrl` that same file as a
  `file://` URI (an empty `-D` fails with `URI is not absolute`), and
  `overrideFile`
  `${project.basedir}/src/license/override-THIRD-PARTY.properties`, the path
  the plugin reads by default, and `fileTemplate` the plugin's default,
  `/org/codehaus/mojo/license/third-party-file.ftl` (a FreeMarker template
  runs code, and can write the override file another module reads; it is
  pinned at plugin level too, since a goal named in `MAVEN_ARGS` runs as
  `default-cli` with plugin-level configuration only); in
  JaCoCo's `check` execution: `haltOnFailure` `true`. A plugin-level value of
  one of these is ignored. A module that must change one redeclares the plugin
  in its own pom with its own `<configuration>` value, which review sees: inside
  `add-third-party` for license (a plugin-level `<fileTemplate>` of the
  module's own is beaten by the execution's literal), inside `check` for
  JaCoCo's `haltOnFailure`, and beside the other parameters for the rest.
  What a consumer sees:
  - `-Dlicense.overrideUrl` and `-Dlicense.licenseMergesUrl` fail the build
    ("You can't use both overrideFile and overrideUrl", and the same for
    `licenseMergesFile` and `licenseMergesUrl`), because the file is always
    set; so does a module's own `<overrideUrl>` or `<licenseMergesUrl>` in
    `add-third-party`;
  - a module's inline `<licenseMerges>` there no longer applies (a forbidden
    licence it allowed fails again); the module names its own file with
    `<overrideFile>` or `<licenseMergesFile>` inside `add-third-party`
    instead, which passes;
  - a build without `-q` logs that `overrideFile` "was configured but doesn't
    exist" for a module without the file;
  - the list files point at the empty file under `.devkit/java/config`, which
    the plugins read as no entry.
- A parameter whose default is unset is pinned as an empty element with
  `combine.self="override"`, such as `<excludes combine.self="override" />`: it
  sets nothing, and keeps the plugin's own `${property}` expression out, so the
  user property is ignored under a bare `mvn` and an IDE too. A module's own
  `<configuration>` value, text or nested elements, replaces the pin. By user
  property, with the parameter where its name differs:
  - compiler: `maven.compiler.proc` (`only` runs the annotation processors and
    compiles no class, so SpotBugs has nothing to analyse);
  - Checkstyle: `checkstyle.excludes`, `checkstyle.resourceExcludes`,
    `checkstyle.violation.ignore` (`violationIgnore`) and
    `checkstyle.suppressions.location` (`suppressionsLocation`);
  - SpotBugs: `spotbugs.onlyAnalyze`, `spotbugs.visitors`,
    `spotbugs.omitVisitors`, `spotbugs.chooseVisitors`,
    `spotbugs.includeFilterFile`, `spotbugs.includeFilterFiles`,
    `spotbugs.excludeFilterFiles`, `spotbugs.excludeBugsFile`,
    `spotbugs.excludeBugsFiles`, `spotbugs.userPrefs`, `spotbugs.jvmArgs` and
    `spotbugs.pluginList`;
  - PMD: `pmd.excludeFromFailureFile`;
  - license, at plugin level: `license.includedGroups`,
    `license.includedArtifacts`, `license.includedTypes`,
    `license.excludedTypes` and `license.missingLicensesFileArtifact`;
  - surefire and failsafe: `jvm`, `maven.test.additionalClasspath`
    (`additionalClasspathElements`), `maven.test.dependency.excludes`
    (`classpathDependencyExcludes`), and, under `surefire.` and `failsafe.`,
    `excludes` and `includes`;
  - Spotless: `spotlessFiles` (`filePatterns`), in the execution
    `spotless-check` only, so `mvn spotless:apply -DspotlessFiles=…` still
    formats the files it names. A module's own value replaces the pin only in
    that execution.

  `surefire.excludedEnvironmentVariables` and
  `failsafe.excludedEnvironmentVariables` (the variables the forked test JVM
  drops, which switches off a test enabled on one; a CI environment still
  decides which variables exist itself) are pinned not empty but to
  `JAVA_TOOL_OPTIONS`, `JDK_JAVA_OPTIONS`, `_JAVA_OPTIONS`,
  `OPENJ9_JAVA_OPTIONS` and `IBM_JAVA_OPTIONS`: the forked test JVM would
  inherit them and read its options from them, so a `-D` there would reach JUnit
  Platform past every pin. A setting the tests need from one of them (a trust
  store, a proxy, `-Xmx`) goes into the pom's `<argLine>` property (in
  `<properties>`), which the parent hands to both plugins' forks beside JaCoCo's
  agent. A module's own `<excludedEnvironmentVariables>`, written as one
  comma-separated string, replaces the list, so it names these five too; the
  parent check refuses nested elements without `combine.self="override"`. The
  two OpenJ9 names are unmeasured on an OpenJ9 JDK.
- `make test` and `make coverage` pass `-DskipTests=false
  -Dmaven.test.skip=false -Dmaven.test.skip.exec=false` after `MAVEN_ARGS`,
  so none of the three, from `MAVEN_ARGS`, `.mvn/maven.config` or a project
  property, skips the tests there (`make coverage` passes `-DskipITs=false`
  likewise). `make lint`, `make test` and `make coverage` also pass
  `-Dmaven.multiModuleProjectDirectory` set to the project directory, so no
  route points the parent at another copy of the files it reads under
  `${maven.multiModuleProjectDirectory}`: devkit's under `.devkit/java/config`
  and the project's own at its root (Checkstyle's `checkstyle-project.xml`).
  They also pass a `-D` for the names below, empty where no value is given, so
  a `MAVEN_ARGS`, `.mvn/maven.config` or project value of one is ignored there
  (`scripts/lib/forced_args.sh`):
  - the names the bullet above pins, but for `maven.compiler.proc`,
    `license.includedTypes` and `maven.test.dependency.excludes`: `make lint`
    those of Checkstyle, SpotBugs, PMD and Spotless, `make test` and `make
    coverage` all of them, with the pinned list for the two
    `excludedEnvironmentVariables`. The `-D` covers what a pin cannot: a module
    that inherits no devkit parent, and a module's own list with
    `combine.self="merge"`, which brings the plugin's `${property}` back;
  - `make test` and `make coverage`: `test`, `it.test`, `groups`,
    `excludedGroups`, `maven.surefire.debug` and `maven.failsafe.debug`
    (surefire and failsafe append any value but `true` to the forked test JVM's
    command line, so a `-D` there would reach JUnit Platform). These are not
    pinned: a developer passes them to a bare `mvn` on purpose;
  - `make test` and `make coverage`: under `surefire.` and `failsafe.`,
    `excludeJUnit5Engines` and `includeJUnit5Engines`. These are not pinned
    either, so a module's own lists written as nested elements are ignored
    there, and no engine's tests are left out. Lists written as one string, or
    with `combine.self="override"`, apply there; under a bare `mvn` every form
    does;
  - all three, and `make format`: `ratchetFrom`, as `NONE`. With a git ref,
    Spotless checks and formats only the files that differ from it, so a format
    break that ref already holds would pass. The `-D` also beats a module's own
    `<ratchetFrom>`; a bare `mvn` honours both.

  `make test` also passes `-Dmaven.test.failure.ignore=false`, so a red test
  fails it from any route; `make coverage` keeps its own `true`, since it finds
  the failures itself. `make lint` passes
  `-Dmaven.test.skip=false` likewise, so `maven.test.skip` does not skip
  test-compile there, nor `-Werror`, Error Prone and NullAway on `src/test`;
  it runs no tests and forces no other test switch. `make install` forces none
  of this. A module whose tests must not run sets
  `<skipTests>true</skipTests>` in its own surefire `<configuration>`, which
  review sees, and `jacoco.check.skip` to `true` in its `<properties>`:
  without execution data `coverage-data` fails it otherwise. One whose
  integration tests must not run sets `<skipITs>true</skipITs>` in its
  failsafe `<configuration>`; a monolith that runs no test at all this way
  fails `make coverage` (see `coverage-data` above). `make install` still passes
  `-DskipTests`.
- Accepted: `jacoco.check.skip` still switches the coverage minimum off from
  any of those routes, the tests still running. It stays a property because a
  module without tests sets it, as `coverage-data` describes.
  `skipTests`, `maven.test.skip` and `maven.test.skip.exec` still skip the
  tests under a bare `mvn` or an IDE, outside the targets. `make gate` and
  `pre-push` run on `MAVEN_ARGS`, on a `-D` in `MAVEN_OPTS` and on an ignored or
  symlinked `.mvn/maven.config` without stopping: `make gate` records nothing,
  so `pre-push` runs its own gate, and `pre-push` warns. A committed
  `.mvn/maven.config` or project property that sets `jacoco.check.skip` is left
  to review.
- The execution `unused-methods` of maven-dependency-plugin (goal
  `build-classpath`, which `make lint` and `make test` run for the unused-method
  check, and whose file also tells the other checks of the class files which
  modules there are) is pinned as a whole, so no `-D`, `.mvn/maven.config`
  entry, project property or plugin-level `<configuration>` changes the
  classpath file it writes; a module changes it only by redeclaring that
  execution, which review sees. A project's own use of the plugin keeps its
  configuration, and gets the parent's version where it names none.
- Accepted: overrides the pins leave open.
  - These stay properties, set from any route: `error-prone.extra.args`,
    which can switch Error Prone and NullAway off through any route;
    `nullaway.annotated.packages`, whose value `make lint` and `make test` hold
    to the project's classes ([NullAway's packages](#nullaways-packages));
    `jacoco.check.lineMinimum` and `jacoco.check.branchMinimum`;
    `pmd-cpd.minTokens`; `dependency-check.failBuildOnCVSS`;
    `nullaway.excluded.field.annotations`; `pmd.extraAssertMethodNames` (whose
    value `devkit-pmd-assert-names` bounds). They are tuning points a project
    sets on purpose, and a value set in a pom, `.mvn/maven.config` or a CI job's
    `MAVEN_ARGS` is left to whoever reviews that file or job.
  - `maven.compiler.release` and `maven.compiler.testRelease` stay properties:
    the consumer must set the release, so it cannot be pinned. A lower value
    from `MAVEN_ARGS` or `.mvn/maven.config` can turn off checks gated on the
    language level (Error Prone, PMD's `targetJdk`), unmeasured for a
    non-deprecated value.
  - The forced `-D` is passed by `make lint`, `make test` and `make coverage`
    only (that of `ratchetFrom` by `make format` too), not by a bare `mvn`, an
    IDE or `make install`. There a value of a name that is only forced applies,
    and one of `maven.multiModuleProjectDirectory` moves the files the parent
    reads under it. The pins hold on every route, but not in a module that
    inherits no devkit parent, nor for a list merged as above: a value of a
    pinned name applies to those outside the targets, and one of the three names
    that are not forced under the targets too. Under the targets too, a goal
    named in `MAVEN_ARGS` runs as `default-cli`, outside the execution-level
    pins (accepted, the bullet on `MAVEN_ARGS` above).
  - The hooks' pair of executions refuses a value that is not the derived
    parents', but a `-D` can still apply devkit's own Vaadin relaxations
    reactor-wide, to a module that is not a Vaadin one.
  - `argLine` in surefire and failsafe: the parent's literal `<argLine>` blocks
    `-DargLine` from `MAVEN_ARGS` and `.mvn/maven.config`, but keeps
    `@{argLine}` for JaCoCo's agent, so a consumer pom's
    `<properties><argLine>` still reaches the test JVM. That edit sits in a
    reviewed pom beside `<configuration><argLine>`, and changing JaCoCo's
    `propertyName` would break every consumer following the `@{argLine}`
    contract above.
- Classified as not weakening a gate while #379 was worked (neither pinned
  nor forced; no regression case repeats the classification):
  `maven.test.additionalClasspathDependencies`, `surefire.suiteXmlFiles` and
  `failsafe.suiteXmlFiles` fail closed on property values (the suite files
  only while the test classpath has no TestNG); `surefire.skipAfterFailureCount`
  and `failsafe.skipAfterFailureCount` truncate a failing run without turning
  it green; and `checkstyle.suppression.expression`,
  `checkstyle.output.rules.file`, PMD's `format` and SpotBugs'
  `spotbugs.noClassOk` leave every gate enforcing.
  `tests/gate_properties_classified.txt` carries those rows, with the class
  and basis the classification bullet below gives.
- Accepted, and left unpinned as tuning points: `reuseForks` (surefire and
  failsafe), `surefire.runOrder` and `failsafe.runOrder`. The default order is
  the filesystem's, so an order-dependent failure is no verdict the gate
  gives, and a fresh JVM per class (`reuseForks`) only hides state shared
  across classes; `balanced` and `failedfirst` also write a `.surefire-*` file
  beside `pom.xml`. Accepted, unmeasured: `surefire.useModulePath` and
  `failsafe.useModulePath`: a pin needs a case that tells it apart, and no
  fixture has a `module-info`, so running the tests on the classpath instead
  of the module path is not measured.
- The claim covers the names listed above and the rows of
  `tests/gate_properties_classified.txt`.
  `tests/gate_properties.txt` records every user property the plugins'
  descriptors declare for the gate goals (compiler, surefire, failsafe, JaCoCo,
  Checkstyle, SpotBugs, PMD, Spotless, license, enforcer, dependency and
  CycloneDX), with each parameter's name. It has no row for one a plugin's code
  reads by itself, as Spotless does `ratchetFrom`. The java part of
  `tests/run.sh` fails when a plugin bump adds, removes, renames or re-defaults
  a declared one, until the snapshot is regenerated; the failure names the rows
  and asks that each be classified, with a line of its class in
  `tests/gate_properties_classified.txt` (the shell part fails without it).
  That file holds one line per snapshot row, with its class and the evidence
  it rests on: `pin` or `force` (pinned in `java/parent/pom.xml` or forced in
  `scripts/lib/forced_args.sh`, in `scripts/java/test.sh` for
  `maven.test.failure.ignore` or in `scripts/java/audit.sh` for
  cyclonedx-maven-plugin, each with a case in `tests/run.sh`; a name held both
  ways is a `pin`, except `spotlessFiles`, pinned for one goal alone and so a
  `force`), `closed` (a measured record with the plugin version, or a case that
  shows the value fails), `inert` (a reading of the plugin's descriptor or code,
  the parent POM or devkit's configuration, or `while` a named pin or force
  holds), `accepted` (a weakening or an unmeasured property this section names
  with the reason it is left open, the #379 rows recorded as not weakening but
  without a recorded run included) and `tuning` (an override point this
  section names, whose values change performance or order, not a verdict).
  The shell part of `tests/run.sh` runs `tests/gate_properties_classified.py`,
  which fails while a snapshot row has no line there, a pin or force names no
  single existing case label or no `-D` in `tests/run.sh`, a `while` names no
  pinned or forced row, or an accepted or tuning row is not named in this
  section. A plugin bump that leaves a row unchanged passes both checks, so a
  closed row then rests on the run of the older plugin version (#415). The
  output paths pinned above are read back by a gate;
  `spotbugs.sarifOutputDirectory`, `spotbugs.sarifOutputFilename`,
  `pmd.benchmarkOutputFilename`, `license.outputDirectory`,
  `license.thirdPartyFilename`, `license.bundleThirdPartyPath`,
  `jacoco.classDumpDir` and surefire's and failsafe's `tempDir` receive a
  file no gate reads by default. A `-D` can aim some of these writes
  elsewhere, and that the result is no gate input a payload can shape is
  unmeasured. `testNGArtifactName` was measured under #395: a dummy
  TestNG-named artifact at 7.0.0 kept surefire's JUnit Platform provider (not
  re-run for failsafe), and junit-jupiter's 6.1.3 failed the build with
  "TestNG support requires version 6.14.3 or above". The surefire
  and failsafe rows are classified on the JUnit Platform provider, which
  devkit's fixtures and the Quarkus parent's tests select; a module whose test
  classpath selects the JUnit 4 or TestNG provider is outside the claim (#416).
  Outside the claim are Maven's own options (refused where they weaken a
  gate, by the bullet on `MAVEN_ARGS` and `.mvn/maven.config` above, which
  names `--file` and `--log-file` as exceptions), JVM options (the bullets on
  `.mvn/jvm.config` and the JVM options variables above refuse the ones they
  list, and that list is a denylist: the bullet on `.mvn/jvm.config` says what
  is accepted of the archive options, and `-XX:OnError` and
  `-XX:OnOutOfMemoryError` are accepted: the JVM runs their command only once it
  has crashed or run out of memory (measured for the second with `-Xmx24m`:
  Maven then failed), and whoever sets one can run code in the build anyway), a
  `-D` in a JVM options variable that reaches SpotBugs' forked JVM (accepted:
  the plugin has no parameter for the fork's environment. Measured with one
  property, find-sec-bugs' sink file: it beats the parent's in `_JAVA_OPTIONS`
  and loses in `JAVA_TOOL_OPTIONS`; a property the parent does not set is
  unmeasured), dependency-check (see `make audit`) and the tools' version
  properties (`-D<tool>.version`), accepted under
  [Plugin checksums](#plugin-checksums).
- Excluding generated sources is the consumer's: checkstyle
  `<sourceDirectories>` or, in the plugin's configuration,
  `<excludeGeneratedSources>true</excludeGeneratedSources>`, PMD
  `<excludeRoots>`, the SpotBugs filter and `error-prone.extra.args`.
- The property names above and the execution ids are contract: a renamed
  one silently ignores a consumer's override. The ids are `default-compile`
  (compiler), `prepare-agent`, `report` and `check` (JaCoCo), `pmd-check` and
  `cpd-check` (PMD),
  `checkstyle` and `project` (Checkstyle), `environment`,
  `coverage-data`, `cpd-tokens`, `devkit-pmd-ruleset`,
  `devkit-spotbugs-filters` and `devkit-pmd-assert-names` (enforcer),
  `spotless-check` (Spotless), `spotbugs-check` (SpotBugs),
  `add-third-party` (license), `default` (failsafe), `pmd-ruleset`
  (resources), `unused-methods` (dependency) and `vaadin-frontend` (Vaadin).
- Two properties are hooks of devkit's derived parents, not override points
  of a consumer: `devkit.spotbugs.filters` (empty; entries, each with its
  leading comma, appended to the baseline in SpotBugs' `excludeFilterFile`
  before the module's `spotbugs-exclude.xml`) and `devkit.pmd.ruleset`
  (`pmd-ruleset.xml`; the file of devkit's `java/config` the PMD gate reads,
  which the execution `pmd-ruleset` copies to `target/devkit/`). The Vaadin
  parent sets them. `parent_check` refuses a consumer pom that sets either: a
  derived parent owns them, and a hook renamed later would silently drop a
  consumer's override. A `-D`, in `MAVEN_ARGS` or on the command line, or a
  `.mvn/maven.config` value that sets either to anything but the derived
  parents' value fails the build at `validate`, in the enforcer executions
  `devkit-pmd-ruleset` and `devkit-spotbugs-filters` (see the enforcer above).
  A module that wants other SpotBugs filters sets `excludeFilterFile` itself,
  and one that wants other PMD rules sets maven-pmd-plugin's `<rulesets>`
  itself.
- Never add a repository whose namespace ownership is unverified to the root pom
  or to Maven's settings. Maven must find the parent only through the link; a
  remote lookup of one of devkit's parents (`de.vptr.devkit:devkit-parent`,
  `de.vptr.devkit:devkit-quarkus-parent`, `de.vptr.devkit:devkit-vaadin-parent`)
  is the failure mode, and whatever serves it would configure the build.

### Quarkus parent

`java/quarkus/pom.xml` is `de.vptr.devkit:devkit-quarkus-parent`, devkit's
parent plus what every Quarkus application module shares. The root pom of a
Quarkus project, or of a multi-module one, inherits it in place of
`devkit-parent`:

```xml
<parent>
  <groupId>de.vptr.devkit</groupId>
  <artifactId>devkit-quarkus-parent</artifactId>
  <version>0.16.0</version>
  <relativePath>.devkit/java/quarkus/pom.xml</relativePath>
</parent>
```

Its version is `devkit-parent`'s, which it inherits through an explicit
`<relativePath>`: the release tag without the `v`, literal, and the parent is
published to no repository. Everything under Parent POM applies to a project
that inherits it. It adds:

- `quarkus.platform.version` and the import of `io.quarkus.platform:quarkus-bom`
  at it, so a Quarkus artifact is declared without a `<version>`. The
  `org.jacoco` management of `devkit-parent` wins over the BOM's. It adds no
  runtime extension: what a module runs on is its own choice.
- security releases of four libraries whose version in that BOM has published
  advisories: Netty (`netty.version`, through `io.netty:netty-bom`), Jackson 2
  (`jackson.version`, through `com.fasterxml.jackson:jackson-bom`), the
  PostgreSQL driver (`postgresql.version`) and Vert.x (`vertx.version`, for
  `vertx-auth-common`, `vertx-bridge-common`, `vertx-core`,
  `vertx-uri-template`, `vertx-web`, `vertx-web-client` and
  `vertx-web-common`; any other Vert.x module stays at the BOM's version).
  They win over the BOM's and add no dependency. Each goes with the devkit
  release whose platform manages its version or a later one. A project that
  needs another version of one manages the artifact in its own
  `<dependencyManagement>`, which wins over the parent's, with a literal
  version or one behind a property of another name. A BOM the project imports
  there wins over the parent's Netty and Jackson, older or newer, but not over
  the driver and the Vert.x modules: each of those needs an entry of its own.
- `io.quarkus:quarkus-junit` in test scope, for `@QuarkusTest`.
- `io.quarkus.platform:quarkus-maven-plugin` at `quarkus.platform.version`,
  with `<extensions>true</extensions>` and no explicit `<executions>`:
  packaging `quarkus` binds `generate-code`, `generate-code-tests`, `build`,
  `native-image-agent` and `build-enhanced-artifact` itself, so a project
  adopting the parent sets `<packaging>quarkus</packaging>` in each
  application module and deletes its own quarkus-maven-plugin executions. A
  `jar` module that deleted them would silently lose the Quarkus build, so it
  keeps them; aggregator roots stay `pom`. Its `<jvmArgs>` are the dev-mode
  JVM's shared `--add-opens`, `--add-exports` and other flags, followed by
  Quarkus' own `jvm.args`, which the plugin's `<jvmArgs>` default to and the
  parent declares empty: a project sets its own flags there, in its
  `<properties>` or as `-Djvm.args=…`.
- the `native` profile, activated by the property `native`, which sets
  `skipITs` to `false` and `quarkus.native.enabled` to `true`. A module's own
  `<skipITs>` in its `<properties>` beats the profile's, so a module that sets
  `skipITs` to `true` runs no integration test under `-Dnative` either:
  delete it.
- `io.quarkus:quarkus-jacoco` in test scope, for `@QuarkusTest` coverage: a
  module's code that only its `@QuarkusTest`s exercise counts in that
  module's jacoco-maven-plugin report and coverage minimum (`tests/run.sh
  java` checks it on a `final` `@ApplicationScoped` bean, which Quarkus
  rewrites; the property `quarkus.jacoco.report` is `false`, see above).

A module that is not a Quarkus application, a library or a client that needs
no Quarkus BOM, inherits `devkit-parent` directly. Once any pom of the project
inherits the Quarkus parent, no pom may define `quarkus.platform.version` (the
partial-migration rule above). `parent_check` also fails on a pom that, in a
profile or not,

- defines `quarkus.platform.group-id` or `quarkus.platform.artifact-id`: like
  the parent, a pom writes `io.quarkus.platform` and `quarkus-bom` literally;
- imports `quarkus-bom` itself, of `io.quarkus.platform` or `io.quarkus`, at any
  version: a library that needs the BOM inherits the Quarkus parent;
- imports another BOM of `io.quarkus.platform`, such as the Camel one, at
  anything but `${quarkus.platform.version}`, so that it moves with devkit;
- gives `quarkus-maven-plugin` a `<version>`, or declares it where devkit's does
  not reach it: with the groupId `io.quarkus`, or in a pom that inherits
  `devkit-parent` but not the Quarkus parent. Maven would take the newest
  release, which no [plugin checksum](#plugin-checksums) covers. A module that
  needs the plugin inherits the Quarkus parent and declares
  `io.quarkus.platform`'s without a version. In a pom that inherits none of
  devkit's parents a declaration without a version passes, since its own parent
  may set one.

A coordinate of `quarkus-bom` or of a plugin written with `${` counts as the one
named, so write those of another BOM or plugin literally. Left to review: a
literal `<version>` on a single dependency of either platform, a third party's
BOM that manages such dependencies, and an import of another platform BOM whose
groupId is a property. A module has one parent, so one on a foreign parent
cannot import the platform's BOM itself in such a project.

A root that only aggregates may inherit the Quarkus parent: a module whose
`<parent>` is the root inherits it through the root, and with it everything
listed above.

A module inherits one parent. One that inherits one of devkit's parents
directly, as a module that is not a Quarkus application in a multi-module
project whose root inherits the Quarkus parent does, or the Vaadin module of
such a project, inherits nothing from the project's root pom: it declares its
own `<groupId>` and restates the root's properties and plugin configuration it
needs.

`quarkus.platform.version` moves with a devkit release, so that the build
extension and the BOM are checked against the plugin checksums at the pinned
version (the deployment modules of a Quarkus extension a module uses are
listed only if devkit's fixtures use them, see Plugin checksums). A Quarkus
patch reaches a project through a release and a bump; ahead of one only
through the command-line hatch described under Parent POM
(`mvn -Dquarkus.platform.version=… verify`, or through `MAVEN_ARGS`): it is
unrecorded and so unchecked, and defining the property in a pom is a partial
migration. `quarkus.platform.version` stays on a Quarkus LTS line, so devkit
moves a project's Quarkus only between LTS releases: a devkit release takes
that line's newest release, and the move to the next LTS line is a change of
its own, with its own upgrade note.

### Vaadin parent

`java/vaadin/pom.xml` is `de.vptr.devkit:devkit-vaadin-parent`, the Quarkus
parent plus what every Vaadin UI module shares. A Vaadin UI module inherits it
in place of the Quarkus parent, directly: the root of a single-module
application, or a module of a multi-module project, whose own root may inherit
the Quarkus parent (it then inherits nothing from that root; see Quarkus
parent):

```xml
<parent>
  <groupId>de.vptr.devkit</groupId>
  <artifactId>devkit-vaadin-parent</artifactId>
  <version>0.16.0</version>
  <relativePath>.devkit/java/vaadin/pom.xml</relativePath>
</parent>
```

(`../.devkit/java/vaadin/pom.xml` in a module one directory below the root.)
Its version is the Quarkus parent's, which it inherits through an explicit
`<relativePath>`: the release tag without the `v`, literal, and the parent is
published to no repository. Everything under Parent POM and Quarkus parent
applies to a project that inherits it. It adds:

- `vaadin.version` and `vaadin.node.version` (the Node that Vaadin's frontend
  build installs), the import of `com.vaadin:vaadin-bom` at `vaadin.version`,
  so a Vaadin artifact is declared without a `<version>`, and
  `com.vaadin:vaadin-quarkus-extension` as a dependency.
- `jackson3.version` and the import of `tools.jackson:jackson-bom` at it, a
  security release of the Jackson 3 that Vaadin brings, on the terms of the
  Quarkus parent's four.
- The overridable defaults `vaadin.require.home.node`, `vaadin.ci.build`,
  `vaadin.pnpm.enable` and `vaadin.react.enable` (Parent POM), and the
  quarkus-maven-plugin `<systemProperties>` that hand the Node, package manager
  and React settings to the Quarkus build step (`vaadin.build.*`) and to dev
  mode's dev server (`vaadin.*`). The `vaadin.*` ones also reach the tests'
  JVMs, through surefire's and failsafe's `<systemPropertyVariables>`: a
  `@QuarkusTest` starts Vaadin's dev mode, and one that needs a dev bundle
  builds it on the build's Node, which Vaadin downloads to the user's home when
  it is not there. A module that stays on npm sets `vaadin.pnpm.enable` to
  `false` in its `<properties>`, never on one command line: a Vaadin build
  deletes the other package manager's lockfile.
- The switch for Vaadin's React integration, `vaadin.react.enable`. That
  integration adds React's packages to every install of the frontend's packages
  and, once a commercial Vaadin component is on the module's classpath,
  `@vaadin/react-components-pro`, which brings the commercially licensed web
  components and Highcharts, which fail `make audit`'s license check. A module
  without React views, and without components built on Vaadin's
  `ReactAdapterComponent`, switches it off by setting the property to `false` in
  its `<properties>`, never on one command line: a build with the other value
  rewrites the frontend files. At `false`
  Vaadin does not use the bundles it ships prebuilt, which contain React, but
  builds its own, which needs Node and the npm registry. So the module commits
  the frontend files the command below writes, without which `make install`
  fails, and the project names it in `FRONTEND_DIR`. A module whose `index.ts`
  uses `@vaadin/router` has to set `false`: at `true` the server would still
  navigate as if React were there.
- `com.vaadin:vaadin-maven-plugin` at `vaadin.version` for a module that
  declares it, and the `production` profile, which does, with the execution
  `vaadin-frontend`: it runs `prepare-frontend` and `build-frontend` at
  `compile`.
- `-Xlint:-serial` and `-Xlint:-this-escape` appended to the compiler's
  `<compilerArgs>`: Vaadin components are `Serializable` by inheritance and
  their constructors build the UI.
- A SpotBugs filter, `java/config/spotbugs-vaadin.xml`, through
  `devkit.spotbugs.filters`, and a PMD ruleset,
  `java/config/pmd-ruleset-vaadin.xml`, through `devkit.pmd.ruleset` (the
  hooks of Parent POM, not override points). The filter silences
  `SE_NO_SERIALVERSIONID`, `SE_BAD_FIELD`, `SE_TRANSIENT_FIELD_NOT_RESTORED`
  and `MC_OVERRIDABLE_METHOD_CALL_IN_CONSTRUCTOR` for every Vaadin module,
  unscoped, so they apply to every class of the module, tests included, and
  non-UI code belongs in a module on the Quarkus parent; a module whose
  sessions really are serialized sets `excludeFilterFile` itself, which
  replaces every shared filter. The ruleset is devkit's without
  `ConstructorCallsOverridableMethod`. A module that drops a further rule
  through its own `pmd-ruleset.xml` references the filtered copy
  `<module dir>/target/devkit/pmd-ruleset-vaadin.xml`
  (`target/devkit/pmd-ruleset-vaadin.xml` in a single-module application), e.g.
  `ui/target/devkit/pmd-ruleset-vaadin.xml` for the `MODULES` entry `ui`, not
  `pmd-ruleset.xml` (Parent POM).

To write the pnpm files of the frontend module, for a project that moves to
pnpm, for a new `vaadin.version`, for another `vaadin.react.enable` or after
`make test` reported rewritten files, commit what is open, the devkit bump
included, and run `make check` so that `.devkit` resolves to the pin. Delete
`node_modules` in the frontend directory: while it matches `package.json`,
Vaadin skips the install and leaves a stale lockfile as it is. Then run from the
project root, with a Maven that `devkit.maven.range` admits:

```sh
mvn -Pproduction compile -Dvaadin.ci.build=false \
  -Dvaadin.force.production.build=true \
  -Dvaadin.clean.build.frontend.files=false
```

The first flag lets the build change the lockfile, the second makes it build
the frontend even when it finds a bundle it could reuse, and the third keeps
it from deleting the new files again. The third also leaves generated files a
project may not keep, such as `.npmrc`, `vite.generated.ts` and
`tsconfig.json`. Commit `pnpm-lock.yaml`, `pnpm-workspace.yaml` and
`package.json` in the frontend directory, remove a `package-lock.json` that is
still there, and drop what else is new and was not committed before.
On npm (`vaadin.pnpm.enable` at `false`) the same command writes
`package-lock.json`: commit that file and `package.json` instead.

The effective `vaadin.version` is the parent's, and `check_frontend_deps.py`
reads it from the frontend module (Scripts). It compares the `@vaadin/*`
versions of the frontend files with it, so a devkit bump that moves
`vaadin.version` fails `check_frontend_deps` when they drift, until the
project regenerates its frontend files for the new release. Both properties
move only with a devkit release, and a pom of a project that inherits the
Vaadin parent that defines either is a partial migration. Nor may any pom of
such a project import a BOM of `com.vaadin`, whose BOMs the parent's
`vaadin-bom` brings, give `vaadin-maven-plugin` a `<version>`, or declare it
while inheriting another of devkit's parents: `parent_check` fails on each, as
for the Quarkus parent, and a module that needs the BOM or the plugin inherits
the Vaadin parent.

As for the Quarkus parent, a `vaadin.version` passed through `-D` is unchecked
by Maven; through `MAVEN_ARGS` or `.mvn/maven.config` with the frontend
selected, it fails `check_frontend_deps` (Scripts). `vaadin.version` is checked
against the plugin checksums at the pinned version (the BOM,
`vaadin-quarkus-extension` with its deployment modules, which devkit's fixtures
resolve by building a Vaadin module with packaging `quarkus`, and
`vaadin-maven-plugin`); `vaadin.node.version` is held by the 24-hour rule alone,
because Vaadin downloads that Node itself, outside Maven.

### Plugin checksums

`java/checksums/checksums.sha256` holds the SHA-256 of every artifact that
building devkit's `java-*` test fixtures through `make lint`, `test`,
`coverage`, `install` and `format` resolves: the parent's plugins and their
dependencies, the annotation processors (Error Prone, NullAway), find-sec-bugs'
jar, which SpotBugs resolves through Maven's resolver, the Quarkus parent's
build extension and BOM at its pinned `quarkus.platform.version`, the Vaadin
parent's BOM, `vaadin-quarkus-extension` with its deployment modules, and
`vaadin-maven-plugin` at its pinned `vaadin.version` (off-pin: see
[Vaadin parent](#vaadin-parent)), the
`vaadin-core-internal` and `vaadin-dev-bundle` jars that
`check_frontend_deps.py` reads and verifies, and the fixtures' dependencies,
plus the closure of
dependency-check's goals (recorded without an NVD key through the plugin's
`help` goal; the closure its analysis downloads at run time, not through Maven,
is not), of cyclonedx-maven-plugin's `makeAggregateBom`, which `make audit`
runs, and of the help and dependency plugins that `check_frontend_deps.py`
runs (`make lint` and `make test` run the dependency plugin too, for
[Unused methods](#unused-methods), and `make audit` the help plugin), and the
other supported platforms' per-platform natives (below).
Each line is `<sha256>  <repository path>`.
Maven's resolver checks every artifact it resolves against the file, from a
download or from the local repository, and fails the build on a mismatch, so a
repository or mirror that serves other bytes for a listed coordinate, or a jar
altered in the local repository, fails the build with
`Checksum validation failed … (Trusted Checksums Source: summaryFile)`.

- The scripts behind `check`, `install`, `lint`, `format`, `test`, `coverage`,
  `audit` and `clean` run Maven through `scripts/lib/mvn_checked.sh`, which
  `scripts/lib/get_maven.sh` exports as `MVN_CMD` (the pinned launcher stays
  `MVN_LAUNCHER`). It requires `JAVA_VERSION` to be a plain JDK major number,
  exiting 1 with an `ERROR` otherwise (`check`, which maps every failure of
  its enforcer run to 11, exits 11), and passes the enforcer its JDK range;
  make exports `JAVA_VERSION` from the project `Makefile`, and a consumer script
  that calls `MVN_CMD` outside make exports it. The wrapper puts the resolver's
  `trustedChecksumsSource.summaryFile` and `trustedChecksums` post-processor
  keys (SHA-256, basedir `$DEVKIT/java/checksums`, `originAware=false` so that a
  mirror cannot bypass the file, `scope=all` so that it covers every artifact)
  last on Maven's command line, after the call's own arguments, and pins the
  post-processor's `record` to `false`, so that neither a project nor a script
  calling `MVN_CMD` can switch verification off through these keys (unlisted
  code inside Maven still can, below). A command-line key beats `MAVEN_ARGS`
  and `.mvn/maven.config`, and of two equal ones the last wins, so for these
  keys and the JDK range those calls ignore a project's own setting and the
  caller's. Nor can either take the keys out of Maven's options: a token in
  double quotes right after the call's arguments ends an argument that opens a
  double quote without closing it, which Maven would otherwise join the keys
  into (another right before the logger keys ends one that `MAVEN_ARGS`
  opens, a backstop behind the refusal of such a word in the bullet on
  `MAVEN_ARGS` and `.mvn/maven.config` above), and the wrapper refuses a `--`
  among the call's arguments or the words of `MAVEN_ARGS` (as Maven's
  launcher splits them), alone or in any other spelling Maven reads as one
  (after an option's first letter or its `=`, as `-B--` or `--quiet=--`),
  after which Maven would take the keys for goals. The wrapper fails closed
  when the file is missing or empty. It also puts
  `org.slf4j.simpleLogger.log.org.apache.maven.plugin.compiler` and
  `org.slf4j.simpleLogger.log.org.apache.maven.plugins.pmd` at `warn` on the
  command line: `-q` alone keeps ERROR only, so a failing build would name
  neither the javac warning `-Werror` fails on nor the PMD and CPD violations,
  and only per-logger keys survive `-q`. These two keys go on every call
  except one asking for debug output (`-X` or `--debug` as one of the call's
  arguments or as a word of `MAVEN_ARGS` as Maven's launcher splits it; one in
  `.mvn/maven.config` does not count), where they are left out so that the
  debug output is complete. A non-quiet call therefore also sees those two
  loggers at `warn`, and a project's own setting of these keys in
  `MAVEN_ARGS` or `.mvn/maven.config` is overridden.
- `failIfMissing` is off: an artifact the file does not list passes
  unchecked. Among them:
  - a project's own artifact, unless it shares a recorded coordinate;
  - a gate plugin a project switches to another version through a
    `-D<tool>.version` in `MAVEN_ARGS` or `.mvn/maven.config` (the file
    records the pinned versions);
  - the Eclipse formatter, when a project overrides the formatter or
    Spotless version (a `-D` in `MAVEN_ARGS` or `.mvn/maven.config`, its own
    `<eclipse><version>` or `<p2Mirrors>`, a plugin dependency on another
    spotless-lib-extra): Spotless can then provision the formatter from P2,
    outside Maven;
  - a version resolved through repository metadata (a version range,
    `LATEST`, `RELEASE`); none is in devkit's closure;
  - the deployment modules of a Quarkus extension a module uses, which run in
    Maven's JVM during `quarkus:build` and `quarkus:generate-code`: the file
    lists only those devkit's fixtures use;
  - a per-platform native for a platform devkit does not support, and any
    other dependency a profile adds only on a platform other than the one
    `make maven-checksums` ran on.

  The file protects devkit's gate tooling at its pinned versions, not the
  project's dependency graph, and only while no unlisted code runs inside Maven:
  code in Maven's JVM can replace the resolver components that do the checking,
  so an unlisted core extension (`.mvn/extensions.xml` or
  `~/.m2/extensions.xml`), a jar on `maven.ext.class.path` (set through any
  `-D`), a Java agent, a code-loading JVM option (`-Xbootclasspath...`,
  `--module-path`), a build extension or plugin the project adds, or a plugin
  the parent manages whose version the project overrides with a literal
  `<version>` can defeat verification of the listed tools too. `MVN_CMD` refuses
  the agents, the code-loading options and the `-D` properties that load code in
  `.mvn/jvm.config` and in the JVM options variables (the bullets on both under
  [Parent POM](#parent-pom)), `maven.ext.class.path` in `.mvn/maven.config` and
  `MAVEN_ARGS`, and reads no mavenrc file. Those two extension files, a goal
  word in `MAVEN_ARGS` and `-Duser.home` can still run unlisted code, as could,
  unmeasured, the archive options, and `-XX:OnError=` and
  `-XX:OnOutOfMemoryError=` run a command, all accepted under [Parent
  POM](#parent-pom).
- A per-platform native, an artifact whose id ends in the platform it is
  built for and which a build resolves only for its own platform, through a
  profile the build machine's OS activates (brotli4j's `native-<os>-<arch>`),
  is listed, `.jar` and `.pom`, for every platform devkit supports (Linux and
  macOS, on x86-64 and arm64) once the recording resolves it for its own.
  `make maven-checksums` resolves the other platforms' by name, so the
  natives the file lists do not depend on where it is recorded. It fails on
  a recorded path that names an operating system or architecture in a word
  `scripts/lib/tree.sh` lists but is no such native, and on a recording
  without any such native.
- The hashes are trust on first use: whatever Maven Central served over
  https when `make maven-checksums` ran. They detect a later substitution by
  a mirror, a proxy or the local repository, not an artifact that was
  already malicious on Central. A re-record refuses to change the hash of a
  path already in the file.
- A plain `mvn` outside the targets is not checked, and neither is anything
  downloaded outside Maven (dependency-check's vulnerability data,
  `make audit`'s osv-scanner, which has a sha256 pin of its own, its OSV
  database, which changes daily and has none, and the licenses it gets from
  `api.deps.dev`, which have none either,
  `-Dnative`'s native-image toolchain or builder image, and a Vaadin module's
  Node at `vaadin.node.version`, the pnpm that Vaadin runs through npx, at a
  version of its own choice, and the npm packages its frontend build
  installs). At the
  parent's `eclipse-formatter.version` and `spotless-plugin.version`, once
  `make maven-checksums` has recorded them (devkit's java tests fail when it
  has not), the Eclipse formatter's artifacts come through Maven and are
  checked, the spotless-lib-extra Spotless runs embedding a lockfile for that
  formatter version. `make maven-checksums` refuses a version without an
  embedded lockfile, whose formatter Spotless would provision from P2,
  outside Maven and so outside the trusted checksums.
- Under `-q`, which `check`, `install`, `lint`, `format`, `test`, `coverage` and
  `clean` pass (`audit` does only when it first writes the effective POM, and
  its analysis prints the error whichever way it names its plugin), a mismatch
  on an artifact of a lifecycle plugin, a plugin dependency or an annotation
  processor shows as that error. devkit invokes its gate plugins by
  `groupId:artifactId:goal`, without a version, so that the parent's pin applies
  and a mismatch shows as that error (only the maven-dependency-plugin of `make
  lint` and `make test` and `make audit`'s maven-help-plugin are called with
  one, so that a project's own version is not used): invoked by prefix
  (`spotless:check`), a mismatch would show only as `No plugin found for
  prefix`. A consumer's own script that does the latter sees that message.
- The file also lists the pinned Maven's distribution
  (`org/apache/maven/apache-maven/<version>/apache-maven-<version>-bin.tar.gz`)
  and is recorded under that Maven, so the default lifecycle plugins it
  binds are checked.
- The file is devkit's, regenerated by `make maven-checksums` in devkit
  ([Gating devkit itself](gating-devkit.md) lists when and what devkit's tests
  check of it). It is no consumer's to edit.

## uv projects

`python-uv.mk` drives a uv project: a single package at the root, or a
virtual workspace root whose members are the packages. The project owns its
tool versions, through its `dev` dependency group, hash-locked in `uv.lock`,
and its tool configuration (ruff, vulture, pytest and coverage) in
`pyproject.toml`; devkit ships none and never passes `--config`. Its scripts
run the tools from `.venv`.

- Pins and drift. `.python-version` pins CPython and the `uv` package in
  `uv.lock` pins uv; neither is a profile variable. `make check` fails, one
  `ERROR` line with its remedy each, when `python3` is older than 3.11,
  when `COVERAGE_FLOOR` is unset (an inherited environment value never
  counts) or not a percent from 0 to 100, when
  `.python-version` is missing, no `major.minor[.patch]` or older than 3.11
  (the anchored-match gate runs under `.venv`'s Python, so `make lint` and
  `make test` fail as well when that Python is older than 3.11), when
  `MODULES` holds a glob character or differs from the members `uv.lock`
  records, when the root `pyproject.toml` sets no `[tool.vulture] paths`,
  when `uv.lock` pins no single usable uv version, lists a uv wheel
  without a sha256 hash, or records no wheel for uv at all (an sdist, git
  or path source), when that uv is older than devkit's minimum, 0.13.10
  (a pre-release of it counts as older; it is the oldest uv devkit tests
  its `uv sync` and `uv export` flags with; it includes the security floors
  for GHSA-vjvj-3m3f-fgmm (0.13.10: ZIP payload obfuscation through
  conflicting compressed sizes) and for the eMudhra emSign CA incident (0.13.5:
  0.13.4 drops the affected emSign root from uv's embedded CA bundle,
  GHSA-hq85-5cpj-mr62, and 0.13.5 also rejects a chain through the
  compromised intermediate keys), and it downloads the updated CPython
  3.11 to 3.15 builds),
  when devkit's copy of the uv `uv.lock` pins is not installed, when `.venv` is
  missing, when its Python's version differs from the pin (`major.minor`,
  or the patch too when the pin names one), when `uv sync --check --frozen
  --offline` cannot confirm `.venv` matches `uv.lock` (drift: run `make
  install`), and when a dev tool is missing from `.venv`. Before uv, it
  validates `devkit.toml`'s `[python.duplication]` (`duplication.py
  check-config`, see the copy-paste gate below) and `[python.anchored-match]`
  (`anchored_match.py check-config`, see the anchored-match gate below), and
  `[[python.audit.accepted]]` (`audit.py check-config`, see `make audit`).
- uv. `scripts/lib/get_uv.sh` exports `UV_CMD`, devkit's per-user copy of
  the uv `uv.lock` pins, `uv-<version>-<platform>-<key>/bin/uv` in
  `${XDG_CACHE_HOME:-$HOME/.cache}/devkit/tools`; `<platform>` is `uname -s`
  and `uname -m`, then the libc (`glibc`, `musl` or `other`) and pointer
  width (`32` or `64`) of the `python3` pip runs under, as in
  `Linux-x86_64-glibc64`, so a cache that machines of another platform,
  libc or word size share keeps a copy each, and `<key>` comes from the
  sha256 of every uv wheel the lock records (hashed with `sha256sum` or
  `shasum`), so projects
  that lock the same uv by the same hashes share one copy and a lock with
  other hashes gets its own. devkit never runs a `uv` on `PATH`, nor the
  one inside `.venv`, but the uv that writes `uv.lock` (`uv lock`, `uv
  add`) is the project's own, which devkit does not check: run it at
  devkit's minimum or later, since one older than 0.13.10 lacks the ZIP fix
  and one older than 0.13.5 some or all of the CA protections the minimum
  includes. The CA protections cover uv's own downloads only, and only while
  uv uses its embedded bundle (not a system
  store or `SSL_CERT_FILE`): pip, which installs the copy below, uses its own
  trust store, while `make audit`'s pip-audit, through the `certifi`
  `uv.lock` pins, is held to that target's certifi minimum, within the
  limits `make audit` (below) names. Every target that
  sources it (`check`, `install`, `test`, `audit`) fails first on a uv
  older than devkit's minimum (see `make check`). Only `make install`
  creates the copy, read-only, when it is missing, and `check`, `test` and
  `audit` fail until then: pip, in a throwaway venv of
  `python3`, installs the machine's uv wheel from the index pip's own
  configuration names (PyPI unless `pip.conf` or a `PIP_*` variable such as
  `PIP_INDEX_URL` names another), and only a wheel whose sha256 `uv.lock`
  lists. A copy that does not report the pinned version fails with the
  command that removes it. devkit's targets always use the project's
  `.venv`, in the project at `$PWD`: `get_uv.sh` unsets
  `UV_PROJECT_ENVIRONMENT`, `UV_PROJECT` and `UV_WORKING_DIR`.
- `make install` runs `uv sync --locked --all-packages --all-extras`: it
  creates or repairs `.venv`, with the pinned CPython, which uv provisions
  when it is missing. It fails when `uv.lock` is stale against
  `pyproject.toml` (run `uv lock`), and never rewrites `uv.lock`. It has no
  `check` prerequisite: a drifted `.venv` fails `check`, and `install` is
  the repair.
- `make lint-code` runs, stopping at the first failure, `ruff check`,
  `ruff format --check`, vulture over the root `pyproject.toml`'s
  `[tool.vulture] paths`, which must be set, then the anchored-match gate,
  then the copy-paste gate. `ONLY` narrows the two ruff passes to the
  selected members; vulture, the anchored-match gate (every `*.py` git
  lists) and the copy-paste gate always scan the whole project.
- `make format` runs `ruff check --fix --exit-zero`, then `ruff format`, on
  the project or the `ONLY` selection: it rewrites and never judges.
- `make test` first asks the pinned uv whether `.venv` matches `uv.lock`
  (`uv sync --check --frozen --offline --all-packages --all-extras`, as
  `make check` does) and fails with uv's report otherwise: run `make
  install`. That catches a package installed or removed behind uv's back and
  a `uv.lock` changed since the install, and touching a workspace member's
  (or a packaged root's) `pyproject.toml`, which makes uv rebuild the
  editable member, whose entry points or pytest plugins may have changed
  (as `make check` already did); any other file in `.venv` uv does not
  hash it does not (a stray `.pth` file, `sitecustomize.py`, an edited file
  in site-packages, an entry script such as `.venv/bin/pytest`,
  `pyvenv.cfg`), and `rm -rf .venv && make install` is the remedy for those.
  It judges `.venv` against `uv.lock`, not `uv.lock` against
  `pyproject.toml`: `make install`'s `--locked` does, and CI's install step
  catches a stale lock. A project whose `[tool.uv] cache-keys` name a git
  commit or a source-file glob makes uv treat it as needing a rebuild after
  every new commit or matching edit, so `make check`, `make test`, `make
  audit`, `make gate` (which runs on the commit), CI's test step and CI's
  audit step fail until `make install`: run it
  after each commit or edit, or drop the cache key. It then runs one
  pytest session per member of the selection, in the member's directory,
  with branch coverage (`--cov-branch`), `--cache-clear` (it empties
  everything the suite keeps in pytest's cache, `config.cache` values and
  `.pytest_cache/d/` too, so a stale `.pytest_cache` steers no session
  through `--lf` or `--sw`; a project that sets `-p no:cacheprovider` in its
  `addopts` keeps no cache, and the option is still accepted) and a
  temporary `COVERAGE_FILE` (a stale `.coverage` or a `data_file` setting
  never reaches the floor, even under `--cov-append`; `make test` leaves no
  `.coverage`, so a project that wants a report adds `--cov-report=html` or
  `xml` to its `addopts`). Each
  session's combined statement and branch coverage must reach
  `COVERAGE_FLOOR`: per package, never combined. The project's pytest
  configuration activates coverage (e.g. `addopts = "--cov=src"`); a
  session that writes no coverage report fails. With `JUNIT_DIR` set
  (relative to the project root), each session writes
  `JUNIT_DIR/<name>.xml`, `<name>` being the member directory's last path
  component (for a single package, the project directory's name); two
  members of one name fail. After the last session it runs the checks of
  `make lint-code` above, with `ONLY` narrowing the same two of them, so it
  needs `node` and `npm` as well.
- `make audit` runs pip-audit on the third-party runtime dependencies
  `uv.lock` pins (`uv export --no-default-groups --all-packages
  --all-extras --format pylock.toml`: every member's and every extra's,
  the project's own packages and its local path dependencies left out,
  what they depend on kept), every one of them on every machine: pip-audit
  reads the export with `--locked`, which ignores environment markers, so
  a dependency only another platform or Python installs
  (`sys_platform == "win32"`) is audited too, and one `devkit.toml` is
  judged alike everywhere. Before pip-audit runs, and before any network
  call, `make audit` fails when `.venv` does not match `uv.lock`, as `make
  check` and `make test` do, and when any `certifi` entry in `uv.lock` is
  older than 2026.10.18 (a pre-release of it counts as older) or has
  no usable version: pip-audit reaches PyPI and OSV through requests, which
  trusts certifi's CA bundle, and older releases carry the compromised emSign
  ECC Root CA - G3. A lock with no certifi passes, and a fork is judged entry
  by entry. The certifi minimum protects only while requests uses the
  bundle of a PyPI certifi: not while the environment sets
  `REQUESTS_CA_BUNDLE` or `CURL_CA_BUNDLE`, while a package the lock pins
  moves requests' trust elsewhere (a `.pth` such as pip-system-certs
  installs), or while the certifi comes from another source (its version is
  judged, not its bundle). pip-audit runs as `.venv`'s Python with `-I`, so
  no `PYTHON*` variable or working directory reaches its imports, and with a
  fresh cache each run. Also before pip-audit runs, an export that is not a
  pylock 1.x file naming each package and its version fails, and so does
  a package it pins from a git, URL or local file or directory source,
  which pip-audit cannot audit against an index (a git or URL one it
  would audit as the PyPI release of its name and version). When
  `uv.lock` pins none, `make audit` passes without running pip-audit,
  saying so, only when no entry is accepted (below; every entry is then
  stale). It runs pip-audit twice over that export, against PyPI and then
  against OSV, both with `--strict`, always both, and judges the two
  reports as the next paragraph says (an exit status 1 whose findings are
  all accepted passes): PyPI's advisory data omits advisories OSV carries,
  and OSV cannot tell an unknown package from a clean one, so only PyPI's
  `--strict` fails closed on a dependency that cannot be audited. It needs
  the network, both pypi.org's JSON API and api.osv.dev, and fails closed
  without either; the export also downloads any artifact whose hash
  `uv.lock` lacks, from its index, to compute it. Neither `check` nor
  `test` runs it.

  An advisory is accepted in `devkit.toml`, one
  `[[python.audit.accepted]]` entry each, with `package`, `id` and a
  non-blank `reason`, and no other key; `make check` and `make audit`
  (before any network call) fail on a malformed entry, on a package that
  is no Python package name, and on a repeat of one package (names
  compared as PEP 503 normalizes them) and id. pip-audit writes JSON
  reports (`--aliases on`), which `scripts/python/audit.py` judges. An
  entry accepts a finding of either service when the package is the
  same and `id` is the finding's id or one of its aliases, compared
  case-insensitively (PyPI lists a PYSEC id and OSV a GHSA id of one
  advisory; the aliases tie them, so one entry covers both rows). A row
  both services report under one id is listed once, with the aliases and
  fix versions of both. Every dependency of a report carries a version,
  and every advisory its `aliases` and `fix_versions`, as pip-audit
  writes them; a report without them fails. Any
  version of the package matches. A finding that more than one entry
  accepts fails, so that each entry stands for one finding: keep one. The
  run fails on every finding no entry accepts, naming its package,
  version, ids, fix versions and service, and on every stale entry, one
  that neither service reports, which is judged only when both reports
  were read. It also fails when a service exits with a status other than
  0 and 1, or 1 with no advisory, leaves no readable report, or reports
  a dependency it skipped, and then says that staleness was not judged.
  A report that leaves out a package the export pins fails too (a name
  `uv.lock` forks into two versions counts twice), and staleness is then
  not judged. `make audit` needs a pip-audit in the dev group with
  `--locked`, `--format json` and `--aliases`; a project pinning one
  without one of them fails both runs with exit status 2 and upgrades it
  (the fixtures pin 2.10.1), and a uv whose `uv export` has
  `--format pylock.toml`, as devkit's minimum uv does. An entry
  has no expiry, and keeps passing when a fixed release appears: a passing
  run lists each accepted finding with its fix versions and reason, so a
  fix does not go unseen.
- `make clean` removes `__pycache__`, `.pytest_cache`, `.ruff_cache`,
  `.coverage` and `.coverage.*` below the project root, skipping the root's
  `.git` and `.devkit`, every `.venv` and `node_modules`, and any directory
  holding a `.git` (a nested checkout). A cache goes whole, with any checkout
  deeper in it. It also removes each `dist` and `*.egg-info` directory there,
  but only when git ignores the directory, not just the files in it, and it
  holds neither a file git tracks nor a checkout (anything named `.git`).
  Otherwise, when it cannot search the directory (find's own message shows why),
  and always outside a git work tree, it leaves the directory in place, the
  caches in it included, and says so in one line: it may hold more than build
  output.
- `ONLY` narrows `format`, the test sessions, and the ruff passes of `lint` and
  `test`; `install`, `check`, `audit` and `clean` act on the whole project.
- The anchored-match gate, which runs after vulture, fails on a regex
  that lets a trailing newline through: Python's `$` also matches before
  one, so `re.match(r"^[a-z]+$", "admin\n")` passes. It parses every `*.py`
  git lists (tracked, plus untracked ones the project does not ignore),
  none through a symlink, and flags `re.match`, and `re.search` whose
  pattern starts with `^` or `\A`, when the pattern holds a `$`; the
  fix is `re.fullmatch` on an unanchored pattern, or `\A…\Z`. The start
  anchor may follow whitespace, global inline flags such as `(?i)`, and
  group openers (`(`, `(?:`, `(?P<name>`, `(?i:`). It
  resolves `re.match` and `re.search` (also through import aliases),
  `re.compile(…).match` and `.search` called inline, and
  `NAME.match` and `.search` where `NAME` is bound once, in module scope or
  the enclosing function, to `re.compile(…)`. The pattern must be a `str`
  or `bytes` literal, also through a module-level constant bound once, or
  the literal parts of an f-string; flags are ignored, and a `$` counts
  unless escaped or inside `[…]`. Each optional
  `[[python.anchored-match.accepted]]` entry names a `file`, a `function`
  (the enclosing class and function names joined by `.`, as the error line
  prints it: no `<locals>`, `<lambda>` for a lambda, `<module>` at top
  level) and a non-empty `reason` saying why that input cannot carry a
  newline. One entry accepts every definition of that name in the file (a
  property's getter and setter, every lambda in one scope). The gate fails,
  naming the call, on every anchored call no entry accepts, and on every
  accepted entry that matches none any more. Each optional
  `[[python.anchored-match.excluded]]` entry names one `file` the gate neither
  parses nor scans (a fixture that is not meant to parse, vendored code) and a
  non-empty `reason`; single files only, no directories or globs, so a file
  added later is always scanned. The gate fails on an excluded entry naming a
  file git no longer lists. It is a ratchet, not a proof: it skips every call it
  cannot resolve, among them a parameter, an attribute such as `self._RE`, a
  class-level constant, a return value, a name bound twice, a bound method kept
  in a name (`v = re.compile(…).match`), a name imported from another module
  (each file is read on its own, so a pattern compiled in one module and used in
  another is not checked), the `regex` module and `PurePath.match`. A `$` in a
  `(?x)` or `(?#…)` comment is a known false positive: accept it; an unbalanced
  `[` inside such a comment can also hide a later `$`. It runs under `.venv`'s
  Python with `-I -S`, so no `PYTHON*` variable, user site or site-packages
  reaches it, and parses with the grammar of the CPython `.python-version`
  pins: a file that Python does not parse, or that cannot be read, fails the
  run, naming the file, and for a parse failure the version and the
  interpreter. `make check`
  validates the table with the `python3` on `PATH`. The table is optional; a
  project without one accepts nothing. `make check` fails, one `ERROR` line with
  its remedy each, when `[python.anchored-match]` is not a table or holds a key
  other than `accepted` or `excluded`, when either is not an array of tables,
  when an entry sets an unknown key, when `file`, `function` or `reason` is
  missing or blank, when two entries accept the same pair or exclude the same
  file (`./src/a.py` counts as `src/a.py`), and when an accepted entry's `file`
  is an excluded file (remove the accepted entry).
- The copy-paste gate, which runs last, runs jscpd at the
  closure `jscpd/package-lock.json` pins, installed and audited like
  markdownlint-cli (see `lint-md`); installed on first use, it needs `node`
  at or above `engines.node` in `jscpd/package.json` and `npm` on `PATH`.
  It scans the Python files git lists (tracked, plus untracked ones the
  project does not ignore; the user's global excludes do not apply) under
  `devkit.toml`'s required `[python.duplication] paths`, project-relative
  directories or files inside the project root, each file once and none
  through a symlink, minus the optional `ignore` globs, which match
  project-relative paths (`src/b.py`) as well as `**/` patterns; a clone
  is a run of at least `min-tokens` tokens (default 50). jscpd gets the
  files on its command line, so no `.ignore` file applies and a list
  beyond the system's argument limit fails; it runs from an empty
  directory with an empty `HOME` and every setting on its command line, so
  no `.jscpd.json` applies. The accepted duplication is a ratchet: each
  `[[python.duplication.accepted]]` entry names a file pair (`files`, in
  any order), a non-empty `reason` and a `max-tokens` ceiling, the sum of
  the `tokens` jscpd reports for every clone of the pair, and the gate
  fails, naming the pair and the lines jscpd reported, on every pair it
  finds a clone of that no entry accepts, on every accepted pair it no
  longer finds, and on every accepted pair whose clones sum to more than
  its `max-tokens` (extract the duplication, or raise the ceiling and
  revise the reason). A pair below its ceiling passes, with a hint naming
  the lower figure; an entry without `max-tokens` fails, naming the
  figure to copy in. The figures are jscpd's own count, so a devkit release
  that bumps its jscpd can move them; its upgrade steps say so. It first
  runs jscpd, with the default `min-tokens` and no `ignore`, on devkit's
  `jscpd/controls/`, and fails unless exactly the one duplicated pair there
  is found, and fails when jscpd writes no report. `make check` fails, one
  `ERROR` line with its remedy each, when the table or `paths` is missing,
  a path is absolute, leaves the project root or does not exist, git lists
  no Python file under `paths`, `min-tokens` is not a positive integer,
  `ignore` is not a list of strings without commas (jscpd splits on them),
  an entry has not exactly two `files`, no `reason` or no `max-tokens`
  (a positive integer; `make lint` names the figure), a pair is accepted
  twice, or the table or an entry holds another key.
