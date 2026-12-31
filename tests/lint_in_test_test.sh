#!/usr/bin/env bash
# Guard: no check is reachable only through make lint. The push gate and some
# consumers' CI run make lint-repo test, so a check that only make lint runs is
# missed by both. Offline: per language, `make lint` and `make lint-repo test`
# run in a temp project with ONLY unset, and every call the first records must
# be one the second records.
#
# Real: make/*.mk, java/parent/pom.xml and the scripts devkit_tree copies
# (check_frontend_deps.py only because tree.sh reads a pin in it). Recorded
# instead of run (name and arguments): python3 and so every helper, the .venv
# tools, uv, node, npm, mvn, the lint-repo stage scripts, mvn_checked.sh and
# node_closure. pinned_maven.sh, get_uv.sh and java are silent stubs: they only
# fetch or name a tool. A check done by anything else (inline shell, grep) is
# not seen; a new script or library a target calls is missing from the stub tree
# and fails the run until added.
#
# Maven calls are compared by goal, not by line, and their options not at all.
# compile and test-compile are covered by a verify; a plugin goal by the same
# plugin, goal and execution id in a test call, or, next to a verify, by an
# execution of the parent POM: of a plugin that build/plugins lists (not a
# profile), declared there or in pluginManagement, bound to verify, or a check
# goal without a phase, since the gate plugins' check goals default to verify.
# An earlier phase is reported too, though verify runs it. A goal named without
# an id runs the plugin's own configuration, so only an execution without one of
# its own covers it, spotless-check's empty pin of filePatterns aside.
# Prints PASS/FAIL per check.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT
stub=$work/devkit
proj=$work/proj
pom=$stub/java/parent/pom.xml
fails=0

# shellcheck disable=SC2016 # the recorder expands these, not this shell
printf '#!/usr/bin/env bash\n{ printf "%%q " "${0##*/}" "$@"; echo; } >>"$RECORD"\n' >"$work/record"
printf '#!/usr/bin/env bash\n' >"$work/silent"
chmod +x "$work/record" "$work/silent"

recorder() { # recorder PATH...: each PATH records its calls
  local path
  for path; do cp "$work/record" "$path"; done
}

# devkit_tree: a fresh stub devkit and project, undoing any control's edit.
devkit_tree() {
  local file
  rm -rf -- "${stub:?}" "${proj:?}"
  mkdir -p "$stub"/scripts/{java,python,lib} "$stub/java/parent" "$work/bin" "$work/jdk/bin" \
    "$proj"/{core,web,pkg_a,pkg_b,.venv/bin}
  ln -s "$root/make" "$stub/make"
  ln -s "$stub" "$proj/.devkit"
  for file in java/{lint.sh,test.sh,check_frontend_deps.py} python/{lint.sh,test.sh} \
    lib/{class_checks,select_modules,get_maven,forced_args,tree,sha256,python,get_venv}.sh; do
    cp -p "$root/scripts/$file" "$stub/scripts/$file"
  done
  cp "$root/java/parent/pom.xml" "$pom"
  recorder "$work"/bin/{python3,uv,node,npm,mvn} "$proj"/.venv/bin/{python,ruff,vulture,pytest} \
    "$stub"/scripts/{devkitw,recipes,pins,decisions,secrets,markdown}.sh "$stub/scripts/lib/mvn_checked.sh"
  cp "$work/silent" "$work/jdk/bin/java"
  printf '#!/usr/bin/env bash\necho /nonexistent/mvn\n' >"$stub/scripts/lib/pinned_maven.sh"
  chmod +x "$stub/scripts/lib/pinned_maven.sh"
  printf 'UV_CMD=%q\n' "$work/bin/uv" >"$stub/scripts/lib/get_uv.sh"
  # shellcheck disable=SC2016 # the stub expands these, not this shell
  echo 'node_closure() { { printf "%q " node_closure "$@"; echo; } >>"$RECORD"; NODE_TOOL=$2; }' \
    >"$stub/scripts/lib/node_closure.sh"
  echo 3.13 >"$proj/.python-version"
  touch "$proj/devkit.toml"
}

# record LANG RECORD TARGET...: make TARGETs in a LANG project, with nothing of
# the caller's environment (an outer make's MAKEFLAGS, ONLY, profile values).
record() {
  local lang=$1 out=$2 profile
  shift 2
  if [[ $lang == java-maven ]]; then
    profile=("MODULES := core web" "FRONTEND_DIR := web")
  else
    profile=("MODULES := pkg_a pkg_b" "COVERAGE_FLOOR := 90")
  fi
  printf '%s\n' "PROJECT := demo" "DEVKIT := $stub" "${profile[@]}" \
    "include .devkit/make/common.mk" "include .devkit/make/$lang.mk" ${extra[@]+"${extra[@]}"} >"$proj/Makefile"
  : >"$out"
  env -i PATH="$work/bin:$PATH" HOME="$work" TMPDIR="$work" JAVA_HOME="$work/jdk" RECORD="$out" \
    make -C "$proj" "$@" >"$work/make.log" 2>&1 || {
    echo "make $* failed:"
    cat "$work/make.log"
    return 1
  }
}

# compare LANG: record both sides and fail, naming them, on calls only make lint makes.
compare() {
  record "$1" "$work/lint.rec" lint && record "$1" "$work/test.rec" lint-repo test || return 1
  python3 -I - "$work/lint.rec" "$work/test.rec" "$pom" "$stub/" <<'EOF'
import shlex, sys
import xml.etree.ElementTree as ET

lint, test = (open(path, encoding="utf-8").read().splitlines() for path in sys.argv[1:3])
if not lint or not test:
    sys.exit("an empty record: the recorders saw nothing")


def maven(line):
    return line.startswith("mvn_checked.sh ")


def goals(lines):
    return [arg for line in lines if maven(line) for arg in shlex.split(line)[1:] if not arg.startswith("-")]


def plugin_goal(goal):
    """(groupId:artifactId, goal, id or None) of g:a[:version]:goal[@id], else None."""
    name, _, execution = goal.partition("@")
    parts = name.split(":")
    return (":".join(parts[:2]), parts[-1], execution or None) if len(parts) > 2 else None


ns = {"m": "http://maven.apache.org/POM/4.0.0"}
project = ET.parse(sys.argv[3]).getroot()


def plugins(path):
    for plugin in project.findall(path, ns):
        group = plugin.findtext("m:groupId", "org.apache.maven.plugins", ns)
        yield f"{group}:{plugin.findtext('m:artifactId', None, ns)}", plugin


def own(name, configuration):
    """Whether an execution's <configuration> is one of its own: any but Spotless' empty pin of filePatterns alone, under
    which the bound check covers every file, as make lint's does."""
    pin = [(child.tag.rpartition("}")[2], child.attrib, len(child), (child.text or "").strip()) for child in configuration]
    return (name != "com.diffplug.spotless:spotless-maven-plugin" or bool(configuration.attrib)
            or pin != [("filePatterns", {"combine.self": "override"}, 0, "")])


# Executions merge by id, build/plugins over pluginManagement, as Maven merges them.
active = {name for name, _ in plugins("m:build/m:plugins/m:plugin")}
executions = {}
for path in ("m:build/m:pluginManagement/m:plugins/m:plugin", "m:build/m:plugins/m:plugin"):
    for name, plugin in plugins(path):
        for node in plugin.findall("m:executions/m:execution", ns):
            merged = executions.setdefault((name, node.findtext("m:id", "default", ns)), {"goals": set(), "own": False})
            merged["goals"] |= {goal.text for goal in node.findall("m:goals/m:goal", ns)}
            merged["phase"] = node.findtext("m:phase", merged.get("phase"), ns)
            merged["own"] |= any(own(name, configuration) for configuration in node.findall("m:configuration", ns))

tested = goals(test)
ran = {plugin_goal(goal) for goal in tested}


def covered(goal):
    if goal in ("compile", "test-compile"):
        return "verify" in tested
    wanted = plugin_goal(goal)
    if wanted is None:
        return goal in tested
    name, mojo, execution = wanted
    return wanted in ran or "verify" in tested and name in active and any(
        plugin == name and (key == execution if execution else not bound["own"])
        and mojo in bound["goals"] and (bound["phase"] or {"check": "verify"}.get(mojo)) == "verify"
        for (plugin, key), bound in executions.items()
    )


only = [line for line in lint if not maven(line) and line not in test]
only += [f"Maven goal {goal}" for goal in goals(lint) if not covered(goal)]
for check in only:
    print(f"only make lint runs: {check.replace(sys.argv[4], '')}\n  make it run in make test too")
sys.exit(bool(only))
EOF
}

pass() { echo "PASS $1"; }
fail() { # fail DESCRIPTION OUTPUT
  printf 'FAIL %s\n%s\n' "$1" "$2"
  fails=$((fails + 1))
}

# green DESCRIPTION LANG: the comparison passes.
green() {
  local out
  if out=$(compare "$2" 2>&1); then pass "$1"; else fail "$1" "$out"; fi
}

# red DESCRIPTION LANG CHECK...: the comparison fails and names every CHECK.
red() {
  local desc=$1 lang=$2 out check
  shift 2
  out=$(compare "$lang" 2>&1) && {
    fail "$desc (it passed)" "$out"
    return
  }
  for check; do
    grep -F 'only make lint runs: ' <<<"$out" | grep -qF -- "$check" || {
      fail "$desc (does not name $check)" "$out"
      return
    }
  done
  pass "$desc"
}

# holds LANG CHECK...: make lint's record of the last comparison has every CHECK.
holds() {
  local lang=$1 check
  shift
  for check; do
    if grep -qF -- "$check" "$work/lint.rec"; then
      pass "$lang: make lint records $check"
    else
      fail "$lang: make lint records $check" "$(cat "$work/lint.rec" 2>/dev/null)"
    fi
  done
}

# edit FILE REGEX REPLACEMENT: a control's change to FILE, which must match.
edit() {
  python3 -I -c 'import pathlib, re, sys
path = pathlib.Path(sys.argv[1])
old = path.read_text()
new = re.sub(sys.argv[2], sys.argv[3], old, flags=re.M | re.S)
sys.exit(f"control edit changed nothing in {path}: {sys.argv[2]}") if new == old else path.write_text(new)' "$@"
}

extra=()
devkit_tree
green "java-maven: make lint-repo test runs every check of make lint" java-maven
holds java-maven unused_methods.py tool_named_annotations.py nullaway_packages.py check_frontend_deps.py maven-pmd-plugin:check

devkit_tree
green "python-uv: make lint-repo test runs every check of make lint" python-uv
holds python-uv "ruff check" "ruff format" "vulture " anchored_match.py duplication.py

# Controls. $DEVKIT and $pmd below are the edited scripts' own.
# shellcheck disable=SC2016
helper='python3 -I "$DEVKIT/scripts/extra.py"'
done_line='^echo "Lint checks completed\."'

devkit_tree
edit "$stub/scripts/java/lint.sh" "$done_line" "$helper"$'\n''\g<0>'
red "java-maven: a helper only lint.sh runs fails" java-maven extra.py

devkit_tree
edit "$stub/scripts/python/lint.sh" "$done_line" "$helper"$'\n''\g<0>'
green "python-uv: a helper added to lint.sh, which test.sh calls, passes" python-uv
holds python-uv extra.py

devkit_tree
extra=("lint: extra-check" "extra-check:" $'\tpython3 -I extra.py')
red "python-uv: a check only the lint target runs fails" python-uv extra.py
extra=()

devkit_tree
# shellcheck disable=SC2016
edit "$stub/scripts/java/lint.sh" '"\$pmd:cpd-check"' '\g<0> org.apache.maven.plugins:maven-enforcer-plugin:display-info'
red "java-maven: a plugin goal the parent does not bind fails" java-maven maven-enforcer-plugin:display-info

devkit_tree
# shellcheck disable=SC2016
edit "$stub/scripts/java/test.sh" '^\. "\$DEVKIT/scripts/lib/class_checks\.sh"\n' ''
red "java-maven: test.sh without class_checks.sh fails" java-maven \
  tool_named_annotations.py nullaway_packages.py check_frontend_deps.py unused_methods.py

devkit_tree
# shellcheck disable=SC2016
edit "$stub/scripts/python/test.sh" '^"\$DEVKIT/scripts/python/lint\.sh"\n' ''
red "python-uv: test.sh without lint.sh fails" python-uv "ruff check" "ruff format" vulture anchored_match.py duplication.py

devkit_tree
edit "$pom" '<filePatterns combine.self="override" />' '<filePatterns>x</filePatterns>'
red "java-maven: a parent whose spotless-check execution sets a value of its own fails" java-maven spotless-maven-plugin:check

devkit_tree
edit "$pom" '<configuration>(\s*<filePatterns combine.self="override" />)' '<configuration combine.self="override">\g<1>'
red "java-maven: a parent whose spotless-check execution drops the plugin-level configuration fails" java-maven spotless-maven-plugin:check

devkit_tree
edit "$pom" '\s*<execution>\s*<id>cpd-check</id>.*?</execution>' ''
red "java-maven: a parent without the cpd-check execution fails" java-maven maven-pmd-plugin:cpd-check

devkit_tree
edit "$pom" '(<id>cpd-check</id>\s*<phase>)verify' '\g<1>install'
red "java-maven: a parent that binds cpd-check after verify fails" java-maven maven-pmd-plugin:cpd-check

devkit_tree
edit "$pom" '<execution>\s*<id>checkstyle</id>.*?</execution>' ''
red "java-maven: a parent without the checkstyle execution fails, whatever the execution project binds" java-maven maven-checkstyle-plugin:check

((fails == 0))
