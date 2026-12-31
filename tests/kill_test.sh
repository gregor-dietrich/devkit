#!/usr/bin/env bash
# Tests for scripts/java/kill.sh: stand-in processes, run as "java" with a
# command line naming a project, and kill.sh with PROJECT_ROOT at a temp
# project.
# Only the project's own JVM may die, and one it cannot signal must be
# reported, not passed over: a sibling checkout named like the project plus a
# space ("proj copy") survives, a launcher-shaped JVM (a bash named java,
# run from outside every project, naming the project in a -D argument) is
# told apart the same way, and a failing pgrep or a ps that cannot read a
# process fails the run, signalling nothing and still running the compose
# step. Then the compose step, over a stub docker: down runs unless a container
# was started from another directory, which is named, and this checkout's own
# then fail the run. Prints PASS/FAIL per process and case.
set -euo pipefail

DEVKIT=$(cd "$(dirname "$0")/.." && pwd)
export DEVKIT
kill_sh=$DEVKIT/scripts/java/kill.sh
work=$(mktemp -d)
pids=()
trap 'kill "${pids[@]}" 2> /dev/null || :; rm -rf "$work"' EXIT
mkdir -p "$work/proj/maven/bin" "$work/other/maven/bin" "$work/proj2/maven/bin"
# A sibling checkout whose path is the project's plus a space (a copy of it).
mkdir -p "$work/proj copy/maven/bin"
# A path holding the project root right after a non-boundary character, and the
# other form of a symlinked project.
mkdir -p "$work/x$work/proj/maven/bin" "$work/d=$work/proj/maven/bin" "$work/d:$work/proj/maven/bin"
ln -s "$work/proj" "$work/link"
# The launcher stand-ins: bash named java, in a directory of no project (not
# python3: a macOS framework Python re-execs Python.app, which ps shows as
# "Python"). The loop keeps bash itself the process.
mkdir "$work/launcher"
ln -s "$(command -v bash)" "$work/launcher/java"
proj_phys=$(cd "$work/proj" && pwd -P)
fails=0

# The stand-ins run the way a real JVM does: the executable is a symlink to
# sleep named java, in a directory of the project it stands for, so its
# command line names that project ("<project>/maven/bin/java 300"). ps shows
# argv[0] as the command on macOS and the executable's name on Linux; a
# stand-in that put the whole command line into argv[0] (exec -a) would show
# on macOS as a command named after the project directory, which no real JVM
# does. sleep is GNU's where the system names it gnusleep: the uutils one that
# is sleep there (Ubuntu 26.04) refuses to run under another name.
sleep=$(command -v gnusleep || command -v sleep)
for d in proj other proj2 "proj copy" "x$work/proj" "d=$work/proj" "d:$work/proj"; do ln -s "$sleep" "$work/$d/maven/bin/java"; done

labels=()
idle='while :; do sleep 1; done'
await_exec() { # await_exec PID LABEL: until the forked bash has exec'd the stand-in, at most 5 s
  local comm _
  for _ in {1..50}; do
    comm=$(ps -ww -o comm= -p "$1" || :)
    [[ -z $comm || ${comm##*/} == bash ]] || return 0
    sleep 0.1
  done
  echo "FAIL $2 (the stand-in never started)"
  fails=$((fails + 1))
}
standin() { # standin LABEL SCRIPT ARG...: a launcher-shaped JVM (bash named java) running SCRIPT, with ARGs on its command line
  local label=$1 script=$2
  shift 2
  "$work/launcher/java" -c "$script" "$@" &
  pids+=($!) labels+=("$label")
  disown "$!" # no "Killed" job message for a stand-in SIGKILL ends
  await_exec "$!" "$label"
}
spawn() { # spawn LABEL PROJECT-DIR [non-jvm|launcher]: a JVM stand-in (or sleep) naming PROJECT-DIR, once it runs
  if [[ ${3:-${SPAWN_KIND:-}} == non-jvm ]]; then
    bash -c 'exec -a "sleep $1/maven" "$0" 300' "$sleep" "$2" &
  elif [[ ${3:-${SPAWN_KIND:-}} == launcher ]]; then
    "$work/launcher/java" -c "$idle" "-Dmaven.multiModuleProjectDirectory=$2" \
      org.codehaus.plexus.classworlds.launcher.Launcher &
  else
    "$2/maven/bin/java" 300 &
  fi
  pids+=($!) labels+=("$1")
  await_exec "$!" "$1"
}

spawn "this project's JVM is killed" "$work/proj"
spawn "another project's JVM survives" "$work/other"
spawn "a JVM in a sibling path sharing the prefix survives" "$work/proj2"
spawn "a non-JVM naming the project survives" "$work/proj" non-jvm
spawn "a JVM whose path only contains the project root survives" "$work/x$work/proj"

PROJECT_ROOT=$work/proj "$kill_sh" > "$work/kill.log" 2>&1 || {
  cat "$work/kill.log"
  fails=$((fails + 1))
}
report() { # report INDEX yes|no: whether the stand-in is alive, as wanted
  local alive=yes
  kill -0 "${pids[$1]}" 2> /dev/null || alive=no
  if [[ $alive == "$2" ]]; then
    echo "PASS ${labels[$1]}"
  else
    echo "FAIL ${labels[$1]} (alive: $alive)"
    fails=$((fails + 1))
  fi
}
for i in "${!pids[@]}"; do
  report "$i" "$([[ $i != 0 ]] && echo yes || echo no)"
done

# More runs, each with a stand-in of its own: the last one spawned is the one reported.
run_kill() { # run_kill ALIVE ROOT RUN-FROM [VAR=value...]: kill.sh (under timeout $KILL_TIMEOUT if set), then report the last stand-in
  local alive=$1 root=$2 from=$3 rc=0
  shift 3
  (cd "$from" && env "$@" PROJECT_ROOT="$root" ${KILL_TIMEOUT:+timeout "$KILL_TIMEOUT"} "$kill_sh") > "$work/kill.log" 2>&1 || rc=$?
  if [[ $rc != 0 ]]; then
    echo "FAIL ${labels[-1]} (kill.sh exit $rc)"
    cat "$work/kill.log"
    fails=$((fails + 1))
  fi
  report "$((${#pids[@]} - 1))" "$alive"
}
kill_run() { # kill_run LABEL ALIVE PROJECT-DIR ROOT RUN-FROM [VAR=value...]
  local label=$1 alive=$2 dir=$3 root=$4 from=$5
  shift 5
  spawn "$label" "$dir"
  run_kill "$alive" "$root" "$from" "$@"
}
kill_run "a JVM naming the logical form of the project is killed" no "$work/link" "$proj_phys" "$work/link"
kill_run "a JVM naming the physical form of the project is killed" no "$proj_phys" "$work/link" "$work"
kill_run "a JVM of an unrelated working directory survives" yes "$work/other" "$work/proj" "$work/other"
kill_run "a JVM is killed under a narrow COLUMNS" no "$work/proj" "$work/proj" "$work" COLUMNS=12
kill_run "a JVM naming the project after = is killed" no "$work/d=$work/proj" "$work/proj" "$work"
kill_run "a JVM naming the project after : is killed" no "$work/d:$work/proj" "$work/proj" "$work"
kill_run "a JVM of a sibling named like the project plus a space survives" yes "$work/proj copy" "$work/proj" "$work"
SPAWN_KIND=launcher kill_run "a launcher-shaped JVM of the project is killed beside a sibling named like it plus a space" no "$work/proj" "$work/proj" "$work"
SPAWN_KIND=launcher kill_run "a launcher-shaped JVM naming the project plus a space survives" yes "$work/proj copy" "$work/proj" "$work"
cd "$work/other" # so the next stand-in's command line names its path as ./maven/...
kill_run "a relative PROJECT_ROOT stops no JVM naming a relative path" yes . . "$work/proj"
cd - > /dev/null

# Guards names_root's cost: one argument of ~100 KB of jar paths naming the
# project's siblings only ("proj2", "proj copy") after the root-shaped text. A
# scan that rescans from the start of the argument per occurrence (a prefix
# strip) is quadratic in its offset and takes minutes; the run must end within
# 8 s with the stand-in alive.
jars=$(printf '/home/u/.m2/maven/lib%05d.jar:' {1..1650})
standin "a JVM with a 100 KB argument naming only siblings survives, and kill.sh is fast" "$idle" \
  "$jars:$work/proj2/a.jar:$jars:$work/proj copy/b.jar"
KILL_TIMEOUT=8 run_kill yes "$work/proj" "$work"

# A sibling's occurrence ("proj copy/a.jar") first, the project's after it
# ("<root> org.codehaus..."), and no "<root>/": the scan must go on past the
# occurrence the sibling explains.
standin "a launcher-shaped JVM naming a sibling and then the project is killed" "$idle" \
  "$work/proj copy/a.jar" "-Dmaven.multiModuleProjectDirectory=$work/proj" org.codehaus.plexus.classworlds.launcher.Launcher
run_kill no "$work/proj" "$work"

# A JVM kill.sh cannot signal, as the kernel refuses (EPERM) another user's
# process: bash imports an exported function, and a function named kill
# shadows the builtin in kill.sh. The subshell keeps it out of this shell.
spawn "an unsignalable JVM of this project is reported" "$work/proj"
rc=0
(
  # shellcheck disable=SC2317,SC2329 # called by kill.sh, through export -f
  kill() { # refuses $KILL_REFUSES and signals the rest
    local arg args=() rc=0
    for arg; do
      if [[ $arg == "$KILL_REFUSES" ]]; then rc=1; else args+=("$arg"); fi
    done
    builtin kill ${args[@]+"${args[@]}"} || rc=$?
    return "$rc"
  }
  export -f kill
  KILL_REFUSES=${pids[-1]} PROJECT_ROOT=$work/proj exec "$kill_sh"
) > "$work/kill.log" 2>&1 || rc=$?
if [[ $rc == 1 ]] && grep -q "survived SIGKILL" "$work/kill.log" &&
  grep -qw "${pids[-1]}" "$work/kill.log" && grep -q "No compose file" "$work/kill.log" &&
  kill -0 "${pids[-1]}"; then
  echo "PASS ${labels[-1]}, and the compose step still runs"
else
  echo "FAIL ${labels[-1]} (exit $rc)"
  cat "$work/kill.log"
  fails=$((fails + 1))
fi

listing_fails() { # listing_fails LABEL STUB-DIR ERROR: kill.sh with STUB-DIR first on PATH fails with ERROR, signals nothing (the last stand-in survives) and still runs the compose step
  local rc=0
  PATH=$2:$PATH PROJECT_ROOT=$work/proj "$kill_sh" > "$work/kill.log" 2>&1 || rc=$?
  if [[ $rc == 1 ]] && grep -qF "ERROR: cannot list this project's processes: $3" "$work/kill.log" &&
    grep -q "No compose file" "$work/kill.log" && ! grep -qE "No Quarkus/Maven|stopped|Stopping" "$work/kill.log" &&
    kill -0 "${pids[-1]}"; then
    echo "PASS $1, and the compose step still runs"
  else
    echo "FAIL $1 (exit $rc)"
    cat "$work/kill.log"
    fails=$((fails + 1))
  fi
}

# A failing pgrep (status 2, not "no match").
mkdir "$work/stub"
printf '#!/bin/sh\nexit 2\n' > "$work/stub/pgrep"
chmod +x "$work/stub/pgrep"
spawn "a failing pgrep leaves this project's JVM alone" "$work/proj"
listing_fails "${labels[-1]}" "$work/stub" "pgrep failed."

# A ps that cannot read a process, as busybox's takes no -p: the run fails
# whether pgrep would list this project's JVM or report no match (status 1,
# which busybox's pgrep also returns on an error), and before the first pgrep:
# the no-match pgrep leaves a marker when it runs.
mkdir "$work/ps" "$work/ps-nomatch"
printf '#!/bin/sh\necho "ps: unrecognized option: w" >&2\nexit 1\n' > "$work/ps/ps"
printf '#!/bin/sh\n: > "%s"\nexit 1\n' "$work/pgrep-ran" > "$work/ps-nomatch/pgrep"
cp "$work/ps/ps" "$work/ps-nomatch/ps"
chmod +x "$work/ps/ps" "$work/ps-nomatch/ps" "$work/ps-nomatch/pgrep"
ps_error="ps cannot read a process's command (make kill needs a procps or BSD ps; busybox's is not supported)."
listing_fails "a ps that cannot read a process leaves this project's JVM alone" "$work/ps" "$ps_error"
listing_fails "a ps that cannot read a process fails the run though pgrep matches nothing" "$work/ps-nomatch" "$ps_error"
if [[ -e $work/pgrep-ran ]]; then
  echo "FAIL the ps probe runs before the first pgrep (pgrep ran)"
  fails=$((fails + 1))
else
  echo "PASS the ps probe runs before the first pgrep"
fi

# pgrep's "no match" (status 1, no output) is not a failure.
printf '#!/bin/sh\nexit 1\n' > "$work/stub/pgrep"
rc=0
PATH=$work/stub:$PATH PROJECT_ROOT=$work/proj "$kill_sh" > "$work/kill.log" 2>&1 || rc=$?
if [[ $rc == 0 ]] && grep -qF "No Quarkus/Maven processes of this project found." "$work/kill.log" &&
  grep -q "No compose file" "$work/kill.log"; then
  echo "PASS a pgrep without a match is no failure, and the compose step runs"
else
  echo "FAIL a pgrep without a match (exit $rc)"
  cat "$work/kill.log"
  fails=$((fails + 1))
fi

# A pgrep that works for its first LIMIT calls and fails after that, so that
# the refresh after SIGTERM (LIMIT 1) or inside the SIGKILL wait loop (LIMIT 2)
# fails: no "stopped", the error, the compose step, exit 1.
real_pgrep=$(command -v pgrep)
flaky_pgrep() { # flaky_pgrep LIMIT
  # shellcheck disable=SC2016 # the stub's own expansions
  printf '#!/bin/sh\nn=$(cat "%s" 2> /dev/null || echo 0)\nn=$((n + 1))\necho "$n" > "%s"\n[ "$n" -le %s ] && exec "%s" "$@"\nexit 2\n' \
    "$work/count" "$work/count" "$1" "$real_pgrep" > "$work/stub/pgrep"
  rm -f "$work/count"
}
flaky_run() { # flaky_run LABEL LIMIT PATTERN: kill.sh over the flaky pgrep; the stand-in is the last one
  local label=$1 rc=0
  flaky_pgrep "$2"
  PATH=$work/stub:$PATH PROJECT_ROOT=$work/proj "$kill_sh" > "$work/kill.log" 2>&1 || rc=$?
  if [[ $rc == 1 ]] && grep -qF "ERROR: cannot list this project's processes: pgrep failed." "$work/kill.log" &&
    grep -qE "$3" "$work/kill.log" && ! grep -q "Quarkus/Maven processes stopped" "$work/kill.log" &&
    grep -q "No compose file" "$work/kill.log" && ! kill -0 "${pids[-1]}" 2> /dev/null; then
    echo "PASS $label"
  else
    echo "FAIL $label (exit $rc)"
    cat "$work/kill.log"
    fails=$((fails + 1))
  fi
}
spawn "a pgrep failing after SIGTERM fails the run, not stopped" "$work/proj"
flaky_run "${labels[-1]}" 1 "Stopping"
standin "a pgrep failing in the SIGKILL wait loop fails the run after the SIGKILL" \
  'trap "" TERM; while :; do sleep 1; done' "-Dmaven.multiModuleProjectDirectory=$work/proj" "$work/proj/target/classes" org.codehaus.plexus.classworlds.launcher.Launcher
flaky_run "${labels[-1]}" 2 "Force killing"

# compose LABEL EXIT DOWN WANT DIR...: kill.sh with a compose file and no process of the project, over a docker with a
# container started from each DIR (none: one without the label; ps or inspect alone: that command fails). It exits EXIT,
# says WANT and runs down only where DOWN is yes.
mkdir "$work/docker"
printf '#!/bin/sh\nexit 1\n' > "$work/docker/pgrep"
cat > "$work/docker/docker" << STUB
#!/bin/sh
dirs=\$(cat "$work/dirs")
case "\$*" in
info) ;;
"compose ps -a -q") [ "\$dirs" != ps ] || exit 1; [ -z "\$dirs" ] || seq "\$(wc -l < "$work/dirs")" ;;
"inspect --format {{index .Config.Labels \"com.docker.compose.project.working_dir\"}} 1"*)
  [ "\$dirs" != inspect ] || exit 1; sed 's/^none\$//' "$work/dirs" ;;
"compose down"*) echo "\$(pwd -P) \$*" >> "$work/downs" ;;
*) echo "unexpected: docker \$*"; exit 2 ;;
esac
STUB
chmod +x "$work/docker/pgrep" "$work/docker/docker"
compose() {
  local label=$1 exit=$2 down=$3 want=$4 rc=0
  shift 4
  : > "$work/downs"
  : > "$work/dirs"
  [[ $# == 0 ]] || printf '%s\n' "$@" > "$work/dirs"
  touch "$work/proj/compose.yaml"
  PATH=$work/docker:$PATH PROJECT_ROOT=$work/proj "$kill_sh" > "$work/kill.log" 2>&1 || rc=$?
  rm "$work/proj/compose.yaml"
  if [[ $rc == "$exit" && $(< "$work/kill.log") == *"$want"* ]] &&
    [[ $(< "$work/downs") == "$([[ $down == no ]] || echo "$proj_phys compose down --remove-orphans")" ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label (exit $rc, down: $(< "$work/downs"))"
    cat "$work/kill.log"
    fails=$((fails + 1))
  fi
}
by_hand=$'\nRun docker compose down there, or docker compose down --remove-orphans here to remove them all.'
compose "without a container, down runs" 0 yes "Running docker compose down..."
compose "containers started here, also by a symlink's path: down runs" 0 yes "Running docker compose down..." "$work/proj" "$work/link"
compose "containers of another checkout alone: no down, the directory named" 0 no "started from"$'\n'"  $work/other$by_hand" "$work/other" "$work/other"
compose "a directory that is gone is said to be" 0 no "  $work/none (no such directory here)$by_hand" "$work/none"
compose "this checkout's containers beside another's: no down, and the run fails" 1 no \
  "  $work/other$by_hand"$'\n'"ERROR: this checkout's own containers were not removed." "$work/other" "$work/proj"
compose "a container without the label: no down" 0 no "  an unknown directory (a container without the label)$by_hand" none
compose "a control character in a directory is replaced" 0 no "  $work/e?c (no such directory here)$by_hand" "$work/e"$'\033c'
compose "the same before another checkout's: no failure" 0 no "  $work/other$by_hand" none "$work/other"
for command in ps inspect; do
  compose "a docker $command that fails: no down, and the run fails" 1 no "ERROR: cannot list this compose project's containers" "$command"
done

[[ $fails == 0 ]]
