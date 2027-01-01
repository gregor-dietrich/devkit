#!/bin/bash

# Sourced, with DEVKIT set, by the scripts of make audit that scan with osv-scanner, so that its two scans run the
# same one. Sets scanner to the path of devkit's pinned osv-scanner, downloading it first when the tools cache lacks
# it, and unsets every OSV_* variable. Also sets name, version, platform, sha256, tools and dir. On failure it prints
# an ERROR line and exits 1.
#
# The scanner is downloaded once per platform into the tools cache and checked against the sha256 pinned below
# before it can run (fetch_sealed_file).
#
# Bumping: set `version`; fetch the release's osv-scanner_SHA256SUMS; cross-check each of the four platforms'
# hashes against the release API's per-asset `digest`
# (api.github.com/repos/google/osv-scanner/releases/tags/v<version>); update all four arms in one commit; re-run
# the java part's make audit checks (tests/run.sh --only 'make audit|OSV' java), which read the report
# format the judges (audit.py packages_of, frontend_licenses.py) expect.

# shellcheck source=SCRIPTDIR/fetch.sh
. "$DEVKIT/scripts/lib/fetch.sh"

no_scanner() {
  echo "ERROR: make audit: $*" >&2
  exit 1
}

# osv-scanner reads OSV_SCANNER_* variables as flags (the database directory, offline mode, ...): callers set their own.
for name in $(compgen -e); do
  [[ $name != OSV_* ]] || unset "$name"
done

version=2.8.0
case "$(uname -s)/$(uname -m)" in
  Linux/x86_64) platform=linux_amd64 sha256=8ef2f8645e489d8801cfa658c6e7baca2a51e8972170a09e80bedd4ccb768494 ;;
  Linux/aarch64 | Linux/arm64) platform=linux_arm64 sha256=ec0fa80a543d7d932b9dbc2e8dab5ccf683a10ca236dde51070509bb04a43f63 ;;
  Darwin/x86_64) platform=darwin_amd64 sha256=50661472be93586c427e9bcb285663570e1498f1fa6524e3de539cf6fe23b784 ;;
  Darwin/arm64) platform=darwin_arm64 sha256=43dae2cfd45e3ccddeef50218a098a89b35e6f72aad500b94095cea58fad3ee8 ;;
  *) no_scanner "devkit pins no osv-scanner build for $(uname -s)/$(uname -m)" ;;
esac

tools=${XDG_CACHE_HOME:-$HOME/.cache}/devkit/tools
case $tools in /*) ;; *) no_scanner "tools cache $tools is not an absolute path" ;; esac
dir=$tools/osv-scanner-$version-$platform scanner=$dir/osv-scanner
if [[ ! -e $scanner ]]; then
  [[ ! -e $dir && ! -L $dir ]] || no_scanner "$dir has no osv-scanner; remove it (chmod -R u+w '$dir'; rm -rf '$dir') and retry"
  echo "make audit: downloading osv-scanner $version ($platform)"
  fetch_sealed_file "make audit" "https://github.com/google/osv-scanner/releases/download/v$version/osv-scanner_$platform" \
    "$sha256" "$dir" osv-scanner || no_scanner "cannot install osv-scanner; see above. To fix: check the network and any proxy curl reads, then rerun."
fi
