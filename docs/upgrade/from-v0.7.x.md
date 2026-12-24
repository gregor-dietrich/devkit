# Upgrading from v0.7.x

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
projects](../contract.md#uv-projects)). After the bump, run `make install`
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
under the old entry ([uv projects](../contract.md#uv-projects)). `make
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
restores it. The exact rule is in [Git hooks](../contract.md#git-hooks).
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
`ERR [git]`. Run [`make lint-secrets`](../contract.md#repository-gates)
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
