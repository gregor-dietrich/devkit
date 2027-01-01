# devkit: working in this repository

devkit is the build and quality-gate tooling its consumers pin and link in
as `.devkit` through `devkitw` (README, "Why it looks like this"). A change
here reaches every consumer at its next bump, and decides whether their
builds pass: nothing consumer-specific lands here, and nothing that can
break a gate silently.

## Layout

| Path | What it is |
| ---- | ---------- |
| `README.md` | What devkit is and why, and how a project adopts and bumps it |
| `docs/contract.md` | The consumer contract: what a consumer commits, `devkitw`, the Make targets, scripts, repository gates, git hooks, Maven and uv configuration. Every other file is written against it |
| `docs/upgrade/` | The upgrade steps, one file per release line a bump starts from (`from-vX.Y.x.md`), each linked in the README's "Upgrading" |
| `docs/gating-devkit.md` | How devkit gates itself, and what each bump of a pin takes |
| `docs/releasing.md` | The release procedure |
| `devkitw` | The wrapper a consumer copies verbatim: fetches the pinned commit once per machine, fails closed |
| `make/` | `common.mk` and the language files `java-maven.mk` and `python-uv.mk` a consumer's `Makefile` includes |
| `scripts/` | The scripts behind the targets: repository gates and git tooling at the top (and `closure_audit.*`, `maven_checksums.sh`, `check_versions.sh`, `lint_python.sh`, `release.sh` and `pin_release.sh`, devkit's own `make audit`, `make maven-checksums`, `make check-versions`, `make lint-python`, `make release` and `make pin-release`, which no consumer target runs), `java/`, `python/`, shared helpers in `lib/`, the git hook bodies in `hooks/` |
| `java/` | The shared Maven gate configurations (`config/`) and the parent POM that applies them (`parent/`), the Quarkus parent inheriting it (`quarkus/`), the Vaadin parent inheriting that (`vaadin/`), and the checksums of its plugin closure (`checksums/`) |
| `markdown/`, `jscpd/` | The pinned Node closures of markdownlint (with devkit's default profile) and jscpd |
| `tests/` | `run.sh`, the shell tests and the Python and JavaScript helpers it runs, `pnpm-yaml/`, the pinned Node closure of the YAML parser pnpm bundles, which only the tests run, `pyright/`, that of the type checker `make lint-python` runs, `swap_signers.sh`, which the tests that run a key-swapped `devkitw` source, `gate_properties.txt`, the gate properties snapshot, `gate_properties_classified.txt`, each snapshot row's class and evidence, `pmd_rules.txt`, the PMD rules the shared ruleset leaves on, and, in `fixtures/`, the consumer fixtures and the `unused-methods`, `tool-named-annotations` and `unmarked-classes` corpora |
| `.gitea/` | devkit's own CI: the workflows in `workflows/`, and `apt_install.sh`, which installs the packages their jobs need |
| `Makefile`, `devkit.toml`, `ruff.toml`, `pyrightconfig.json` | devkit gating itself, the release pin `GATES=release` uses, and the settings of `make lint-python` |

## Rules

- **Shared tooling changes are made and released here, never in a
  consumer.** A consumer's `.devkit` is a read-only cache and its
  `devkitw` a verbatim copy; a fix found there lands here, ships in a
  release, and reaches the consumer through a bump.
- `docs/contract.md` is the interface. A change to what a consumer
  commits, runs or may override updates the contract in the same change;
  one that makes a consumer act also adds upgrade steps to
  `docs/upgrade/from-vX.Y.x.md`, named after the newest release tag (v0.16.0:
  `from-v0.16.x.md`), not after the version the tree declares. A change that
  finds no such file creates it and links it in the README's "Upgrading". Where
  a gate can tell that a step was skipped, the same change makes that gate
  (`make check`, `make lint` or the target the step concerns) fail until it is
  done, so whoever fixes a bump's pull request is led to every step; a step no
  gate can detect, such as the `make clean` below, stays prose only.
- A change to the parent's compiler arguments tells consumers in its
  upgrade note to run `make clean` once after the bump:
  maven-compiler-plugin does not recompile up-to-date classes for a changed
  argument, so a stale `target/` passes what a clean build fails.
- Name no consumer repository or person in shipped files; describe a
  consumer by its shape (a Maven monolith, a uv workspace).
- A dependency pin bump takes only a release published at least 24 hours
  before the bump's commit (`docs/gating-devkit.md` lists the pins it
  covers). `devkit.toml`'s pin of devkit's own release is not one.
- Shell scripts pass shellcheck; Python helpers pass ruff and pyright
  (`make lint-python`) and run on python3 3.11 or later (`scripts/lib/python.sh`
  checks the floor before any helper, and `tests/run.sh floor` runs the shell
  part's tests and its inline Python checks under 3.11). The Java programs in
  `scripts/java/` compile without warnings for JDK 24.
- Markdown is hard-wrapped at 80 columns (`markdown/markdownlint.jsonc`).
- Security-relevant paths, which take a full `/agent-kit:ai-review`
  rather than one reviewer: `devkitw` and the gate that delivers it
  (`scripts/devkitw.sh`); what fetches, verifies and seals a tool
  (`scripts/lib/get_uv.sh`, `scripts/lib/node_closure.sh`,
  `scripts/lib/fetch.sh`, `scripts/lib/pinned_maven.sh`, which pins the
  Maven every Java target runs, `scripts/lib/get_osv_scanner.sh`, which pins the
  osv-scanner `make audit` runs, `scripts/java/osv.sh`, which decides whether a
  scan that did not happen can pass, `scripts/java/frontend_licenses.sh` and
  `scripts/java/frontend_licenses.py`, which decide the same for the license
  scan and which licenses a frontend's npm packages may have,
  `scripts/lint_python.sh`, which pins the ruff that lints devkit's
  own Python and decides whether a type check that skipped a file can pass,
  `scripts/lib/sha256.sh`,
  `scripts/lib/sealed_dir.sh`,
  `scripts/secrets.sh` and `scripts/lib/git_status/git`, the wrapper that
  tells it whether gitleaks' git failed, `scripts/python/uv_project.py`, which
  writes the uv bootstrap's hashes, and the lockfiles in `markdown/`,
  `jscpd/`, `tests/pnpm-yaml/` and `tests/pyright/`);
  what decides whether an advisory against them is silenced
  (`scripts/closure_audit.sh`, `scripts/closure_audit.py` and each
  closure's `audit-ignore`), and against a uv consumer's dependencies
  (`scripts/python/audit.sh`, `scripts/python/audit.py` and
  `scripts/python/project_files.py`, which reads its accepted entries),
  and against a Maven consumer's (`scripts/java/audit.sh`, which passes
  dependency-check the suppression file `audit.py` writes, forces the settings
  that would leave dependencies unchecked and decides whether `.env.build`,
  which holds the NVD key, is read, `scripts/java/audit.py`, which judges the
  project's plugin settings, the modules it leaves out and the OSV findings,
  and writes the suppressions dependency-check gets, and
  `scripts/java/java_config.py`, which reads the accepted entries of these
  checks, of the license scan and of the unused-methods check);
  what pins the Maven plugin closure (`java/checksums/`,
  `scripts/maven_checksums.sh`,
  `scripts/lib/get_maven.sh`, `scripts/lib/mvn_checked.sh`,
  `scripts/lib/tree.sh`, whose helpers steer the recording and decide what the
  shell tests require of it, and `scripts/java/check_frontend_deps.py`, whose
  constants name plugins the file must hold and which verifies the Vaadin jars
  it reads against it, and `scripts/java/formatter_lockfile.py`, which refuses a
  formatter version Spotless would fetch from P2);
  what silences or adds a SpotBugs finding for every consumer
  (`java/config/spotbugs-baseline.xml` and
  `java/config/findsecbugs-crlf-jboss-logging.txt`), or for every Vaadin
  module (`java/config/spotbugs-vaadin.xml`), what silences a PMD rule
  (`java/config/pmd-ruleset.xml` and `java/config/pmd-ruleset-vaadin.xml`), what
  fails a PMD bump that drops or adds one (`tests/pmd_rules.py` and
  `tests/pmd_rules.txt`), and the parent POMs
  (`java/parent/pom.xml`, which applies the gates,
  `java/quarkus/pom.xml`, whose BOM import and build extension decide what
  code runs in every Quarkus build, and `java/vaadin/pom.xml`, whose BOM
  import, extension and production profile's `vaadin-maven-plugin` decide what
  code runs in every Vaadin build);
  what names the failing tests and unfinished runs that fail `make coverage`
  (`scripts/java/failed_tests.py`);
  what forces the gates' neutral values and the project directory onto the
  targets' Maven calls (`scripts/lib/forced_args.sh`, and the scripts that
  place them after `MAVEN_ARGS`: `scripts/java/lint.sh`,
  `scripts/java/test.sh` and `scripts/java/coverage.sh`, which force some
  values of their own) and the empty list file
  several of the parent's pins name (`java/config/empty-list.txt`), and the
  snapshot that fails a plugin bump adding, removing, renaming the parameter of
  or re-defaulting a user property of a gate goal
  (`tests/gate_properties_current.py` and `tests/gate_properties.txt`);
  the classification of those rows and the check that holds it to the snapshot,
  the cases and the contract (`tests/gate_properties_classified.txt` and
  `tests/gate_properties_classified.py`, whose failure and line helpers
  are `tests/vaadin_node_version.py`'s, as the snapshot check's and the PMD rule
  check's are);
  the rules of `java/config/checkstyle.xml` that keep a consumer's code from
  silencing a gate (the annotation bans, `MatchXpath.NullAwayPackage`,
  `MatchXpath.AnnotationProcessorInMain`, the bans on the NOPMD, CPD and
  `SuppressMatchType` markers, `RegexpMultiline.UnicodeEscapedAscii`,
  `MatchXpath.InvisibleCharacterInName`, `MatchXpath.SplitName` and `TypeName`,
  which they rely on, and the path filters that exempt test sources from three
  of them; a change to its other rules takes one reviewer);
  `scripts/java/parent_check.py`, which keeps Maven from looking a parent up
  remotely, a pom from configuring the plugins whose output `make audit`
  judges, and a pom from moving the Quarkus or Vaadin platform or the published
  pom away from what the parents set;
  `scripts/java/version_check.py`, whose own copy of the
  `DEVKIT_MAVEN_MIRROR` rule decides where its requests go and keeps a
  credential out of what it prints;
  `scripts/java/UnusedMethods.java` and `scripts/java/unused_methods.py`, which
  decide which unused methods of a consumer's production code fail `make lint`
  and `make test`, and which `devkit.toml` entries accept one;
  `scripts/java/ToolNamedAnnotations.java` and
  `scripts/java/tool_named_annotations.py`, which decide which annotations in a
  consumer's class files fail them, `scripts/java/UnmarkedClasses.java`,
  `scripts/java/nullaway_packages.py` and `java/config/nullaway-packages.txt`,
  which decide which classes fail them because NullAway does not check them,
  `scripts/java/ClassFiles.java` and `scripts/java/java_program.py`, which read
  the class files and run the JVM for the three checks,
  `scripts/lib/class_checks.sh`, which runs them, and
  `tests/lint_in_test_test.sh`, which fails when `make test` misses a check of
  `make lint`;
  the git hooks and the record that lets `pre-push` skip
  (`scripts/hooks/`, `scripts/hooks.sh`, `scripts/gate.sh`);
  `scripts/recipes.sh`, which fails a project whose recipe replaces devkit's;
  `scripts/release.sh`, which signs and pushes the tag every wrapper trusts,
  `scripts/lib/inert.sh`, which it sources, and `tests/release_test.sh`, which
  runs it;
  `.gitea/workflows/` and `.gitea/apt_install.sh`, which its jobs run as root;
  and what in `tests/run.sh` decides which java checks CI's shards run, and
  fails where one is in none (a change to the rest of it takes one reviewer).
- A closure bump that changes nothing but its `package-lock.json`,
  regenerated as `docs/gating-devkit.md` prescribes, takes a
  `quick` `/agent-kit:ai-review` instead. Its one reviewer reads, from the
  npm tarballs whose sha512 matches the lockfile, the diff of every package
  whose version moves and the whole of any package it adds: the 24-hour
  cutoff, npm's integrity check and `npm ci --ignore-scripts` cover the
  rest, and what is left is whether that code belongs in the closure.

## Gates

- `make lint-repo` runs devkit's repository gates (`docs/contract.md`,
  "Repository gates") over its own tree. `GATES=tree` (the default) runs the
  working tree's scripts, `GATES=release` those of the release
  `devkit.toml` pins; CI runs both (`docs/gating-devkit.md`).
  `make lint-repo` also runs `make lint-python`, ruff and pyright over devkit's
  own Python (`ruff.toml`, `pyrightconfig.json`), with the working tree's script
  either way.
- `make test` runs the shell, python and floor parts of `tests/run.sh`, and
  `make test-all` the java part too. The java part is left to CI, whose
  checks `main` requires, except on a release's tree, where `make test` adds
  it (`docs/gating-devkit.md`). `tests/run.sh shell`, `floor`, `java` or
  `python` runs one part; its header lists what each part needs. The shell
  part needs the npm registry and GitHub on first use; the floor part
  runs the shell part's tests and inline Python checks under a CPython 3.11 and
  the newest stable one, which the pinned uv finds installed or downloads, and
  it and the java and python parts need the network on every run (the java and
  python parts build every fixture in a fresh cache). The parts always run in
  the order shell, java, python, floor.
- `make audit` runs `npm audit` over the `markdown/`, `jscpd/`,
  `tests/pnpm-yaml/` and `tests/pyright/` lockfiles; it needs the network, and
  neither `lint-repo`, `test` nor `gate` runs it. CI's `audit` job runs it on
  every pull request and every push to `main`, `.gitea/workflows/audit.yml`
  weekly, and a release is tagged only after it passes. A new closure joins its
  list in the `Makefile`.
- `make maven-checksums` regenerates `java/checksums/checksums.sha256`
  (network); `docs/gating-devkit.md` lists the changes that need it.
- `make hooks` once per clone; `make gate` runs `make lint-repo test` and
  records a passing clean HEAD, so `pre-push` skips it. Commit first, then
  run `make gate`, then push.
- While iterating, run `make lint-repo` and, for a change to one script, that
  script's own `tests/*_test.sh`. `tests/run.sh shell` runs all of them and
  `tests/run.sh floor` repeats them under two other Pythons: leave both to
  `make gate`, which a push needs anyway.
- Before `make gate`, also run the java checks the change needs:
  `tests/run.sh --changed origin/main java`, which counts uncommitted and
  untracked files. A path no row of `java_map` in `tests/run.sh` names selects
  the whole part. One that nearly every check runs, such as the parent POM,
  selects the fixtures' own targets and the checks its row names: where these do
  not judge the change, give it a check of its own, or add
  `tests/run.sh --only REGEX java` (`tests/run.sh --list java` prints the labels
  `REGEX` is matched against). The report names the checks that ran and says
  that CI runs the rest.
- A new or renamed java check has to match the `exempt` pattern of each earlier
  check whose output it needs, directly or through another check, and that of
  each `java_map` row whose files it is to judge without naming them: no test
  reports a miss. In CI, which runs the part in shards (`tests/run.sh --shard`),
  a missed `exempt` pattern can make a check fail or pass on less than its label
  says, also in a later change, as a check added or removed re-deals the shards.
  A new file gets a row in `java_map`, with `-` where the java part does not use
  it.
- After a push, suggest a monitor of the pull request's CI run in the report;
  start one only when asked.
- `make check` applies to `GATES=release` only, which it defaults to when
  run on its own (or with `check-devkit`), and runs the working tree's
  `scripts/hooks.sh status` (the copy `make hooks` installs from) and
  `make check-versions`: the working tree's `version_check.py` over every
  parent POM in `java/` and the plugins `check_frontend_deps.py` pins
  (advisory, needs the network). `GATES=release`
  `lint-repo` fails when `./devkitw` differs from the pinned release's copy
  without a higher `# devkitw revision`: a change to `devkitw` raises that
  line once per release. Never copy the old wrapper over devkit's own.

## Releasing

The procedure is `docs/releasing.md`, step by step, and tags with
`make release`, not `make tag`. Tags are never moved to another commit or
reused.

## Agent tooling

The agent-kit plugin is installed once per machine at user scope, as its
README describes, and deliberately not declared in a tracked
`.claude/settings.json`: a project declaration makes Claude Code keep a
separate project-scope install for every checkout and worktree that opens
a session, and those lag behind the user-scope one.

Generic method is agent-kit's and is not restated here: its skills
`delegation` (dispatching subagents), `review-triage` and `ai-review`
(reviews), `debugging`, `design-exploration`, and `plan-create` /
`plan-run` (planning and executing a change). This file holds only what
is specific to devkit.
