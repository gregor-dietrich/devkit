#!/bin/bash

set -euo pipefail

# The PWD a recipe inherits is the path the user ran make from, which may be the other form of a
# symlinked checkout.
inherited_pwd=${PWD:-}
# An empty PROJECT_ROOT would match every process below.
cd "${PROJECT_ROOT:?}"
# shellcheck source=SCRIPTDIR/../lib/inert.sh
. "$DEVKIT/scripts/lib/inert.sh"

# The project's directory as PROJECT_ROOT, physically and as the inherited PWD: each that is
# absolute and names this directory (a relative one would match any argument naming that path).
roots=()
for root in "$PROJECT_ROOT" "$(pwd -P)" "$inherited_pwd"; do
    [[ $root == /* && $root -ef . ]] || continue
    roots+=("$root")
done

# names_root ARGS ROOT: status 0 when ARGS, a command line joined with spaces and padded with one
# at each end, names ROOT or a path inside it after a space, = or : (else 1). ROOT followed by a
# slash does. ROOT followed by a space ends an argument only when no existing path "ROOT <name>"
# explains the space: for each such occurrence, in order, "<name>" is the rest of the path component
# after the space, or any prefix of it that ends just before a space. Other occurrences (ROOT
# followed by anything else) are skipped. Each occurrence is cut off with a suffix removal: a prefix
# strip rescans from the start and is quadratic in the offset of a late match. [[ -e ]] needs search
# permission on ROOT's parent only.
names_root() {
    local rest=$1 root=$2 pre comp
    [[ $rest == *[\ =:]"$root"/* ]] && return 0
    while [[ $rest == *[\ =:]"$root"" "* ]]; do
        pre=${rest%%[\ =:]"$root"" "*}
        rest=${rest:${#pre}+1+${#root}}
        comp=${rest#" "}
        comp=${comp%%/*}
        while [[ ! -e "$root $comp" ]]; do
            [[ $comp == *" "* ]] || return 0
            comp=${comp% *}
        done
    done
    return 1
}

# ps_field FIELD PID: PID's FIELD (comm or args) as ps prints it. -ww: ps may cut its column to a
# terminal width (procps only when COLUMNS is set).
ps_field() { ps -ww -o "$1=" -p "$2"; }

# pids of this project's Quarkus and Maven processes: JVMs whose command line names the project
# directory or a path inside it (-Dmaven.multiModuleProjectDirectory, target/ jars, ...) after a
# word, = or : boundary, in any of $roots. ps joins arguments with spaces, so the root followed by a
# space counts as the end of an argument only when no existing path `<root> <name>` (a copy of the
# checkout) explains it. JVMs only, so an editor or shell with the project open survives. A failing
# pgrep fails the caller, as its status 1 alone means no match. ps_reads has passed, so a candidate
# ps cannot read has exited since pgrep listed it.
project_pids() {
    local pid comm args root list
    list=$(pgrep -f 'quarkus|maven') || [[ $? == 1 ]] || return 1
    for pid in $list; do
        comm=$(ps_field comm "$pid" || :)
        [[ ${comm##*/} == java ]] || continue
        args=" $(ps_field args "$pid" || :) "
        for root in "${roots[@]}"; do
            if names_root "$args" "$root"; then
                echo "$pid"
                break
            fi
        done
    done
    return 0
}

# ps_reads: status 0 when ps_field reads this shell's comm and args, as project_pids reads a
# candidate's. A ps that cannot would make every candidate read as "not a JVM", and the run would
# find nothing and pass. procps and BSD ps can; busybox's cannot (it takes no -p) and is not
# supported. Probing before the first pgrep also keeps busybox's pgrep, which exits 1 on an error
# as on no match, from passing; a busybox pgrep beside a procps or BSD ps is not supported either.
ps_reads() {
    local comm args
    comm=$(ps_field comm "$$") && args=$(ps_field args "$$") && [[ -n $comm && -n $args ]]
}

failed=false
# refresh: pids = this project's processes. A failure is reported and fails the run, and leaves pids
# empty: callers tell it from "none left" by $failed (nothing else has set it by then).
refresh() {
    pids=$(project_pids) || {
        echo "ERROR: cannot list this project's processes: pgrep failed." >&2
        failed=true
        pids=
        return 1
    }
}

if ! ps_reads; then
    echo "ERROR: cannot list this project's processes: ps cannot read a process's command" \
        "(make kill needs a procps or BSD ps; busybox's is not supported)." >&2
    failed=true
elif ! refresh; then
    : # reported; nothing is signalled
elif [[ -n $pids ]]; then
    echo "Stopping this project's Quarkus/Maven processes..."
    # shellcheck disable=SC2086 # one argument per pid
    kill $pids 2> /dev/null || :
    sleep 2
    if refresh && [[ -n $pids ]]; then
        echo "Force killing the remaining ones..."
        # shellcheck disable=SC2086
        kill -9 $pids 2> /dev/null || :
        # SIGKILL lands once a thread leaves uninterruptible I/O; give it a few seconds.
        for _ in 1 2 3 4 5; do
            sleep 1
            refresh || break
            [[ -n $pids ]] || break
        done
    fi
    if [[ -n $pids ]]; then
        # A JVM this user cannot signal (e.g. one started as root) survives both.
        echo "ERROR: these processes of this project survived SIGKILL:" >&2
        ps -ww -o user=,pid=,args= -p "${pids//$'\n'/,}" >&2 || :
        echo "Please stop them as the user that owns them." >&2
        failed=true
    elif [[ $failed == false ]]; then
        echo "Quarkus/Maven processes stopped."
    fi
else
    echo "No Quarkus/Maven processes of this project found."
fi

# The project's own compose services only. The file check keeps compose from walking up to a parent
# directory's compose file. Compose names a project after its directory unless told otherwise, so
# another checkout may have the same one, and down would remove its containers too: each container's
# label says which directory it was started from (-ef: by the path compose came by, a symlink
# included). docker inspect reads it, as Compose 2.20's ps takes no template. Accepted: a
# COMPOSE_FILE whose first file is in another directory counts as another checkout.
if [[ ! -e compose.yaml && ! -e compose.yml && ! -e docker-compose.yaml && ! -e docker-compose.yml ]]; then
    echo "No compose file; no containers to stop."
elif command -v docker &> /dev/null && docker info &> /dev/null; then
    own=false others=
    # shellcheck disable=SC2086 # one argument per id
    if ! ids=$(docker compose ps -a -q) || ! dirs=$([[ -z $ids ]] ||
        docker inspect --format '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' $ids | LC_ALL=C sort -u); then
        echo "ERROR: cannot list this compose project's containers, so docker compose down was not run." >&2
        failed=true
    else
        while IFS= read -r dir; do
            if [[ -z $ids || $dir -ef . ]]; then
                own=true # or no container at all, where down may still remove a network
            else
                [[ -z $dir || -d $dir ]] || dir+=" (no such directory here)"
                others+="  ${dir:-an unknown directory (a container without the label)}"$'\n'
            fi
        done <<< "$dirs"
        if [[ -z $others ]]; then
            echo "Running docker compose down..."
            docker compose down --remove-orphans || {
                echo "ERROR: docker compose down failed." >&2
                failed=true
            }
        else
            echo "Skipping docker compose down: it would also remove this compose project's containers started from"
            printf '%s' "$others" | inert_lines
            echo "Run docker compose down there, or docker compose down --remove-orphans here to remove them all."
            if [[ $own == true ]]; then
                echo "ERROR: this checkout's own containers were not removed." >&2
                failed=true
            fi
        fi
    fi
else
    echo "Docker is not installed or not running. Skipping docker compose down."
fi

if [[ $failed == true ]]; then
    echo "Process cleanup incomplete; see the errors above." >&2
    exit 1
fi
echo "Process cleanup complete."
