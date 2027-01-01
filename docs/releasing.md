# Releasing

A release is an annotated tag on `main`, signed with devkit's SSH release
key, whose allowed-signers line `devkitw` carries. `devkitw` refuses a tag
that key did not sign, one named other than the pinned version, and one whose
commit is not on `main`. The last check relies on every commit on `main` having
been reviewed, on devkit's remote and on the mirror a consumer may pin: `main`
protected, and pull requests squash-merged, but for one that carries a commit
`.git-blame-ignore-revs` lists and a [patch release from an older
tag](#a-patch-release-from-an-older-tag).

## The release commit

The release commit sets the version in `java/parent/pom.xml`, the
`<parent><version>` of `java/quarkus/pom.xml` and of `java/vaadin/pom.xml`, the
`<parent>` versions of the fixtures in `tests/fixtures/` (the `ui` module of
`java-quarkus` included), and in `docs/contract.md` the header, the TOML
example's `version`, the version of the three `<parent>` snippets and the
tag-to-version example below it; the tag is `v` + that version, and
`tests/run.sh` tags the tree under test under the same name. A release whose
`devkitw` changed since the previous release has raised its `# devkitw revision`
line.

## Before tagging

On the merged `main`:

1. Check that the release's upgrade steps are in the file that names the release
   before it (`docs/upgrade/from-v0.13.x.md` for v0.14.0): a consumer bumping to
   the release looks nowhere else, and a tagged file cannot be corrected. A pull
   request merged while the release was being prepared can have filed its steps
   under the new release's own name. `make release` refuses to tag a `vX.Y.0`
   that has such a file, but cannot tell that steps are missing.
2. Review the pins of every parent POM and of `check_frontend_deps.py` against
   the repositories `DEVKIT_MAVEN_MIRROR` lists, devkit's default list when it
   is unset, empty or blank, with `make check-versions` (advisory, needs the
   network; `make check` runs it too).
3. Where the git hooks are not installed, run `make gate`, since the tag's push
   then runs no gate.

`make release` runs `make audit`, which must pass: a release ships its closures
to every consumer that bumps to it. A failing advisory is fixed or justified in
the closure's `audit-ignore`, in a pull request of its own, first; for a patch
release, in its release commit (below).

## Tagging

Run `make release`, not `make tag`. It needs git 2.36 or later (older git reads
`core.fsmonitor=false` as the path of a hook named `false`), ssh-keygen (OpenSSH
8.1 or later), python3 3.11 or later, npm and its registry
(`registry.npmjs.org`) for the audit, and the release key's private key file
(`SHA256:YJ2Fd7DJs457P73/i3q0Q5uHKM9z6X2wcz/pbj14+/8`) at `~/.ssh/id_devkit`, or
at the path `DEVKIT_RELEASE_KEY` names; no ssh-agent is involved. Tag from a
clone only you can write: `make release` runs that clone's `Makefile`, scripts,
git configuration and hooks as you, its `gpg.ssh.program` included, which is
handed the key file's path.

It takes no version: it tags the one `HEAD`'s `java/parent/pom.xml` declares, so
it runs only once the release commit is on `main`. `scripts/release.sh`, in this
order:

1. switches to `main`, fast-forwards it to the remote's, and refuses when the
   two still differ. It also refuses when the script that is running, or the
   helper it sources, is not the one `main` holds: an older clone would
   otherwise release with an outdated script. The same command run again then
   uses `main`'s, unless the file was edited;
2. with `DEVKIT_RELEASE_COMMIT` set, checks out the commit it names, detached,
   which is `HEAD` from then on. It refuses an empty value and a commit that is
   not on `main`;
3. refuses a merge commit: right after a patch release `main`'s tip is one, and
   holds all of `main` rather than what the release ships. With
   `DEVKIT_RELEASE_COMMIT` set, it also refuses a commit that does not itself
   change the version in `java/parent/pom.xml`, as a release commit does;
4. refuses a working tree that is not clean (untracked files included) or where
   `git status` fails or prints anything on stderr;
5. refuses a key file whose public key is not the one on the allowed-signers
   line of `HEAD`'s `devkitw`, a `devkitw` without that line, a parent POM
   without a version, a tag this clone already holds, and the misfiled upgrade
   steps above;
6. runs `make audit`, and refuses when it fails;
7. shows the tag and its commit and asks whether to sign and push it: anything
   but `y`, or no answer, stops it, as does a `HEAD` that moved since step 3 or
   a working tree that is no longer clean, checked as in step 4. It cannot tell
   whether the steps under "Before tagging" were done;
8. tags, and refuses a tag whose object has no SSH signature block (a signer
   that exited 0 without signing, or a git that keeps the tag when its signer
   fails, as Alpine 3.18's git 2.40.4 does);
9. runs `HEAD`'s `devkitw` as a project pinning the new tag would, with an empty
   cache, from a temporary directory whose `devkit.toml` pins this clone
   (`file://`), the tag and its commit: this verifies the signature;
10. pushes that tag alone (`--no-follow-tags`).

When step 8, 9 or 10 fails, it deletes the local tag; after a failed push, check
origin before retrying. When it cannot delete the tag, it says to delete it
before any other push. Interrupted with Ctrl-C, it may leave the local tag,
which the next run names: delete it before any other push, since
`push.followTags` would send it along. A tag only the remote holds is not seen
before the push, which the remote then rejects.

Where the git hooks are installed, the push runs the `pre-push` gate unless
`make gate` passed on this commit. Either way the gate includes the java part,
since `devkit.toml` does not pin the release yet
([Gating devkit itself](gating-devkit.md)).

The `git status` of step 4 runs without an fsmonitor hook, untracked cache,
optional index lock and replace refs, as `make gate`'s clean check does. It
leaves out that check's other screens: assume-unchanged and skip-worktree
entries, the clean-filter and `ident` screen, the throwaway-index read, and the
unset of all of git's local environment variables. `make release` and
`make pin-release` drop only `GIT_DIR`, `GIT_WORK_TREE` and `GIT_INDEX_FILE`,
which would lead git to another repository. The tag binds the commit checked
against `FETCH_HEAD`, which a hidden edit is not in, and the status and the tag
run in the same environment; the tests pin that a tree with a hidden edit is
still tagged. `make audit` and the push's gate read the working tree, a hidden
edit included.
Of a submodule whose working tree git cannot read, or whose object store lacks a
blob, `git status` says nothing, both accepted limits; only `git fsck` in the
submodule finds the latter.

## Pinning the release in devkit

Then, in a pull request of its own, point `devkit.toml` at the new release,
so that CI's `GATES=release` run gates the next changes with it: `version`
the tag, `commit` the peeled commit the tag names (as for a
[consumer's bump](../README.md#upgrading)). The forge's weekly Renovate run
opens that pull request (`renovate.json`); `make pin-release` makes the same
change by hand when it should not wait, and runs `make lint-repo GATES=release`
with it.

It takes the highest release-shaped `vX.Y.Z` tag on the remote (an `-rc`/`rc`
name sorts before its final, so the final is taken when both exist; a name such
as `vfoo` is never taken), comparing ref names whole (a ref such as
`refs/tags/x/refs/tags/v9.0.0` is not a tag `v9.0.0`). It stops when
`git ls-remote` fails, and says so when no such tag exists, when the highest
one has no peeled commit (a lightweight tag), or when `devkit.toml` spells
`version` or `commit` in a way the edit does not match.

## Tags and the release key

The release key signs devkit's release tags and nothing else: a signature
binds the commit, type, tag name and namespace, not the repository.

Tags are never moved to another commit, and never reused. Were one moved,
the wrapper would refuse the fetched commit rather than build with it.
Every release tag is signed with the release key; v0.1.0 through v0.7.0 were
re-signed with it at their same commits.

On devkit's forge, and on any mirror a consumer pins, only the maintainer may
create, move or delete `v*` tags. A signature does not stop anyone deleting a
pinned tag, and then every project without a cached copy fails closed.

A new release key ships in `devkitw` as a second allowed-signers line (the
single-quoted `signers` value may span lines; the rotation release loosens the
one-line guards of `swap_signers`, in `tests/swap_signers.sh`, and has
`scripts/release.sh` take the key that signs, and `tests/release_test.sh` with
it), in a release the old key signs. Every existing `v*` tag is re-signed
with the new key at its same commit, so a newer wrapper still fetches older
releases, and later releases are signed with the new key. A consumer bumps
through the release that carries both lines: a wrapper that knows only the old
key, bumped straight past it, refuses the tag as "not signed by devkit's release
key". The old line goes once every tag is re-signed and that release has
shipped.

## A patch release from an older tag

When consumers need a fix without what else `main` holds by then, the release is
built on the last tag rather than on `main`'s tip. Where the sections above say
the merged `main`, this route means the release commit:

1. Land the fix on `main`, as any change.
2. Branch from the tag (`git switch --no-track -c release-X.Y.Z vX.Y.W`),
   cherry-pick the fix, re-record the checksums if it needs that
   ([Gating devkit itself](gating-devkit.md)), and check that its upgrade steps
   are in the file that names the tag's release line (in a tag without
   `docs/upgrade/`, the README section of that name). The release commit comes
   last.
3. On the release commit, run `make gate`, which includes the java part there,
   `make audit` and `make check-versions`, and review all of
   `git diff vX.Y.W HEAD`. Do it here: with `main` merged in, CI no longer tests
   the tree that ships, and the pull request no longer shows this diff. Amend
   the release commit with what this finds, since a commit on top would not be
   tagged, and repeat the step. Then note the commit's full hash.
4. Merge `main` into the branch, never rebase it: a rebase replaces the release
   commit. The result is `main` with the release's version. In that merge
   commit, say in that upgrade file which steps this release already brought.
5. Merge the pull request with a **merge commit**. A squash leaves the release
   commit off `main`, where its tag is refused, and puts one there that looks
   like it but holds all of `main`: never tag that one. Tag before anything else
   lands: without the variable below, `make release` tags `main`'s tip, and
   refuses that only while it is this merge commit.
6. On `main`, run `make release DEVKIT_RELEASE_COMMIT=<hash>` with the release
   commit's hash, not the branch's tip. The tag's push gates that commit's tree,
   unless the last `make gate` in that checkout passed on it. The clone stays on
   the commit, also when the run failed: run `git switch main` before a retry or
   anything else. When its `make audit` fails on an advisory published since
   step 3, a fix on `main` does not help: make a new release commit with the
   fix, from step 2 on.
