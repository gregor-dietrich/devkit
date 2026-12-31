# Upgrading from v0.16.x

- `devkitw` changed (revision 7). Copy it with the bump
  (`cp .devkit/devkitw devkitw`) and commit it; `make lint` fails until then. It
  refuses a `url` or `mirror` in `devkit.toml` with a character outside
  printable ASCII: percent-encode it, or use an address without one.
- The git hooks changed. Run `make hooks` once per clone after the bump;
  `make check` warns that they are stale until then.
- The upgrade steps moved out of `.devkit/README.md` into one file per release
  line, `.devkit/docs/upgrade/from-vX.Y.x.md`, which the README links under
  "Upgrading". Correct a reference to one of the old sections in the project's
  own docs.
- `make lint-secrets` no longer follows `git replace`. A project that hid a
  committed token behind a replace ref now fails, as a push still sends the
  original commit. Rotate the token, then record the finding's `Fingerprint` in
  `.gitleaksignore`.
- `make branch`, `rebase`, `tag` and `untag` now ignore an inherited `GIT_DIR`,
  `GIT_WORK_TREE` and `GIT_INDEX_FILE`. A checkout git finds only through them
  needs the `.git` file that [the notes for v0.15.x](from-v0.15.x.md) describe.
- The targets' Maven calls no longer read a mavenrc file (`/etc/mavenrc`,
  `/usr/local/etc/mavenrc`, `~/.mavenrc`), and a target that then fails does not
  name the file. Before the bump, on each machine and in CI, set what one sets
  (`JAVA_HOME`, `-Xmx` in `MAVEN_OPTS`) in the environment, and a proxy in
  `<proxies>` in `~/.m2/settings.xml`. Then remove the file, or set
  `MAVEN_SKIP_RC=1`. `make gate` records nothing while a plain `mvn` would read
  a mavenrc, or while `MAVEN_ARGS` is set or `MAVEN_OPTS` holds a `-D`.
- `MAVEN_ARGS` and `.mvn/maven.config` may no longer set `java.home` or
  `maven.ext.class.path`: every target that runs Maven fails and names the
  property. Remove a `-Djava.home` and set `JAVA_HOME`; declare an extension in
  `.mvn/extensions.xml`, by the coordinates it has in a repository.
- In a uv project, `make clean` now removes a `dist` or `*.egg-info` directory
  only when git ignores the directory, not just the files in it, and tracks
  nothing in it. It names each one it leaves. Add those that hold only build
  output to `.gitignore`: `*.egg-info/`, and each `dist` by its path (`/dist/`,
  or `/<member>/dist/` for a workspace member that builds in place), since a
  bare `dist/` would also have `make clean` delete a `dist` of your own
  elsewhere. Outside a git work tree it leaves all of them.
- In a Maven project, `make kill` no longer runs `docker compose down` when the
  compose project also has containers started from another directory, as another
  checkout with the same directory name has. It names the directory, and fails
  when the compose project has this checkout's containers too. A project whose
  `COMPOSE_FILE` starts with a file in another directory is skipped too: run
  `docker compose down --remove-orphans` by hand instead.
