#!/usr/bin/env bash
# Tests for scripts/java/kill.sh: stand-in processes, run as "java" with a
# command line naming a project, and kill.sh with PROJECT_ROOT at a temp
# project.
# Only the project's own JVM may die, and one it cannot signal must be
# reported, not passed over. Prints PASS/FAIL per process.
set -euo pipefail

kill_sh=$(cd "$(dirname "$0")/.." && pwd)/scripts/java/kill.sh
work=$(mktemp -d)
pids=()
trap 'kill "${pids[@]}" 2> /dev/null || :; rm -rf "$work"' EXIT
mkdir -p "$work/proj/maven/bin" "$work/other/maven/bin" "$work/proj2/maven/bin"
# A path holding the project root right after a non-boundary character, and the
# other form of a symlinked project.
mkdir -p "$work/x$work/proj/maven/bin" "$work/d=$work/proj/maven/bin" "$work/d:$work/proj/maven/bin"
ln -s "$work/proj" "$work/link"
proj_phys=$(cd "$work/proj" && pwd -P)
fails=0

# The stand-ins run the way a real JVM does: the executable is a symlink to
# sleep named java, in a directory of the project it stands for, so its
# command line names that project ("<project>/maven/bin/java 300"). ps shows
# argv[0] as the command on macOS and the executable's name on Linux; a
# stand-in that put the whole command line into argv[0] (exec -a) would show
# on macOS as a command named after the project directory, which no real JVM
# does.
for d in proj other proj2 "x$work/proj" "d=$work/proj" "d:$work/proj"; do ln -s "$(command -v sleep)" "$work/$d/maven/bin/java"; done

labels=()
spawn() { # spawn LABEL PROJECT-DIR [non-jvm]: a JVM stand-in (or sleep) naming PROJECT-DIR, once it runs
  local comm _
  if [[ ${3:-} == non-jvm ]]; then
    bash -c 'exec -a "sleep $1/maven" "$0" 300' "$(command -v sleep)" "$2" &
  else
    "$2/maven/bin/java" 300 &
  fi
  pids+=($!) labels+=("$1")
  for _ in {1..50}; do # until the forked bash has exec'd the stand-in, at most 5 s
    comm=$(ps -ww -o comm= -p "$!" || :)
    [[ -z $comm || ${comm##*/} == bash ]] || return 0
    sleep 0.1
  done
  echo "FAIL $1 (the stand-in never started)"
  fails=$((fails + 1))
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
kill_run() { # kill_run LABEL ALIVE PROJECT-DIR ROOT RUN-FROM [VAR=value...]
  local label=$1 alive=$2 dir=$3 root=$4 from=$5
  shift 5
  spawn "$label" "$dir"
  (cd "$from" && env "$@" PROJECT_ROOT="$root" "$kill_sh") > "$work/kill.log" 2>&1 || {
    cat "$work/kill.log"
    fails=$((fails + 1))
  }
  report "$((${#pids[@]} - 1))" "$alive"
}
kill_run "a JVM naming the logical form of the project is killed" no "$work/link" "$proj_phys" "$work/link"
kill_run "a JVM naming the physical form of the project is killed" no "$proj_phys" "$work/link" "$work"
kill_run "a JVM of an unrelated working directory survives" yes "$work/other" "$work/proj" "$work/other"
kill_run "a JVM is killed under a narrow COLUMNS" no "$work/proj" "$work/proj" "$work" COLUMNS=12
kill_run "a JVM naming the project after = is killed" no "$work/d=$work/proj" "$work/proj" "$work"
kill_run "a JVM naming the project after : is killed" no "$work/d:$work/proj" "$work/proj" "$work"
cd "$work/other" # so the next stand-in's command line names its path as ./maven/...
kill_run "a relative PROJECT_ROOT stops no JVM naming a relative path" yes . . "$work/proj"
cd - > /dev/null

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

[[ $fails == 0 ]]
