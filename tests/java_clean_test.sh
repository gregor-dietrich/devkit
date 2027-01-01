#!/usr/bin/env bash
# Tests for scripts/java/clean.sh, with a fake Maven in devkit's tools cache (a
# seeded XDG_CACHE_HOME), and decoys, an mvn on PATH and a wrapper-jar ./mvnw in
# the project, that must stay unused: per case, a temp project (pom.xml
# inheriting devkit's parent, devkit.toml pinned to its version) holding the
# frontend build output and logs clean removes, next to the manifests and
# sources it must keep: for a monolith whose frontend is the project root, for
# MODULES whose frontend is gui, and for the same MODULES with ONLY=api, which
# must remove api's logs only, keep gui's logs and frontend output, and pass
# -pl api to mvn (the whole-reactor cases pass no -pl), and the last two again
# with the modules nested (modules/api, modules/gui). Each project is a git
# repository that ignores that output. Then what clean.sh must keep, saying why:
# a directory git does not ignore, or whose files alone it ignores, one with a
# tracked file, one a checkout is nested in or that find fails on, and every one
# outside a git work tree. Then modules that are a checkout of their own or a
# link, each judged by the repository that holds it, and a run with git
# variables a hook may export. A curl stub that fails sits first on PATH, so a
# drift of the cache layout from the pin cannot reach the network (the case
# would fail). Prints PASS/FAIL per path. No Maven, no network.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=SCRIPTDIR/../scripts/lib/tree.sh
. "$root/scripts/lib/tree.sh"
work=$(mktemp -d)
# No -- for chmod: macOS's rejects it; || : keeps set -e from ending the trap before rm.
trap 'chmod -R u+w "${work:?}" 2>/dev/null || :; rm -rf -- "${work:?}"' EXIT # the pinned Maven's cache is read-only
version=$(parent_version "$root")
fails=0

# shellcheck disable=SC2046 # one argument per variable name
unset $(git rev-parse --local-env-vars) GIT_TEMPLATE_DIR
export XDG_CACHE_HOME=$work/cache GIT_CEILING_DIRECTORIES=$work
export GIT_CONFIG_GLOBAL=$work/gitconfig GIT_CONFIG_NOSYSTEM=1 # no signing, no hooks from the user
git config --file "$work/gitconfig" maintenance.auto false # no automatic gc or maintenance (zombies under a PID 1 that does not reap)
git config --file "$work/gitconfig" gc.auto 0
export GIT_ATTR_NOSYSTEM=1 XDG_CONFIG_HOME=$work/xdg-config
maven=$(maven_version "$root")
mvn_bin=$XDG_CACHE_HOME/devkit/tools/maven-$maven/apache-maven-$maven/bin
mkdir -p "$work/bin" "$mvn_bin"
cat >"$mvn_bin/mvn" <<'MVN'
#!/bin/bash
echo "$*" >>"$MVN_LOG"
MVN
cat >"$work/bin/mvn" <<'MVN'
#!/bin/bash
echo decoy >>"$MVN_LOG"
exit 1
MVN
printf '#!/bin/sh\nexit 22\n' >"$work/bin/curl"
chmod +x "$mvn_bin/mvn" "$work/bin/mvn" "$work/bin/curl"

# write_project DIR: DIR with a pom.xml inheriting devkit's parent and a devkit.toml pinned to its version
write_project() {
  mkdir -p "$1"
  {
    printf '<project xmlns="http://maven.apache.org/POM/4.0.0"><parent><groupId>de.vptr.devkit</groupId>'
    printf '<artifactId>devkit-parent</artifactId><version>%s</version>' "$version"
    printf '<relativePath>.devkit/java/parent/pom.xml</relativePath></parent>'
    printf '<groupId>my.app</groupId><artifactId>my-app</artifactId></project>\n'
  } >"$1/pom.xml"
  printf '[devkit]\nversion = "v%s"\n' "$version" >"$1/devkit.toml"
}

# run_clean LABEL MODULES FRONTEND_DIR ONLY: clean.sh on the project $work/LABEL, its output in $out; ends the test when
# it fails
run_clean() {
  out=$(cd "$work/$1" && env -u ONLY -u REVISION ${4:+ONLY="$4"} PATH="$work/bin:$PATH" JAVA_VERSION=25 MVN_LOG="$work/$1.mvn.log" \
    DEVKIT="$root" PROJECT_ROOT="$work/$1" MODULES="$2" FRONTEND_DIR="$3" "$root/scripts/java/clean.sh" 2>&1) || {
    echo "FAIL $1: clean.sh exited non-zero:"
    printf '%s\n' "$out"
    exit 1
  }
}

# run_case LABEL FRONTEND_DIR MODULES ONLY: a fresh project, clean.sh run on it,
# then the paths under FRONTEND_DIR (or the logs of MODULES) checked; with ONLY
# set, only its module's logs are removed, and the frontend output only if it
# is the frontend
run_case() {
  local label=$1 frontend=$2 modules=$3 only=$4 module path
  local proj=$work/$label
  local gone=("$frontend/node_modules" "$frontend/src/main/frontend/generated")
  local kept=("$frontend/package.json" "$frontend/package-lock.json" "$frontend/pnpm-lock.yaml" "$frontend/pnpm-workspace.yaml" "$frontend/src/main/frontend/index.html" pom.xml)
  for module in ${modules:-.}; do
    if [[ -z $only || $module == "$only" ]]; then gone+=("$module/logs"); else kept+=("$module/logs"); fi
  done
  if [[ -n $only && $only != "$frontend" ]]; then kept+=("${gone[@]:0:2}") gone=("${gone[@]:2}"); fi
  gone=("${gone[@]#./}") kept=("${kept[@]#./}")
  write_project "$proj"
  git init -q "$proj"
  printf 'logs/\nnode_modules/\ngenerated/\n' >"$proj/.gitignore"
  # shellcheck disable=SC2016 # $MVN_LOG is for the decoy to expand
  printf '#!/bin/sh\n# MavenWrapperMain\necho decoy >>"$MVN_LOG"\nexit 1\n' >"$proj/mvnw"
  chmod +x "$proj/mvnw"
  for path in "${gone[@]}" "${kept[@]}"; do
    mkdir -p "$proj/$(dirname "$path")"
    case $path in
      *logs | *node_modules | *generated) mkdir -p "$proj/$path" && touch "$proj/$path/f" ;;
      *) [[ -e $proj/$path ]] || touch "$proj/$path" ;;
    esac
  done

  local out
  run_clean "$label" "$modules" "$frontend" "$only"
  if grep -qw clean "$work/$label.mvn.log"; then echo "PASS $label runs mvn clean"; else echo "FAIL $label runs mvn clean" && fails=$((fails + 1)); fi
  if ! grep -qw decoy "$work/$label.mvn.log"; then echo "PASS $label runs no decoy mvn or ./mvnw"; else echo "FAIL $label runs no decoy mvn or ./mvnw" && fails=$((fails + 1)); fi
  if [[ -z $only ]]; then
    if ! grep -qw -- -pl "$work/$label.mvn.log"; then echo "PASS $label passes no -pl"; else echo "FAIL $label passes no -pl" && fails=$((fails + 1)); fi
  else
    if grep -qw -- "-pl $only" "$work/$label.mvn.log"; then echo "PASS $label passes -pl $only"; else echo "FAIL $label passes -pl $only" && fails=$((fails + 1)); fi
  fi
  for path in "${gone[@]}"; do
    if [[ ! -e $proj/$path ]]; then echo "PASS $label removes $path"; else echo "FAIL $label removes $path" && fails=$((fails + 1)); fi
  done
  for path in "${kept[@]}"; do
    if [[ -e $proj/$path ]]; then echo "PASS $label keeps $path"; else echo "FAIL $label keeps $path" && fails=$((fails + 1)); fi
  done
}

run_case monolith . "" ""
run_case modules gui "api gui" ""
run_case only-api gui "api gui" api
run_case nested modules/gui "modules/api modules/gui" ""
run_case nested-only-api modules/gui "modules/api modules/gui" modules/api

# dirs_case LABEL MODULES FRONTEND_DIR PATH=REASON...: clean.sh on the project $work/LABEL keeps each PATH with its file
# f, saying REASON in one line, or, where REASON is empty, removes PATH without naming it
dirs_case() {
  local label=$1 path reason out proj=$work/$1
  run_clean "$label" "$2" "$3" ""
  for path in "${@:4}"; do
    reason=${path#*=} path=${path%%=*}
    if [[ -n $reason && -e $proj/$path/f && $(grep -cF "Kept $path: $reason. " <<<"$out") == 1 ]]; then
      echo "PASS $label keeps $path: $reason"
    elif [[ -z $reason && ! -e $proj/$path && ! -L $proj/$path && $out != *"Kept $path:"* ]]; then
      echo "PASS $label removes $path"
    else
      echo "FAIL $label $([[ -n $reason ]] && echo keeps || echo removes) $path${reason:+: $reason} in:" && printf '%s\n' "$out" && fails=$((fails + 1))
    fi
  done
}

# output DIR...: each DIR below $work with a file f in it
output() {
  local dir
  for dir; do mkdir -p "$work/$dir" && touch "$work/$dir/f"; done
}

ignores='git does not ignore it' tracks='git tracks files in it' refuses='git finds no work tree there, or refuses it (dubious ownership)'
generated=src/main/frontend/generated
for label in untracked tracked outside; do
  write_project "$work/$label"
  output "$label/logs" "$label/node_modules" "$label/$generated"
  [[ $label == outside ]] || git init -q "$work/$label"
done
printf 'node_modules/\nlogs/*\n' >"$work/untracked/.gitignore" # the files in logs, not the directory
dirs_case untracked "" . "logs=$ignores" node_modules= "$generated=$ignores"
printf 'logs/\nnode_modules/\ngenerated/\n' >"$work/tracked/.gitignore"
git -C "$work/tracked" add -f logs/f
dirs_case tracked "" . "logs=$tracks" node_modules= $generated=
write_project "$work/nesting"
output nesting/logs nesting/node_modules/x "nesting/$generated" nesting/node_modules
git init -q "$work/nesting"
git init -q "$work/nesting/node_modules/x"
git init -q "$work/nesting/$generated" # the directory itself is the checkout
printf 'logs/\nnode_modules/\ngenerated/\n' >"$work/nesting/.gitignore"
dirs_case nesting "" . logs= "node_modules=it holds a git checkout (node_modules/x/.git)" \
  "$generated=it holds a git checkout ($generated/.git)"
# A frontend directory that find takes for an option, so that the search fails and sees no checkout.
unsearched='it cannot be searched for a git checkout'
write_project "$work/unsearched"
output unsearched/-ui/node_modules "unsearched/-ui/$generated"
git init -q "$work/unsearched"
git init -q "$work/unsearched/-ui/node_modules/x"
printf 'node_modules/\ngenerated/\n' >"$work/unsearched/.gitignore"
dirs_case unsearched -ui -ui "-ui/node_modules=$unsearched" "-ui/$generated=$unsearched"
dirs_case outside "" . "logs=$refuses" "node_modules=$refuses" "$generated=$refuses"

# Modules, in a project that ignores logs: nested, a clone the project does not know, tracks its logs; sub, a submodule
# (a gitlink), ignores its own; linked is a link to a directory; link's logs is a link.
write_project "$work/checkouts"
output checkouts/{nested,sub,real}/logs checkouts/elsewhere
mkdir "$work/checkouts/link"
ln -s real "$work/checkouts/linked"
ln -s ../elsewhere "$work/checkouts/link/logs"
git init -q "$work/checkouts"
git init -q "$work/checkouts/nested"
git init -q "$work/checkouts/sub"
echo logs | tee "$work/checkouts/.gitignore" >"$work/checkouts/sub/.gitignore"
git -C "$work/checkouts/nested" add -f logs/f
git -C "$work/checkouts/sub" -c user.name=devkit -c user.email=devkit@example.invalid commit -q --allow-empty -m x
git -C "$work/checkouts" add sub 2>/dev/null # it warns of the embedded repository
dirs_case checkouts "nested sub linked link" "" "nested/logs=$tracks" sub/logs= linked/logs= link/logs=
if [[ -e $work/checkouts/elsewhere/f ]]; then
  echo "PASS checkouts keeps what the removed link named"
else
  echo "FAIL checkouts keeps what the removed link named" && fails=$((fails + 1))
fi

# A project below the top of its work tree, with inherited variables, each of which alone hides that logs/f is tracked.
write_project "$work/hook/project"
output hook/project/logs
git init -q "$work/hook"
echo logs/ >"$work/hook/project/.gitignore"
git -C "$work/hook" add -f project/logs/f
GIT_DIR=$work/hook/.git GIT_WORK_TREE=$work/hook/project GIT_INDEX_FILE=$work/none \
  dirs_case hook/project "" "" "logs=$tracks"

[[ $fails == 0 ]]
