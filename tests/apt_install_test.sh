#!/usr/bin/env bash
# Tests for .gitea/apt_install.sh, with stubs first on PATH: timeout logs its
# arguments and exits with the status the case's plan gives for that call,
# without running apt-get, whose own stub only fails, so a call without the
# limit is seen. sleep logs its argument and returns at once, and dpkg-query
# prints the case's package states. The script's messages go to the same log.
# Prints PASS/FAIL per case. No apt, no network.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT
fails=0

mkdir "$work/bin"
cat >"$work/bin/timeout" <<'TIMEOUT'
#!/bin/bash
{ printf '%q ' "$@"; echo; } >>"$WORK/log"
exit "$(sed -n "$(grep -c '^-k' "$WORK/log")p" "$WORK/plan")"
TIMEOUT
cat >"$work/bin/apt-get" <<'APT'
#!/bin/sh
echo "apt-get without a time limit"
exit 1
APT
cat >"$work/bin/sleep" <<'SLEEP'
#!/bin/sh
echo "sleep $*" >>"$WORK/log"
SLEEP
cat >"$work/bin/dpkg-query" <<'QUERY'
#!/bin/bash
[[ $# == 4 && "$*" == '-W -f=${db:Status-Status}  make procps' ]] && printf %s "$STATE"
QUERY
chmod +x "$work/bin/"*
export WORK=$work

cache="-o Acquire::http::Proxy=http://apt.vptr.de:3142"
direct="-o Acquire::http::Proxy=DIRECT"
download="install -y --download-only make procps"
install="install -y --no-download make procps"

# ran ARGUMENTS: the log line of an apt-get call under the limit
ran() { echo "-k 10 180 apt-get -qq $1 "; }
# failed ARGUMENTS STATUS: the log lines of such a call that fails
failed() {
  ran "$1"
  echo "apt_install.sh: apt-get $1 failed (exit $2; 124 is the 180 s limit, 137 a kill)"
}

# run_case LABEL STATUS STATE PLAN LOG: STATE is what dpkg-query prints, PLAN is the exit status of each apt-get call in turn
run_case() {
  local label=$1 want=$2 rc=0
  tr ' ' '\n' <<<"$4" >"$work/plan"
  : >"$work/log"
  STATE=$3 PATH=$work/bin:$PATH "$root/.gitea/apt_install.sh" make procps >>"$work/log" 2>&1 || rc=$?
  if [[ $rc == "$want" && $(<"$work/log") == "$5" ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label (status $rc)"
    sed 's/^/    /' "$work/log"
    fails=$((fails + 1))
  fi
}

run_case "installed packages need no apt-get" 0 "installed installed " "" ""
run_case "the first attempt goes through the cache" 0 "installed config-files " "0 0 0" \
  "$(echo "sleep 0"; ran "$cache update"; ran "$cache $download"; ran "$install")"
run_case "a failed update is retried direct" 0 "installed not-installed " "100 0 0 0" \
  "$(echo "sleep 0"; failed "$cache update" 100
    echo "sleep 15"; ran "$direct update"; ran "$direct $download"; ran "$install")"
run_case "a download that hits the limit starts over with update" 0 "installed not-installed " "0 124 0 0 0" \
  "$(echo "sleep 0"; ran "$cache update"; failed "$cache $download" 124
    echo "sleep 15"; ran "$direct update"; ran "$direct $download"; ran "$install")"
run_case "a failed install is not retried" 124 "installed not-installed " "0 0 124" \
  "$(echo "sleep 0"; ran "$cache update"; ran "$cache $download"; failed "$install" 124)"
run_case "four failed attempts fail the step" 1 "installed not-installed " "100 100 100 100" \
  "$(echo "sleep 0"; failed "$cache update" 100
    echo "sleep 15"; failed "$direct update" 100
    echo "sleep 15"; failed "$cache update" 100
    echo "sleep 15"; failed "$direct update" 100
    echo "apt_install.sh: could not download make procps")"

exit $((fails > 0))
