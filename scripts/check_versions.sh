#!/bin/bash

# devkit's own `make check-versions`: report newer releases of the version pins of every parent POM in
# java/ and of the two Maven plugins check_frontend_deps.py runs. Those two are pinned in that script,
# not in a POM, so version_check.py reads them from a POM made here. Visits every one; the exit status
# is 1 if any failed. Needs python3 3.11 or later and the network.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
# shellcheck source=SCRIPTDIR/lib/python.sh
. scripts/lib/python.sh
# shellcheck source=SCRIPTDIR/lib/tree.sh
. scripts/lib/tree.sh
python3_floor
tmp=$(mktemp -d)
trap 'rm -rf -- "${tmp:?}"' EXIT
trap 'exit 1' HUP INT TERM

failed=0
# visit LABEL DIR: version_check.py's report on DIR/pom.xml, under the heading LABEL
visit() {
    echo "== $1"
    PROJECT_ROOT=$2 python3 -I scripts/java/version_check.py || failed=1
}

for pom in java/*/pom.xml; do visit "${pom%/pom.xml}" "${pom%/pom.xml}"; done

plugins=$(frontend_plugins . |
    sed 's|\(.*\):\(.*\):\(.*\)|<plugin><groupId>\1</groupId><artifactId>\2</artifactId><version>\3</version></plugin>|')
(($(wc -l <<<"$plugins") == 2)) || {
    echo "ERROR: check_frontend_deps.py does not pin exactly HELP_EVALUATE and DEPENDENCY_GET." >&2
    exit 1
}
echo "<project xmlns=\"http://maven.apache.org/POM/4.0.0\">$plugins</project>" >"$tmp/pom.xml"
visit scripts/java/check_frontend_deps.py "$tmp"
exit "$failed"
