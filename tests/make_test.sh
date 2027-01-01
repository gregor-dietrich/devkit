#!/usr/bin/env bash
# Tests for what make/*.mk promise a consumer's Makefile (docs/contract.md,
# "Make"), offline: the real make/ files run in a temp project whose DEVKIT is
# a stub tree, with scripts/python/test.sh a stub that prints "devkit test
# ran"; the other gates are stubs that print "<name> ran" and fail when FAIL
# names them, but recipes.sh (and gate.sh) are the real ones. The project
# Makefile is the uv skeleton's shape plus extra lines each case supplies
# (lang=java-maven swaps in the Java file, which only includes).
# Covered: a profile variable inherited from the environment never counts
# (JAVA_VERSION and FRONTEND_DIR only in a Java project), a command-line one
# does (under make gate only the Makefile's value counts, even a command-line
# or make -e one), and a profile line that reads the earlier value takes the
# environment's; an added prerequisite runs first and, failing, stops the
# target and no help entry appears; recipes and $(shell) run under bash
# outside POSIX mode despite SHELL in the environment or set before the
# includes (replaced); a SHELL on the command line, after the includes or
# set with override before them wins. A probe target prints "probe ran", then
# fails unless its recipe runs under bash outside POSIX mode; the failing
# cases require that marker, so only the probe's own test can fail them.
# make lint alone runs every repository gate, then the language gates, past a
# failure, then an added prerequisite, and fails; lint-repo, lint with another
# goal and make gate stop at the first failure; lint-code runs no repository
# gate. gate-makefiles prints the makefiles make read, and make help leaves it
# out. A recipe that replaces one of devkit's fails lint-repo and make gate,
# naming the target and nothing else, also from an included file, under a
# condition on the goals, with a MAKEFILES file or make flags in the
# environment, through another spelling of the include or a .devkit that is not
# $DEVKIT, and with a make that translates outside the C
# locale, merges stderr into stdout or words the warning as GNU make 3.81 does;
# an added prerequisite, a recipe before the includes, one on a target devkit
# gives none, a project's own target and its own make/common.mk pass.
# recipes.sh runs no goal's recipe, leaves a $(shell $(MAKE)) its own goal and
# takes no other make's warning for one about devkit's recipes, and fails on
# a Makefile make cannot read and on a make whose warning it does not know.
# Prints PASS/FAIL per check.
set -euo pipefail
# What common.mk exports, so an outer make's (devkit's own make gate) values
# reach no case: under make -e its DEVKIT and profile values would win over the
# project Makefile's.
unset PROJECT_ROOT PROJECT JAVA_VERSION MODULES FRONTEND_DIR COVERAGE_FLOOR ONLY DEVKIT

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT
stub=$work/devkit
proj=$work/proj
fails=0

mkdir -p "$stub/scripts/python" "$proj"
ln -s "$root/make" "$stub/make"
# shellcheck disable=SC2016 # the stub expands MODULES, not this shell
printf '#!/usr/bin/env bash\necho "devkit test ran"\necho "modules=${MODULES-unset}"\n' >"$stub/scripts/python/test.sh"
chmod +x "$stub/scripts/python/test.sh"
# make gate runs the real gate.sh and recipes.sh; the other gates are stubs.
ln -s "$root/scripts/gate.sh" "$stub/scripts/gate.sh"
ln -s "$root/scripts/recipes.sh" "$stub/scripts/recipes.sh"
mkdir "$stub/scripts/java"
for s in devkitw pins decisions secrets markdown python/lint java/lint; do
  n=${s##*/}
  # shellcheck disable=SC2016 # the stub expands FAIL, not this shell
  printf '#!/usr/bin/env bash\necho "%s ran"\n[[ " ${FAIL-} " != *" %s "* ]]\n' "$n" "$n" >"$stub/scripts/$s.sh"
  chmod +x "$stub/scripts/$s.sh"
done
ln -s "$stub" "$proj/.devkit"

# [lang=java-maven] [bare=1] [before=LINE] write_makefile [LINE...]: the skeleton (bare=1 omits the
# MODULES and COVERAGE_FLOOR lines) with the optional before
# line ahead of the includes, then LINEs (one per argument) after them.
write_makefile() {
  {
    printf '%s\n' "PROJECT := demo" "DEVKIT := $stub"
    [[ -n ${bare:-} ]] || printf '%s\n' "MODULES :=" "COVERAGE_FLOOR := 90"
    [[ -z ${before:-} ]] || printf '%s\n' "$before"
    printf '%s\n' "include .devkit/make/common.mk" "include .devkit/make/${lang:-python-uv}.mk" \
      "probe:" $'\t@echo "probe ran"; [[ -n $${BASH_VERSION:-} ]] && ! shopt -oq posix' \
      "prof:" $'\t@echo "prof=$(MODULES)|$(FRONTEND_DIR)|$(JAVA_VERSION)|$(COVERAGE_FLOOR)"'
    (($# == 0)) || printf '%s\n' "$@"
  } >"$proj/Makefile"
}

# run_make ARGS...: make in the project with an outer make's state cleared (as devkit's own `test` does);
# sets out and rc.
run_make() {
  rc=0
  out=$(env -u MAKEFLAGS -u MFLAGS -u GNUMAKEFLAGS -u MAKELEVEL -u MAKEFILES \
    -u SHELLOPTS -u POSIXLY_CORRECT -u BASH_ENV make -C "$proj" "$@" 2>&1) || rc=$?
}

expect() { # expect DESCRIPTION COMMAND...: PASS when COMMAND succeeds
  local desc=$1
  shift
  if "$@"; then echo "PASS $desc"; else echo "FAIL $desc" && fails=$((fails + 1)); fi
}
ran_before() { # ran_before A B: both lines are in $out, A first
  local a b
  a=$(grep -nxF "$1" <<<"$out" | head -n1 | cut -d: -f1)
  b=$(grep -nxF "$2" <<<"$out" | head -n1 | cut -d: -f1)
  [[ -n $a && -n $b ]] && ((a < b))
}
made_ok() { ((rc == 0)); }
made_fail() { ((rc != 0)); }
has() { grep -qxF "$1" <<<"$out"; }
lacks() { ! has "$1"; }
probe_failed() { made_fail && has "probe ran"; } # failed in the probe's test, not elsewhere
lists_once() { (($(grep -cE "^  make $1 +-" <<<"$out") == 1)); }

# An added prerequisite runs before devkit's recipe.
write_makefile "test: extra" "extra:" $'\t@echo "extra ran"'
run_make test
expect "make test passes with an added prerequisite" made_ok
expect "the added prerequisite runs before devkit's recipe" ran_before "extra ran" "devkit test ran"

# A failing one fails the target before devkit's recipe runs.
write_makefile "test: extra" "extra:" $'\t@echo "extra failed"; exit 1'
run_make test
expect "make test fails when an added prerequisite fails" made_fail
expect "it failed in that prerequisite" has "extra failed"
expect "devkit's recipe does not run after it" lacks "devkit test ran"

# A prerequisite-only rule line adds no help entry.
write_makefile "test: extra" "extra:" $'\t@echo "extra ran"'
run_make help
expect "make help lists test exactly once" lists_once test

# gate-makefiles, which gate.sh and pre-push read; GNU make 3.81 puts a second space first.
write_makefile
run_make gate-makefiles
lists_makefiles() { made_ok && grep -qxE 'devkit-makefiles: +Makefile \.devkit/make/common\.mk \.devkit/make/python-uv\.mk' <<<"$out"; }
expect "make gate-makefiles prints the makefiles make read" lists_makefiles
run_make help
hidden() { made_ok && ! grep -q 'gate-makefiles' <<<"$out"; }
expect "make help leaves gate-makefiles out" hidden

# Recipes run under bash, even with SHELL in the environment.
write_makefile
run_make probe
expect "make probe passes (recipes run under bash)" made_ok
SHELL=/bin/sh run_make probe
expect "make probe passes with SHELL=/bin/sh in the environment" made_ok

# The probe discriminates, and the project's own SHELL wins.
run_make probe SHELL=/bin/sh
expect "make probe fails with SHELL=/bin/sh on the command line" probe_failed
write_makefile "SHELL := /bin/sh"
run_make probe
expect "make probe fails when the project sets SHELL after the includes" probe_failed

# A SHELL set before the includes is replaced; override keeps it.
before="SHELL := /bin/sh" write_makefile
run_make probe
expect "make probe passes when the project sets SHELL before the includes" made_ok
before="override SHELL := /bin/sh" write_makefile
run_make probe
expect "make probe fails when the project overrides SHELL before the includes" probe_failed

# A $(shell) expanded after the includes runs under bash outside POSIX mode too.
# shellcheck disable=SC2016 # make's $$, not the shell's
write_makefile 'X := $(shell [[ -n $${BASH_VERSION:-} ]] && ! shopt -oq posix && echo bash)' 'show:' $'\t@echo "bash=$(X)"'
run_make show
expect "\$(shell) after the includes runs under bash" has "bash=bash"

# An inherited profile value never counts; a command-line one does. MODULES and
# COVERAGE_FLOOR in a uv project, MODULES, FRONTEND_DIR and JAVA_VERSION in a
# Java one; a uv project's recipes still see an inherited JAVA_VERSION and
# FRONTEND_DIR, which only the Java scripts read.
bare=1 write_makefile
MODULES=m FRONTEND_DIR=f JAVA_VERSION=21 COVERAGE_FLOOR=80 run_make prof
expect "inherited MODULES and COVERAGE_FLOOR are empty for a bare uv Makefile" has "prof=|f|21|"
run_make prof MODULES=m FRONTEND_DIR=f JAVA_VERSION=21 COVERAGE_FLOOR=80
expect "command-line profile values are kept" has "prof=m|f|21|80"
MODULES=m FRONTEND_DIR=f JAVA_VERSION=21 COVERAGE_FLOOR=80 run_make -e prof
expect "make -e keeps inherited profile values" has "prof=m|f|21|80"
bare=1 before=$'MODULES := a\nCOVERAGE_FLOOR := 90' write_makefile
MODULES=m COVERAGE_FLOOR=80 run_make prof
expect "the Makefile's profile values win over inherited ones" has "prof=a|||90"

lang=java-maven bare=1 write_makefile
MODULES=m FRONTEND_DIR=f JAVA_VERSION=21 run_make prof
expect "inherited profile values are empty for a bare Java Makefile" has "prof=|||"
FRONTEND_DIR=f run_make prof
expect "an inherited FRONTEND_DIR is empty for a Java Makefile" has "prof=|||"
JAVA_VERSION=21 run_make prof
expect "an inherited JAVA_VERSION is empty for a Java Makefile" has "prof=|||"
run_make prof MODULES=m FRONTEND_DIR=f JAVA_VERSION=21
expect "command-line Java profile values are kept" has "prof=m|f|21|"
MODULES=m FRONTEND_DIR=f JAVA_VERSION=21 run_make -e prof
expect "make -e keeps inherited Java profile values" has "prof=m|f|21|"
lang=java-maven bare=1 before=$'MODULES := a\nFRONTEND_DIR := b\nJAVA_VERSION := 25' write_makefile
MODULES=m FRONTEND_DIR=f JAVA_VERSION=21 run_make prof
expect "the Makefile's Java profile values win over inherited ones" has "prof=a|b|25|"

# Under make gate the inner make sees the outer command-line value as an
# inherited one, so only the Makefile's counts. MODULES is exported, so a
# bare Makefile's stage sees it set but empty.
bare=1 before='MODULES := a' write_makefile
run_make test MODULES=x
expect "a command-line MODULES counts for make test" has "modules=x"
run_make gate MODULES=x
expect "make gate ignores a command-line MODULES for the Makefile's" has "modules=a"
MODULES=x run_make -e gate
expect "make gate ignores make -e's MODULES for the Makefile's" has "modules=a"
bare=1 write_makefile
run_make gate MODULES=x
expect "make gate empties a command-line MODULES the Makefile does not set" has "modules="

# An inherited PROJECT_ROOT never counts, not even under make -e; a
# command-line one and a project's line after the include do.
write_makefile "root:" $'\t@echo "root=$(PROJECT_ROOT)"'
here=$(cd "$proj" && pwd -P)
PROJECT_ROOT=/elsewhere run_make -e root
expect "make -e ignores an inherited PROJECT_ROOT" has "root=$here"
run_make root PROJECT_ROOT=/elsewhere
expect "a command-line PROJECT_ROOT counts" has "root=/elsewhere"
write_makefile "PROJECT_ROOT := /mine" "root:" $'\t@echo "root=$(PROJECT_ROOT)"'
run_make root
expect "a project's PROJECT_ROOT line after the include counts" has "root=/mine"
PROJECT_ROOT=/elsewhere run_make -e root
expect "make -e with an inherited PROJECT_ROOT gives the project directory, not the inherited value" has "root=$here"

# A line that reads the earlier value takes the environment's, so the docs say
# to assign with := alone.
bare=1 before='MODULES += a' write_makefile
MODULES=b run_make prof
expect "MODULES += a over an inherited MODULES=b yields b a" has "prof=b a|||"

# make lint keeps going, as the sole goal only.
all_ran() { has "devkitw ran" && has "pins ran" && has "decisions ran" && has "secrets ran" && has "markdown ran" && has "lint ran"; }
write_makefile
run_make lint
expect "make lint passes when every gate does" made_ok
expect "it runs the repository gates and the language gates" all_ran
expect "it runs the language gates last" ran_before "markdown ran" "lint ran"
for gate in devkitw markdown lint; do
  FAIL=$gate run_make lint
  expect "make lint fails when $gate does" made_fail
  expect "make lint runs every gate when $gate fails" all_ran
done
lang=java-maven write_makefile
FAIL=devkitw run_make lint
expect "a Java make lint fails when a repository gate does" made_fail
expect "a Java make lint runs every gate past it" all_ran
write_makefile
stopped() { made_fail && has "devkitw ran" && lacks "pins ran" && lacks "lint ran" && lacks "devkit test ran"; }
FAIL=devkitw run_make lint-repo
expect "make lint-repo stops at the first failure" stopped
FAIL=devkitw run_make lint test
expect "make lint test stops at the first failure" stopped
FAIL=devkitw run_make gate
expect "make gate stops at the first failure" stopped
run_make lint-code
only_code() { made_ok && has "lint ran" && lacks "devkitw ran" && lacks "markdown ran"; }
expect "make lint-code runs no repository gate" only_code
write_makefile "lint: extra" "extra:" $'\t@echo "extra failed"; exit 1'
run_make lint
expect "make lint fails when an added prerequisite does" made_fail
expect "it failed in that prerequisite, after every gate" ran_before "lint ran" "extra failed"
expect "make lint runs every gate beside it" all_ran

# A recipe that replaces devkit's fails lint-repo and the push gate.
# run_recipes: scripts/recipes.sh alone, so $out holds only what it prints, not make's own warnings.
run_recipes() {
  rc=0
  out=$(PROJECT_ROOT=$proj DEVKIT=${kit:-$stub} "$stub/scripts/recipes.sh" 2>&1 </dev/null) || rc=$?
}
matches() { grep -qE "$1" <<<"$out"; }
refused() { made_fail && matches "^ERROR: a recipe of devkit's is replaced"; }
names() { # names TARGET FILE: refused, with make's two warnings for TARGET, the second in devkit's FILE, and no others
  refused && matches "warning: overriding (recipe|commands) for target ['\`]$1'" &&
    matches "/make/$2\.mk:[0-9]+: warning: ignoring old (recipe|commands) for target ['\`]$1'" &&
    (($(grep -c 'warning:' <<<"$out") == 2))
}
for replaced in "test python-uv" "lint-md common" "clean java-maven"; do
  read -r target file <<<"$replaced"
  lang=${file/common/python-uv} write_makefile "$target:" $'\t@echo "replaced"' "own:" $'\t@echo "one"' "own:" $'\t@echo "two"'
  run_make lint-repo
  expect "make lint-repo fails when the project replaces $target" refused
  run_make gate
  expect "make gate fails when the project replaces $target" refused
  run_recipes
  expect "the replaced $target is named, and no target of the project's" names "$target" "$file"
done
printf 'test:\n\t@echo "replaced"\n' >"$proj/extra.mk"
write_makefile "include extra.mk"
run_recipes
expect "a replaced recipe in an included file is found" names test python-uv
# shellcheck disable=SC2016 # make's variable, not the shell's
write_makefile 'ifneq ($(filter test,$(MAKECMDGOALS)),)' "include extra.mk" "endif"
run_recipes
expect "a recipe replaced only for the goal test is found" names test python-uv
write_makefile "include extra.mk"
sed -i.bak "s#^include \.devkit/#include $stub/#" "$proj/Makefile" && rm "$proj/Makefile.bak"
run_recipes
expect "a replaced recipe is found when the include names devkit by its path" names test python-uv
write_makefile "include extra.mk"
# shellcheck disable=SC2016 # make's variables, not the shell's
printf '$(error a MAKEFILES file was read)\n' >"$work/ambient.mk"
MAKEFILES=$work/ambient.mk run_recipes
expect "recipes.sh reads no MAKEFILES file" names test python-uv
# shellcheck disable=SC2016 # make's $(error), not the shell's
for flags in MAKEFLAGS GNUMAKEFLAGS; do
  export "$flags=--eval=\$(error)"
  run_recipes
  unset "$flags"
  expect "recipes.sh takes no flag from $flags" names test python-uv
done
kit=$work/elsewhere run_recipes
expect "a replaced recipe is found when .devkit is not \$DEVKIT" names test python-uv
rm "$proj/extra.mk"

passes_recipes() { # passes_recipes DESCRIPTION LINE...: make lint-repo passes with LINEs after the includes
  local desc=$1
  shift
  write_makefile "$@"
  run_make lint-repo
  expect "$desc passes lint-recipes" made_ok
}
passes_recipes "an added prerequisite" "test: extra" "extra:" $'\t@echo "extra ran"'
before=$'test:\n\t@echo "early"' passes_recipes "a recipe before the includes"
passes_recipes "a recipe on lint-repo, lint and check, which have none of devkit's," "lint-repo lint check:" $'\t@echo "own ran"'
expect "its prerequisites still run" has "markdown ran"
passes_recipes "a project's own target, even given two recipes," "own:" $'\t@echo "one"' "own:" $'\t@echo "two"'
mkdir "$proj/make"
printf 'own:\n\t@echo "one"\n' >"$proj/make/common.mk"
passes_recipes "a target of the project's own make/common.mk, given another recipe," "include make/common.mk" "own:" $'\t@echo "two"'
rm -r "$proj/make"
mkdir "$proj/sub"
# A Makefile that needs its own goal and replaces a recipe of its own.
# shellcheck disable=SC2016 # make's functions, not the shell's
printf '%s\n' '$(if $(filter version,$(MAKECMDGOALS)),,$(error no goal))' 'include rules.mk' 'version: ; @echo 1' >"$proj/sub/Makefile"
printf 'version: ; @echo 2\n' >"$proj/sub/rules.mk"
# shellcheck disable=SC2016 # make's functions, not the shell's
passes_recipes "a version read with \$(shell \$(MAKE))" 'V := $(shell $(MAKE) -s --no-print-directory -C sub version)' '$(if $(V),,$(error no version))'
write_makefile "lint-repo test: extra" "extra:" $'\t+@echo ran >extra-ran'
run_recipes
quiet() { made_ok && [[ -z $out && ! -e $proj/extra-ran ]]; }
expect "recipes.sh runs no recipe of its goals' prerequisites, a + line included" quiet

# shellcheck disable=SC2016 # make's $(error), not the shell's
printf '$(error boom)\n' >"$proj/Makefile"
run_recipes
unread() { made_fail && matches "^ERROR: make cannot read the project's Makefile"; }
expect "recipes.sh fails on a Makefile make cannot read" unread

# fake_make: a make on PATH that runs the script on stdin; $real is the real one.
real=$(command -v make)
mkdir "$work/fake"
fake_make() {
  { printf '#!/usr/bin/env bash\nreal=%q\n' "$real" && cat; } >"$work/fake/make"
  chmod +x "$work/fake/make"
}
write_makefile "test:" $'\t@echo "replaced"'
fake_make <<'EOF'
[[ ${LC_ALL-} == C ]] || { echo "Makefile:1: Warnung: ignoriert" >&2; exit 0; }
exec "$real" "$@"
EOF
LC_ALL='' PATH=$work/fake:$PATH run_recipes
expect "recipes.sh reads make in the C locale" names test python-uv
fake_make <<'EOF'
exec "$real" "$@" 2>&1
EOF
PATH=$work/fake:$PATH run_recipes
expect "recipes.sh finds a warning that a make wrapper sends to stdout" names test python-uv
fake_make <<'EOF'
set -o pipefail
"$real" "$@" 2>&1 | sed "s/recipe for target '/commands for target \`/" >&2
EOF
PATH=$work/fake:$PATH run_recipes
expect "recipes.sh reads GNU make 3.81's wording" names test python-uv
fake_make <<'EOF'
echo "Makefile:1: Warnung: ignoriert" >&2
EOF
PATH=$work/fake:$PATH run_recipes
unknown() { made_fail && matches "^ERROR: make's warning for a replaced recipe is not recognised"; }
expect "recipes.sh fails closed on a make whose wording it does not know" unknown

((fails == 0))
