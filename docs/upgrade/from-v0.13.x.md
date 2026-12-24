# Upgrading from v0.13.x

The Vaadin parent now installs the frontend with pnpm rather than npm: its new
property `vaadin.pnpm.enable` defaults to `true` and reaches the production
build, the Quarkus build step, dev mode and the tests' JVMs alike.
`check_frontend_deps` reads the property and checks `pnpm-lock.yaml` and the
`overrides` of `pnpm-workspace.yaml`, where it used to pass a pnpm project
without reading its lockfile. A project whose frontend module inherits the
Vaadin parent does one of two things with the bump. Until then `make lint` and
`make install` fail while its frontend directory holds a `package-lock.json`,
and a build that installs the frontend's packages deletes that file and fails.

- To stay on npm, set `<vaadin.pnpm.enable>false</vaadin.pnpm.enable>` in the
  frontend module's `<properties>`.
- To move to pnpm, commit the bump, then follow the contract's
  [Vaadin parent](../contract.md#vaadin-parent) section, which has the command
  that writes the pnpm files. Scripts, CI caches and container builds that name
  `package-lock.json` or run `npm ci` in that directory move to the pnpm files
  too.

A frontend module that does not inherit the Vaadin parent and turns pnpm on
itself (`vaadin.build.pnpm-enable`, or `<pnpmEnable>` in its
vaadin-maven-plugin) also defines
`<vaadin.pnpm.enable>true</vaadin.pnpm.enable>` in its `<properties>`: without
it the check takes the module for an npm one and fails on its `pnpm-lock.yaml`.
It passes the property to the tests' JVMs as the Vaadin parent does, or a
`@QuarkusTest` can delete that lockfile.

A project already on pnpm removes from `pnpm-workspace.yaml` the settings the
check now refuses; the [contract](../contract.md) ("Scripts") lists them,
and says which `overrides` of an `@vaadin/*` or listed package pass. A project
whose only `pnpm-workspace.yaml` is in a directory above the frontend's gives
the frontend directory one of its own.

Vaadin fetches its own pnpm through npx, so the frontend build needs none
installed. `make audit` does: dependency-check runs `pnpm audit` on a
`pnpm-lock.yaml`, so install `pnpm` where `make audit` runs. On pnpm it matches
fewer frontend packages against the NVD than on npm; the
[contract](../contract.md#scripts) says what is checked. A project that
already set `vaadin.build.pnpm-enable` or `vaadin.pnpm.enable` in the
quarkus-maven-plugin's `<systemProperties>` deletes them there once its module
inherits the Vaadin parent.

The Vaadin parent now pins Vaadin 25.4.0 rather than 25.3.10 and Node v26.15.0
rather than v24.22.3: Vaadin 25.4 needs Node 26 or newer. With the parent's
`vaadin.require.home.node` the frontend build downloads that Node into
`~/.vaadin` on its first run, so a CI cache or image that carries the old one
is refreshed. A project inheriting the Vaadin parent does this with the bump:

- Regenerate the committed frontend files (the move to pnpm above already does),
  or `check_frontend_deps` fails on the `@vaadin/*` versions. The contract's
  [Vaadin parent](../contract.md#vaadin-parent) section has the command.
- Go through Vaadin's own upgrade guide for 25.4. Among its breaking changes,
  custom CSS and tests that reach into Date Picker calendar or Grid body cells
  meet a new DOM, and Hilla's TypeScript generator drops its plugin
  configuration, the `nodeCommand` option and `hilla-openapi.json`.

The parent now runs Error Prone 2.54.0 rather than 2.53.0. Under `-Werror`, a
check it adds or tightens can fail compilation on code that passed before: a new
finding is fixed with the bump, or suppressed where the contract allows it. Its
release removes the flags `LoopConditionChecker:ParenthesizedConditions`,
`ImpossibleNullComparison:CheckObjectsMethods` and
`TruthIncompatibleType:CheckTableSubject`: drop them from
`error-prone.extra.args`, whose severity flags now apply in the order they are
written. Run `make clean` once after the bump so stale classes are recompiled.

`make audit` (Maven) no longer shows what `.env.build` writes to stderr, since
the shell's message for a malformed line could quote the NVD key. A file that
fails or exits now ends the target before Maven with a fixed message.

- Remove an `exit` from the file. Until now an `exit 0` there ended
  `make audit` with success and no audit.
- A file that prompts for the key on stderr, as `read -p` does, now waits with
  nothing on screen. Have it prompt on `/dev/tty`, or pass the key as
  `NVD_API_KEY` in the environment.
- An EXIT trap the file sets no longer runs once the file has run through:
  clean up in the file itself.

If a malformed line may have put the key into a CI log, request a new one.

Every Maven call of the Java targets now screens the environment variables
that carry JVM options: `MAVEN_OPTS`, `MAVEN_DEBUG_OPTS`, `JAVA_TOOL_OPTIONS`,
`JDK_JAVA_OPTIONS`, `_JAVA_OPTIONS`, `OPENJ9_JAVA_OPTIONS` and
`IBM_JAVA_OPTIONS`. It refuses in them the options it refuses in
`.mvn/jvm.config` (listed under [Upgrading from v0.12.x](from-v0.12.x.md)): one
that ends java or replaces Maven's main class (`MAVEN_OPTS=-version` made
`make test` pass without running Maven), reads options from a file, loads an
agent (`-javaagent:`) or loads classes ahead of Maven's, a help word, an option
that unlocks diagnostic or experimental ones, an option missing its value, and a
bare word. The two `MAVEN_` variables also get that list's glob rule
(`-Xlog:gc*:stdout` passes), a backslash outside a `-D` value is refused there,
and a quote groups nothing (`MAVEN_OPTS='-Dx="a b"'` is refused for its bare
word `b"`). `-Xmx`, `--add-exports` and `-D` system properties (other than
`maven.conf`, `maven.ext.class.path` and the ones below) stay allowed.

Check the CI workflow and the runner's environment for these variables before
the bump: a tool that adds itself to the build through `-javaagent:` in one of
them now fails it, and so does debugging Maven through `MAVEN_DEBUG_OPTS`.

New in both places, the variables and `.mvn/jvm.config`, is the refusal of:

- `-XXaltjvm=` and `-J-XXaltjvm=`, which make java load another JVM library;
- `-Djava.home`, which picks the java that runs the tests, and `-Duser.dir`,
  which makes Maven build another project.

In `_JAVA_OPTIONS`, `OPENJ9_JAVA_OPTIONS` and `IBM_JAVA_OPTIONS` it also
refuses `-Djava.class.path`, `-Dclassworlds.conf`, `-Dmaven.home` and
`-Dmaven.multiModuleProjectDirectory`, which there can override what Maven's
launcher passes. `JDK_ALTERNATE_VM`, the variable form of `-XXaltjvm=`, fails
every Maven call when it is set. `make gate` records nothing under it or under
`-XXaltjvm=` in a JVM options variable, in a uv project too. Run `make hooks`,
so `pre-push` warns on both; `make check` warns until then.

`make test` and `make coverage` no longer pass `JAVA_TOOL_OPTIONS`,
`JDK_JAVA_OPTIONS`, `_JAVA_OPTIONS`, `OPENJ9_JAVA_OPTIONS` and
`IBM_JAVA_OPTIONS` on to the forked test JVMs, where a `-D` in one could
deactivate JUnit's conditions and timeouts and turn a red test green. Maven's
own JVM still reads them. If the tests rely on a setting from one (a trust
store, a proxy, a memory limit), set it in the pom's `<argLine>` property (in
`<properties>`), which reaches surefire's and failsafe's forks beside JaCoCo's
agent. A module that sets its own `<excludedEnvironmentVariables>` writes it as
one comma-separated string and adds these five names to it, since its value
replaces devkit's.
