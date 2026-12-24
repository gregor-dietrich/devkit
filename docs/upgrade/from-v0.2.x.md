# Upgrading from v0.2.x

v0.3.0 adds the repository gates `lint-pins`, `lint-decisions`,
`lint-secrets` and `lint-md` to `make lint`, and `format-md` to `make format`
(see [Repository gates](../contract.md#repository-gates)). Besides the
version bump, make `make lint` pass them:

1. Add a digest to every container image the project names, as
   `<repository>:<tag>@sha256:<64 hex>`. To find one, run
   `docker buildx imagetools inspect <image>:<tag>`, or `docker pull
   <image>:<tag>` and then
   `docker inspect --format '{{index .RepoDigests 0}}' <image>:<tag>`.
2. Pin every workflow action to its full commit SHA with the release as a
   comment: `uses: owner/repo[/path]@<40 lowercase hex> # vX.Y.Z`. An
   action with no `vX.Y.Z` release is vendored as a `./` action or
   pinned through a tagged fork.
3. Declare the namespaces of the images the project publishes itself in
   `devkit.toml`, as `[pins] first-party = ["<namespace>", ...]`; their
   tags may stay unpinned.
4. A project that keeps `docs/decisions.md` now has to follow its entry
   format: `## ADR-<digits>` headings, one `**Status:** Accepted` or
   `Proposed` per active entry, retired entries under `## Superseded`, and
   a `**Guard:**` for every `**Premise:**`. Once an active `cascade` guard
   names a `trigger: tag:<tag>`, CI checks out the full history with its
   tags (`fetch-depth: 0`), since a shallow clone fails.
5. Check out with full history in every CI job that runs `make lint`
   (`actions/checkout` with `fetch-depth: 0`): `lint-secrets` fails on a
   shallow clone.
6. Run `make lint-secrets` and triage what it finds in the history: remove
   and rotate a real secret, then record its fingerprint, like a false
   positive's, in `.gitleaksignore`.
7. Make `make lint-md` pass: `make format-md` fixes what markdownlint can;
   wrap long lines by hand, exclude files in `.markdownlintignore`, add
   a `.markdownlint.jsonc` that extends devkit's profile, or give a subtree
   its own profile in `devkit.toml` (`[markdown.profiles]`).
8. Provide Node.js 22.22.2 or later with npm in CI, e.g.
   `actions/setup-node` with `node-version: "22"` and `check-latest: true`
   (without it, an older cached 22.x can win), pinned like every other
   action.

It also adds the [git hooks](../contract.md#git-hooks): run `make hooks`
once per clone; `make check` notes it until then.
