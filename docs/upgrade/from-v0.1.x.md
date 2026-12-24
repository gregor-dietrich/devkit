# Upgrading from v0.1.x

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
4. Adopt the [parent POM](../contract.md#parent-pom); v0.2.0 requires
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
