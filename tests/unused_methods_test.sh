#!/usr/bin/env bash
# Tests for scripts/java/unused_methods.py with a stub java (the shell part has
# no JDK): a shell script that records the arguments, working directory and
# environment it ran with and prints what the case wants. A temp project with
# devkit.toml written per case and three modules ("." plus a and b), each with
# its target/devkit/classpath and a compiled class (fresh rebuilds them).
# Prints PASS/FAIL per case. No network.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd -P)
# Physical: the script reports resolved paths, and macOS's TMPDIR is under the
# /var -> /private/var symlink. Two steps, so set -e catches a failed mktemp.
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
trap 'rm -rf "$work"' EXIT
proj=$work/proj rec=$work/rec fails=0
mkdir -p "$work/bin" "$proj"
# fresh: the project holds only devkit.toml and the three modules, each with its class path file and a class
fresh() {
  local entry module
  for entry in "$proj"/* "$proj"/.[!.]*; do
    if [[ ( -e $entry || -L $entry ) && $entry != "$proj/devkit.toml" ]]; then rm -rf "$entry"; fi
  done
  for module in . a b; do
    mkdir -p "$proj/$module/target/devkit" "$proj/$module/target/classes/p"
    : >"$proj/$module/target/devkit/classpath" && : >"$proj/$module/target/classes/p/C.class"
  done
}
# plant DIR...: each DIR (below the project) gets a class path file
plant() {
  local dir
  for dir in "$@"; do mkdir -p "$proj/$dir/target/devkit" && : >"$proj/$dir/target/devkit/classpath"; done
}
fresh

# The stub: records what it ran with in $rec, says $STUB_ERR on stderr and
# prints $STUB_OUT (printf %b) and exits $STUB_RC. A second one hangs with a
# child, whose pid it writes to $work/child.
# shellcheck disable=SC2016 # the stubs expand their variables when they run
{
  printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"%s/args"\npwd -P >"%s/cwd"\nenv >"%s/env"\n' "$rec" "$rec" "$rec"
  printf 'printf "%%s" "$STUB_ERR" >&2\nprintf "%%b" "$STUB_OUT"\nexit "${STUB_RC:-0}"\n'
} >"$work/bin/java"
printf '#!/bin/sh\nsleep 60 >/dev/null 2>&1 &\necho $! >"%s/child"\nwait\n' "$work" >"$work/hangs"
chmod +x "$work/bin/java" "$work/hangs"
stub=$work/bin/java

config() { printf '%s\n' "$@" >"$proj/devkit.toml"; } # config LINE...: devkit.toml holds the LINEs

# expect LABEL WANT-STATUS ARG... -- WANT-TEXT...: $driver ARGs, in the project, end with WANT-STATUS, saying
# every WANT-TEXT (one starting with ! must be absent) on stdout or stderr, and no Python traceback. $wrap
# (a command prefix) wraps the driver; $rec holds what the stub saw in this case only.
driver=(python3 -I "$root/scripts/java/unused_methods.py") wrap=()
expect() {
  local label=$1 want=$2 args=() out rc=0 text ok=true
  shift 2
  while [[ $1 != -- ]]; do args+=("$1") && shift; done
  shift
  rm -rf "$rec" && mkdir "$rec"
  out=$(cd "$proj" && "${wrap[@]}" "${driver[@]}" "${args[@]}" 2>&1) || rc=$?
  last_out=$out
  for text in "$@"; do
    if [[ $text == '!'* ]]; then [[ $out != *"${text:1}"* ]] || ok=false; else [[ $out == *"$text"* ]] || ok=false; fi
  done
  if [[ $rc == "$want" && $ok == true && $out != *Traceback* ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label: exit $rc, want $want and each of [$*] in:"
    printf '%s\n' "$out"
    fails=$((fails + 1))
  fi
}
# java_ran LABEL WANT: the stub did (WANT=yes) or did not (no) run in the last expect
java_ran() {
  local did=no
  [[ ! -e $rec/args ]] || did=yes
  if [[ $did == "$2" ]]; then
    echo "PASS $1"
  else
    echo "FAIL $1: java ran: $did, want $2"
    fails=$((fails + 1))
  fi
}
# silent LABEL: the last expect printed nothing
silent() {
  if [[ -z $last_out ]]; then
    echo "PASS $1"
  else
    echo "FAIL $1: it printed:"
    printf '%s\n' "$last_out"
    fails=$((fails + 1))
  fi
}
# lines LABEL N TEXT: N lines of the last expect's output hold TEXT
lines() {
  local got
  got=$(grep -c -F -- "$3" <<<"$last_out" || :)
  if [[ $got == "$2" ]]; then
    echo "PASS $1"
  else
    echo "FAIL $1: $got lines have '$3', want $2 in:"
    printf '%s\n' "$last_out"
    fails=$((fails + 1))
  fi
}
# present LABEL yes|no FILE...: every FILE (relative to the project) exists, or none does
present() {
  local label=$1 want=$2 file ok=true
  shift 2
  for file in "$@"; do
    if [[ -e $proj/$file ]]; then [[ $want == yes ]] || ok=false; else [[ $want == no ]] || ok=false; fi
  done
  if [[ $ok == true ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label: not every one of $* is there: $want"
    fails=$((fails + 1))
  fi
}
# recorded LABEL WANT FILE: what the stub recorded in FILE is WANT
recorded() {
  if [[ $(cat "$rec/$3" 2>/dev/null) == "$2" ]]; then
    echo "PASS $1"
  else
    echo "FAIL $1: want:"
    printf '%s\n' "$2"
    echo "got:"
    cat "$rec/$3" 2>/dev/null || echo "(nothing recorded)"
    fails=$((fails + 1))
  fi
}

export JAVA_VERSION=25 STUB_OUT='' STUB_ERR='' STUB_RC=0
method='com.example.Clock#fixedForTests(java.time.Instant)'
other='com.example.Repo#unused()'
entry='[[java.unused-methods.accepted]]'
accept() { printf '%s\n' "$entry" "method = \"$1\"" 'reason = "tests set the clock through it"'; } # accept METHOD: its entry
delete_remedy='delete each method with the tests that only call it, or accept it with a [[java.unused-methods.accepted]] entry (method, reason) in devkit.toml; a method only listed methods call is listed too (.devkit/docs/contract.md, "Unused methods")'
stale_remedy='remove the stale entries from devkit.toml'
delete_hint="To fix: $delete_remedy."
stale_hint="To fix: $stale_remedy."
run=("$stub" .) # the usual arguments

# Configuration.
expect "no devkit.toml fails" 1 "${run[@]}" -- "ERROR: no devkit.toml in the project root."
config 'java = ['
expect "a devkit.toml that is not TOML fails" 1 "${run[@]}" -- "ERROR: cannot read devkit.toml:"
config 'java = 1'
expect "java not a table fails" 1 "${run[@]}" -- "ERROR: [java] in devkit.toml must be a table."
config '[java]' 'other = 1'
expect "an unknown key in [java] fails" 1 "${run[@]}" -- "unknown key(s) other; it reads only unused-methods."
config '[java]' 'unused-methods = 1'
expect "unused-methods not a table fails" 1 "${run[@]}" -- "ERROR: [java.unused-methods] in devkit.toml must be a table."
config '[java.unused-methods]' 'other = 1'
expect "an unknown key in [java.unused-methods] fails" 1 "${run[@]}" -- "unknown key(s) other; it reads only accepted."
config '[java.unused-methods]' 'accepted = 1'
expect "accepted not an array fails" 1 "${run[@]}" -- "must be an array of tables"
config '[java.unused-methods]' 'accepted = [1]'
expect "accepted not an array of tables fails" 1 "${run[@]}" -- "must be an array of tables"
config "$entry" "method = \"$method\"" 'reason = "r"' 'other = 1'
expect "an unknown key in an entry fails" 1 "${run[@]}" -- "entry 1 sets unknown key(s) other; it reads only method and reason."
config "$entry" 'reason = "r"'
expect "an entry without a method fails" 1 "${run[@]}" -- "entry 1 needs a method in the form pkg.Class\$Nested#method(java.lang.String,int[])"
config "$entry" 'method = 1' 'reason = "r"'
expect "a method that is no string fails" 1 "${run[@]}" -- "entry 1 needs a method in the form"
config "$(accept "$method")" "$entry" 'method = "com.example.A#f(int, int)"' 'reason = "r"'
expect "a method with a space after a comma fails, the entry numbered" 1 "${run[@]}" -- "entry 2 needs a method in the form" \
  "'com.example.A#f(int, int)'"
config "$entry" 'method = "com.example.A#f"' 'reason = "r"'
expect "a method without parentheses fails" 1 "${run[@]}" -- "entry 1 needs a method in the form"
config "$entry" 'method = "void com.example.A#f()"' 'reason = "r"'
expect "a method with a return type fails" 1 "${run[@]}" -- "entry 1 needs a method in the form"
config "$entry" 'method = "com.example.A#f(int[][)"' 'reason = "r"'
expect "a method with a broken array type fails" 1 "${run[@]}" -- "entry 1 needs a method in the form"
config "$entry" "method = \"$method\""
expect "an entry without a reason fails" 1 "${run[@]}" -- "entry 1 ($method) needs a reason"
config "$entry" "method = \"$method\"" 'reason = 5'
expect "a reason that is no string fails" 1 "${run[@]}" -- "entry 1 ($method) needs a reason"
config "$entry" "method = \"$method\"" 'reason = "  "'
expect "a blank reason fails" 1 "${run[@]}" -- "entry 1 ($method) needs a reason"
config "$(accept "$method")" "$(accept "$method")"
expect "the same method twice fails" 1 "${run[@]}" -- "ERROR: [[java.unused-methods.accepted]] accepts $method twice; remove one entry."
config '[devkit]' 'version = "v0.0.0"'
expect "no [java] table and no finding passes" 0 "${run[@]}" -- "Unused methods: none beyond the 0 accepted in devkit.toml."
config '[java]'
expect "an empty [java] passes" 0 "${run[@]}" -- "Unused methods: none beyond the 0 accepted in devkit.toml."
config '[java.unused-methods]'
expect "no accepted passes" 0 "${run[@]}" -- "Unused methods: none beyond the 0 accepted in devkit.toml."
config '[java.unused-methods]' 'accepted = []'
expect "an empty accepted passes" 0 "${run[@]}" -- "Unused methods: none beyond the 0 accepted in devkit.toml."
config "$(accept "$method")"
STUB_OUT="$method\n" expect "the documented entry parses and is accepted" 0 "${run[@]}" -- \
  "Unused methods: none beyond the 1 accepted in devkit.toml."

# Findings.
config '[devkit]'
STUB_OUT="$method\n" expect "a finding fails with its hint and not the stale one" 1 "${run[@]}" -- \
  "ERROR: no production code calls $method" "$delete_hint" "!$stale_remedy" "!stale"
config "$(accept "$method")"
STUB_OUT="$method\n$other\n" expect "an accepted finding passes beside a new one failing" 1 "${run[@]}" -- \
  "ERROR: no production code calls $other" "$delete_hint" "!calls $method"
lines "a finding gets one To fix line" 1 "To fix:"
config "$(accept "$method")" "$(accept "$other")"
STUB_OUT="$other\n$method\n" expect "accepted findings pass, counted" 0 "${run[@]}" -- \
  "Unused methods: none beyond the 2 accepted in devkit.toml."
STUB_OUT='' expect "a stale entry fails with its hint and not the delete one" 1 "${run[@]}" -- \
  "ERROR: stale [[java.unused-methods.accepted]] entry, not an unused method: $method" \
  "ERROR: stale [[java.unused-methods.accepted]] entry, not an unused method: $other" "$stale_hint" "!delete each method" "!no production code"
lines "a stale entry gets one To fix line" 1 "To fix:"
config "$(accept "$method")"
STUB_OUT="$other\n" expect "a finding plus a stale entry shows all three lines and one To fix line with both remedies" 1 "${run[@]}" -- \
  "ERROR: no production code calls $other" "ERROR: stale [[java.unused-methods.accepted]] entry, not an unused method: $method" \
  "To fix: $delete_remedy; $stale_remedy."
lines "a finding plus a stale entry gets one To fix line" 1 "To fix:"
config '[devkit]'
STUB_OUT="com.example.Zed#z()\ncom.example.Alpha#a()\n" expect "findings are sorted" 1 "${run[@]}" -- \
  "ERROR: no production code calls com.example.Alpha#a()
ERROR: no production code calls com.example.Zed#z()"
# shellcheck disable=SC2016 # a nested class's $ is literal
nested='com.example.Outer$Inner#run()' arrays='com.example.A#f(java.lang.String[],int[][])'
config "$(accept "$nested")" "$(accept "$arrays")" "$(accept "$other")"
STUB_OUT="$nested\n$arrays\n$other" expect "a nested class, arrays and no arguments are accepted spellings, the last line without a newline" 0 \
  "${run[@]}" -- "none beyond the 3 accepted"

# JAVA_VERSION.
config '[devkit]'
for bad in 21 23 abc 2x ''; do
  JAVA_VERSION=$bad expect "JAVA_VERSION '$bad' fails, java not run" 1 "${run[@]}" -- "ERROR: "
  java_ran "JAVA_VERSION '$bad' does not run java" no
done
JAVA_VERSION=23 expect "JAVA_VERSION 23 says why" 1 "${run[@]}" -- "needs JAVA_VERSION 24 or later, not 23" "java.lang.classfile"
wrap=(env -u JAVA_VERSION)
expect "JAVA_VERSION unset fails" 1 "${run[@]}" -- "ERROR: JAVA_VERSION must be a JDK major version"
java_ran "an unset JAVA_VERSION does not run java" no
wrap=()
JAVA_VERSION=24 expect "JAVA_VERSION 24 passes" 0 "${run[@]}" -- "Unused methods: none"
java_ran "JAVA_VERSION 24 runs java" yes

# Modules.
rm -r "$proj/b/target"
expect "a module without its class path file fails, java not run" 1 "$stub" . a b -- "ERROR: module b has no target/devkit/classpath" \
  "the Maven run before this check writes it through the execution unused-methods of maven-dependency-plugin" \
  "Maven does not build the module, or its pom redeclares this execution or sets another build directory." "!mdep.skip"
java_ran "a missing class path file does not run java" no
fresh

# What java gets.
expect "java gets the finder, the absolute module directories in order, no -cp" 0 "$stub" b . a -- "Unused methods: none"
recorded "the arguments" "$root/scripts/java/UnusedMethods.java
$proj/b
$proj
$proj/a" args
recorded "the working directory is devkit's scripts/java" "$root/scripts/java" cwd
# the five JVM option variables, from the one list the parent's targets force
# shellcheck source=SCRIPTDIR/../scripts/lib/forced_args.sh
jvm_vars=$(. "$root/scripts/lib/forced_args.sh" && echo "$jvm_option_vars")
IFS=, read -ra jvm_vars <<<"$jvm_vars"
[[ ${#jvm_vars[@]} -ge 5 ]] || { echo "FAIL jvm_option_vars lists fewer than the five known variables: ${jvm_vars[*]}"; fails=$((fails + 1)); }
for name in "${jvm_vars[@]}"; do export "$name=-Dx"; done
export CLASSPATH=/x JDK_ALTERNATE_VM=/y KEEP=1
expect "java runs with every dropped variable set by the caller" 0 "${run[@]}" -- "Unused methods: none"
unset CLASSPATH JDK_ALTERNATE_VM KEEP "${jvm_vars[@]}"
for name in CLASSPATH JDK_ALTERNATE_VM "${jvm_vars[@]}"; do
  if grep -q "^$name=" "$rec/env"; then
    echo "FAIL java gets $name"
    fails=$((fails + 1))
  else
    echo "PASS java does not get $name"
  fi
done
if grep -qx 'KEEP=1' "$rec/env" && grep -q '^PATH=' "$rec/env"; then
  echo "PASS java gets the other variables"
else
  echo "FAIL java gets the other variables (KEEP, PATH)"
  fails=$((fails + 1))
fi

# Modules below the project root that the caller did not list: read after the given ones, sorted, each once.
# The walk skips node_modules, .git, target, and a directory with a .git entry (a file, as in a git worktree, or
# a directory), and follows no symbolic link.
config '[devkit]'
plant c d/e node_modules/x target/inner nested nested/deep clone a/target/inner
mkdir -p "$proj/clone/.git" "$work/outside/target/devkit"
: >"$proj/nested/.git" && : >"$work/outside/target/devkit/classpath"
ln -s "$work/outside" "$proj/link"
expect "the unlisted modules follow the given ones, sorted, each once, also when a given one is written ./a" 0 "$stub" d/e ./a -- \
  "Modules read: ./a, ., b."
recorded "the finder gets the given modules, then the other ones sorted, and none of the places the walk skips" \
  "$root/scripts/java/UnusedMethods.java
$proj/d/e
$proj/a
$proj
$proj/b
$proj/c" args
fresh
plant real && ln -s real "$proj/alias"
expect "a given module that is a link to a listed one is read once" 0 "$stub" alias -- "Modules read: ., a, b."
recorded "a link given as a module and its target are one directory" "$root/scripts/java/UnusedMethods.java
$proj/alias
$proj
$proj/a
$proj/b" args
fresh

# A module with sources but no compiled class is not checked; the others are named.
mkdir -p "$proj/a/src/main/java/p" "$proj/b/src/main/java/p" "$proj/s/src/main/java/p" "$proj/s/target/classes"
: >"$proj/a/src/main/java/p/A.java" && : >"$proj/b/src/main/java/p/package-info.java" && : >"$proj/s/src/main/java/p/module-info.java"
rm "$proj/a/target/classes/p/C.class" "$proj/b/target/classes/p/C.class"
plant s && : >"$proj/s/target/classes/package-info.class"
expect "a module with sources and no class is not checked, and not one with only package-info.java or module-info.java" 0 "$stub" . a b s -- \
  "Not checked: module a has sources but no compiled class (<skipMain>?)." "Modules read: ." "!Not checked: module b" \
  "!Not checked: module s" "!Not checked: module ."
expect "a module found by the walk is checked too" 0 "$stub" . -- "Not checked: module a has" "Modules read: ."
recorded "the finder still gets the module without a class" "$root/scripts/java/UnusedMethods.java
$proj
$proj/a
$proj/b
$proj/s" args
STUB_OUT="$method\n" expect "the line is printed beside a failure" 1 "$stub" . a -- \
  "Not checked: module a has sources but no compiled class (<skipMain>?)." "ERROR: no production code calls $method"
mkdir -p "$proj/a/target/classes/p" && : >"$proj/a/target/classes/p/package-info.class"
expect "a class file that is only package-info.class is no class" 0 "$stub" . -- "Not checked: module a has" "Modules read: ."
rm "$proj/target/classes/p/C.class"
expect "a pass with no compiled class says nothing was checked" 0 "$stub" . -- \
  "Unused methods: no module has a compiled class, so nothing was checked." "!Modules read" "!none beyond"
config "$(accept "$method")"
expect "a stale entry fails when no module has a class" 1 "$stub" . -- "ERROR: stale [[java.unused-methods.accepted]] entry" \
  "To fix: $stale_remedy."
config '[devkit]'
fresh
expect "the pass line lists the modules with a class, given ones first" 0 "$stub" b . -- \
  "Unused methods: none beyond the 0 accepted in devkit.toml. Modules read: b, ., a."

# --prepare: the entries and JAVA_VERSION as the final run checks them, then every class path file of the given and
# the unlisted modules goes, and nothing is printed.
plant c d/e node_modules/x nested clone/sub nested/deep a/target/inner
mkdir -p "$proj/clone/.git" && : >"$proj/nested/.git"
files=(target/devkit/classpath a/target/devkit/classpath b/target/devkit/classpath c/target/devkit/classpath d/e/target/devkit/classpath)
expect "--prepare passes" 0 --prepare . a --
silent "--prepare prints nothing"
present "--prepare deletes the files of the given modules and of every other one" no "${files[@]}"
present "--prepare leaves the places the walk skips alone" yes node_modules/x/target/devkit/classpath nested/target/devkit/classpath \
  clone/sub/target/devkit/classpath nested/deep/target/devkit/classpath a/target/inner/target/devkit/classpath
expect "--prepare of a module without a file passes" 0 --prepare ./a x --
silent "--prepare of a module without a file prints nothing"
fresh
config 'java = ['
expect "--prepare fails on a malformed devkit.toml" 1 --prepare . a -- "ERROR: cannot read devkit.toml:"
present "--prepare deletes nothing after a bad devkit.toml" yes "${files[@]:0:3}"
config "$entry" 'method = "com.example.A#f"' 'reason = "r"'
expect "--prepare fails on a malformed entry" 1 --prepare . -- "entry 1 needs a method in the form"
present "--prepare deletes nothing after a bad entry" yes "${files[@]:0:3}"
config '[devkit]'
JAVA_VERSION=23 expect "--prepare fails on a JAVA_VERSION below 24" 1 --prepare . -- "needs JAVA_VERSION 24 or later, not 23"
JAVA_VERSION=abc expect "--prepare fails on a JAVA_VERSION that is no number" 1 --prepare . -- "ERROR: JAVA_VERSION must be a JDK major version"
present "--prepare deletes nothing after a bad JAVA_VERSION" yes "${files[@]:0:3}"
rm "$proj/devkit.toml"
expect "--prepare fails without devkit.toml" 1 --prepare . -- "ERROR: no devkit.toml in the project root."
present "--prepare deletes nothing without devkit.toml" yes "${files[@]:0:3}"
config '[devkit]'
if [[ $(id -u) != 0 ]]; then # root reads and writes everywhere
  chmod a-w "$proj/a/target/devkit"
  expect "--prepare fails on a file it cannot delete, naming it" 1 --prepare . a -- "ERROR: cannot delete a/target/devkit/classpath:"
  chmod u+w "$proj/a/target/devkit"
  mkdir "$proj/volume" && chmod a-rwx "$proj/volume"
  expect "--prepare passes over a directory it cannot read" 0 --prepare . --
  silent "--prepare says nothing of a directory it cannot read"
  plant . a b
  expect "the final run passes over a directory it cannot read" 0 "$stub" . -- "Modules read: ., a, b."
  chmod u+rwx "$proj/volume"
  chmod a-rx "$proj/a/target/classes/p"
  expect "a class directory it cannot read fails, naming it" 1 "$stub" . -- "ERROR: cannot read the directory a/target/classes/p:"
  chmod u+rx "$proj/a/target/classes/p"
fi
fresh

# java's output and failures.
STUB_RC=3 STUB_ERR=$'finder broke\nsecond line' expect "a failing java fails with its status and stderr" 1 "${run[@]}" -- \
  "ERROR: the unused methods finder failed (exit 3). It reported:
    finder broke
    second line"
STUB_RC=3 expect "a failing java without output says nothing" 1 "${run[@]}" -- "(exit 3). It reported:
    nothing"
STUB_OUT="$method\nnot a method\n" expect "a junk line fails, named" 1 "${run[@]}" -- \
  "ERROR: the unused methods finder printed a line that is not a method: 'not a method'"
STUB_OUT="$method\n\n$other\n" expect "a blank line fails" 1 "${run[@]}" -- "printed a line that is not a method: ''"
STUB_OUT="$other\n\n" expect "a trailing blank line fails" 1 "${run[@]}" -- "printed a line that is not a method: ''"
STUB_OUT='com.example.A#f(int, int)\n' expect "a method with a space fails" 1 "${run[@]}" -- "printed a line that is not a method"
STUB_OUT='com.example.A#f\n' expect "a method without parentheses fails" 1 "${run[@]}" -- "printed a line that is not a method"
STUB_OUT='int com.example.A#f()\n' expect "a method with a return type fails" 1 "${run[@]}" -- "printed a line that is not a method"
STUB_OUT="$method \n" expect "a method with a trailing space fails" 1 "${run[@]}" -- "printed a line that is not a method"
STUB_OUT="$method\r\n" expect "a method with a carriage return fails" 1 "${run[@]}" -- "printed a line that is not a method"
STUB_OUT="com.example.A#f()\0377\n" expect "output that is not UTF-8 fails without a traceback" 1 "${run[@]}" -- \
  "ERROR: the unused methods finder printed output that is not UTF-8"
STUB_ERR='warning: ignored' expect "stderr of a successful run is ignored" 0 "${run[@]}" -- "Unused methods: none" "!warning"
expect "a java that is not found fails" 1 "$work/nowhere/java" . -- "ERROR: cannot find the java command '$work/nowhere/java'."
PATH=$work/bin:$PATH expect "a bare java is found on PATH" 0 java . -- "Unused methods: none"
recorded "a bare java gets the same arguments, the unlisted modules after the given one" "$root/scripts/java/UnusedMethods.java
$proj
$proj/a
$proj/b" args
expect "a relative java path works from the project" 0 ../bin/java . -- "Unused methods: none"
java_ran "a relative java path runs java" yes
expect "a usage error exits 2" 2 -- "usage: unused_methods.py JAVA MODULE..."
expect "a java without a module exits 2" 2 "$stub" -- "usage: unused_methods.py JAVA MODULE..."
expect "--prepare without a module exits 2" 2 --prepare -- "usage: unused_methods.py"

# The timeout: 1 second here instead of the script's 300, set where the tests (not a user) can.
driver=(python3 -I -B -c 'import sys; sys.path.insert(0, sys.argv.pop(1)); import unused_methods; unused_methods.TIMEOUT = 1; unused_methods.main()'
  "$root/scripts/java")
expect "a java past the timeout fails" 1 "$work/hangs" . -- "ERROR: the unused methods finder did not finish within 1 seconds; it was killed."
driver=(python3 -I "$root/scripts/java/unused_methods.py")
gone() { # gone PID: PID has exited within 2 seconds; a zombie counts, as a container's PID 1 may never reap it
  for _ in {1..10}; do
    kill -0 "$1" 2>/dev/null && [[ $(ps -o stat= -p "$1") != Z* ]] || return 0
    sleep 0.2
  done
  return 1
}
if gone "$(cat "$work/child")"; then
  echo "PASS the timeout kills java's children too"
else
  echo "FAIL the timeout kills java's children too: pid $(cat "$work/child") still runs"
  fails=$((fails + 1))
fi

[[ $fails == 0 ]]
