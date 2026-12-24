# Upgrading from v0.8.x

A Quarkus project can now inherit `devkit-quarkus-parent` instead of
`devkit-parent` ([Quarkus parent](../contract.md#quarkus-parent)): set the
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
([Scripts](../contract.md#scripts)).

A Vaadin UI module can now inherit `devkit-vaadin-parent`, which derives from
the Quarkus parent ([Vaadin parent](../contract.md#vaadin-parent)). Adopting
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
([Parent POM](../contract.md#parent-pom)). Unset, empty or blank, it no longer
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
the [Vaadin parent](../contract.md#vaadin-parent), which appends both flags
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
plugins at WARN, which [Plugin checksums](../contract.md#plugin-checksums)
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
parent](../contract.md#vaadin-parent), whose PMD ruleset drops
ConstructorCallsOverridableMethod beside the `-Xlint:-this-escape` it appends
(above). Any other module that must drop a rule uses the recipe in the
[Parent POM](../contract.md#parent-pom) section: its own `pmd-ruleset.xml`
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
