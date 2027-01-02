# Upgrading from v0.12.x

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
POM](../contract.md#parent-pom)). Such a setting moves into the plugin's own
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
  NullAway checked none of its code.
  [Upgrading from v0.15.x](from-v0.15.x.md) has the rule that replaced this
  one, and its steps;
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
  `io.quarkus.logging.Log` and call `Log.infof(…)` (the
  [notes for v0.16.x](from-v0.16.x.md) forbid that import). An entry keyed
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
`dependency-check.skip` now fails `make audit` (below);
[Upgrading from v0.14.x](from-v0.14.x.md) covers it in a module.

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
