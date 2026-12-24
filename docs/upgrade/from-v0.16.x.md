# Upgrading from v0.16.x

- The git hooks changed, in comments only. Run `make hooks` once per clone after
  the bump; `make check` warns that they are stale until then.
- The upgrade steps moved out of `.devkit/README.md` into one file per release
  line, `.devkit/docs/upgrade/from-vX.Y.x.md`, which the README links under
  "Upgrading". Correct a reference to one of the old sections in the project's
  own docs.
