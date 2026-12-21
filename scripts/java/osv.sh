#!/bin/bash
# Usage, in the project root: osv.sh EFFECTIVE SBOM OUT
# Scan SBOM, the CycloneDX SBOM make audit's Maven run wrote (its file name must be bom.json, which osv-scanner reads
# as one), with a pinned osv-scanner against the OSV database of the Maven ecosystem, and judge the result with
# audit.py judge against the [[java.audit.accepted]] entries of devkit.toml. EFFECTIVE is the build's effective POM
# (the modules the SBOM must hold); OUT is written by the judge: the dependency-check suppression file, the project's
# own plus one rule per accepted finding. Runs no Maven and never sees NVD_API_KEY.
# Exit 0: no finding that fails; 1: findings (the judge's output has them), the caller still runs dependency-check,
# then fails; 2: the scan could not be judged (a download, the scanner or the judgement failed), which the caller
# treats as a failed audit before anything else runs. Any other status of a step is 2, never a pass.
#
# The scanner is downloaded once per platform into the tools cache and checked against the sha256 pinned below
# before it can run (fetch_sealed_file). The database changes daily, so it has no pin: it is fetched over https
# into a private directory on every run, checked to be a zip archive, and trusted as far as TLS goes; its
# Last-Modified is printed. The scan runs offline against that directory, with an empty config of devkit's own,
# so that an osv-scanner.toml in the project has no say: accepting is devkit.toml's [[java.audit.accepted]].
#
# Bumping: set `version`; fetch the release's osv-scanner_SHA256SUMS; cross-check each of the four platforms'
# hashes against the release API's per-asset `digest`
# (api.github.com/repos/google/osv-scanner/releases/tags/v<version>); update all four arms in one commit; re-run
# the java part's make audit checks (tests/run.sh --only 'make audit|OSV' java), which read the report format the
# judge (audit.py report_of) expects.
set -eEuo pipefail

# shellcheck source=SCRIPTDIR/../lib/fetch.sh
. "$DEVKIT/scripts/lib/fetch.sh"

result=
tmp=
trap 'exit 2' ERR
# A step that dies without its own status (an unset variable exits 1) leaves $result empty: that is 2, never a finding.
trap '[[ -z $tmp ]] || rm -rf -- "$tmp"; [[ -n $result ]] || exit 2' EXIT

die() {
  echo "ERROR: make audit (OSV): $*" >&2
  result=2
  exit 2
}

(($# == 3)) || die "usage: osv.sh EFFECTIVE SBOM OUT"
effective=$1 sbom=$2 out=$3
[[ ${sbom##*/} == bom.json ]] || die "the SBOM is named ${sbom##*/}, which osv-scanner reads only as bom.json"
# Nothing here needs the key, and no step may pass it on.
unset NVD_API_KEY
# osv-scanner reads OSV_SCANNER_* variables as flags (the database directory, offline mode, ...): ours are set below.
for name in $(compgen -e); do
  [[ $name != OSV_* ]] || unset "$name"
done

version=2.8.0
case "$(uname -s)/$(uname -m)" in
  Linux/x86_64) platform=linux_amd64 sha256=8ef2f8645e489d8801cfa658c6e7baca2a51e8972170a09e80bedd4ccb768494 ;;
  Linux/aarch64 | Linux/arm64) platform=linux_arm64 sha256=ec0fa80a543d7d932b9dbc2e8dab5ccf683a10ca236dde51070509bb04a43f63 ;;
  Darwin/x86_64) platform=darwin_amd64 sha256=50661472be93586c427e9bcb285663570e1498f1fa6524e3de539cf6fe23b784 ;;
  Darwin/arm64) platform=darwin_arm64 sha256=43dae2cfd45e3ccddeef50218a098a89b35e6f72aad500b94095cea58fad3ee8 ;;
  *) die "devkit pins no osv-scanner build for $(uname -s)/$(uname -m)" ;;
esac

tools=${XDG_CACHE_HOME:-$HOME/.cache}/devkit/tools
case $tools in /*) ;; *) die "tools cache $tools is not an absolute path" ;; esac
dir=$tools/osv-scanner-$version-$platform scanner=$dir/osv-scanner
if [[ ! -e $scanner ]]; then
  [[ ! -e $dir && ! -L $dir ]] || die "$dir has no osv-scanner; remove it (chmod -R u+w '$dir'; rm -rf '$dir') and retry"
  echo "make audit: downloading osv-scanner $version ($platform)"
  fetch_sealed_file "make audit (OSV)" "https://github.com/google/osv-scanner/releases/download/v$version/osv-scanner_$platform" \
    "$sha256" "$dir" osv-scanner || die "cannot install osv-scanner; see above. To fix: check the network and any proxy curl reads, then rerun."
fi

tmp=$(mktemp -d) # private (0700): the database, the report and the scan's working directory
db=$tmp/db/osv-scalibr/Maven
mkdir -p "$db" "$tmp/scan"
# https only (also across redirects), timed, capped at 500 MiB (the file is about 10 MB), retried as fetch.sh does.
# The size limit holds twice, as there: --max-filesize, and a file-size limit on curl alone for a source that states none.
retry=--retry-connrefused
[[ $(curl --help all 2>/dev/null) != *--retry-all-errors* ]] || retry=--retry-all-errors
url=https://osv-vulnerabilities.storage.googleapis.com/Maven/all.zip
(
  set +o posix
  trap '' XFSZ
  limit=$(ulimit -S -f)
  if [[ ! $limit =~ ^[0-9]+$ ]] || ((limit >= 500 * 1024)); then
    ulimit -S -f $((500 * 1024)) || exit 1
  fi
  exec curl -fsSL --globoff --proto '=https' --proto-redir '=https' --tlsv1.2 --connect-timeout 10 --max-time 300 \
    --max-filesize 500M --retry 3 "$retry" --retry-max-time 300 -D "$tmp/headers" -o "$db/all.zip" "$url"
) || die "cannot download the OSV database from $url. To fix: check the network, then rerun."
# The last response's header, after any redirect or retry; printable characters only.
modified=$(sed -n 's/^[Ll]ast-[Mm]odified:[[:space:]]*//p' "$tmp/headers" | tail -n1 | tr -cd '[:print:]')
echo "OSV database: Maven/all.zip, Last-Modified: ${modified:-not sent}"
python3 -I "$DEVKIT/scripts/java/audit.py" check-db "$db/all.zip" || die "the downloaded OSV database is unusable (above)."

: >"$tmp/empty.toml"
project=
[[ ! -f dependency-check-suppression.xml ]] || project=$PWD/dependency-check-suppression.xml
# Any status of the scanner goes to the judge, which accepts 0 and 1 (its results) and 128 (no package) only.
scan=0
(cd "$tmp/scan" && OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY=$tmp/db "$scanner" scan source --offline --format json --all-packages \
  --output-file "$tmp/report.json" --config "$tmp/empty.toml" -L "$sbom") || scan=$?
judged=0
python3 -I "$DEVKIT/scripts/java/audit.py" judge "$effective" "$sbom" "$scan" "$tmp/report.json" "$project" "$out" || judged=$?
case $judged in 0 | 1) result=$judged ;; *) result=2 ;; esac
exit "$result"
