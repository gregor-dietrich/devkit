#!/usr/bin/env bash
# Tests for scripts/java/test.sh's guard against tests that rewrite the frontend
# files: it runs the real script and the real scripts/lib/ it sources in a stub
# devkit, where mvn_checked.sh is a fake Maven that runs the case's $ON_VERIFY in
# the project root on verify, and the Python helpers only record that they ran.
# No real Maven, no network. Prints PASS/FAIL per case.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
# No -- for chmod: macOS's rejects it; || : keeps set -e from ending the trap before rm.
trap 'chmod -R u+rwx "${work:?}" 2>/dev/null || :; rm -rf -- "${work:?}"' EXIT # cases leave files unreadable
stub=$work/devkit
proj=$work/proj
fails=0
files=(package.json pnpm-lock.yaml pnpm-workspace.yaml)

mkdir -p "$stub"/scripts/{java,lib} "$work/jdk/bin"
for file in java/test.sh lib/{class_checks,select_modules,get_maven,forced_args,tree,sha256,python}.sh; do
  cp "$root/scripts/$file" "$stub/scripts/$file"
done
printf '#!/usr/bin/env bash\n' >"$work/jdk/bin/java"
printf '#!/usr/bin/env bash\necho /nonexistent/mvn\n' >"$stub/scripts/lib/pinned_maven.sh"
# shellcheck disable=SC2016 # the fake Maven expands these, not this shell
printf '#!/usr/bin/env bash\nfor arg; do [[ $arg != verify ]] || eval "$ON_VERIFY"; done\n' >"$stub/scripts/lib/mvn_checked.sh"
chmod +x "$work/jdk/bin/java" "$stub"/scripts/lib/{pinned_maven,mvn_checked}.sh
: >"$stub/scripts/java/parent_check.py"
for helper in check_frontend_deps unused_methods tool_named_annotations nullaway_packages; do
  printf 'import os\nopen(os.environ["RAN"], "a").write("%s\\n")\n' "$helper" >"$stub/scripts/java/$helper.py"
done
# tree.sh's dependency_plugin reads the pin here.
echo 'DEPENDENCY_GET = "g:maven-dependency-plugin:1:get"' >>"$stub/scripts/java/check_frontend_deps.py"

# project [DIR]: a fresh project whose DIR (default web) holds the three pnpm files.
project() {
  local file
  chmod -R u+rwx "$proj" 2>/dev/null || :
  rm -rf -- "${proj:?}"
  mkdir -p "$proj"/{core,web}
  for file in "${files[@]}"; do echo "$file" >"$proj/${1:-web}/$file"; done
}

# run ON_VERIFY [FRONTEND_DIR [ONLY [SCRIPT]]]: test.sh's status in rc, its output in out, the helpers it ran in ran.
run() {
  : >"$work/ran"
  rc=0
  out=$(env -i PATH="$PATH" HOME="$work" TMPDIR="$work" LC_ALL=C JAVA_HOME="$work/jdk" JAVA_VERSION=25 \
    DEVKIT="$stub" PROJECT_ROOT="$proj" MODULES="core web" FRONTEND_DIR="${2-web}" ONLY="${3-}" \
    ON_VERIFY="$1" RAN="$work/ran" "${4:-$stub/scripts/java/test.sh}" 2>&1) || rc=$?
  ran=$(<"$work/ran")
}

report() { # report DESCRIPTION STATUS-OF-THE-CONDITIONS
  if (($2 == 0)); then
    echo "PASS $1"
  else
    printf 'FAIL %s: exit %s, ran %s, output:\n%s\n' "$1" "$rc" "${ran//$'\n'/ }" "$out"
    fails=$((fails + 1))
  fi
}

# passes DESCRIPTION: the last run was green, down to the pin check, which runs unless the second argument is false.
passes() {
  local ok=0 pin=false
  [[ $ran != *check_frontend_deps* ]] || pin=true
  [[ $rc == 0 && $out == *"Tests completed."* && $out != *ERROR* && $pin == "${2:-true}" ]] || ok=1
  report "$1" $ok
}

# stops DESCRIPTION STATUS TEXT...: the last run exited STATUS with every TEXT, and neither the pin check nor the end of
# the script was reached.
stops() {
  local desc=$1 status=$2 text ok=0
  shift 2
  [[ $rc == "$status" && $ran != *check_frontend_deps* && $out != *"Tests completed."* ]] || ok=1
  for text; do [[ $out == *"$text"* ]] || ok=1; done
  report "$desc" $ok
}

project
run :
passes "unchanged files pass, and the pin check runs"

for file in "${files[@]}"; do
  project
  run "echo new >>web/$file"
  stops "a changed $file fails" 1 "files in web were rewritten" ": $file changed." \
    "Delete web/node_modules, then regenerate" '.devkit/docs/contract.md, "Vaadin parent"'
done

project
run "echo {} >web/package-lock.json"
stops "an added package-lock.json fails" 1 ": package-lock.json added."

project
run "rm web/pnpm-lock.yaml"
stops "a deleted pnpm-lock.yaml fails" 1 ": pnpm-lock.yaml deleted."

project
run "echo new >web/package.json; rm web/pnpm-lock.yaml; echo new >web/pnpm-workspace.yaml; echo {} >web/package-lock.json"
stops "several rewritten files are all named" 1 \
  ": package.json changed, pnpm-lock.yaml deleted, pnpm-workspace.yaml changed, package-lock.json added."

project
run "rm web/package.json; ln -s nowhere web/package.json"
stops "a file the tests leave as a dangling link fails" 1 "cannot read web/package.json"

project
ln -s nowhere "$proj/web/package-lock.json"
run :
stops "a dangling link before the tests fails" 1 "cannot read web/package-lock.json"

if ((EUID == 0)); then
  echo "SKIP unreadable files: root reads them anyway"
else
  project
  chmod 000 "$proj/web/package.json"
  run :
  stops "a file unreadable before the tests fails" 1 "cannot read web/package.json"
  project
  run "chmod 000 web/pnpm-lock.yaml"
  stops "a file the tests leave unreadable fails" 1 "cannot read web/pnpm-lock.yaml"
fi

project
run "echo new >>web/package.json" ""
passes "without FRONTEND_DIR a rewrite does not fail" false

project
run "echo new >>web/package.json" web core
passes "under ONLY naming another module a rewrite does not fail" false

project .
run : .
passes "FRONTEND_DIR=. passes unchanged files"
project .
run "echo new >>package.json" .
stops "FRONTEND_DIR=. fails on a rewrite" 1 "files in . were rewritten" ": package.json changed."

project
run "echo new >>web/package.json; exit 7"
[[ $out != *rewritten* ]] && same=0 || same=1
report "a red verify that rewrote the files does not add the rewrite's ERROR" "$same"
stops "a red verify that rewrote the files exits with Maven's status" 7

# Negative control: without the comparison, the changed case passes.
control=$stub/scripts/java/control.sh
# shellcheck disable=SC2016 # sed's literal ${...}
sed 's/\[\[ ${STATE\[i\]} != "${before\[i\]}" \]\] || continue/continue/' "$stub/scripts/java/test.sh" >"$control"
chmod +x "$control"
if cmp -s "$control" "$stub/scripts/java/test.sh"; then
  rc=- ran='' out="the control edit changed nothing"
  report "control: test.sh without the comparison" 1
else
  project
  run "echo new >>web/package.json" web "" "$control"
  passes "control: test.sh without the comparison passes a changed file"
fi

((fails == 0))
