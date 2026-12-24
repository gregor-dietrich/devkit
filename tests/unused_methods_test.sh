#!/usr/bin/env bash
# Tests for scripts/java/unused_methods.py, scripts/java/tool_named_annotations.py
# and scripts/java/nullaway_packages.py with a stub java (the shell part has no
# JDK): a shell script that records the arguments, working directory,
# environment and stdin it ran with and prints what the case wants. A temp
# project with devkit.toml written per case and three modules ("." plus a and
# b), each with its target/devkit/classpath and a compiled class (fresh rebuilds
# them).
# The tool-named annotations and NullAway packages runners read the same project but not devkit.toml, which the
# former's section removes.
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
  printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"%s/args"\npwd -P >"%s/cwd"\nenv >"%s/env"\ncat >"%s/stdin"\n' "$rec" "$rec" "$rec" "$rec"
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
# raw_free LABEL CHAR...: the last expect's output holds none of the characters
raw_free() {
  local label=$1 char
  shift
  for char in "$@"; do
    if [[ $last_out == *"$char"* ]]; then
      echo "FAIL $label: it holds a raw ${char@Q}"
      fails=$((fails + 1))
      return
    fi
  done
  echo "PASS $label"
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
delete_remedy='delete each method with the tests that only call it, or accept it with a [[java.unused-methods.accepted]] entry (method, reason) in devkit.toml; a method only listed methods call is listed too and needs no entry once its caller has one (.devkit/docs/contract.md, "Unused methods")'
stale_remedy='remove the stale and unneeded entries from devkit.toml'
delete_hint="To fix: $delete_remedy."
stale_hint="To fix: $stale_remedy."
run=("$stub" .) # the usual arguments
unseen=$'\xe2\x80\x8b' escaped="\\u200b" # a zero-width space, as a paste brings one, and how it is printed

# Configuration.
expect "no devkit.toml fails" 1 "${run[@]}" -- "ERROR: no devkit.toml in the project root."
config 'java = ['
expect "a devkit.toml that is not TOML fails" 1 "${run[@]}" -- "ERROR: cannot read devkit.toml:"
config 'java = 1'
expect "java not a table fails" 1 "${run[@]}" -- "ERROR: [java] in devkit.toml must be a table."
config '[java]' 'other = 1'
expect "an unknown key in [java] fails" 1 "${run[@]}" -- "unknown key(s) other; it reads only audit and unused-methods."
config '[java]' '"x\ty" = 1'
expect "an unknown key in [java] is printed with its control characters escaped" 1 "${run[@]}" -- 'unknown key(s) x\ty; it reads only audit and unused-methods.'
config '[java.unused-methods]' '"x\ty" = 1'
expect "an unknown key in [java.unused-methods] is printed with its control characters escaped" 1 "${run[@]}" -- 'unknown key(s) x\ty; it reads only accepted.'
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
config "$entry" "method = \"$method\"" 'reason = "r"' '"x\ty" = 1'
expect "an unknown key in an entry is printed with its control characters escaped" 1 "${run[@]}" -- 'entry 1 sets unknown key(s) x\ty; it reads only method and reason.'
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
config "$entry" "method = \"p.A#f$unseen()\""
expect "the method of an entry without a reason is printed escaped" 1 "${run[@]}" -- "entry 1 (p.A#f$escaped()) needs a reason"
raw_free "the line on the missing reason holds no raw character" "$unseen"
config "$(accept "p.A#f$unseen()")" "$(accept "p.A#f$unseen()")"
expect "a method accepted twice is printed escaped" 1 "${run[@]}" -- "accepts p.A#f$escaped() twice"
raw_free "the line on the method accepted twice holds no raw character" "$unseen"
config '[devkit]' 'version = "v0.0.0"'
expect "no [java] table and no finding passes" 0 "${run[@]}" -- "Unused methods: none beyond the 0 accepted in devkit.toml."
config '[java]'
expect "an empty [java] passes" 0 "${run[@]}" -- "Unused methods: none beyond the 0 accepted in devkit.toml."
config '[java.audit]' 'skipped = []'
expect "a [java.audit] table beside is not this check's concern" 0 "${run[@]}" -- "Unused methods: none beyond the 0 accepted in devkit.toml."
config '[java.unused-methods]'
expect "no accepted passes" 0 "${run[@]}" -- "Unused methods: none beyond the 0 accepted in devkit.toml."
config '[java.unused-methods]' 'accepted = []'
expect "an empty accepted passes" 0 "${run[@]}" -- "Unused methods: none beyond the 0 accepted in devkit.toml."
config "$(accept "$method")"
expect "the documented entry parses and is accepted" 0 "${run[@]}" -- \
  "Unused methods: none beyond the 1 accepted in devkit.toml."
recorded "the accepted method reaches the finder on stdin" "$method" stdin

# Findings.
config '[devkit]'
STUB_OUT="$method\n" expect "a finding fails with its hint and not the stale one" 1 "${run[@]}" -- \
  "ERROR: no production code reaches $method" "$delete_hint" "!$stale_remedy" "!stale"
if [[ -e $rec/stdin && ! -s $rec/stdin ]]; then
  echo "PASS with no entries the finder's stdin is empty"
else
  echo "FAIL with no entries the finder's stdin is empty"
  fails=$((fails + 1))
fi
STUB_OUT=$'p.A#f\x1b()\n' expect "a non-printable character in a method's name is printed escaped" 1 "${run[@]}" -- \
  'ERROR: no production code reaches p.A#f\x1b()'
raw_free "the output holds no raw escape" $'\x1b'
lines "a finding gets one To fix line" 1 "To fix:"
umlaut='com.example.Clock#grüße()'
config "$(accept "$other")" "$(accept "$method")" "$(accept "$umlaut")"
expect "accepted methods pass, counted" 0 "${run[@]}" -- "Unused methods: none beyond the 3 accepted in devkit.toml."
recorded "the finder's stdin holds the accepted methods, one per line, a non-ASCII one as UTF-8" \
  "$method
$umlaut
$other" stdin
STUB_OUT="stale $method\nstale $other\n" expect "a stale entry fails with its hint and not the delete one" 1 "${run[@]}" -- \
  "ERROR: stale [[java.unused-methods.accepted]] entry, not an unused method: $method" \
  "ERROR: stale [[java.unused-methods.accepted]] entry, not an unused method: $other" "$stale_hint" "!delete each method" "!no production code"
lines "a stale entry gets one To fix line" 1 "To fix:"
STUB_OUT="unneeded $method\n" expect "an unneeded entry fails with its hint and not the delete one" 1 "${run[@]}" -- \
  "ERROR: unneeded [[java.unused-methods.accepted]] entry, another accepted method reaches it: $method" "$stale_hint" \
  "!delete each method" "!no production code" "!ERROR: stale"
lines "an unneeded entry gets one To fix line" 1 "To fix:"
config "$(accept "$method")" "$(accept "$umlaut")"
STUB_OUT="$other\nstale $method\nunneeded $umlaut\n" expect "a finding, a stale and an unneeded entry show all three lines and one To fix line with both remedies" 1 "${run[@]}" -- \
  "ERROR: no production code reaches $other" "ERROR: stale [[java.unused-methods.accepted]] entry, not an unused method: $method" \
  "ERROR: unneeded [[java.unused-methods.accepted]] entry, another accepted method reaches it: $umlaut" \
  "To fix: $delete_remedy; $stale_remedy."
lines "the three kinds give three ERROR lines" 3 "ERROR:"
lines "the three kinds get one To fix line" 1 "To fix:"
STUB_OUT="gone $method\n" expect "a line with an unknown marker is not a method" 1 "${run[@]}" -- \
  "ERROR: the unused methods finder printed a line that is not a method: 'gone $method'"
config '[devkit]'
STUB_OUT=$'stale p.A#f\x1b()\nunneeded p.A#g\x1b()\n' expect "a non-printable character in an entry's method is printed escaped" 1 "${run[@]}" -- \
  'not an unused method: p.A#f\x1b()' 'reaches it: p.A#g\x1b()'
raw_free "the output on the entries holds no raw escape" $'\x1b'
STUB_OUT="com.example.Zed#z()\ncom.example.Alpha#a()\n" expect "findings keep the finder's order" 1 "${run[@]}" -- \
  "ERROR: no production code reaches com.example.Zed#z()
ERROR: no production code reaches com.example.Alpha#a()"
# shellcheck disable=SC2016 # a nested class's $ is literal
nested='com.example.Outer$Inner#run()' arrays='com.example.A#f(java.lang.String[],int[][])'
config "$(accept "$nested")" "$(accept "$arrays")" "$(accept "$other")"
STUB_OUT="stale $nested\nstale $arrays\nstale $other" expect "a nested class, arrays and no arguments are accepted spellings, the last line without a newline" 1 \
  "${run[@]}" -- "unused method: $nested" "unused method: $arrays" "unused method: $other"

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
  "Maven does not build the module, or its pom inherits no devkit parent, redeclares this execution or sets another build directory." "!mdep.skip"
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
  "Not checked for unused methods: module a has sources but no compiled class (<skipMain>, or an output directory other than target/classes?)." "Modules read: ." "!Not checked for unused methods: module b" \
  "!Not checked for unused methods: module s" "!Not checked for unused methods: module ."
expect "a module found by the walk is checked too" 0 "$stub" . -- "Not checked for unused methods: module a has" "Modules read: ."
recorded "the finder still gets the module without a class" "$root/scripts/java/UnusedMethods.java
$proj
$proj/a
$proj/b
$proj/s" args
STUB_OUT="$method\n" expect "the line is printed beside a failure" 1 "$stub" . a -- \
  "Not checked for unused methods: module a has sources but no compiled class (<skipMain>, or an output directory other than target/classes?)." "ERROR: no production code reaches $method"
mkdir -p "$proj/a/target/classes/p" && : >"$proj/a/target/classes/p/package-info.class"
expect "a class file that is only package-info.class is no class" 0 "$stub" . -- "Not checked for unused methods: module a has" "Modules read: ."
rm "$proj/target/classes/p/C.class"
expect "a pass with no compiled class says nothing was checked" 0 "$stub" . -- \
  "Unused methods: no module has a compiled class, so nothing was checked." "!Modules read" "!none beyond"
config "$(accept "$method")"
STUB_OUT="stale $method\n" expect "a stale entry fails when no module has a class" 1 "$stub" . -- "ERROR: stale [[java.unused-methods.accepted]] entry" \
  "To fix: $stale_remedy."
config '[devkit]'
fresh
expect "the pass line lists the modules with a class, given ones first" 0 "$stub" b . -- \
  "Unused methods: none beyond the 0 accepted in devkit.toml. Modules read: b, ., a."
# A module directory's name is printed escaped: r has a class, s sources only, n neither, and d a directory for a class path file.
plant "r$unseen" "s$unseen"
mkdir -p "$proj/r$unseen/target/classes" "$proj/s$unseen/src/main/java" "$proj/n$unseen" "$proj/d$unseen/target/devkit/classpath"
: >"$proj/r$unseen/target/classes/C.class" && : >"$proj/s$unseen/src/main/java/C.java"
expect "module names are printed escaped on a pass" 0 "${run[@]}" -- "module s$escaped has sources" "Modules read: ., a, b, r$escaped."
raw_free "the output of a pass holds no raw character" "$unseen"
expect "the name of a module without its class path file is printed escaped" 1 "$stub" "n$unseen" -- "module n$escaped has no target/devkit/classpath"
raw_free "the line on the missing class path file holds no raw character" "$unseen"
expect "--prepare prints the name of a file it cannot delete escaped" 1 --prepare "d$unseen" -- "cannot delete d$escaped/target/devkit/classpath:"
raw_free "the line on the file it cannot delete holds no raw character" "$unseen"
if [[ $(id -u) != 0 ]]; then # root reads everywhere
  chmod a-rx "$proj/r$unseen/target/classes"
  expect "the name of a directory it cannot read is printed escaped" 1 "${run[@]}" -- "cannot read the directory r$escaped/target/classes:"
  raw_free "the line on the directory it cannot read holds no raw character" "$unseen"
  chmod u+rx "$proj/r$unseen/target/classes"
fi
fresh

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
driver=(python3 -I -B -c 'import sys; sys.path.insert(0, sys.argv.pop(1)); import java_program, unused_methods; java_program.TIMEOUT = 1; unused_methods.main()'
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

# The tool-named annotations runner: the program's lines are TOOL TAB PLACE TAB ANNOTATION TAB REPEATED.
driver=(python3 -I "$root/scripts/java/tool_named_annotations.py")
fresh
rm "$proj/devkit.toml"
sb_direct=$'SpotBugs\tclass p.A\tdep.Base$SuppressWarnings\t'
sb_box=$'SpotBugs\tmethod p.A#f()\tdep.BulkSuppressWarnings\tdep.Bulk'
na_box=$'NullAway\tfield p.A#g\tdep.NullUnmarked\tdep.Unmark'
jc_box=$'JaCoCo\tclass p.B\tdep.CoverageGenerated\tdep.Cov'
tn_fix="To fix: remove the annotation, or use a repeated one only once; suppress a single SpotBugs finding with SpotBugs' own @SuppressFBWarnings and its bug type (.devkit/docs/contract.md, \"Tool-named annotations\")."
run=("$stub" .)
expect "tool-named: no finding passes, naming every module with a class" 0 "${run[@]}" -- "Tool-named annotations: none. Modules read: ., a, b."
recorded "tool-named: java gets the program and the absolute module directories" "$root/scripts/java/ToolNamedAnnotations.java
$proj
$proj/a
$proj/b" args
# shellcheck disable=SC2016 # the messages hold a literal $
STUB_OUT="$sb_direct\n" expect "tool-named: a direct SpotBugs finding fails" 1 "${run[@]}" -- \
  'ERROR: class p.A carries dep.Base$SuppressWarnings: SpotBugs honours an annotation of that name as its own suppression' "$tn_fix"
STUB_OUT="$sb_box\n" expect "tool-named: a SpotBugs container names the repeated annotation" 1 "${run[@]}" -- \
  'ERROR: method p.A#f() carries dep.BulkSuppressWarnings, the container javac writes for the repeated @dep.Bulk: SpotBugs honours an annotation of that name as its own suppression'
STUB_OUT="$na_box\n" expect "tool-named: a NullAway container fails" 1 "${run[@]}" -- \
  'ERROR: field p.A#g carries dep.NullUnmarked, the container javac writes for the repeated @dep.Unmark: NullAway honours an annotation of that name'
STUB_OUT="$jc_box\n" expect "tool-named: a JaCoCo container fails" 1 "${run[@]}" -- \
  'ERROR: class p.B carries dep.CoverageGenerated, the container javac writes for the repeated @dep.Cov: JaCoCo leaves that code out of the coverage check'
# shellcheck disable=SC2016 # the messages hold a literal $
STUB_OUT="$sb_box\n$jc_box\n$sb_direct\n$na_box\n" expect "tool-named: findings keep the program's order and get one To fix line" 1 "${run[@]}" -- \
  "$(printf '%s\n' 'ERROR: method p.A#f() carries dep.BulkSuppressWarnings, the container javac writes for the repeated @dep.Bulk: SpotBugs honours an annotation of that name as its own suppression' \
    'ERROR: class p.B carries dep.CoverageGenerated, the container javac writes for the repeated @dep.Cov: JaCoCo leaves that code out of the coverage check' \
    'ERROR: class p.A carries dep.Base$SuppressWarnings: SpotBugs honours an annotation of that name as its own suppression' \
    'ERROR: field p.A#g carries dep.NullUnmarked, the container javac writes for the repeated @dep.Unmark: NullAway honours an annotation of that name')" "!Tool-named annotations: none"
lines "tool-named: findings get one To fix line" 1 "To fix:"
STUB_OUT=$'SpotBugs\tmethod p.A#f()\tdep.SuppressFBWarnings\t\n' expect "tool-named: a scalar SuppressFBWarnings says its value is no array" 1 "${run[@]}" -- \
  'ERROR: method p.A#f() carries dep.SuppressFBWarnings, whose value is not an array, so that it names no bug type: SpotBugs honours an annotation of that name as its own suppression'
STUB_OUT='SpotBugs\tclass p.A\tdep.X\rY\t\n' expect "tool-named: a carriage return in the annotation is printed escaped" 1 "${run[@]}" -- \
  'ERROR: class p.A carries dep.X\rY: SpotBugs honours'
raw_free "tool-named: the output holds no raw carriage return" $'\r'
STUB_OUT="not a finding\n" expect "tool-named: a junk line fails, named" 1 "${run[@]}" -- \
  "ERROR: the tool-named annotations program printed a line that is not a finding: 'not a finding'"
STUB_OUT=$'Other\tclass p.A\tx.Y\t\n' expect "tool-named: an unknown tool fails" 1 "${run[@]}" -- "printed a line that is not a finding"
STUB_OUT=$'SpotBugs\tclass p.A\tx.Y\n' expect "tool-named: too few fields fail" 1 "${run[@]}" -- "printed a line that is not a finding"
STUB_OUT=$'SpotBugs\tclass p.A\tx.Y\t\tz\n' expect "tool-named: too many fields fail" 1 "${run[@]}" -- "printed a line that is not a finding"
STUB_OUT=$'SpotBugs\t\tx.Y\t\n' expect "tool-named: an empty place fails" 1 "${run[@]}" -- "printed a line that is not a finding"
STUB_OUT=$'SpotBugs\tclass p.A\t\t\n' expect "tool-named: an empty annotation fails" 1 "${run[@]}" -- "printed a line that is not a finding"
STUB_OUT="\n" expect "tool-named: a blank line fails" 1 "${run[@]}" -- "printed a line that is not a finding: ''"
STUB_RC=3 STUB_ERR='program broke' expect "tool-named: a failing program is reported with its stderr" 1 "${run[@]}" -- \
  "ERROR: the tool-named annotations program failed (exit 3). It reported:
    program broke"
STUB_RC=3 STUB_ERR=$'broke\x1b[31m\nsecond\rline' expect "tool-named: non-printable characters of a failing program's stderr are escaped, its lines kept" 1 "${run[@]}" -- \
  'It reported:
    broke\x1b[31m
    second\rline'
raw_free "tool-named: the stderr holds no raw escape or carriage return" $'\x1b' $'\r'

# Which modules: without --only the unlisted ones with a class path file too, with it exactly the given ones.
plant c && mkdir -p "$proj/c/target/classes" && : >"$proj/c/target/classes/C.class"
expect "tool-named: the unlisted modules are read too" 0 "$stub" a -- "Modules read: a, ., b, c."
recorded "tool-named: the program gets the given module, then the unlisted ones" "$root/scripts/java/ToolNamedAnnotations.java
$proj/a
$proj
$proj/b
$proj/c" args
expect "tool-named: --only reads the given modules alone" 0 --only "$stub" a -- "Modules read: a."
recorded "tool-named: --only passes the given module alone" "$root/scripts/java/ToolNamedAnnotations.java
$proj/a" args
mkdir -p "$proj/r$unseen/target/classes" && : >"$proj/r$unseen/target/classes/C.class"
expect "tool-named: a module's name is printed escaped on a pass" 0 --only "$stub" "r$unseen" -- "Modules read: r$escaped."
raw_free "tool-named: the pass line holds no raw character" "$unseen"
expect "tool-named: --only keeps the order of the given modules" 0 --only "$stub" b . -- "Modules read: b, ."
fresh
rm -r "$proj/b/target/devkit"
expect "tool-named: a module without target/devkit/classpath is read" 0 "$stub" . b -- "Modules read: ., b, a."
expect "tool-named: --only reads a module without target/devkit/classpath" 0 --only "$stub" b -- "Modules read: b."
fresh

# What counts as a compiled class and as sources.
mkdir -p "$proj/a/src/main/java/p" "$proj/b/src/main/java/p" "$proj/s/target/classes" "$proj/m/src/main/java/p" "$proj/m/target/classes"
rm "$proj/a/target/classes/p/C.class" "$proj/b/target/classes/p/C.class"
: >"$proj/a/src/main/java/p/A.java" && : >"$proj/b/src/main/java/p/package-info.java" && : >"$proj/m/src/main/java/p/module-info.java"
: >"$proj/s/target/classes/package-info.class" && : >"$proj/m/target/classes/module-info.class"
plant s m
expect "tool-named: sources without a compiled class are named, a package-info.class alone is read, a module-info.class alone is not" 0 "$stub" . a b s m -- \
  "Not checked for tool-named annotations: module a has sources but no compiled class (<skipMain>, or an output directory other than target/classes?)." \
  "Not checked for tool-named annotations: module b has sources but no compiled class (<skipMain>, or an output directory other than target/classes?)." "Modules read: ., s." \
  "!Not checked for tool-named annotations: module s" "!Not checked for tool-named annotations: module m" \
  "!Not checked for tool-named annotations: module ."
STUB_OUT="$sb_direct\n" expect "tool-named: the Not checked line is printed beside a failure" 1 "$stub" a -- \
  "Not checked for tool-named annotations: module a has" "ERROR: class p.A carries"
fresh
rm "$proj"/{,a/,b/}target/classes/p/C.class
expect "tool-named: no compiled class says nothing was checked" 0 "${run[@]}" -- \
  "Tool-named annotations: no module has a compiled class, so nothing was checked." "!Modules read"

# JAVA_VERSION, usage, java.
fresh
JAVA_VERSION=23 expect "tool-named: JAVA_VERSION 23 fails naming the check" 1 "${run[@]}" -- \
  "ERROR: the tool-named annotations check needs JAVA_VERSION 24 or later, not 23"
java_ran "tool-named: JAVA_VERSION 23 does not run java" no
JAVA_VERSION=24 expect "tool-named: JAVA_VERSION 24 passes" 0 "${run[@]}" -- "Tool-named annotations: none"
expect "tool-named: a java that is not found fails" 1 "$work/nowhere/java" . -- "ERROR: cannot find the java command '$work/nowhere/java'."
expect "tool-named: no argument exits 2" 2 -- "usage: tool_named_annotations.py [--only] JAVA MODULE..."
expect "tool-named: a java without a module exits 2" 2 "$stub" -- "usage: tool_named_annotations.py [--only] JAVA MODULE..."
expect "tool-named: --only alone exits 2" 2 --only -- "usage: tool_named_annotations.py"
expect "tool-named: --only and a java without a module exits 2" 2 --only "$stub" -- "usage: tool_named_annotations.py"
java_ran "tool-named: a usage error does not run java" no

# The NullAway packages runner: the program's lines are MODULE_DIR TAB CLASS.
driver=(python3 -I "$root/scripts/java/nullaway_packages.py")
# packages VALUE MODULE...: each MODULE's nullaway-packages.txt holds VALUE, and $np_args as its error-prone.extra.args
np_args=
packages() {
  local module
  for module in "${@:2}"; do printf '%s\n%s\n' "$1" "$np_args" >"$proj/$module/target/devkit/nullaway-packages.txt"; done
}
# listed MODULE_DIR CLASS...: the program's output (for STUB_OUT) naming each CLASS of the module
listed() {
  local class
  for class in "${@:2}"; do printf '%s\t%s\\n' "$1" "$class"; done
}
fresh
packages t . a b
np_pass="NullAway's packages: every class is in one or @NullMarked."
np_fix="To fix an unchecked class: add its package to <nullaway.annotated.packages> of the module's pom (a value there replaces the inherited one, by default \${project.groupId}, so keep its entries), move the class to a package named there, or mark it @NullMarked; then run make clean once and fix what NullAway reports. To leave packages out while adopting NullAway, name them there too and add -XepOpt:NullAway:UnannotatedSubPackages=<package>[,<package>...] to <error-prone.extra.args>, which leaves out every package below each too: exclude none above a package that is to stay checked (.devkit/docs/contract.md, \"NullAway's packages\")."
expect "nullaway-packages: no listed class passes, naming every module with a class" 0 "${run[@]}" -- "$np_pass Modules read: ., a, b."
recorded "nullaway-packages: java gets the program and the absolute module directories" "$root/scripts/java/UnmarkedClasses.java
$proj
$proj/a
$proj/b" args
STUB_OUT=$(listed "$proj" t.A t.sub.B) expect "nullaway-packages: a class in a named package and in a subpackage passes" 0 "${run[@]}" -- "$np_pass"
STUB_OUT=$(listed "$proj" tt.A) expect "nullaway-packages: a package that shares only the letters fails" 1 "${run[@]}" -- \
  "ERROR: module .: NullAway does not check package tt (class tt.A): nullaway.annotated.packages is t, and the class is not @NullMarked"
packages t,u.v a
STUB_OUT=$(listed "$proj/a" t.A u.v.B) expect "nullaway-packages: either of two entries passes a class" 0 "${run[@]}" -- "$np_pass"
STUB_OUT=$(listed "$proj/a" u.A) expect "nullaway-packages: the parent of an entry is not named" 1 "${run[@]}" -- \
  "ERROR: module a: NullAway does not check package u (class u.A): nullaway.annotated.packages is t,u.v,"
packages t a
STUB_OUT=$(listed "$proj/a" u.A) expect "nullaway-packages: a class outside fails with the module, package, value and fix" 1 "${run[@]}" -- \
  "ERROR: module a: NullAway does not check package u (class u.A): nullaway.annotated.packages is t, and the class is not @NullMarked
$np_fix" "!$np_pass"
STUB_OUT=$(listed "$proj/a" u.B u.sub.C u.A) expect "nullaway-packages: one ERROR per package, in the program's order" 1 "${run[@]}" -- \
  "ERROR: module a: NullAway does not check package u (2 classes, such as u.B): nullaway.annotated.packages is t, and the classes are not @NullMarked
ERROR: module a: NullAway does not check package u.sub (class u.sub.C): nullaway.annotated.packages is t, and the class is not @NullMarked
$np_fix"
lines "nullaway-packages: findings get one To fix line" 1 "To fix an unchecked class:"
packages u b
STUB_OUT=$(listed "$proj/a" u.A t.A)$(listed "$proj/b" u.A t.A) expect "nullaway-packages: each module is held to its own value" 1 "${run[@]}" -- \
  "ERROR: module a: NullAway does not check package u (class u.A): nullaway.annotated.packages is t," \
  "ERROR: module b: NullAway does not check package t (class t.A): nullaway.annotated.packages is u,"
lines "nullaway-packages: two modules give two ERRORs" 2 "ERROR:"
STUB_OUT=$(listed "$proj" Bare) expect "nullaway-packages: the unnamed package fails" 1 "${run[@]}" -- \
  "ERROR: module .: NullAway does not check the unnamed package (class Bare): nullaway.annotated.packages is t,"
packages '' .
STUB_OUT=$(listed "$proj" Bare t.A) expect "nullaway-packages: an empty value names no package, the unnamed one included" 1 "${run[@]}" -- \
  "ERROR: module .: NullAway does not check the unnamed package (class Bare): nullaway.annotated.packages is empty, and the class is not @NullMarked" \
  "ERROR: module .: NullAway does not check package t (class t.A): nullaway.annotated.packages is empty,"
packages $'t\rx' .
STUB_OUT=$(listed "$proj" $'u\x1b.A') expect "nullaway-packages: non-printable characters of the value and the class are escaped" 1 "${run[@]}" -- \
  'package u\x1b (class u\x1b.A): nullaway.annotated.packages is t\rx,'
raw_free "nullaway-packages: the output holds no raw escape or carriage return" $'\x1b' $'\r'

# Excluded packages: NullAway leaves out each with every package below it, by the last option given.
fresh
np_ex=-XepOpt:NullAway:UnannotatedSubPackages=
# np_excludes LABEL WANT-STATUS PACKAGES ARGS [TEXT...]: module a's file holds PACKAGES and ARGS, with a class in t listed
np_excludes() {
  np_args=$4 packages "$3" a
  STUB_OUT=$(listed "$proj/a" t.A) expect "nullaway-packages: $1" "$2" --only "$stub" a -- "${@:5}"
}
np_below="ERROR: module a: NullAway does not check package t.u, which nullaway.annotated.packages names: UnannotatedSubPackages in error-prone.extra.args excludes t and every package below it; stop excluding t, or take t.u off the list to accept that"
np_excludes "a named package below an excluded one fails with the fix, though every class lies in a named one" 1 t.u,t "$np_ex"t "$np_below
$np_fix" "!$np_pass"
np_excludes "a package named and excluded itself passes" 0 t,u "$np_ex"t,u "$np_pass"
np_excludes "a package named and excluded itself passes below another excluded one" 0 t,t.u "$np_ex"t,t.u "$np_pass"
np_excludes "an excluded package that shares only the letters passes" 0 t,tt.u "$np_ex"t "$np_pass"
np_excludes "an excluded package below a named one passes" 0 t "$np_ex"t.u "$np_pass"
np_excludes "the second of two excluded packages, among other options, counts" 1 t,t.u "-Xep:X:OFF
  $(printf '%s' "$np_ex")v,t -XepOpt:Y=z" "$np_below"
np_excludes "the last of two options counts" 1 t,t.u "${np_ex}v ${np_ex}t" "$np_below"
np_excludes "an option a later one replaces does not count" 0 t,t.u "${np_ex}t ${np_ex}v" "$np_pass"
np_args="$np_ex"t packages t.u,t a
expect "nullaway-packages: a module without a listed class is held to it too" 1 --only "$stub" a -- "$np_below"

# The value file.
fresh
packages t . b
expect "nullaway-packages: a module without a listed class needs no file" 0 "${run[@]}" -- "$np_pass Modules read: ., a, b."
STUB_OUT=$(listed "$proj/a" t.A) expect "nullaway-packages: a module with a listed class and no file fails" 1 "${run[@]}" -- \
  "ERROR: module a has classes but no target/devkit/nullaway-packages.txt; the Maven run before this check writes it through the execution pmd-ruleset of maven-resources-plugin. The module's pom inherits none of devkit's parents, redeclares this execution or sets another build directory, or Maven does not build the module (then take it out of MODULES)." "!To fix"
mkdir "$proj/a/target/devkit/nullaway-packages.txt"
STUB_OUT=$(listed "$proj/a" t.A) expect "nullaway-packages: a file that cannot be read fails" 1 "${run[@]}" -- \
  "ERROR: cannot read a/target/devkit/nullaway-packages.txt:"
mkdir -p "$proj/r$unseen/target/devkit" "$proj/r$unseen/target/classes" && : >"$proj/r$unseen/target/classes/C.class"
STUB_OUT=$(listed "$proj/r$unseen" t.A) expect "nullaway-packages: the name of a module without the file is printed escaped" 1 --only "$stub" "r$unseen" -- \
  "ERROR: module r$escaped has classes but no target/devkit/nullaway-packages.txt;"
raw_free "nullaway-packages: the line on the missing file holds no raw character" "$unseen"
mkdir "$proj/r$unseen/target/devkit/nullaway-packages.txt"
STUB_OUT=$(listed "$proj/r$unseen" t.A) expect "nullaway-packages: the name of a file that cannot be read is printed escaped" 1 --only "$stub" "r$unseen" -- \
  "ERROR: cannot read r$escaped/target/devkit/nullaway-packages.txt:"
raw_free "nullaway-packages: the line on the file that cannot be read holds no raw character" "$unseen"
rmdir "$proj/r$unseen/target/devkit/nullaway-packages.txt"
np_args="${np_ex}t$unseen" packages "t$unseen.u,t$unseen" "r$unseen"
expect "nullaway-packages: the module and the packages of an exclusion are printed escaped" 1 --only "$stub" "r$unseen" -- \
  "ERROR: module r$escaped: NullAway does not check package t$escaped.u, which" "excludes t$escaped and every package below it; stop excluding t$escaped, or take t$escaped.u off the list"
raw_free "nullaway-packages: the line on the exclusion holds no raw character" "$unseen"

# The program's lines and its failure.
for bad in "not a finding" "$proj/c"$'\t'"t.A" $'a\tt.A' "$proj"$'\t' "$proj"$'\tt.A\tx' ''; do
  STUB_OUT="$bad\n" expect "nullaway-packages: the line ${bad@Q} fails" 1 "${run[@]}" -- \
    "ERROR: the unmarked classes program printed a line that is not a finding:"
done
STUB_RC=3 STUB_ERR='program broke' expect "nullaway-packages: a failing program is reported with its stderr" 1 "${run[@]}" -- \
  "ERROR: the unmarked classes program failed (exit 3). It reported:
    program broke"

# Which modules, and what counts as a compiled class.
plant c && mkdir -p "$proj/c/target/classes" && : >"$proj/c/target/classes/C.class"
packages t c
expect "nullaway-packages: --only reads the given modules alone" 0 --only "$stub" a -- "$np_pass Modules read: a."
recorded "nullaway-packages: --only passes the given module alone" "$root/scripts/java/UnmarkedClasses.java
$proj/a" args
STUB_OUT=$(listed "$proj/c" u.A) expect "nullaway-packages: without --only an unlisted module is judged too" 1 "$stub" a -- "ERROR: module c: NullAway"
STUB_OUT=$(listed "$proj/c" u.A) expect "nullaway-packages: --only takes no class of a module it was not given" 1 --only "$stub" a -- \
  "printed a line that is not a finding"
fresh
mkdir -p "$proj/a/src/main/java/p"
: >"$proj/a/src/main/java/p/A.java"
rm "$proj/a/target/classes/p/C.class"
: >"$proj/a/target/classes/p/package-info.class" && : >"$proj/a/target/classes/module-info.class"
expect "nullaway-packages: sources without a compiled class are named" 0 "${run[@]}" -- \
  "Not checked for NullAway's packages: module a has sources but no compiled class (<skipMain>, or an output directory other than target/classes?)." \
  "Modules read: ., b."
rm "$proj"/{,b/}target/classes/p/C.class
expect "nullaway-packages: no compiled class says nothing was checked" 0 "${run[@]}" -- \
  "NullAway's packages: no module has a compiled class, so nothing was checked." "!Modules read"

# JAVA_VERSION and usage.
fresh
JAVA_VERSION=23 expect "nullaway-packages: JAVA_VERSION 23 fails naming the check" 1 "${run[@]}" -- \
  "ERROR: the NullAway packages check needs JAVA_VERSION 24 or later, not 23"
java_ran "nullaway-packages: JAVA_VERSION 23 does not run java" no
expect "nullaway-packages: no argument exits 2" 2 -- "usage: nullaway_packages.py [--only] JAVA MODULE..."
expect "nullaway-packages: a java without a module exits 2" 2 "$stub" -- "usage: nullaway_packages.py [--only] JAVA MODULE..."
expect "nullaway-packages: --only and a java without a module exits 2" 2 --only "$stub" -- "usage: nullaway_packages.py"
java_ran "nullaway-packages: a usage error does not run java" no

[[ $fails == 0 ]]
