#!/usr/bin/env bash
# Installs the given packages in a CI job, as root: .gitea/apt_install.sh PACKAGE...
# When all of them are installed, it uses no network.
# A distribution's servers can disagree for hours while they sync (seen on
# Ubuntu's), which fails apt-get update with "File has unexpected size", and
# apt's own Acquire::Retries does not retry that. So update and the download are
# tried up to four times, 15 s apart, alternating between the network's package
# cache (apt-cacher-ng, which can hold an older, consistent index) and the
# distribution's servers. An unreachable cache only makes update warn; the
# download then fails, and the next attempt goes direct. Each apt-get call is
# ended after 180 s: one that hangs would otherwise hold the job until the
# runner's own timeout. At worst that adds up to about 30 minutes. The install
# runs once, from the downloaded files: ending apt-get leaves its dpkg running
# and holding the lock, so a retry would fail.
# A stale or hostile cache can keep a job on an old index, whose signature stays
# valid (Debian's main suite names no expiry), but cannot forge a package.
set -euo pipefail

apt() { # ARGUMENT...: apt-get under the time limit
  timeout -k 10 180 apt-get -qq "$@" || {
    local rc=$?
    echo "apt_install.sh: apt-get $* failed (exit $rc; 124 is the 180 s limit, 137 a kill)" >&2
    return "$rc"
  }
}

# dpkg -s would also pass a removed package whose configuration files remain
if state=$(dpkg-query -W -f='${db:Status-Status} ' "$@" 2>/dev/null) && [[ $state =~ ^(installed )+$ ]]; then exit 0; fi

cache=http://apt.vptr.de:3142
pause=0
for proxy in "$cache" DIRECT "$cache" DIRECT; do
  sleep "$pause"
  pause=15
  via=(-o "Acquire::http::Proxy=$proxy")
  if apt "${via[@]}" update && apt "${via[@]}" install -y --download-only "$@"; then
    apt install -y --no-download "$@"
    exit
  fi
done
echo "apt_install.sh: could not download $*" >&2
exit 1
