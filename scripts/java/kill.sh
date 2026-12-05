#!/bin/bash

set -euo pipefail

# The PWD a recipe inherits is the path the user ran make from, which may be the other form of a
# symlinked checkout.
inherited_pwd=${PWD:-}
# An empty PROJECT_ROOT would match every process below.
cd "${PROJECT_ROOT:?}"

# The project's directory as PROJECT_ROOT, physically and as the inherited PWD: each that is
# absolute and names this directory (a relative one would match any argument naming that path).
roots=()
for root in "$PROJECT_ROOT" "$(pwd -P)" "$inherited_pwd"; do
    [[ $root == /* && $root -ef . ]] || continue
    roots+=("$root")
done

# pids of this project's Quarkus and Maven processes: JVMs whose command line names the project
# directory or a path inside it (-Dmaven.multiModuleProjectDirectory, target/ jars, ...) after a
# word, = or : boundary, in any of $roots. JVMs only, so an editor or shell with the project open
# survives. ps -ww: ps may cut its column to a terminal width (procps only when COLUMNS is set).
project_pids() {
    local pid comm args root
    for pid in $(pgrep -f 'quarkus|maven' || :); do
        comm=$(ps -ww -o comm= -p "$pid" || :)
        [[ ${comm##*/} == java ]] || continue
        args=" $(ps -ww -o args= -p "$pid" || :) "
        for root in "${roots[@]}"; do
            if [[ $args == *[\ =:]"$root"[/\ ]* ]]; then
                echo "$pid"
                break
            fi
        done
    done
    return 0
}

failed=false
pids=$(project_pids)
if [[ -n $pids ]]; then
    echo "Stopping this project's Quarkus/Maven processes..."
    # shellcheck disable=SC2086 # one argument per pid
    kill $pids 2> /dev/null || :
    sleep 2
    pids=$(project_pids)
    if [[ -n $pids ]]; then
        echo "Force killing the remaining ones..."
        # shellcheck disable=SC2086
        kill -9 $pids 2> /dev/null || :
        # SIGKILL lands once a thread leaves uninterruptible I/O; give it a few seconds.
        for _ in 1 2 3 4 5; do
            sleep 1
            pids=$(project_pids)
            [[ -n $pids ]] || break
        done
    fi
    if [[ -n $pids ]]; then
        # A JVM this user cannot signal (e.g. one started as root) survives both.
        echo "ERROR: these processes of this project survived SIGKILL:" >&2
        ps -o user=,pid=,args= -p "${pids//$'\n'/,}" >&2 || :
        echo "Please stop them as the user that owns them." >&2
        failed=true
    else
        echo "Quarkus/Maven processes stopped."
    fi
else
    echo "No Quarkus/Maven processes of this project found."
fi

# The project's own compose services only: `docker compose down` finds the compose file and the
# compose project name in this directory, and leaves every other container alone.
# The file check keeps compose from walking up to a parent directory's compose file.
if [[ ! -e compose.yaml && ! -e compose.yml && ! -e docker-compose.yaml && ! -e docker-compose.yml ]]; then
    echo "No compose file; no containers to stop."
elif command -v docker &> /dev/null && docker info &> /dev/null; then
    echo "Running docker compose down..."
    docker compose down --remove-orphans || {
        echo "ERROR: docker compose down failed." >&2
        failed=true
    }
else
    echo "Docker is not installed or not running. Skipping docker compose down."
fi

if [[ $failed == true ]]; then
    echo "Process cleanup incomplete; see the errors above." >&2
    exit 1
fi
echo "Process cleanup complete."
