# Upgrading from v0.10.x

`check_frontend_deps` now verifies the SHA-256 of the two Vaadin jars it
reads, against `.devkit/java/checksums/checksums.sha256`, before parsing
them. On a mismatch, delete the jar from the local repository and rerun
`make install`; a repeat points at a tampered mirror or proxy. It also fails
on a frontend module whose `vaadin.version` is not the one devkit's Vaadin
parent pins, however it is set, because the file does not list that version's
jars. Inherit that parent and define no `vaadin.version`, or, off it, set
`vaadin.version` where the project sets it to the one the parent pins;
regenerate the frontend files, and drop any `-Dvaadin.version` from
`MAVEN_ARGS` and `.mvn/maven.config`.

`make tag` now refuses a git older than 2.36, devkit's stated requirement,
which it did not check before, and refuses a tag created without a signature
instead of pushing it. A consumer whose release machine runs an older git
upgrades it.

When `.git-blame-ignore-revs` at the project root is a regular file (not a
symlink), `make hooks` now sets `blame.ignoreRevsFile` to
`.git-blame-ignore-revs` in the clone's git config (leaving any existing
clone-local setting alone), and `make check` prints a `NOTE` when it is
unconfigured. Projects that keep `.git-blame-ignore-revs` run `make hooks`
once per clone after the bump. Once configured, `git blame` fails on checkouts
without `.git-blame-ignore-revs`; pass `git blame --no-ignore-revs-file`
there.

The parent now runs Checkstyle 14.5.0 rather than 14.4.0 and
flatten-maven-plugin 1.10.1 rather than 1.10.0. A check Checkstyle
14.5.0 changes can fail the build on code that passed before: a new
finding is fixed with the bump, or suppressed where the contract allows
it. The Vaadin parent now pins Vaadin 25.3.7 rather than 25.3.6, and its
default Node stays v24.22.3; projects inheriting the Vaadin parent
regenerate their committed frontend files so `check_frontend_deps`
stays in step.
