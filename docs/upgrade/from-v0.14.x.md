# Upgrading from v0.14.x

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
  [Vaadin parent](../contract.md#vaadin-parent) section and commit the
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
contract's [Unused methods](../contract.md#unused-methods) section has the
rules. With the bump:

- A project on a JDK below 24 raises `JAVA_VERSION` in its `Makefile` and points
  `JAVA_HOME` at that JDK, in CI and build images too. Its tests then run on
  that JDK; `maven.compiler.release` can stay where it is.
- Run `make lint` and delete each method it lists, together with the tests that
  only call it. Accept what stays on purpose with a
  `[[java.unused-methods.accepted]]` entry in `devkit.toml` that gives `method`,
  as the error prints it, and a `reason`; what an accepted method calls needs no
  entry ([Upgrading from v0.15.x](from-v0.15.x.md)). Deleting one method can
  uncover the next, so repeat until it passes.
- A few failures take another remedy than an entry, such as two modules that
  hold a class of the same name; that section lists them.

`make lint` now also reads the compiled main classes for annotations that
SpotBugs, NullAway or JaCoCo honours by name and Checkstyle cannot see: a
dependency's `SuppressWarnings` that the source reaches as plain
`@SuppressWarnings`, a dependency's `SuppressFBWarnings` whose `value` is not an
array, and a repeated annotation whose container is named after a tool. The
contract's
[Tool-named annotations](../contract.md#tool-named-annotations) section has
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
  [Maven configuration](../contract.md#maven-configuration) section. The old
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

The rest of this file shipped in v0.14.1 already: a project coming from that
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
  parent](../contract.md#quarkus-parent) section does not list stays at the
  platform's 4.5.36, next to the pinned ones.
