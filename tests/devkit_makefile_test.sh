#!/usr/bin/env bash
# Tests for devkit's own top-level Makefile, offline: how it selects GATES.
# The real Makefile is copied into a temp project whose devkitw is a stub that
# records its call and prints a stub tree, so "release" means the stub ran and
# "tree" means it did not; nothing is fetched. Covered: check and check-devkit,
# alone or together, select release; lint-repo, a bare make and check-versions
# select tree; check beside a goal other than check-devkit, or with GATES=tree
# on the command line or in the environment, fails with the release-only
# message; an explicit GATES=release is honoured and an unknown GATES fails.
# check-versions really runs, over a stub python3 and two empty parent POMs:
# it visits every parent though one fails, fails when the Python floor is not
# met before visiting any, and does so even with rc=0 in the environment. It
# then visits a POM holding the plugins the real check_frontend_deps.py pins,
# and fails when that visit fails or the script does not pin both.
# check-hooks runs the working tree's scripts/hooks.sh, which `make hooks`
# installs from, with DEVKIT set to the tree in its environment, in release
# mode too, while check-devkit still compares against the stub. Prints
# PASS/FAIL per check.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT
proj=$work/proj
called=$work/devkitw.called
fails=0

mkdir -p "$proj" "$work/stub"
cp "$root/Makefile" "$proj/Makefile"
ln -s "$root/make" "$proj/make"
ln -s "$work/stub" "$proj/.devkit"
ln -s "$root/make" "$work/stub/make"
printf '#!/usr/bin/env bash\necho called >>%q\necho %q\n' "$called" "$work/stub" >"$proj/devkitw"
chmod +x "$proj/devkitw"

mkdir -p "$proj/scripts/lib" "$proj/scripts/java" "$proj/java/a" "$proj/java/b" "$work/bin"
ln -s "$root/scripts/lib/python.sh" "$root/scripts/lib/tree.sh" "$proj/scripts/lib/"
cp "$root/scripts/check_versions.sh" "$proj/scripts/"
cp "$root/scripts/java/check_frontend_deps.py" "$proj/scripts/java/"
: >"$proj/scripts/java/version_check.py"
: >"$proj/java/a/pom.xml"
: >"$proj/java/b/pom.xml"
# The stub python3: -c is the floor probe, anything else a helper run, which prints the POM it is given.
cat >"$work/bin/python3" <<'STUB'
#!/usr/bin/env bash
for a in "$@"; do [[ $a == -c ]] && exit "${STUB_FLOOR:-0}"; done
[[ -n ${STUB_FAIL:-} && $PROJECT_ROOT == $STUB_FAIL ]] && exit 1 # STUB_FAIL is a pattern
echo "checked $PROJECT_ROOT $(<"$PROJECT_ROOT/pom.xml")"
STUB
chmod +x "$work/bin/python3"
# Stub hooks.sh copies, the tree's and the pin's, each naming itself.
mkdir -p "$work/stub/scripts"
for copy in tree:"$proj" pin:"$work/stub"; do
  # shellcheck disable=SC2016 # expands when the stub runs
  printf '#!/usr/bin/env bash\necho "%s hooks.sh DEVKIT=$DEVKIT"\n' "${copy%%:*}" >"${copy#*:}/scripts/hooks.sh"
  chmod +x "${copy#*:}/scripts/hooks.sh"
done
tree=$(cd "$proj" && pwd -P)

out=
rc=0
run() { # run [VAR=VALUE...] -- MAKE_ARGS...: sets out, rc
  local envs=()
  while [[ $1 != -- ]]; do envs+=("$1"); shift; done
  shift
  : >"$called"
  rc=0
  out=$(env -u MAKEFLAGS -u MFLAGS -u GNUMAKEFLAGS -u MAKELEVEL -u MAKEFILES -u GATES \
    ${envs[@]+"${envs[@]}"} make -n -C "$proj" "$@" 2>&1) || rc=$?
}

run_real() { # run_real [VAR=VALUE...] [-- MAKE_ARGS...]: make for real (default check-versions), stub python3
  local envs=() args=(check-versions)
  while (($#)) && [[ $1 != -- ]]; do envs+=("$1"); shift; done
  (($#)) && shift && args=("$@")
  rc=0
  out=$(env -u MAKEFLAGS -u MFLAGS -u GNUMAKEFLAGS -u MAKELEVEL -u MAKEFILES -u GATES \
    PATH="$work/bin:$PATH" ${envs[@]+"${envs[@]}"} make -C "$proj" ${args[@]+"${args[@]}"} 2>&1) || rc=$?
}
has() { [[ $out == *"$1"* ]]; }

verdict() { # verdict DESCRIPTION CONDITION_RESULT
  if [[ $2 == ok ]]; then echo "PASS $1"; else echo "FAIL $1" && fails=$((fails + 1)); fi
}
mode() { [[ -s $called ]] && echo release || echo tree; }

ok_mode() { # ok_mode DESCRIPTION EXPECTED_MODE: rc 0 and that mode
  verdict "$1" "$( ((rc == 0)) && [[ $(mode) == "$2" ]] && echo ok || echo no)"
}
fails_with() { # fails_with DESCRIPTION MESSAGE: rc != 0, message, stub unused
  verdict "$1" "$( ((rc != 0)) && [[ $out == *"$2"* ]] && [[ $(mode) == tree ]] && echo ok || echo no)"
}
msg='make check applies to GATES=release only'

run -- check
ok_mode "make check selects release" release
run -- check-devkit
ok_mode "make check-devkit selects release" release
run -- check check-devkit
ok_mode "make check check-devkit selects release" release
run -- lint-repo
ok_mode "make lint-repo selects tree" tree
run --
ok_mode "a bare make selects tree" tree
run -- check-versions
ok_mode "make check-versions selects tree" tree
run -- check lint-repo
fails_with "make check lint-repo fails with the release-only message" "$msg"
run -- GATES=tree check
fails_with "make GATES=tree check fails with the release-only message" "$msg"
run GATES=tree -- check
fails_with "GATES=tree in the environment with check fails likewise" "$msg"
run -- GATES=release lint-repo
ok_mode "make GATES=release lint-repo selects release" release
run -- GATES=bogus lint-repo
fails_with "GATES=bogus fails naming the choices" "GATES must be tree or release"

run_real
verdict "check-versions passes and visits both parents" "$( ((rc == 0)) && has '== java/a' && has '== java/b' && has 'checked java/a' && has 'checked java/b' && echo ok || echo no)"
run_real STUB_FAIL=java/a
verdict "check-versions fails but still visits the parent after a failing one" "$( ((rc != 0)) && has 'checked java/b' && echo ok || echo no)"
verdict "check-versions still visits the frontend check's plugins after a failing parent" "$(has '<artifactId>maven-help-plugin</artifactId><version>' && echo ok || echo no)"
run_real
for plugin in help dependency; do
  pin=$(sed -nE "s/.*\"org\.apache\.maven\.plugins:maven-$plugin-plugin:([0-9.]+):.*/\1/p" "$root/scripts/java/check_frontend_deps.py")
  verdict "check-versions checks maven-$plugin-plugin at the version check_frontend_deps.py pins" "$([[ -n $pin ]] && has "<plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-$plugin-plugin</artifactId><version>$pin</version></plugin>" && echo ok || echo no)"
done
run_real STUB_FAIL='/*'
verdict "check-versions fails when only the visit to the frontend check's plugins does" "$( ((rc != 0)) && has 'checked java/a' && has 'checked java/b' && echo ok || echo no)"
sed -i.orig '/^HELP_EVALUATE = /d' "$proj/scripts/java/check_frontend_deps.py"
run_real
verdict "check-versions fails when check_frontend_deps.py does not pin both plugins" "$( ((rc != 0)) && has 'does not pin exactly HELP_EVALUATE and DEPENDENCY_GET' && echo ok || echo no)"
run_real STUB_FLOOR=1
verdict "check-versions fails below the Python floor before any parent" "$( ((rc != 0)) && ! has '== java/' && echo ok || echo no)"
run_real STUB_FLOOR=1 rc=0
verdict "check-versions fails below the floor even with rc=0 in the environment" "$( ((rc != 0)) && ! has '== java/' && echo ok || echo no)"

run -- check
verdict "make check runs the tree's hooks.sh status, and check-devkit still the pin" "$( ((rc == 0)) && has "$tree/scripts/hooks.sh\" status" && ! has "$work/stub/scripts/hooks.sh" && has "cd \"$work/stub\"" && echo ok || echo no)"
run_real -- GATES=release check-hooks
verdict "release-mode check-hooks runs the tree's hooks.sh with DEVKIT set to the tree" "$( ((rc == 0)) && [[ $'\n'$out$'\n' == *$'\n'"tree hooks.sh DEVKIT=$tree"$'\n'* ]] && ! has 'pin hooks.sh' && echo ok || echo no)"

((fails == 0))
