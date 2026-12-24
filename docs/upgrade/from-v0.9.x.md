# Upgrading from v0.9.x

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
the lookaheads from [Maven configuration](../contract.md#maven-configuration):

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
([Parent POM](../contract.md#parent-pom)). Run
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
