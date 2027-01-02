#!/usr/bin/env bash
# Tests for scripts/pins.sh and its check_pins.py: per case, a fresh temp git repository whose
# committed files (and, for some cases, untracked or ignored ones) the check
# reads as a project; then the table of tests/check_pins_corpus.py over its
# pure part. No network. Prints PASS/FAIL per case.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# shellcheck disable=SC2046 # one argument per variable name
unset $(git rev-parse --local-env-vars) GIT_TEMPLATE_DIR
export GIT_CONFIG_GLOBAL=$work/gitconfig GIT_CONFIG_NOSYSTEM=1 # no signing, no hooks from the user
git config --file "$work/gitconfig" maintenance.auto false # no automatic gc or maintenance (zombies under a PID 1 that does not reap)
git config --file "$work/gitconfig" gc.auto 0
export GIT_ATTR_NOSYSTEM=1 XDG_CONFIG_HOME=$work/xdg-config
export GIT_AUTHOR_NAME=devkit GIT_AUTHOR_EMAIL=devkit@example.invalid
export GIT_COMMITTER_NAME=devkit GIT_COMMITTER_EMAIL=devkit@example.invalid
repo=$work/repo
fails=0

sha=3d3c42e5aac5ba805825da76410c181273ba90b1
digest=@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef

# put FILE CONTENT...: write FILE (a line per CONTENT) into the repo, uncommitted
put() {
  mkdir -p "$(dirname "$repo/$1")"
  printf '%s\n' "${@:2}" >"$repo/$1"
}

# project FILE CONTENT...: a fresh repo with FILE committed (no FILE when none)
project() {
  rm -rf "$repo"
  git init -q -b main "$repo"
  [[ $# == 0 ]] || put "$@"
  git -C "$repo" add -A
  git -C "$repo" commit -q --allow-empty -m case
}

# step LINE...: a fresh repo whose one workflow's steps are LINE... (from line 4)
step() {
  local lines=() line
  for line in "$@"; do lines+=("      $line"); done
  project .gitea/workflows/ci.yml "jobs:" "  a:" "    steps:" "${lines[@]}"
}

# image VALUE: a fresh repo whose compose.yaml names image VALUE on line 3
image() { project compose.yaml "services:" "  db:" "    image: $1"; }

# dockerfile LINE...: a fresh repo whose Dockerfile holds LINE...
dockerfile() { project Dockerfile "$@"; }

# expect LABEL WANT-STATUS WANT-TEXT...: run the check on the repo; the
# output must contain every WANT-TEXT and no Python traceback
expect() {
  local label=$1 want=$2 out rc=0 text ok=true
  shift 2
  out=$(PROJECT_ROOT=$repo DEVKIT=$root "$root/scripts/pins.sh" 2>&1) || rc=$?
  for text in "$@"; do [[ $out == *"$text"* ]] || ok=false; done
  if [[ $rc == "$want" && $ok == true && $out != *Traceback* ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label: exit $rc, want $want and each of [$*] in:"
    printf '%s\n' "$out"
    fails=$((fails + 1))
  fi
}
no_digest="it carries no digest"
not_sha="is not pinned to a full commit SHA"
not_exact="where an exact '# vX.Y.Z' is required"
unread="in a shape this check cannot read"
unparsed="does not parse as"

# Actions.
step "- uses: actions/checkout@$sha # v7.0.1"
expect "an action pinned to a SHA with '# v7.0.1' passes" 0 "1 workflow,"
step "- uses: actions/checkout@v4"
expect "an action on a tag fails" 1 "ci.yml:4: action reference 'actions/checkout@v4' $not_sha"
step "- uses: actions/checkout@${sha:0:7} # v7.0.1"
expect "an action on a short SHA fails" 1 "$not_sha"
step "- uses: actions/checkout@${sha^^} # v7.0.1"
expect "an action on an uppercase SHA fails" 1 "$not_sha"
step "- uses: actions/checkout@$sha"
expect "a SHA without a version comment fails" 1 "carries no comment $not_exact"
step "- uses: actions/checkout@$sha # v7"
expect "a SHA with a floating '# v7' fails" 1 "carries '# v7' $not_exact"
step "- uses: ./x"
put x/action.yml "runs:" "  using: composite" "  steps: []"
expect "a local ./ action whose action.yml is listed passes" 0 "1 workflow, 1 action,"
step "- uses: ./x"
expect "a local ./ action without an action file fails" 1 "local action './x' names no x/action.yml or x/action.yaml"
step "- uses: https://example.com/actions/checkout@$sha # v7.0.1"
expect "an absolute-URL action fails" 1 "is an absolute URL"
step "- uses: docker://alpine:3.20"
expect "a docker:// action without a digest fails" 1 "image reference 'alpine:3.20' is not pinned" "$no_digest"
step "- uses: docker://alpine:3.20$digest"
expect "a docker:// action with a digest passes" 0 "1 workflow,"
step "- uses: owner/repo/sub@$sha # v1.0.0"
expect "an action in a repository subdirectory passes" 0 "1 workflow,"

# YAML shapes the line reader cannot read, and lines it must not read.
step "- {uses: actions/checkout@$sha}"
expect "a flow mapping fails" 1 "ci.yml:4: live line" "$unread"
step "- \"uses\": actions/checkout@$sha # v7.0.1"
expect "a quoted key fails" 1 "$unread"
project compose.yaml "services:" "  db:" "    image:" "      postgres:18$digest"
expect "a value on the next line fails" 1 "compose.yaml:3: live line 'image:'" "$unread"
step "- uses: actions/checkout" "    @$sha # v7.0.1"
expect "a value continued on a deeper line fails" 1 "ci.yml:5: live line '@$sha # v7.0.1'" "$unread"
project .gitea/workflows/ci.yml "jobs:" "  a:" "    container:" "      node:22"
expect "a container: whose value is on the next line fails" 1 "ci.yml:4: live line 'node:22'" "$unread"
project .gitea/workflows/ci.yml "jobs:" "  a:" "    container:  # the image" "      node:22"
expect "a container: whose value follows a comment fails" 1 "ci.yml:4: live line 'node:22'" "$unread"
project .gitea/workflows/ci.yml "jobs:" "  a:" "    container:" "      *image"
expect "a container: whose value is an alias on the next line fails" 1 "ci.yml:4: live line '*image'" "$unread"
project compose.yaml "x-base:" "  ? db" "  : image: postgres:18"
expect "an explicit '?' key and a ':' value indicator fail" 1 "compose.yaml:2: live line '? db'" \
  "compose.yaml:3: live line ': image: postgres:18'"
project compose.yaml "x-base:" "  *key : postgres:18"
expect "an alias used as a key fails" 1 "compose.yaml:2: live line '*key : postgres:18'" "$unread"
project compose.yaml "x-base:" "  !t name: postgres:18"
expect "a tagged key fails" 1 "compose.yaml:2: live line '!t name: postgres:18'" "$unread"
step "- - uses: actions/checkout@v4"
expect "a nested sequence item fails" 1 "ci.yml:4: live line '- - uses: actions/checkout@v4'" "$unread"
# shellcheck disable=SC2016 # a literal shell line inside the workflow
step "- run: |" '    : "${TOKEN:?set TOKEN}"' "    ? x"
expect "shell lines shaped like keys inside run: | pass" 0 "1 workflow,"
project .github/workflows/ci.yml "jobs:" "  a:" "    services:" "      db: postgres:18"
expect "a workflow service's scalar image is read" 1 "ci.yml:4: image reference 'postgres:18'" "$no_digest"
project .github/workflows/ci.yml "jobs:" "  a:" "    services:" "      db: *postgres"
expect "a workflow service that is an alias fails" 1 "ci.yml:4: live line 'db: *postgres'" "$unread"
project compose.yaml "services:" "  a:" "    build:" "      args:" "        - BUILDKIT_SYNTAX=docker/dockerfile:1"
expect "a compose BUILDKIT_SYNTAX build argument fails" 1 "compose.yaml:5: live line" "$unread"
project compose.yaml "services:" "  a:" "    build:" "      additional_contexts:" "        base: docker-image://alpine:3"
expect "compose additional_contexts fails" 1 "compose.yaml:4: live line 'additional_contexts:'" "$unread"
project compose.yaml "services:" "  a:" "    build:" "      dockerfile: build/recipe.txt"
expect "a compose dockerfile: outside the Dockerfile family fails" 1 \
  "compose.yaml:4: dockerfile 'build/recipe.txt' is not a path inside the repository named as a Dockerfile"
project compose.yaml "services:" "  a:" "    build:" "      dockerfile: docker/app.Dockerfile"
expect "a compose dockerfile: in the Dockerfile family passes" 0 "1 compose file,"
project .gitea/workflows/ci.yml "jobs:" "  a:" "    env:" '      X: "q' " k: |" '"' "    container:" "      node:22"
expect "a quoted value left open fails and cannot fake a block scalar" 1 "ci.yml:4: live line 'X: \"q'" \
  "ci.yml:8: live line 'node:22'"
project .gitea/workflows/ci.yml "jobs:" "  a:" "    env: {X: [" " k: |" "]}" "    container:" "      node:22"
expect "a flow mapping left open fails and cannot fake a block scalar" 1 "ci.yml:3: live line 'env: {X: ['" \
  "ci.yml:7: live line 'node:22'"
project compose.yaml "services:" "  web:" "    environment:" '      X: "a' 'x: "' "  db: postgres:18"
expect "a quoted value's continuation cannot close services:" 1 "compose.yaml:4: live line" \
  "compose.yaml:6: image reference 'postgres:18'"
project compose.yaml "services:" "  db:" "    healthcheck:" "      test:" "        [" '          "CMD-SHELL",' \
  '          "pg_isready || exit 1",' "        ]" "    image: postgres:18$digest"
expect "a flow sequence of scalars over several lines passes" 0 "1 compose file,"
project compose.yaml "x-a:" "  [" "    image: postgres:18," "  ]"
expect "a flow sequence over several lines holding a key fails" 1 "compose.yaml:2: live line '['" "$unread"
for spelling in '"services":' "'services':" "services :" "&s services:"; do
  project compose.yaml "$spelling" "  db: postgres:18"
  expect "services spelled $spelling fails" 1 "compose.yaml:1: live line" "$unread"
done
project compose.yaml "x: {a: 1, services: {db: postgres:18}}"
expect "a services key inside a flow mapping fails" 1 "compose.yaml:1: live line" "$unread"
project compose.yaml "services:" "  a:" "    build:" "      args:" '        "BUILDKIT_\x53YNTAX": docker/dockerfile:1'
expect "a backslash escape in a double-quoted key fails" 1 "compose.yaml:5: live line" "$unread"
# shellcheck disable=SC2016 # a literal compose interpolation
project compose.yaml "services:" "  a:" "    build:" "      args:" '        - ${NAME}=docker/dockerfile:1'
expect "a list-form build argument named by a variable fails" 1 "compose.yaml:5: live line" "$unread"
project compose.yaml "services:" "  a:" "    build:" "      dockerfile: Dockerfile.yml"
expect "a compose dockerfile: with a YAML suffix fails" 1 "dockerfile 'Dockerfile.yml' is not a path inside the repository"
project compose.yaml "services:" "  a:" "    build:" "      dockerfile: ../Dockerfile"
expect "a compose dockerfile: leading out of the repository fails" 1 "dockerfile '../Dockerfile' is not a path inside"
project compose.yaml "include:" "  - base/compose.yaml" "services: {}"
put base/compose.yaml "services: {}"
expect "an include: of a listed compose file passes" 0 "2 compose files"
project compose.yaml "include:" "  - missing.yaml" "services: {}"
expect "an include: of a file git does not list fails" 1 "include file 'missing.yaml' is not a compose file that git lists"
project compose.yaml "services:" "  a:" "    extends:" "      file: common.yaml" "      service: base"
expect "an extends: file git does not list fails" 1 "extends file 'common.yaml' is not a compose file that git lists"
project compose.yaml "services:" "  a:" "    extends: {file: common.yaml, service: base}"
expect "a flow extends: fails" 1 "compose.yaml:3: live line" "$unread"
step "- run: |2" "        echo deeper first" "    ? content at the indicated indent"
expect "an explicit indentation indicator sets the content indent" 0 "1 workflow,"
project compose.yaml "services:" "  app:" "    build:" "      dockerfile_inline: |" "        FROM alpine:3"
expect "an inline Dockerfile fails" 1 "compose.yaml:4: live line 'dockerfile_inline: |'" "$unread"
project compose.yaml "services:" $'  db:\xe2\x80\xa8    image: postgres:18' # U+2028 in UTF-8
expect "a line holding U+2028 fails" 1 "compose.yaml:2: live line" "$unread"
project compose.yaml "services:" $'  db:\xc2\x85    image: postgres:18' # U+0085 in UTF-8
expect "a line holding U+0085 fails" 1 "compose.yaml:2: live line" "$unread"
project compose.yaml "services:" $'  db:\xe2\x80\xa9    image: postgres:18' # U+2029 in UTF-8
expect "a line holding U+2029 fails" 1 "compose.yaml:2: live line" "$unread"
step '- run: echo "image: x"' "# - uses: actions/checkout@v4"
expect "a key inside a string and a commented key are not read" 0 "1 workflow,"

# Images.
image "postgres:18.6$digest"
expect "an image with a tag and a digest passes" 0 "1 compose file,"
image "postgres:18.6"
expect "an image with a tag only fails" 1 "compose.yaml:3: image reference 'postgres:18.6'" "$no_digest"
image "postgres$digest"
expect "an image with a digest only fails" 1 "it carries no tag"
image "acme/app:\${REVISION:-1}"
expect "a first-party image with a variable tag fails without [pins]" 1 "$unparsed"
put devkit.toml '[pins]' 'first-party = ["acme"]'
expect "a first-party image with a variable tag passes when acme is declared" 0 "1 compose file,"
image "\${NS:-acme}/app:1"
put devkit.toml '[pins]' 'first-party = ["acme"]'
expect "a variable in the repository part fails even with first-party" 1 "$unparsed"
image "docker.io/library/postgres:18.6"
expect "docker.io/library/postgres is read as postgres" 1 "'postgres:<tag>@sha256:<64 hex>'"
image "acme/app:1"
put devkit.toml '[pins]' 'first-party = ["docker.io/acme"]'
expect "first-party docker.io/acme covers acme/app" 0 "1 compose file,"
image "docker.io/acme/app:1"
put devkit.toml '[pins]' 'first-party = ["acme"]'
expect "first-party acme covers docker.io/acme/app" 0 "1 compose file,"
image "docker.io/ghcr.io/acme/app:1"
put devkit.toml '[pins]' 'first-party = ["ghcr.io/acme"]'
expect "docker.io/ghcr.io/acme/app is not under ghcr.io/acme" 1 "$no_digest"
project .gitea/workflows/ci.yml "jobs:" "  a:" "    container: node:22"
expect "a scalar container: without a digest fails" 1 "ci.yml:3: image reference 'node:22'" "$no_digest"
project .gitea/workflows/ci.yml "jobs:" "  a:" "    container:" "      image: node:22"
expect "the image: of a mapping-form container: is read" 1 "ci.yml:4: image reference 'node:22'"
project .github/workflows/ci.yml "jobs:" "  a:" "    services:" "      db:" "        image: postgres:18"
expect "a workflow's services: images are read" 1 "ci.yml:5: image reference 'postgres:18'"

# Dockerfiles.
dockerfile "FROM alpine:3.20$digest"
expect "a pinned FROM passes" 0 "1 Dockerfile checked"
# shellcheck disable=SC2016 # a literal Dockerfile variable
dockerfile 'FROM --platform=$BUILDPLATFORM alpine:3.20'"$digest"
expect "a FROM with --platform=\$X passes" 0 "1 Dockerfile checked"
dockerfile "FROM alpine:3.20$digest AS build" "FROM build" "COPY --from=build /a /a" "COPY --from=0 /b /b"
expect "stage references pass" 0 "1 Dockerfile checked"
dockerfile "FROM scratch" "COPY --from=alpine:3 /a /a"
expect "COPY --from= an image without a digest fails" 1 "Dockerfile:2: image reference 'alpine:3'" "$no_digest"
dockerfile "FROM scratch"
expect "FROM scratch passes" 0 "1 Dockerfile checked"
# shellcheck disable=SC2016 # a literal Dockerfile variable
dockerfile 'FROM ${BASE}'
expect "FROM \${BASE} fails" 1 "Dockerfile:1: image reference '\${BASE}' $unparsed"
dockerfile "# syntax=docker/dockerfile:1" "FROM scratch"
expect "an unpinned # syntax= fails" 1 "Dockerfile:1: image reference 'docker/dockerfile:1'" "$no_digest"
dockerfile "# escape=\`" "FROM scratch"
expect "an # escape= directive fails" 1 "Dockerfile:1: live line" "$unread"
dockerfile "FROM scratch" "RUN <<EOF" "echo hi" "EOF"
expect "a heredoc fails" 1 "Dockerfile:2: live line 'RUN <<EOF'" "$unread"
dockerfile "FROM \\" "  alpine:3.20$digest"
expect "a continued FROM fails" 1 "Dockerfile:1: live line" "$unread"
dockerfile "FROM alpine:3.20$digest" "FR\\" "OM busybox:1.36"
expect "a FROM keyword split by a continuation fails" 1 "Dockerfile:2: live line 'FROM busybox:1.36'" "$unread"
dockerfile "FROM --platform linux/amd64 alpine:3.20$digest"
expect "a FROM with a bare --flag fails" 1 "Dockerfile:1: live line" "$unread"
dockerfile "FROM alpine:3.20$digest AS build extra"
expect "a FROM with extra words fails" 1 "Dockerfile:1: live line" "$unread"
dockerfile "FROM scratch" 'COPY --from=alp\ine:3 /a /a'
expect "a COPY --from= value holding a backslash fails" 1 "Dockerfile:2: live line 'COPY --from=alp\\\\ine:3 /a /a'" "$unread"
project
printf '%s\n%s' "FROM scratch" "\\" >"$repo/Dockerfile" # no newline after the backslash
expect "a lone backslash at the end of a Dockerfile fails" 1 "Dockerfile:2: live line ''" "$unread"
project Dockerfile.dockerignore "FROM alpine:3"
expect "Dockerfile.dockerignore is not read" 0 "0 Dockerfiles checked"
dockerfile "#!/usr/bin/env -S docker build -f" "# syntax=docker/dockerfile:1" "FROM scratch"
expect "a #! line keeps the directive block open" 1 "Dockerfile:2: image reference 'docker/dockerfile:1'"
dockerfile "// syntax=docker/dockerfile:1" "FROM scratch"
expect "a // frontend line fails" 1 "Dockerfile:1: live line '// syntax=docker/dockerfile:1'" "$unread"
dockerfile '{"syntax": "docker/dockerfile:1"}'
expect "a JSON frontend fails" 1 "Dockerfile:1: live line" "$unread"
dockerfile "FROM scratch" "FETCH alpine:3"
expect "a word that is no Dockerfile instruction fails" 1 "Dockerfile:2: live line 'FETCH alpine:3'" "$unread"
dockerfile "FROM scratch" "COPY --fr\\" "om=alpine:3 /a /a"
expect "COPY --from= split by a continuation is read" 1 "Dockerfile:2: image reference 'alpine:3'" "$no_digest"
dockerfile "FROM scratch" "RUN --mount=type=bind,fr\\" "# a comment" "om=alpine:3,target=/x true"
expect "a --mount from= split by a continuation fails" 1 \
  "Dockerfile:2: live line 'RUN --mount=type=bind,from=alpine:3,target=/x true'" "$unread"
put devkit.toml "[pins]" 'first-party = ["acme"]'
dockerfile "# syntax=acme/frontend:1" "FROM acme/base:2 AS build" "COPY --from=acme/tools:3 /t /t"
put devkit.toml "[pins]" 'first-party = ["acme"]'
expect "first-party images pass in # syntax=, FROM and COPY --from=" 0 "1 Dockerfile checked"
project app.Dockerfile "FROM alpine:3"
put Containerfile "FROM alpine:3"
put build/dockerfile-dev "FROM alpine:3"
put build/Dockerfile_prod "FROM alpine:3"
put build/.containerignore "FROM alpine:3"
expect "every Dockerfile spelling is read, the ignore file is not" 1 "4 Dockerfiles checked" \
  "app.Dockerfile:1:" "Containerfile:1:" "build/dockerfile-dev:1:" "build/Dockerfile_prod:1:"
project .github/workflows/Dockerfile.ci.yml "jobs:" "  a:" "    container: node:22"
expect "a workflow named Dockerfile.*.yml is read as a workflow" 1 "1 workflow," \
  ".github/workflows/Dockerfile.ci.yml:3: image reference 'node:22'"

# Discovery.
project deploy/compose.prod.yaml "services:" "  db:" "    image: postgres:18"
expect "a nested compose.prod.yaml is read" 1 "deploy/compose.prod.yaml:3:"
names=(deploy/deploy.compose.yml app-compose.yaml my.docker-compose.yml prod.compose.override.yml
  prod_compose.yml compose_dev.yml docker-compose_prod.yml)
project
for name in "${names[@]}"; do put "$name" "image: alpine:3"; done
expect "compose as a part of the name or as its prefix makes a compose file" 1 "7 compose files" \
  "${names[@]/%/:1: image reference}"
project decompose.yml "image: alpine:3"
for name in recomposed.yml my_composed.yml deploy.Compose.yml; do put "$name" "image: alpine:3"; done
expect "a name that only holds the letters of compose, or has it in upper case, is not read" 0 "0 compose files"
project compose.yaml "include:" "  - deploy.compose.yml" "services: {}"
put deploy.compose.yml "services: {}"
expect "an include: of a file with compose inside its name passes" 0 "2 compose files"
project .github/workflows/x.yml "    - uses: actions/checkout@v4"
expect "a .github workflow is read" 1 ".github/workflows/x.yml:1:"
project .gitea/workflows/sub/x.yaml "    - uses: actions/checkout@v4"
expect "a .gitea workflow in a subdirectory is read" 1 ".gitea/workflows/sub/x.yaml:1:"
project .gitea/actions/build/action.yml "    - uses: actions/checkout@v4"
expect "a composite action is read" 1 ".gitea/actions/build/action.yml:1:" "1 action,"
project tools/x/action.yml "runs:" "  using: docker" "  image: Dockerfile"
put tools/x/Dockerfile "FROM alpine:3.20$digest"
expect "an action.yml anywhere is read; its relative Dockerfile passes" 0 "1 action, 0 compose files, 1 Dockerfile"
project tools/x/action.yml "runs:" "  using: docker" "  image: Dockerfile"
expect "an action's Dockerfile that git does not list fails" 1 "image 'Dockerfile' is not a Dockerfile that git lists"
project tools/x/action.yml "runs:" "  using: docker" "  image: docker://alpine:3.20"
expect "a docker:// action image without a digest fails" 1 "tools/x/action.yml:3: image reference 'alpine:3.20'"
project "deploy dir/compose.yaml" "services:" "  db:" "    image: postgres:18"
put "déploy/compose.yaml" "services:" "  db:" "    image: postgres:18"
expect "paths with a space or non-ASCII are read" 1 "deploy dir/compose.yaml:3:" "déploy/compose.yaml:3:"
project
printf 'image: \xff\n' >"$repo/compose.yaml"
expect "a compose file that is not UTF-8 fails" 1 "compose.yaml:0: cannot be read (not UTF-8)"
project .gitignore "/compose.yaml"
put compose.yaml "image: postgres:18"
expect "an ignored compose file is not read" 0 "0 compose files"
project
put docker-compose.dev.yml "image: postgres:18"
expect "an untracked compose file that is not ignored is read" 1 "docker-compose.dev.yml:1:"
project
expect "a repository without such files passes" 0 \
  "reference pins: 0 workflows, 0 actions, 0 compose files, 0 Dockerfiles checked"
project compose.yaml "image: postgres:18"
rm "$repo/compose.yaml"
expect "a tracked file deleted from disk is skipped" 0 "0 compose files"
mkdir "$work/plain"
GIT_CEILING_DIRECTORIES=$work repo=$work/plain expect "a directory outside a git work tree fails" 1 \
  "ERROR: git cannot list the files in"
project elsewhere.yaml "image: postgres:18"
ln -s elsewhere.yaml "$repo/compose.yaml"
expect "a symlinked compose file fails" 1 "compose.yaml:0: is a symlink"

# Files declared in [pins] extra, read as workflows.
probe=docs/probe/ci.yml
project "$probe" "jobs:" "  a:" "    steps:" "      - uses: actions/checkout@v4"
expect "an undeclared YAML file is not read" 0 "0 workflows,"
put devkit.toml "[pins]" 'extra = ["docs/probe/*.yml"]'
expect "a declared file is read as a workflow" 1 "1 workflow," "$probe:4: action reference" "$not_sha"
put "$probe" "jobs:" "  a:" "    container: node:22$digest" "    steps:" "      - uses: actions/checkout@$sha # v7.0.1"
expect "a declared file with pinned references passes" 0 "1 workflow,"
put docs/probe/sub/x.yml "image: node:22"
expect "a declared '*' stops at '/'" 0 "1 workflow,"
put devkit.toml "[pins]" 'extra = ["docs/**/*.yml"]'
expect "a declared '**/' crosses directories" 1 "2 workflows," "docs/probe/sub/x.yml:1: image reference 'node:22'"
project .gitea/workflows/ci.yml "jobs:" "  a:" "    uses: ./$probe"
put "$probe" "image: node:22$digest"
expect "a ./ reusable workflow that is not declared fails" 1 \
  "ci.yml:3: local action './$probe' names no $probe that the pin check reads"
put devkit.toml "[pins]" 'extra = ["docs/probe/*.yml"]'
expect "a ./ reusable workflow that is declared is read itself" 0 "2 workflows,"
project compose.yaml "include:" "  - other.yaml"
put devkit.toml "[pins]" 'extra = ["*.yaml"]'
expect "a declared file keeps its own family" 1 "0 workflows, 0 actions, 1 compose file," \
  "compose.yaml:2: include file 'other.yaml' is not a compose file that git lists"
project deploy.compose.yml "include:" "  - other.yaml"
put devkit.toml "[pins]" 'extra = ["deploy.*.yml"]'
expect "a declared file with compose inside its name is read as a compose file" 1 "0 workflows, 0 actions, 1 compose file," \
  "deploy.compose.yml:2: include file 'other.yaml' is not a compose file that git lists"
project .gitignore "/docs/"
put "$probe" "image: node:22"
put devkit.toml "[pins]" 'extra = ["docs/probe/*.yml"]'
expect "a declared pattern matching only ignored files fails" 1 \
  "ERROR: devkit.toml: [pins] extra entry 'docs/probe/*.yml' matches no file git lists"
project
put "$probe" "image: node:22"
put devkit.toml "[pins]" 'extra = ["docs/probe/*.yml"]'
expect "an untracked declared file that is not ignored is read" 1 "$probe:1: image reference"
GIT_LITERAL_PATHSPECS=1 expect "an inherited GIT_LITERAL_PATHSPECS does not stop the glob" 1 "$probe:1: image reference"
put devkit.toml "[pins]" 'extra = ["docs/probe/*.yml", "docs/typo/*.yml"]'
expect "each extra entry must match a file" 1 "ERROR: devkit.toml: [pins] extra entry 'docs/typo/*.yml' matches no file"
project app/devkit.toml "[pins]" 'extra = ["**/*.yml"]'
put app/docs/ci.yml "image: node:22"
put top.yml "image: node:22"
repo=$repo/app expect "a project below the git top level declares only its own files" 1 \
  "docs/ci.yml:1: image reference" "1 workflow,"
project docs/x.yml/notes.md "image: node:22"
put devkit.toml "[pins]" 'extra = ["docs/x.yml"]'
expect "a declared directory's non-YAML files are not read" 1 \
  "ERROR: devkit.toml: [pins] extra entry 'docs/x.yml' matches no file"

# devkit.toml.
project devkit.toml "[devkit]" 'version = "v0.0.0"'
expect "devkit.toml without [pins] passes" 0 "0 compose files"
project devkit.toml "[pins]" "other = 1"
expect "an unknown key under [pins] fails" 1 "ERROR: devkit.toml: unknown key(s) under [pins]: other"
project devkit.toml "[pins]" 'first-party = "acme"'
expect "a first-party string, not a list, fails" 1 "ERROR: devkit.toml: [pins] first-party must be a list"
project devkit.toml "[pins]" 'first-party = ["Acme"]'
expect "an uppercase first-party entry fails" 1 "ERROR: devkit.toml: [pins] first-party entry 'Acme'"
project devkit.toml "[pins]" 'first-party = ["acme:1"]'
expect "a first-party entry with a tag fails" 1 "ERROR: devkit.toml: [pins] first-party entry 'acme:1'"
project devkit.toml "pins = 1"
expect "pins that is not a table fails" 1 "ERROR: devkit.toml: pins must be the table [pins]"
project devkit.toml "[pins]" "first-party = [1]"
expect "a first-party entry that is not a string fails" 1 "ERROR: devkit.toml: [pins] first-party entry 1"
for spec in ghcr.io=ghcr.io localhost=localhost docker.io=docker.io index.docker.io=index.docker.io \
  docker.io/ghcr.io=ghcr.io library/ghcr.io=ghcr.io; do
  entry=${spec%=*} host=${spec#*=}
  project devkit.toml "[pins]" "first-party = [\"$entry\"]"
  expect "a first-party entry $entry, only a registry host, fails" 1 \
    "ERROR: devkit.toml: [pins] first-party entry '$entry' is only a registry host" "\"$host/team\""
done
project devkit.toml "[pins]" 'first-party = ["localhost:5000"]'
expect "a first-party registry host with a port fails" 1 "ERROR: devkit.toml: [pins] first-party entry 'localhost:5000'"
for entry in acme docker.io/acme ghcr.io/me localhost/me; do
  project devkit.toml "[pins]" "first-party = [\"$entry\"]"
  expect "a first-party namespace $entry passes" 0 "0 compose files"
done
project devkit.toml "[pins"
expect "an invalid devkit.toml fails" 1 "ERROR: cannot read devkit.toml"
project devkit.toml "[pins]" 'extra = "docs/*.yml"'
expect "an extra string, not a list, fails" 1 "ERROR: devkit.toml: [pins] extra must be a list"
for entry in '"docs/*.md"' '"/docs/*.yml"' '"../x.yml"' '"docs/../x.yml"' '"docs/\u0000.yml"' '1'; do
  project devkit.toml "[pins]" "extra = [$entry]"
  expect "an extra entry $entry fails" 1 "ERROR: devkit.toml: [pins] extra entry" "is not a relative pattern"
done
project devkit.toml "[pins]" 'extra = ["docs/*.yml"]'
expect "an extra entry matching no file fails" 1 "ERROR: devkit.toml: [pins] extra entry 'docs/*.yml' matches no file"

# A compose service that builds a first-party image needs pull_policy: build.
built="is first-party and built by this service, which has no 'pull_policy: build'"
# service LINE...: a fresh repo, acme first-party, whose compose.yaml has one
# service "app" holding LINE... (from line 3)
service() {
  local lines=() line
  for line in "$@"; do lines+=("    $line"); done
  project compose.yaml "services:" "  app:" "${lines[@]}"
  put devkit.toml '[pins]' 'first-party = ["acme"]'
}
# passes LABEL: the check passes and reads one compose file
passes() { expect "$1" 0 "1 compose file,"; }

service "build: ." "image: acme/app"
expect "build: beside a first-party image: without pull_policy fails" 1 \
  "compose.yaml:4: image 'acme/app' $built" "may otherwise take that name from the registry" "in the service itself"
service "image: acme/app" "build: ."
expect "image: before build: fails too" 1 "compose.yaml:3: image 'acme/app' $built"
# shellcheck disable=SC2016 # a literal compose interpolation
service "build: ." 'image: "acme/app:${TAG:-1}" # ours'
# shellcheck disable=SC2016 # a literal compose interpolation
expect "a quoted image with a variable tag fails" 1 'compose.yaml:4: image '"'"'acme/app:${TAG:-1}'"'"
for build in "build: {context: .}" "build: &b ." "build: # ours" '"build": .' "'build': ." "build : ." "&k build: ."; do
  service "image: acme/app" "$build"
  expect "build spelled $build counts" 1 "compose.yaml:3: image 'acme/app' $built"
done
service "build:" "  context: ." "  args:" "    - A=1" "image: acme/app"
expect "a nested build: mapping with args: counts" 1 "compose.yaml:7: image 'acme/app' $built"
service "build: &b" "  context: ." "image: acme/app"
expect "an anchored build: mapping counts" 1 "compose.yaml:5: image 'acme/app' $built"
for policy in "pull_policy: build" 'pull_policy: "build"' "pull_policy: 'build' # ours" '"pull_policy": build'; do
  service "build: ." "image: acme/app" "$policy"
  passes "$policy passes"
  service "image: acme/app" "$policy" "build: ."
  passes "$policy before image: and build: passes"
done
# shellcheck disable=SC2016 # a literal compose interpolation
for policy in "pull_policy: missing" "pull_policy: always" "pull_policy: never" 'pull_policy: ${P:-build}' \
  "pull_policy:"; do
  service "build: ." "image: acme/app" "$policy"
  expect "$policy is not build" 1 "compose.yaml:4: image 'acme/app' $built"
done
service "build: ." "image: acme/app" "x-a:" "  pull_policy: build"
expect "a pull_policy nested under another key is not the service's" 1 "compose.yaml:4: image 'acme/app' $built"
service "image: acme/app" "x-a:" "  build: ."
passes "a build: nested under another key is not the service's"
service "image: acme/app"
passes "a first-party image: without build: passes"
service "build: ."
passes "build: without image: passes"
service "build: ." "image: postgres:18$digest"
passes "build: beside a pinned image outside first-party passes"
for reset in "build: !reset null" "build: !reset"; do
  service "image: acme/app" "$reset"
  passes "$reset, which removes an earlier file's build:, passes"
done
service "extends:" "  service: base" "image: acme/app"
passes "a build: reaching the service through extends: is not followed"
service "<<: *base" "image: acme/app"
passes "a build: reaching the service through a merge key is not followed"
service "<<: *policy" "build: ." "image: acme/app"
expect "a pull_policy from a merge key does not count" 1 "compose.yaml:5: image 'acme/app' $built"
service "build: ." "command: |" "  pull_policy: build" "entrypoint: [" '  "a",' "]" "extends:" "  service: base" \
  "image: acme/app"
expect "a block scalar, a flow sequence and extends: between the keys do not hide them" 1 \
  "compose.yaml:11: image 'acme/app' $built"
project compose.yaml "services:" "    app:" "        ports:" "        - 80:80" "        build: ." "        image: acme/app"
put devkit.toml '[pins]' 'first-party = ["acme"]'
expect "a service's keys are found at the file's own indent, a list at the key's column beside them" 1 \
  "compose.yaml:6: image 'acme/app' $built"
project compose.yaml "services:" "  a:" "    build: ." "    image: acme/a" "  b:" "    pull_policy: build"
put devkit.toml '[pins]' 'first-party = ["acme"]'
expect "the next service's pull_policy does not count" 1 "compose.yaml:4: image 'acme/a' $built"
project .gitea/workflows/ci.yml "jobs:" "  a:" "    services:" "      db:" "        build: ." "        image: acme/db"
put devkit.toml '[pins]' 'first-party = ["acme"]'
expect "a workflow's services are not compose services" 0 "1 workflow,"

# Run from a hook of another repository, the check still reads this one: a tracked workflow that .gitignore names,
# which GIT_DIR and GIT_INDEX_FILE would hide, and an untracked compose file, which GIT_WORK_TREE would.
other=$work/other
git init -q -b main "$other"
step "- uses: actions/checkout@v4"
put .gitignore ".gitea/workflows/ci.yml"
put compose.yaml "services:" "  db:" "    image: postgres:16"
both=(1 "ci.yml:4: " "compose.yaml:3: image reference 'postgres:16'")
GIT_DIR=$other/.git expect "a foreign GIT_DIR hides no file" "${both[@]}"
GIT_WORK_TREE=$other expect "a foreign GIT_WORK_TREE hides no file" "${both[@]}"
GIT_INDEX_FILE=$other/.git/index expect "a foreign GIT_INDEX_FILE hides no file" "${both[@]}"

# The table of reference shapes, over the pure check.
PYTHONPATH=$root/scripts python3 "$root/tests/check_pins_corpus.py" || fails=$((fails + 1))

[[ $fails == 0 ]]
