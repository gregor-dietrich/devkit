#!/usr/bin/env bash
# Tests for scripts/java/check_frontend_deps.py: per case, a fresh temp HOME
# whose ~/.m2 holds fake Vaadin jars, and a stand-in mvn (MVN_CMD) that
# answers the script's exact help:evaluate calls (local repository,
# vaadin.version, vaadin.pnpm.enable) and "resolves" the dev bundle by
# writing it; one temp project whose files (package.json, package-lock.json
# or pnpm-lock.yaml and pnpm-workspace.yaml, devkit.toml) project() or
# pnpm_project() rewrites before a case. No Maven, no network. Prints
# PASS/FAIL per case. The script verifies the jars against the checksums file
# of the devkit tree it sits in, so it runs from a copy in a stand-in tree
# whose listing each case rebuilds: jar() lists the jar it writes, and the
# dev bundle the stand-in will resolve is listed too (the fake jars are
# byte-deterministic for that). Knobs, set per case: vaadin_version,
# local_repo, resolve ("fail", or "tamper" for other bytes than listed),
# unlisted (jar() lists nothing), bundle_unlisted (the dev bundle the
# stand-in resolves is not listed), frontend (the frontend directory,
# default "."), pnpm_enable (what Maven reports for vaadin.pnpm.enable,
# default false: every case not setting it is an npm case), unwanted (text
# the output must not contain).
set -euo pipefail
unset vaadin_version local_repo resolve unlisted bundle_unlisted frontend pnpm_enable unwanted

src=$(cd "$(dirname "$0")/.." && pwd)/scripts/java/check_frontend_deps.py
# Physical: the scripts report resolved paths, and macOS's TMPDIR is under the
# /var -> /private/var symlink. Two steps, so set -e catches a failed mktemp.
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
trap 'rm -rf "$work"' EXIT
check=$work/devkit/scripts/java/check_frontend_deps.py
listing=$work/devkit/java/checksums/checksums.sha256
mkdir -p "${check%/*}" "${listing%/*}"
cp "$src" "$check"
# shellcheck source=SCRIPTDIR/../scripts/lib/sha256.sh
. "${src%/java/*}/lib/sha256.sh"
proj=$work/proj
mkdir "$proj"
# Real Maven would read it; the stand-in reports vaadin.version on its own.
echo '<project><properties><vaadin.version>9.9.9</vaadin.version></properties></project>' > "$proj/pom.xml"
fails=0 case_no=0

# jar_path ARTIFACT: com/vaadin/ARTIFACT/V/ARTIFACT-V.jar in the case's ~/.m2, V being
# $vaadin_version (default 9.9.9), the version the stand-in reports
jar_path() {
  local v=${vaadin_version:-9.9.9}
  printf '%s' "$HOME/.m2/repository/com/vaadin/$1/$v/$1-$v.jar"
}
# jar ARTIFACT [MEMBER CONTENT]...: write that jar with these members, with a
# fixed date so equal members give equal bytes, and list its SHA-256 in
# $listing (set once above, which expect rewrites; unset in the stand-in mvn)
# unless $unlisted
jar() {
  local list=${listing:-}
  [[ -z ${unlisted:-} ]] || list=
  python3 - "$(jar_path "$1")" "$list" "${@:2}" << 'EOF'
import hashlib, sys, zipfile
from pathlib import Path
path, listing = Path(sys.argv[1]), sys.argv[2]
path.parent.mkdir(parents=True, exist_ok=True)
with zipfile.ZipFile(path, "w") as jar:
    for member, content in zip(sys.argv[3::2], sys.argv[4::2]):
        jar.writestr(zipfile.ZipInfo(member, (2020, 1, 1, 0, 0, 0)), content)
if listing:
    with open(listing, "a", encoding="utf-8") as out:
        out.write(f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.relative_to(Path.home() / '.m2' / 'repository').as_posix()}\n")
EOF
}
# @vaadin/common-frontend is absent from the core manifest, as in Vaadin itself:
# only the dev bundle's package-lock.json supplies its version.
core_jar() { jar vaadin-core-internal META-INF/VAADIN/versions/vaadin-core-versions.json '{}'; }
core_jar_with_common_frontend() {
  jar vaadin-core-internal META-INF/VAADIN/versions/vaadin-core-versions.json \
    '{"core": {"common": {"npmName": "@vaadin/common-frontend", "jsVersion": "0.0.25"}}}'
}
core_jar_garbage() {
  local path
  path=$(jar_path vaadin-core-internal)
  mkdir -p "${path%/*}"
  printf 'not a zip' > "$path"
  printf '%s  %s\n' "$(sha256_of "$path")" "${path#"$HOME/.m2/repository/"}" >> "$listing"
}
# Other bytes than the ones listed: a trailing byte after the jar was listed.
core_jar_tampered() { core_jar; printf x >> "$(jar_path vaadin-core-internal)"; }
dev_jar_tampered() { dev_jar; printf x >> "$(jar_path vaadin-dev-bundle)"; }
list_9_9_9() {
  mkdir -p "$HOME/.m2/repository"
  printf '%064d  com/vaadin/vaadin-core-internal/9.9.9/vaadin-core-internal-9.9.9.jar\n' 0 >> "$listing"
}
no_listing() { rm "$listing"; }
empty_listing() { : > "$listing"; }
prod_jar() { jar vaadin-prod-bundle vaadin-prod-bundle/config/stats.json '{}'; }
dev_jar() {
  jar vaadin-dev-bundle vaadin-dev-bundle/config/stats.json '{}' vaadin-dev-bundle/package-lock.json \
    '{"packages": {"node_modules/@vaadin/common-frontend": {"version": "0.0.24"}}}'
}
dev_jar_without_lock() { jar vaadin-dev-bundle vaadin-dev-bundle/config/stats.json '{}'; }
dev_jar_without_vaadin() {
  jar vaadin-dev-bundle vaadin-dev-bundle/package-lock.json \
    '{"packages": {"node_modules/lit": {"version": "3.0.0"}}}'
}
no_toml() { rm "$proj/devkit.toml"; }
bad_package_json() { echo '{' > "$proj/${frontend:-.}/package.json"; }
scalar_package_json() { echo null > "$proj/${frontend:-.}/package.json"; }
array_package_lock() { echo '[]' > "$proj/${frontend:-.}/package-lock.json"; }

# A stand-in for mvn, run as the script runs Maven: from PROJECT_ROOT, with
# exactly these argument lists. help:evaluate answers settings.localRepository
# with $local_repo (default the case's ~/.m2/repository) and vaadin.version,
# asked of the frontend pom, with $vaadin_version (default 9.9.9), and
# vaadin.pnpm.enable, asked the same way, with $pnpm_enable (default false);
# dependency:get writes the dev bundle, as Maven would, unless $resolve is
# "fail" (it exits 1); with "tamper" it then appends a byte to it. Anything
# else exits 1.
{
  printf '#!/usr/bin/env bash\nset -euo pipefail\n'
  declare -f jar_path jar dev_jar
  cat << 'EOF'
[[ $(pwd -P) == "$(cd "$PROJECT_ROOT" && pwd -P)" ]] || exit 1
help=org.apache.maven.plugins:maven-help-plugin:3.6.0:evaluate
pom=$(cd "$PROJECT_ROOT/${frontend:-.}" && pwd -P)/pom.xml
case "$*" in
  "-B -q -N $help -Dexpression=settings.localRepository -DforceStdout")
    printf '%s' "${local_repo-$HOME/.m2/repository}" ;;
  "-B -q -N $help -Dexpression=vaadin.version -DforceStdout -f $pom")
    printf '%s' "${vaadin_version:-9.9.9}" ;;
  "-B -q -N $help -Dexpression=vaadin.pnpm.enable -DforceStdout -f $pom")
    printf '%s' "${pnpm_enable-false}" ;;
  "-q -N org.apache.maven.plugins:maven-dependency-plugin:3.11.0:get -Dartifact=com.vaadin:vaadin-dev-bundle:${vaadin_version:-9.9.9} -Dtransitive=false")
    [[ ${resolve:-} != fail ]] || exit 1
    dev_jar
    [[ ${resolve:-} != tamper ]] || printf x >> "$(jar_path vaadin-dev-bundle)" ;;
  *) exit 1 ;;
esac
EOF
} > "$work/mvn"
chmod +x "$work/mvn"
export MVN_CMD=$work/mvn

# project PKG-JSON PKG-LOCK TOML [PKG]: the project's files; package.json and
# package-lock.json, in $frontend, lack PKG (default somepkg) when PKG-JSON or
# PKG-LOCK is empty, and TOML follows the [devkit] table in devkit.toml.
project() {
  local pkg=${4:-somepkg} dir=$proj/${frontend:-.}
  local json=${1:+", \"$pkg\": \"$1\""} lock=${2:+", \"node_modules/$pkg\": {\"version\": \"$2\"}"}
  mkdir -p "$dir"
  rm -f "$dir/pnpm-lock.yaml" "$dir/pnpm-workspace.yaml"
  printf '{"dependencies": {"@vaadin/common-frontend": "0.0.24"%s}}\n' "$json" > "$dir/package.json"
  printf '{"packages": {"node_modules/@vaadin/common-frontend": {"version": "0.0.24"}%s}}\n' \
    "$lock" > "$dir/package-lock.json"
  printf '[devkit]\nversion = "v0.0.0"\n\n%s\n' "$3" > "$proj/devkit.toml"
}

# pnpm_project PKG-JSON PKG-LOCK TOML [OVERRIDES]: project(), then as a pnpm
# project: package-lock.json gives way to a pnpm-lock.yaml holding
# common-frontend and, unless PKG-LOCK is empty, somepkg@PKG-LOCK (the key's
# version as written, plain), and a pnpm-workspace.yaml of "---", "overrides:"
# and the OVERRIDES lines, when given.
pnpm_project() {
  local dir=$proj/${frontend:-.}
  project "$1" "" "$3"
  rm "$dir/package-lock.json"
  {
    printf "lockfileVersion: '9.0'\n\nsettings:\n  autoInstallPeers: true\n\nimporters:\n\n  .: {}\n\npackages:\n\n"
    printf "  '@vaadin/common-frontend@0.0.24':\n    resolution: {integrity: sha512-x}\n\n"
    [[ -z $2 ]] || printf '  somepkg@%s:\n    resolution: {integrity: sha512-y}\n\n' "$2"
    printf "snapshots:\n\n  '@vaadin/common-frontend@0.0.24': {}\n"
  } > "$dir/pnpm-lock.yaml"
  [[ -z ${4:-} ]] || printf -- '---\noverrides:\n%s\n' "$4" > "$dir/pnpm-workspace.yaml"
}
no_pnpm_lock() { rm "$proj/${frontend:-.}/pnpm-lock.yaml"; }
# next_line FILE: the number of the line a printf >> FILE appends first
next_line() { echo $(($(wc -l < "$1") + 1)); }

# expect LABEL WANT-STATUS WANT-TEXT SETUP...: run the check on $frontend with a
# fresh ~/.m2 prepared by the SETUP functions; the output must contain
# WANT-TEXT (and not $unwanted) and no Python traceback.
expect() {
  local label=$1 want=$2 text=$3 out rc=0 setup
  shift 3
  export HOME=$work/home-$((++case_no))
  # An unrelated line, so that a listing without the jar's line is not an empty one.
  printf '%064d  com/example/other/1/other-1.jar\n' 0 > "$listing"
  for setup in "$@"; do "$setup"; done
  # The dev bundle the stand-in resolves is listed as dev_jar writes it.
  [[ -f $(jar_path vaadin-dev-bundle) || ! -s $listing || -n ${unlisted:-}${bundle_unlisted:-} ]] ||
    (HOME=$work/canonical dev_jar && rm -rf "$work/canonical")
  out=$(PROJECT_ROOT=$proj python3 "$check" "${frontend:-.}" 2>&1) || rc=$?
  if [[ $rc == "$want" && $out == *"$text"* && $out != *Traceback* && ( -z ${unwanted:-} || $out != *"$unwanted"* ) ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label: exit $rc, want $want and '$text' (no traceback) in:"
    printf '%s\n' "$out"
    fails=$((fails + 1))
  fi
}
passed="Frontend dependency check passed."
dev_bundle_path=.m2/repository/com/vaadin/vaadin-dev-bundle/9.9.9/vaadin-dev-bundle-9.9.9.jar
core_path=.m2/repository/com/vaadin/vaadin-core-internal/9.9.9/vaadin-core-internal-9.9.9.jar
pins=$'[frontend.min-pins]\nsomepkg = "1.2.3"'

# The project's minimums, [frontend.min-pins].
project 1.2.3 1.2.3 '[frontend.min-pins]'
expect "an empty [frontend.min-pins] passes" 0 "$passed" core_jar dev_jar
project 1.2.3 1.2.3 "$pins"
expect "a met minimum passes" 0 "$passed" core_jar dev_jar
project 1.2.2 1.2.3 "$pins"
expect "package.json below the minimum fails" 1 "somepkg is 1.2.2 in package.json" core_jar dev_jar
project 1.2.3 1.2.2 "$pins"
expect "package-lock.json below the minimum fails" 1 "somepkg is 1.2.2 in package-lock.json" \
  core_jar dev_jar
project '1.2.3\n' 1.2.3 "$pins"
expect "a package.json version with a trailing newline fails" 1 \
  $'somepkg is 1.2.3\n in package.json' core_jar dev_jar
project 1.2.3 '1.2.3\n' "$pins"
expect "a package-lock.json version with a trailing newline fails" 1 \
  $'somepkg is 1.2.3\n in package-lock.json' core_jar dev_jar
project "" 1.2.3 "$pins"
expect "a pinned package missing from package.json fails" 1 "somepkg missing version in package.json" \
  core_jar dev_jar
project 1.2.3 "" "$pins"
expect "a pinned package missing from package-lock.json fails" 1 \
  "somepkg missing version in package-lock.json" core_jar dev_jar
project 1.2.9 1.2.9 $'[frontend.min-pins]\nsomepkg = "1.2.10"'
expect "versions compare numerically: 1.2.9 is below 1.2.10" 1 "somepkg is 1.2.9 in package.json" \
  core_jar dev_jar
project 1.2.10 1.2.10 $'[frontend.min-pins]\nsomepkg = "1.2.9"'
expect "versions compare numerically: 1.2.10 meets 1.2.9" 0 "$passed" core_jar dev_jar
project 1.2.3 1.2.3 $'[frontend.min-pins]\n"@scope/name" = "1.2.3"' @scope/name
expect "a met minimum on a quoted scoped name passes" 0 "$passed" core_jar dev_jar
project 1.2.3 1.2.3 ''
expect "a missing table fails" 1 "[frontend.min-pins]" core_jar dev_jar
project 1.2.3 1.2.3 "$pins"
expect "a missing devkit.toml fails" 1 "devkit.toml: no such file" no_toml core_jar dev_jar
project 1.2.3 1.2.3 $'[frontend.min-pins]\nsomepkg = '
expect "invalid TOML fails" 1 "is not valid TOML" core_jar dev_jar
project 1.2.3 1.2.3 $'[frontend.min-pins]\nsomepkg = "1.2.3-rc.1"'
expect "a minimum that is not x.y.z fails" 1 "is not a stable x.y.z" core_jar dev_jar
project 1.2.3 1.2.3 $'[frontend.min-pins]\nsomepkg = "1.2.3\\n"'
expect "a minimum with a trailing newline fails" 1 'somepkg = "1.2.3\n" in' core_jar dev_jar
project 1.2.3 1.2.3 $'[frontend.min-pins]\nsomepkg = 1'
expect "a minimum that is not a string fails" 1 "somepkg = 1 in [frontend.min-pins]" \
  core_jar dev_jar
project 1.2.3 1.2.3 $'[frontend.min-pins]\nchart.js = "1.2.3"'
expect "an unquoted dotted package name fails" 1 'quote package names that contain "."' \
  core_jar dev_jar
project 1.2.3 1.2.3 $'[frontend]\nmin-pins = "x"'
expect "a min-pins that is not a table fails" 1 "[frontend.min-pins] in $proj/devkit.toml must be a table" \
  core_jar dev_jar
project 1.2.3 1.2.3 $'[frontend]\nother = 1\n\n[frontend.min-pins]'
expect "a stray key under [frontend] fails" 1 \
  "devkit.toml: other; only [frontend.min-pins] and [frontend.licenses] are read." core_jar dev_jar
project 1.2.3 1.2.3 $'[frontend.licenses]\nallowed = ["Python-2.0"]\n\n[frontend.min-pins]'
expect "[frontend.licenses] beside min-pins passes" 0 "$passed" core_jar dev_jar
project 1.2.2 1.2.3 "$pins"
resolve=fail expect "a minimum's error still shows when the bundle step fails" 1 \
  "somepkg is 1.2.2 in package.json" core_jar

# Unreadable project files.
project 1.2.3 1.2.3 "$pins"
expect "an invalid package.json fails naming it" 1 "package.json is not valid JSON" bad_package_json
expect "a package.json that is not an object fails naming it" 1 "package.json is not a JSON object" scalar_package_json
project 1.2.3 1.2.3 "$pins"
expect "a package-lock.json that is not an object fails naming it" 1 "package-lock.json is not a JSON object" \
  array_package_lock

# What Maven reports: the local repository and the frontend module's vaadin.version.
project 1.2.3 1.2.3 '[frontend.min-pins]'
vaadin_version=9.9.8 expect "the vaadin.version Maven reports is the one used, not the pom's text" 0 \
  "against Vaadin 9.9.8 manifest" core_jar dev_jar
vaadin_version=25.3 expect "a vaadin.version that is not x.y.z fails naming it" 1 'vaadin.version as "25.3"'
project 1.2.2 1.2.3 "$pins"
vaadin_version=25.3 expect "a minimum's error still shows when vaadin.version is not x.y.z" 1 \
  "somepkg is 1.2.2 in package.json"
project 1.2.3 1.2.3 '[frontend.min-pins]'
# What Maven prints for vaadin.version when the pom does not define it.
vaadin_version="null object or invalid expression" expect "an undefined vaadin.version fails" 1 \
  'vaadin.version as "null object or invalid expression"'
local_repo=$work/none expect "a local repository that is not a directory fails naming it" 1 \
  "local repository as \"$work/none\""
local_repo='' expect "an empty local repository answer fails" 1 'local repository as ""'
MVN_CMD='' expect "without MVN_CMD the check fails naming it" 1 "ERROR: MVN_CMD is not set" core_jar dev_jar
MVN_CMD=false expect "a failing Maven call fails naming it" 1 "Maven failed to evaluate vaadin.pnpm.enable"
MVN_CMD=$work/none expect "a missing MVN_CMD binary fails naming it" 1 "No such file"
frontend=gui project 1.2.3 1.2.3 "$pins"
frontend=gui expect "a frontend in a module directory passes" 0 "$passed" core_jar dev_jar

# Vaadin's manifests: the core jar, gaps filled from the dev bundle.
project 1.2.3 1.2.3 '[frontend.min-pins]'
expect "the core manifest wins over the dev bundle" 1 "expected 0.0.25 per the Vaadin manifest" \
  core_jar_with_common_frontend dev_jar
expect "a drifted @vaadin/ version prints the remedy" 1 "Regenerate the committed frontend files" \
  core_jar_with_common_frontend dev_jar
project 1.2.3 1.2.3 '[frontend.min-pins]'
sed 's/0\.0\.24/0.0.24-rc.1/' "$proj/package-lock.json" > "$work/lock" && mv "$work/lock" "$proj/package-lock.json"
expect "a drifted @vaadin/ prerelease prints the remedy too" 1 "Regenerate the committed frontend files" core_jar dev_jar
project 1.2.3 1.2.3 '[frontend.min-pins]'
expect "a present prod bundle does not stop the dev bundle being resolved" 0 \
  "Resolving vaadin-dev-bundle 9.9.9" core_jar prod_jar
resolve=fail expect "a failed resolution names the dev bundle" 1 "$dev_bundle_path" core_jar prod_jar
expect "a dev bundle without package-lock.json fails loudly" 1 "ERROR: No package-lock.json found in" \
  core_jar dev_jar_without_lock
expect "a dev bundle lock without @vaadin/ entries fails naming the jar" 1 \
  "vaadin-dev-bundle-9.9.9.jar lists no @vaadin/ package" core_jar dev_jar_without_vaadin
project 1.2.2 1.2.3 "$pins"
expect "a core jar that is not a zip fails naming the error" 1 "File is not a zip file" core_jar_garbage
expect "a core jar that is not a zip keeps the minimum's error" 1 "somepkg is 1.2.2 in package.json" \
  core_jar_garbage

# The jars are verified against the listing before they are parsed.
project 1.2.3 1.2.3 '[frontend.min-pins]'
expect "a dev bundle the stand-in resolves with the listed bytes passes" 0 "$passed" core_jar
expect "a core jar with other bytes than listed fails naming it" 1 "$core_path do not have" \
  core_jar_tampered dev_jar
expect "a core jar with other bytes than listed names the way out" 1 "a repeat points at a tampered mirror" \
  core_jar_tampered dev_jar
expect "a present dev bundle with other bytes than listed fails naming it" 1 "$dev_bundle_path do not have" \
  core_jar dev_jar_tampered
resolve=tamper expect "a resolved dev bundle with other bytes than listed fails naming it" 1 \
  "$dev_bundle_path do not have" core_jar
unlisted=1 vaadin_version=9.9.8 expect "a vaadin.version the listing has no line for fails naming the jar" 1 \
  "com/vaadin/vaadin-core-internal/9.9.8/vaadin-core-internal-9.9.8.jar is not listed in $listing, which carries no Vaadin" \
  core_jar dev_jar
unlisted=1 vaadin_version=9.9.8 expect "an unlisted vaadin.version with no jars present fails not listed, naming the listed one" 1 \
  "is not listed in $listing, which carries vaadin.version 9.9.9" list_9_9_9
# resolve=fail: a check that resolved the bundle first would fail "bundle jar not found" instead.
bundle_unlisted=1 resolve=fail expect "a listed core jar with an unlisted dev bundle fails before resolving it" 1 \
  "com/vaadin/vaadin-dev-bundle/9.9.9/vaadin-dev-bundle-9.9.9.jar is not listed" core_jar
expect "a missing listing fails naming it" 1 "$listing" core_jar dev_jar no_listing
expect "an empty listing fails naming it" 1 "$listing lists no jar" core_jar dev_jar empty_listing
project 1.2.2 1.2.3 "$pins"
expect "an unverified jar keeps the minimum's error" 1 "somepkg is 1.2.2 in package.json" core_jar_tampered dev_jar

# pnpm: vaadin.pnpm.enable true reads pnpm-lock.yaml and pnpm-workspace.yaml's overrides.
plock=$proj/pnpm-lock.yaml pws=$proj/pnpm-workspace.yaml
ws_ok=$'  \'@vaadin/common-frontend\': "0.0.24"\n  \'@vaadin/aura\': "$@vaadin/aura"\n  lodash: 4.17.21 # why'
# config_document BODY: pnpm-lock.yaml with a config document of BODY ahead of its own: pnpm reads a file whose
# first line is --- as a config document and the project's
config_document() {
  { printf -- "---\nlockfileVersion: '9.0'\n\n%s\n\n---\n" "$1"; cat "$plock"; } > "$plock.new"
  mv "$plock.new" "$plock"
}
# before_document KEY: a config document whose packages: hold the one package KEY
before_document() { config_document "$(printf 'packages:\n\n  %s: {}\n' "$1")"; }
# clean_root: no pnpm file in the project root, for a frontend in a module directory
clean_root() { rm -f "$proj/pnpm-lock.yaml" "$proj/pnpm-workspace.yaml"; }
pnpm_project 1.2.3 1.2.3 "$pins" "$ws_ok"
pnpm_enable=true expect "a correct pnpm project passes" 0 "$passed" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
pnpm_enable=true expect "a pnpm project without a pnpm-workspace.yaml passes" 0 "$passed" core_jar dev_jar
pnpm_enable=true expect "a pnpm project without a pnpm-lock.yaml passes" 0 "$passed" core_jar dev_jar no_pnpm_lock
# pnpm can switch to the version these name; npx passes a devEngines list that names npm too.
field() { # JSON: the member JSON added to package.json
  sed "s/^{/{$1, /" "$proj/package.json" > "$proj/new.json"
  mv "$proj/new.json" "$proj/package.json"
}
package_manager() { field '"packageManager": "pnpm@10.28.0"'; }
dev_engines() { field '"devEngines": {"packageManager": [{"name": "npm"}, {"name": "pnpm", "onFail": "download"}]}'; }
dev_engines_runtime() { field '"devEngines": {"runtime": {"name": "node"}}'; }
pnpm_enable=true expect "a packageManager in a pnpm project's package.json fails" 1 \
  "package.json sets packageManager, which can make pnpm run another version" core_jar dev_jar package_manager
pnpm_project 1.2.3 1.2.3 "$pins"
pnpm_enable=true expect "a devEngines.packageManager in a pnpm project's package.json fails" 1 \
  "package.json sets devEngines.packageManager, which can make pnpm run another version" core_jar dev_jar dev_engines
pnpm_project 1.2.3 1.2.3 "$pins"
pnpm_enable=true expect "both fields in a pnpm project's package.json are named at once" 1 \
  "package.json sets packageManager and devEngines.packageManager, which can make" core_jar dev_jar package_manager dev_engines
pnpm_project 1.2.3 1.2.3 "$pins"
pnpm_enable=true expect "a devEngines without a packageManager passes" 0 "$passed" core_jar dev_jar dev_engines_runtime
project 1.2.3 1.2.3 "$pins"
expect "a packageManager and a devEngines.packageManager in an npm project's package.json pass" 0 "$passed" \
  core_jar dev_jar package_manager dev_engines
pnpm_project 1.2.3 1.2.3 "$pins" "$ws_ok"
printf 'minimumReleaseAge: 1440\nonlyBuiltDependencies:\n  - esbuild\nlist:\n- x\n' >> "$pws"
pnpm_enable=true expect "a user's sections and list items in pnpm-workspace.yaml pass" 0 "$passed" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
before_document pnpm@11.0.0
pnpm_enable=true expect "a two-document lockfile passes" 0 "$passed" core_jar dev_jar

# A pnpm module of a multi-module project.
clean_root
frontend=gui pnpm_project 1.2.3 1.2.3 "$pins" "$ws_ok"
frontend=gui pnpm_enable=true expect "a correct pnpm project in a module directory passes" 0 "$passed" core_jar dev_jar
sed "s/common-frontend@0.0.24':\$/common-frontend@0.0.23':/" "$proj/gui/pnpm-lock.yaml" > "$proj/gui/new" &&
  mv "$proj/gui/new" "$proj/gui/pnpm-lock.yaml"
frontend=gui pnpm_enable=true expect "a planted @vaadin/ version in a module's pnpm-lock.yaml fails" 1 \
  "@vaadin/common-frontend is 0.0.23 in pnpm-lock.yaml" core_jar dev_jar
frontend=gui pnpm_project 1.2.3 1.2.3 "$pins" '  somepkg: 1.2.2'
frontend=gui pnpm_enable=true expect "a planted override in a module's pnpm-workspace.yaml fails" 1 \
  "somepkg is 1.2.2 in pnpm-workspace.yaml" core_jar dev_jar
frontend=gui pnpm_project 1.2.3 1.2.3 "$pins"
printf -- '---\nlockfileVersion: x\n' > "$pws"
frontend=gui pnpm_enable=true expect "a workspace file of the project root is not the module's own: the module needs one" 1 \
  "$pws exists, but $proj/gui has no pnpm-workspace.yaml: pnpm then uses that directory's pnpm-lock.yaml" core_jar dev_jar
printf 'overrides:\n  somepkg: 1.2.2\n' > "$proj/gui/pnpm-workspace.yaml"
frontend=gui pnpm_enable=true expect "a module's own pnpm-workspace.yaml is the one read, whatever is above" 1 \
  "somepkg is 1.2.2 in pnpm-workspace.yaml" core_jar dev_jar
clean_root
frontend=gui pnpm_project 1.2.3 1.2.3 "$pins"
printf 'overrides:\n  somepkg: 1.2.2\n' > "$work/pnpm-workspace.yaml"
frontend=gui pnpm_enable=true expect "a pnpm-workspace.yaml above the project root is not looked for" 0 "$passed" core_jar dev_jar
rm "$work/pnpm-workspace.yaml"
clean_root

# Planted versions, as pnpm install --frozen-lockfile would install them.
pnpm_project 1.2.3 1.2.3 "$pins"
sed "s/common-frontend@0.0.24':\$/common-frontend@0.0.23':/" "$plock" > "$plock.new" && mv "$plock.new" "$plock"
pnpm_enable=true expect "a planted @vaadin/ version in pnpm-lock.yaml fails" 1 \
  "@vaadin/common-frontend is 0.0.23 in pnpm-lock.yaml, expected 0.0.24 per the Vaadin manifest" core_jar dev_jar
pnpm_enable=true expect "a drifted version prints the remedy with the command's place" 1 \
  '(.devkit/docs/contract.md, "Vaadin parent", has the command)' core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins" $'  \'@vaadin/common-frontend\': "0.0.23"'
pnpm_enable=true expect "a planted @vaadin/ version in pnpm-workspace.yaml fails" 1 \
  "@vaadin/common-frontend is 0.0.23 in pnpm-workspace.yaml, expected 0.0.24 per the Vaadin manifest" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
before_document "'@vaadin/common-frontend@0.0.23'"
pnpm_enable=true expect "a planted @vaadin/ version in the config document of a lockfile fails" 1 \
  "@vaadin/common-frontend is 0.0.23 in pnpm-lock.yaml" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
before_document somepkg@1.2.2
pnpm_enable=true expect "a below-minimum version in the config document of a lockfile fails" 1 \
  "somepkg is 1.2.2 in pnpm-lock.yaml" core_jar dev_jar
pnpm_project 1.2.3 "" "$pins"
before_document somepkg@1.2.3
pnpm_enable=true expect "a minimum present only in the config document of a lockfile is missing" 1 \
  "somepkg missing version in pnpm-lock.yaml" core_jar dev_jar
pnpm_project 1.2.2 1.2.3 "$pins"
pnpm_enable=true expect "package.json below the minimum fails under pnpm" 1 "somepkg is 1.2.2 in package.json" \
  core_jar dev_jar
pnpm_project 1.2.3 1.2.2 "$pins"
pnpm_enable=true expect "pnpm-lock.yaml below the minimum fails" 1 "somepkg is 1.2.2 in pnpm-lock.yaml" core_jar dev_jar
pnpm_project 1.2.3 "" "$pins"
pnpm_enable=true expect "a pinned package missing from pnpm-lock.yaml fails" 1 \
  "somepkg missing version in pnpm-lock.yaml" core_jar dev_jar
pnpm_project 1.2.3 git+https://example.com/x/y.git#abc "$pins"
pnpm_enable=true expect "a git version of a pinned package fails" 1 \
  "somepkg is git+https://example.com/x/y.git#abc in pnpm-lock.yaml (require stable" core_jar dev_jar

# A dependency pnpm installs under its name from another package: packages: lists only the other one.
# graph_document LINES: a config document of evil@1.0.0 and the sections LINES ahead of pnpm-lock.yaml
graph_document() { config_document "$(printf 'packages:\n\n  evil@1.0.0: {}\n\n%s\n' "$1")"; }
importer=$'importers:\n\n  .:\n    dependencies:\n'
snapshot=$'snapshots:\n\n  evil@1.0.0(x@1.0.0):\n    dependencies:\n'
pnpm_project 1.2.3 1.2.3 "$pins"
graph_document "$importer      '@vaadin/common-frontend':"$'\n        specifier: npm:evil@1.0.0\n        version: evil@1.0.0'
unwanted="Regenerate the committed" pnpm_enable=true expect "an @vaadin/ dependency aliased to another package fails" 1 \
  "@vaadin/common-frontend is evil@1.0.0 in pnpm-lock.yaml, expected 0.0.24 per the Vaadin manifest" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
graph_document "$snapshot      '@vaadin/common-frontend': 7evil@1.0.0"
pnpm_enable=true expect "a transitive @vaadin/ dependency aliased to a package whose name starts with a digit fails" 1 \
  "@vaadin/common-frontend is 7evil@1.0.0 in pnpm-lock.yaml" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
graph_document "$importer      '@vaadin/common-frontend':"$'\n        specifier: link:../evil\n        version: link:../evil'
unwanted="Regenerate the committed" pnpm_enable=true expect "a linked @vaadin/ dependency fails" 1 \
  "@vaadin/common-frontend is link:../evil in pnpm-lock.yaml" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
graph_document "$snapshot      somepkg: '@evil/pkg@9.9.9'"
pnpm_enable=true expect "a pinned package aliased to another one fails" 1 \
  "somepkg is @evil/pkg@9.9.9 in pnpm-lock.yaml (require stable" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
graph_document "$snapshot      '@vaadin/common-frontend': 0.0.23(x@1.0.0)"
pnpm_enable=true expect "another version of an @vaadin/ dependency that packages: does not list fails" 1 \
  "@vaadin/common-frontend is 0.0.23 in pnpm-lock.yaml" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
graph_document "$snapshot      '@vaadin/common-frontend': 0.0.24(x"
pnpm_enable=true expect "a peer suffix that is not closed stays part of the version" 1 \
  "@vaadin/common-frontend is 0.0.24(x in pnpm-lock.yaml" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
graph_document "$snapshot      '@vaadin/common-frontend': 0.0.24(x@1.0.0)y"
pnpm_enable=true expect "text after a peer suffix stays part of the version" 1 \
  "@vaadin/common-frontend is 0.0.24(x@1.0.0)y in pnpm-lock.yaml" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
graph_document "$snapshot      '@vaadin/common-frontend': 0.0.24(patch_hash=abc)"
pnpm_enable=true expect "a patched @vaadin/ package fails" 1 \
  "@vaadin/common-frontend is 0.0.24(patch_hash=abc) in pnpm-lock.yaml" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
graph_document "$snapshot      somepkg: 1.2.3(x@1.0.0)(patch_hash=abc)"
pnpm_enable=true expect "a patched pinned package fails" 1 \
  "somepkg is 1.2.3(x@1.0.0)(patch_hash=abc) in pnpm-lock.yaml" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
graph_document "$snapshot      somepkg: 1.2.3'"
pnpm_enable=true expect "a plain version with a stray quote fails" 1 "somepkg is 1.2.3' in pnpm-lock.yaml" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
graph_document "$snapshot      other: 1.0.0(patch_hash=abc)"
pnpm_enable=true expect "a patched package that is not guarded passes" 0 "$passed" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
graph_document "$importer      '@vaadin/common-frontend':"$'\n        specifier: ^0.0.24 || ^1\n        version: 0.0.24(x@1.0.0(y@2.0.0))\n      other:\n        specifier: npm:evil@1.0.0\n        version: evil@1.0.0\n\n'"$snapshot      somepkg: 1.2.3(x@1.0.0)"$'\n    transitivePeerDependencies:\n      - x\n    optional: true\n\n  other@1.0.0: {}'
pnpm_enable=true expect "peer suffixes and an alias of a package the check does not guard pass" 0 "$passed" core_jar dev_jar

# What counts as declared: package.json plus the exact overrides.
pnpm_project "" 1.2.3 "$pins" '  somepkg: 1.2.3'
pnpm_enable=true expect "a minimum met only through an override passes" 0 "$passed" core_jar dev_jar
pnpm_project "" 1.2.3 "$pins" "  'parent>somepkg': '1.2.3'"
pnpm_enable=true expect "a minimum met only through a parent>child override passes" 0 "$passed" core_jar dev_jar
pnpm_project "" 1.2.3 "$pins" "  'somepkg@>=1 <2': \"1.2.3\""
pnpm_enable=true expect "a minimum met only through a name@>=1 <2 override passes" 0 "$passed" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins" '  somepkg: 1.2.2'
pnpm_enable=true expect "an override below the minimum fails naming the file" 1 \
  "somepkg is 1.2.2 in pnpm-workspace.yaml" core_jar dev_jar
pnpm_project "" 1.2.3 "$pins" '  other: 1.2.3'
pnpm_enable=true expect "a pinned package declared in neither file fails naming both" 1 \
  "somepkg missing version in package.json and pnpm-workspace.yaml" core_jar dev_jar
pnpm_project "" 1.2.3 "$pins"
pnpm_enable=true expect "a pinned package missing from package.json alone fails naming it" 1 \
  "somepkg missing version in package.json (require" core_jar dev_jar
project 1.2.3 1.2.3 "$pins"
printf 'overrides: [\n' > "$pws"
expect "a stale pnpm-workspace.yaml is ignored under npm" 0 "$passed" core_jar dev_jar

# Every override value is recorded, as pnpm applies it: only an exact version, or a range beside a lockfile, passes.
# Selectors are read as pnpm parses them.
ranged="'somepkg@>=1.0.0 <1.2.3': ^1.2.3"
pnpm_project 1.2.3 1.2.3 "$pins" "  $ranged"
pnpm_enable=true expect "a range override, as pnpm audit --fix writes it, passes beside a lockfile" 0 "$passed" core_jar dev_jar
pnpm_enable=true expect "a range override fails without a lockfile, naming the way out" 1 \
  "somepkg is overridden to the range ^1.2.3 in pnpm-workspace.yaml: a range needs a committed pnpm-lock.yaml" \
  core_jar dev_jar no_pnpm_lock
for range in "'>=1.2 <2'" "'1.x'" "'^1.2.3 || ^2.0.0'" "=1.2.3" "'v1.2.3'" "'~1.2.3'" "'<1.2.4'"; do
  pnpm_project 1.2.3 1.2.3 "$pins" "  somepkg: $range"
  pnpm_enable=true expect "the range override $range passes beside a lockfile" 0 "$passed" core_jar dev_jar
  pnpm_enable=true expect "the range override $range fails without one" 1 "needs a committed pnpm-lock.yaml" \
    core_jar dev_jar no_pnpm_lock
done
pnpm_project "" 1.2.3 "$pins" '  somepkg: ^1.2.3'
pnpm_enable=true expect "a range override does not count as a declaration of a minimum" 1 \
  "somepkg missing version in package.json and pnpm-workspace.yaml" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins" "  '@vaadin/common-frontend': ^0.0.24"
sed "s/common-frontend@0.0.24':\$/common-frontend@0.0.23':/" "$plock" > "$plock.new" && mv "$plock.new" "$plock"
pnpm_enable=true expect "a ranged @vaadin/ override leaves the lockfile's wrong version to fail" 1 \
  "@vaadin/common-frontend is 0.0.23 in pnpm-lock.yaml" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins" "  '@vaadin/common-frontend': ^0.0.24"
pnpm_enable=true expect "a ranged @vaadin/ override fails without a lockfile" 1 "needs a committed pnpm-lock.yaml" \
  core_jar dev_jar no_pnpm_lock
# shellcheck disable=SC2016  # $other is the text of the override
for value in npm:other@1.2.3 link:../x "'catalog:'" latest '$other' "'*'" "'-'" file:./x https://example.com/x.tgz; do
  pnpm_project 1.2.3 1.2.3 "$pins" "  somepkg: $value"
  pnpm_enable=true expect "the override $value of a pinned package fails beside a lockfile" 1 \
    "somepkg is ${value//\'/} in pnpm-workspace.yaml (require stable" core_jar dev_jar
done
pnpm_project 1.2.3 1.2.3 "$pins" "  '@vaadin/common-frontend': npm:evil@1.0.0"
unwanted="Regenerate the committed" pnpm_enable=true expect "an alias override of an @vaadin/ package fails beside a lockfile" 1 \
  "@vaadin/common-frontend is npm:evil@1.0.0 in pnpm-workspace.yaml, expected 0.0.24" core_jar dev_jar
# shellcheck disable=SC2016  # $somepkg is the text of the override
pnpm_project 1.2.3 1.2.3 "$pins" '  somepkg: $somepkg'
pnpm_enable=true expect "the exact self reference of a pinned package passes" 0 "$passed" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins" $'  other: npm:evil@1.0.0\n  another: \'-\'\n  third: latest'
pnpm_enable=true expect "overrides of a package that is not guarded pass whatever their value" 0 "$passed" core_jar dev_jar
for key in "' somepkg'" "'parent> somepkg'" "'parent>somepkg@>=1 <2'"; do
  pnpm_project 1.2.3 1.2.3 "$pins" "  $key: 1.2.2"
  pnpm_enable=true expect "the selector $key is read as somepkg, as pnpm trims it" 1 \
    "somepkg is 1.2.2 in pnpm-workspace.yaml" core_jar dev_jar
done
pnpm_project 1.2.3 1.2.3 "$pins" "  ' @vaadin/common-frontend': 0.0.23"
pnpm_enable=true expect "a selector with a space before an @vaadin/ name is read as that package" 1 \
  "@vaadin/common-frontend is 0.0.23 in pnpm-workspace.yaml" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins" "  'parent>other>somepkg': 1.2.2"
pnpm_enable=true expect "a selector is split at its first >, as pnpm splits it" 0 "$passed" core_jar dev_jar
for value in 1.2.3-rc.1 1.2.4-beta 1.2.4+build; do
  pnpm_project 1.2.3 1.2.3 "$pins" "  somepkg: $value"
  pnpm_enable=true expect "the override $value is no range and no stable version: it fails beside a lockfile" 1 \
    "somepkg is ${value//\'/} in pnpm-workspace.yaml (require stable" core_jar dev_jar
done
pnpm_project 1.2.3 1.2.3 "$pins" $'  \'\u00a0somepkg\': 1.2.2'
pnpm_enable=true expect "an override key with a no-break space, which pnpm trims, fails" 1 \
  "$pws:3: expected an overrides entry" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins" '  other: ^1.0.0'
pnpm_enable=true expect "a range override of a package that is not guarded passes without a lockfile" 0 "$passed" \
  core_jar dev_jar no_pnpm_lock
for value in "'^1.2.3 || npm:evil@1.0.0'" "'1.x/evil'" "'1.0.0@x'" "'>=1.0.0 <2.0.0 || github:a/b'"; do
  pnpm_project 1.2.3 1.2.3 "$pins" "  somepkg: $value"
  pnpm_enable=true expect "the override $value is no range: it fails beside a lockfile" 1 \
    "somepkg is ${value//\'/} in pnpm-workspace.yaml (require stable" core_jar dev_jar
done

# The other manager's lockfile, and what Maven reports for vaadin.pnpm.enable.
pnpm_project 1.2.3 1.2.3 "$pins"
echo '{}' > "$proj/package-lock.json"
pnpm_enable=true expect "a package-lock.json under pnpm fails" 1 \
  "package-lock.json exists, but vaadin.pnpm.enable is true for $proj/pom.xml: the frontend build uses pnpm and deletes it. Move the project to pnpm-lock.yaml (.devkit/docs/contract.md, \"Vaadin parent\"), or set vaadin.pnpm.enable to false in that pom to stay on npm." \
  core_jar dev_jar
not_true="pnpm-lock.yaml exists, but vaadin.pnpm.enable is not true for $proj/pom.xml: the check takes the frontend for an npm one, and a build that uses npm deletes the file. If the build uses pnpm, set the property to true in that pom (.devkit/docs/contract.md, \"Vaadin parent\"); otherwise remove the file."
project 1.2.3 1.2.3 "$pins"
echo "lockfileVersion: '9.0'" > "$plock"
expect "a pnpm-lock.yaml under npm fails" 1 "$not_true" core_jar dev_jar
pnpm_enable=false expect "a pnpm-lock.yaml under an explicit false fails" 1 "$not_true" core_jar dev_jar
pnpm_enable="null object or invalid expression" expect "a pnpm-lock.yaml under an undefined vaadin.pnpm.enable fails" 1 \
  "$not_true" core_jar dev_jar
project 1.2.3 1.2.3 "$pins"
pnpm_enable="null object or invalid expression" expect "an undefined vaadin.pnpm.enable is npm" 0 "$passed" core_jar dev_jar
pnpm_enable=yes expect "a vaadin.pnpm.enable that is not true or false fails naming it" 1 \
  "vaadin.pnpm.enable as \"yes\" for $proj/pom.xml, not true or false" core_jar dev_jar
pnpm_enable='' expect "an empty vaadin.pnpm.enable fails naming it" 1 'vaadin.pnpm.enable as ""'

# A project modelled on what pnpm writes for a feature-rich one, trimmed: settings, catalogs, overrides, a patched
# and a linked and a local and a git dependency, a URL entry with its version:, platform fields, plain and block
# deprecated texts, peers, and the sections the check does not read.
rich_lock() {
  cat << 'EOF'
lockfileVersion: '9.0'

# a comment at column 0
settings:
  autoInstallPeers: true
  excludeLinksFromLockfile: false

catalogs:
  default:
    is-odd:
      specifier: 3.0.1
      version: 3.0.1

overrides:
  is-even>is-odd: 0.1.2
  '@babel/core@<7.20.0': 7.26.0
  somepkg: 1.2.3

packageExtensionsChecksum: sha256-pY2n1nJ5AXSRn/I83rhnywowEqOH67Rlyi8hLkM/hEg=

patchedDependencies:
  is-even@1.0.0: b1276b7928c41855ef7fb3652b148e1629bc0ecfec5cc100e745a3dcacc9c7ba

importers:

  .:
    dependencies:
      '@vaadin/common-frontend':
        specifier: 0.0.24
        version: 0.0.24
      alias-odd:
        specifier: npm:is-odd@3.0.0
        version: is-odd@3.0.0
      gitdep:
        specifier: github:jonschlinkert/is-number#7.0.0
        version: is-number@https://codeload.github.com/jonschlinkert/is-number/tar.gz/98e8ff1da1a89f93d1397a24d7413ed15421c139
      is-even:
        specifier: 1.0.0
        version: 1.0.0(patch_hash=b1276b7928c41855ef7fb3652b148e1629bc0ecfec5cc100e745a3dcacc9c7ba)
      linkpkg:
        specifier: link:./linkpkg
        version: link:linkpkg
      localpkg:
        specifier: file:./localpkg
        version: file:localpkg
      react-dom:
        specifier: 19.0.0
        version: 19.0.0(react@19.0.0)
      somepkg:
        specifier: 1.2.3
        version: 1.2.3
    devDependencies:
      typescript:
        specifier: 5.6.3
        version: 5.6.3
    optionalDependencies:
      fsevents:
        specifier: 2.3.3
        version: 2.3.3
    dependenciesMeta:
      localpkg:
        injected: true
    publishDirectory: dist

  packages/a:
    dependencies:
      b:
        specifier: workspace:*
        version: link:../b

packages:

  '@vaadin/common-frontend@0.0.24':
    resolution: {integrity: sha512-x}
    engines: {node: '>=6.9.0'}
    peerDependencies:
      '@babel/core': 7.26.0
    peerDependenciesMeta:
      '@babel/core':
        optional: true

  fsevents@2.3.3:
    resolution: {integrity: sha512-y}
    engines: {node: ^8.16.0 || ^10.6.0 || >=11.0.0}
    os: [darwin]
    libc: [glibc]
    deprecated: This module isn't supported, and it's replaced; see https://example.com/x#y and use 'another' instead.
    hasBin: true

  is-number@https://codeload.github.com/jonschlinkert/is-number/tar.gz/98e8ff1da1a89f93d1397a24d7413ed15421c139:
    resolution: {tarball: https://codeload.github.com/jonschlinkert/is-number/tar.gz/98e8ff1da1a89f93d1397a24d7413ed15421c139}
    version: 7.0.0
    engines: {'0': node >=0.6.0}

  old@1.0.0:
    resolution: {integrity: sha512-z}
    deprecated: |-
      "A block text with an open quote
      and version: 9.9.9 and snapshots:
    bundledDependencies:
      - bundled

  react-dom@19.0.0:
    resolution: {integrity: sha512-w}

  somepkg@1.2.3:
    resolution: {integrity: sha512-v}

snapshots:

  '@vaadin/common-frontend@0.0.24': {}

  fsevents@2.3.3:
    optional: true

  is-even@1.0.0(patch_hash=b1276b7928c41855ef7fb3652b148e1629bc0ecfec5cc100e745a3dcacc9c7ba):
    dependencies:
      is-odd: 0.1.2

  react-dom@19.0.0(react@19.0.0):
    dependencies:
      react: 19.0.0
    transitivePeerDependencies:
      - supports-color

  somepkg@1.2.3: {}

time:
  somepkg@1.2.3: '2024-01-01T00:00:00.000Z'
EOF
}
rich_workspace() {
  cat << 'EOF'
packages:
  - 'packages/*'
catalog:
  is-odd: 3.0.1
catalogs:
  legacy:
    is-number: 6.0.0
overrides:
  somepkg: 1.2.3
  'is-even>is-odd': 0.1.2
  '@babel/core@<7.20.0': 7.26.0
  "ansi-regex": "5.0.1"
  'semver@>=7.0.0 <7.8.6': ^7.8.6
  qs@<6.0.0: 6.0.0
packageExtensions:
  react-dom:
    peerDependencies:
      foo: '*'
    peerDependenciesMeta:
      foo:
        optional: true
patchedDependencies:
  is-even@1.0.0: patches/is-even.patch
onlyBuiltDependencies:
  - esbuild
minimumReleaseAge: 0
EOF
}
pnpm_project 1.2.3 1.2.3 "$pins"
rich_lock > "$plock"
rich_workspace > "$pws"
pnpm_enable=true expect "a feature-rich pnpm lockfile and workspace file pass" 0 "$passed" core_jar dev_jar

# The readers fail on what they do not recognise, naming file, line number and line.
# reject_lock LABEL LINE WANT [SHOWN]: a pnpm project whose pnpm-lock.yaml ends in LINE fails with WANT at that line,
# which is shown as SHOWN (default: LINE as Python's repr writes it). A $lock_tail is a lockfile of its own, the
# lockfileVersion line and then that tail, instead of the project's
reject_lock() {
  pnpm_project 1.2.3 1.2.3 "$pins"
  local n shown=${4:-}
  if [[ -z $shown ]]; then [[ $2 == *"'"* && $2 != *'"'* ]] && shown="\"$2\"" || shown="'$2'"; fi
  [[ -z ${lock_tail-} ]] || printf "lockfileVersion: '9.0'\n%s\n" "$lock_tail" > "$plock"
  n=$(next_line "$plock")
  printf '%s\n' "$2" >> "$plock"
  pnpm_enable=true expect "pnpm-lock.yaml: $1" 1 "$plock:$n: $3: $shown" core_jar dev_jar
}
# reject_file LABEL CONTENT WANT: a pnpm project whose pnpm-lock.yaml is CONTENT fails with WANT
reject_file() {
  pnpm_project 1.2.3 1.2.3 "$pins"
  printf '%s\n' "$2" > "$plock"
  pnpm_enable=true expect "pnpm-lock.yaml: $1" 1 "$3" core_jar dev_jar
}
# reject_ws LABEL CONTENT LINE-NO WANT SHOWN: a pnpm project whose pnpm-workspace.yaml is CONTENT fails with WANT at
# that line, shown as SHOWN
reject_ws() {
  pnpm_project 1.2.3 1.2.3 "$pins"
  printf '%s\n' "$2" > "$pws"
  pnpm_enable=true expect "pnpm-workspace.yaml: $1" 1 "$pws:$3: $4: $5" core_jar dev_jar
}
col0="expected a blank line, a comment, --- or a top-level key"
pkg_entry="expected a package entry 'name@version': at two spaces"
pkg_field="expected a field pnpm writes below a packages: entry, at four spaces ('version' only on a URL, git or file entry), then lines that close their quotes and brackets"
graph=": as pnpm writes it"
closed="expected every quote closed on its line"
indicator="expected a plain scalar that opens with no YAML indicator (anchor, tag, alias, ? key)"
colon="expected no ': ' or trailing ':' in a plain scalar"
flow_quote="expected a quote in a flow collection only after { [ , or a colon"
doc_marker="expected --- only as the first line, then once more after the config document"
no_importers="has no importers: section in its project document"
in_packages=packages:
in_entry=$'packages:\n  x@1.0.0:'
in_url_entry=$'packages:\n  x@https://h/x.tgz:'
in_snapshot=$'snapshots:\n  x@1:'
in_deps=$'snapshots:\n  x@1:\n    dependencies:'
in_importer=$'importers:\n  .:'
in_importer_dep=$'importers:\n  .:\n    dependencies:\n      a:'
in_unread=settings:
reject_lock "a duplicate packages: fails" "packages:" "expected one packages: with nothing or {} after the colon"
reject_lock "a packages: with a flow value fails" "packages: {x: 1}" \
  "expected one packages: with nothing or {} after the colon"
reject_lock "a duplicate importers: fails" "importers:" "expected one importers: with nothing or {} after the colon"
reject_lock "a duplicate snapshots: fails" "snapshots:" "expected one snapshots: with nothing or {} after the colon"
reject_lock "an unknown column-0 line fails" "- stray" "$col0"
reject_lock "a quoted top-level key fails" "'packages':" "$col0" "\"'packages':\""
reject_lock "an explicit key fails" "? packages" "$col0"
reject_lock "a merge key fails" "<<: *a" "$col0"
reject_lock "a tab at column 0 fails" $'\tpackages:' "$col0" "'\\tpackages:'"
reject_lock "a document end fails" "..." "$col0"
reject_lock "a document marker with a comment fails" "--- # c" "$col0"
reject_lock "a lockfileVersion that is not 9.0 fails" "lockfileVersion: '10.0'" "expected lockfileVersion: '9.0'" \
  "\"lockfileVersion: '10.0'\""
reject_lock "a --- after the first line of a one-document lockfile fails" "---" "$doc_marker"
reject_file "a third document fails" $'---\nlockfileVersion: \'9.0\'\nimporters: {}\n---\nlockfileVersion: \'9.0\'\nimporters: {}\n---' \
  "$plock:7: $doc_marker: '---'"
reject_file "an indented line below lockfileVersion fails" $'lockfileVersion: \'9.0\'\n  x: 1' \
  "$plock:2: expected nothing below lockfileVersion: '  x: 1'"
pnpm_project 1.2.3 1.2.3 "$pins"
printf "lockfileVersion: '9.0'\n" >> "$plock"
pnpm_enable=true expect "pnpm-lock.yaml: a second lockfileVersion in a document fails" 1 \
  "$plock: document 1 holds 2 lockfileVersion lines, expected one: lockfileVersion: '9.0'" core_jar dev_jar
reject_file "a config document without a lockfileVersion fails" \
  $'---\nsettings:\n  autoInstallPeers: true\n---\nlockfileVersion: \'9.0\'\nimporters: {}' \
  "$plock: document 1 holds 0 lockfileVersion lines"
reject_file "a leading --- without a second document fails" $'---\nlockfileVersion: \'9.0\'\nimporters: {}' \
  "$plock: the first line --- has no second document, so pnpm reads the lockfile as empty"
reject_file "a project document without importers: fails" $'lockfileVersion: \'9.0\'\npackages:\n  a@1.0.0: {}' \
  "$plock $no_importers"
reject_file "a lockfile whose project document has no importers: fails" \
  $'---\nlockfileVersion: \'9.0\'\nimporters: {}\n---\nlockfileVersion: \'9.0\'\npackages: {}' "$plock $no_importers"
reject_file "an empty lockfile fails" "" "$plock $no_importers"
reject_file "an indented line before any key fails" "  x: 1" \
  "$plock:1: expected a top-level key before an indented line: '  x: 1'"
reject_file "an indented line after importers: {} fails" $'lockfileVersion: \'9.0\'\nimporters: {}\n  .: {}' \
  "$plock:3: expected nothing below importers: {}: '  .: {}'"
pnpm_project 1.2.3 1.2.3 "$pins"
printf "lockfileVersion: '9.0'\nimporters: {}\npackages: {}\nsnapshots: {}\n" > "$plock"
pnpm_enable=true expect "importers: {}, packages: {} and snapshots: {} are read as empty" 1 \
  "somepkg missing version in pnpm-lock.yaml" core_jar dev_jar
pnpm_project "" "" '[frontend.min-pins]'
printf "# c\nlockfileVersion: '9.0'\nimporters:\n  .: {}\npackages: {}\n" > "$plock"
pnpm_enable=true expect "a lockfile of links only, with a column-0 comment and packages: {}, passes" 0 "$passed" core_jar dev_jar
# packages: entries
lock_tail=$in_packages reject_lock "an entry at another indentation fails" "    'x@1': {}" "$pkg_entry" "\"    'x@1': {}\""
lock_tail=$in_packages reject_lock "an entry with a value fails" "  'x@1': foo" "$pkg_entry" "\"  'x@1': foo\""
lock_tail=$in_packages reject_lock "an entry without a version fails" "  nover:" "$pkg_entry" "'  nover:'"
lock_tail=$in_packages reject_lock "an entry whose version is empty fails" "  nover@:" "$pkg_entry" "'  nover@:'"
lock_tail=$in_packages reject_lock "an entry with a doubled quote fails" "  'a''b@1': {}" "$pkg_entry" "\"  'a''b@1': {}\""
lock_tail=$in_packages reject_lock "an entry with a double-quoted key fails" '  "x@1": {}' "$pkg_entry" "'  \"x@1\": {}'"
lock_tail=$in_packages reject_lock "a comment in packages: fails" "  # c" "$pkg_entry" "'  # c'"
# the fields of a packages: entry, at four spaces
lock_tail=$in_entry reject_lock "a version: in an entry of a registry package fails" "    version: 3.0.0" "$pkg_field"
lock_tail=$in_entry reject_lock "a name: in an entry fails" "    name: other" "$pkg_field"
lock_tail=$in_entry reject_lock "an id: in an entry fails" "    id: other" "$pkg_field"
lock_tail=$in_entry reject_lock "a dependencies: in an entry fails" "    dependencies:" "$pkg_field"
lock_tail=$in_entry reject_lock "an optionalDependencies: in an entry fails" "    optionalDependencies:" "$pkg_field"
lock_tail=$in_entry reject_lock "a list item with a field's name at four spaces fails" "    - resolution: x" "$pkg_field"
lock_tail=$in_entry reject_lock "a quoted field name fails" "    'version': 3.0.0" "$pkg_field"
lock_tail=$in_entry reject_lock "a body at three spaces fails" "   resolution: {integrity: x}" "$pkg_field"
lock_tail=$in_entry reject_lock "a body at six spaces fails" "      resolution: {integrity: x}" "$pkg_field"
lock_tail=$'packages:\n  x@1.0.0: {}' reject_lock "an entry written {} has no body" "    resolution: {integrity: x}" \
  "$pkg_field"
lock_tail=$'packages:\n  x@1.0.0:\n    resolution: {integrity: x}' reject_lock "a list item at four spaces fails" \
  "    - x" "$pkg_field"
lock_tail=$'packages:\n  x@1.0.0:\n    deprecated: ok' reject_lock "a line below a field that leaves a quote open fails" \
  '      more: "x' "$pkg_field"
lock_tail=$in_entry reject_lock "a field whose value leaves a quote open fails" "    deprecated: 'x" "$pkg_field"
lock_tail=$in_entry reject_lock "a field whose value leaves a flow collection open fails" "    engines: {node: x" "$pkg_field"
lock_tail=$in_url_entry reject_lock "a name: in an entry of a URL package fails" "    name: other" "$pkg_field"
lock_tail=$in_url_entry reject_lock "an id: in an entry of a URL package fails" "    id: other" "$pkg_field"
# snapshots: and importers:
reject_lock "a flow importers: fails" "importers: {.: {dependencies: {a: {version: b@1}}}}" \
  "expected one importers: with nothing or {} after the colon"
reject_lock "an aliased snapshots: fails" "snapshots: *a" "$indicator"
lock_tail=$'snapshots:\n  x@1:\n    transitivePeerDependencies:' reject_lock \
  "a list item that may run on to the next line fails" '      - "x' "expected a line of snapshots$graph"
lock_tail=$in_snapshot reject_lock "a flow mapping in snapshots: fails" "    dependencies: {a: b@1}" \
  "expected a line of snapshots$graph"
lock_tail=$in_snapshot reject_lock "a skipped indentation level in snapshots: fails" "      dependencies:" \
  "expected a line of snapshots$graph"
lock_tail=$in_snapshot reject_lock "a version: in a snapshot fails" "    version: 3.0.0" "expected a line of snapshots$graph"
lock_tail=$in_snapshot reject_lock "a resolution: in a snapshot fails" "    resolution:" "expected a line of snapshots$graph"
lock_tail=$in_snapshot reject_lock "an id: in a snapshot fails" "    id: other" "expected a line of snapshots$graph"
lock_tail=$in_snapshot reject_lock "an unknown field in a snapshot fails" "    notDependencies:" \
  "expected a line of snapshots$graph"
lock_tail=$in_deps reject_lock "a list item below dependencies: fails" "      - a" "expected a line of snapshots$graph"
lock_tail=$in_deps reject_lock "an odd indentation below dependencies: fails" "     a: 1.0.0" "expected a line of snapshots$graph"
lock_tail=$'importers:\n  .:\n    dependencies:' reject_lock "a line two levels below the last fails" "        version: 9.9.9" \
  "expected a line of importers$graph"
lock_tail=$'snapshots:\n  x@1:\n    dependencies:\n      a:' reject_lock "a fourth level in snapshots: fails" \
  "        version: b@1" "expected a line of snapshots$graph"
lock_tail=$'snapshots:\n  x@1: {}' reject_lock "a snapshot written {} has no body" "    dependencies:" \
  "expected a line of snapshots$graph"
lock_tail=$'importers:' reject_lock "a double-quoted key in importers: fails" '  ".":' "expected a line of importers$graph"
lock_tail=$in_importer reject_lock "an unknown field of an importer fails" "    notDependencies:" \
  "expected a line of importers$graph"
lock_tail=$in_importer reject_lock "a specifiers: of an importer fails" "    specifiers:" "expected a line of importers$graph"
lock_tail=$in_importer reject_lock "a flow value of dependencies: in an importer fails" "    dependencies: {a: 1}" \
  "expected a line of importers$graph"
lock_tail=$'importers:\n  .:\n    dependencies:\n      a:\n        specifier: 1' reject_lock \
  "a fifth level in importers: fails" "          x: 1" "expected a line of importers$graph"
# js-yaml merges these into the dependencies
for section in importers snapshots; do
  for line in "      <<: {a: b@1}" "      '<<': x" "      a: {version: b@1}" "      a: [b]"; do
    lock_tail=$section$':\n  x@1:\n    dependencies:' reject_lock "below dependencies: in $section:, ${line##      } fails" \
      "$line" "expected a line of $section$graph"
  done
done
# the state of the section before does not carry over
lock_tail=$'importers:\n  .:\n    dependencies:\npackages:' reject_lock "an entry at five spaces after importers: fails" \
  "     x@1.0.0:" "$pkg_entry"
lock_tail=$in_importer_dep reject_lock "a quoted version: of an importer's dependency fails" "        'version': b@1" \
  "expected a line of importers$graph"
lock_tail=$in_importer_dep reject_lock "an unknown field of an importer's dependency fails" "        id: b@1" \
  "expected a line of importers$graph"
lock_tail=$in_importer_dep reject_lock "a version: without a value fails" "        version:" \
  "expected a line of importers$graph"
lock_tail=$in_importer_dep reject_lock "a list item below an importer's dependency fails" "        - version: b@1" \
  "expected a line of importers$graph"
# every line closes its quotes and brackets, in the sections nothing reads too
reject_lock "a quote left open after a top-level key fails" 'time: "x' "$closed"
reject_lock "a flow collection left open after a top-level key fails" "settings: {a: b" \
  "expected every flow collection closed on its line"
lock_tail=$in_unread reject_lock "a quote left open in an unread section fails" "  key: 'x" "$closed"
lock_tail=$in_unread reject_lock "a quoted key left open in an unread section fails" "  'key: x" "$closed"
lock_tail=$in_unread reject_lock "a quote inside a flow collection after a plain word fails" "  key: {a: b'c'}" "$flow_quote"
lock_tail=$in_unread reject_lock "a quote after a flow collection's colon without a space fails" "  key: {a:'b'}" \
  "$flow_quote"
lock_tail=$in_unread reject_lock "a comment inside a flow collection fails" "  key: {a: b #c}" \
  "expected no comment inside a flow collection"
# js-yaml starts a comment at each of these, which leaves the collection open
for flow in '{#}' '[a,#]' '[[a]#]' '[{a: b}#]' '{"a"#}' "{'a'#}" '{"a":#}'; do
  lock_tail=$in_unread reject_lock "a # after an indicator in $flow fails" "  key: $flow" \
    "expected no comment inside a flow collection"
done
lock_tail=$in_unread reject_lock "a list item without a value fails" "  - " "expected a key or a value"
lock_tail=$in_unread reject_lock "a block scalar header without a key fails" "  |" \
  "expected a block scalar below a key or a list item"
lock_tail=$in_unread reject_lock "a mismatched flow bracket fails" "  key: {a: b]" \
  "expected every flow collection closed on its line"
lock_tail=$in_unread reject_lock "a plain scalar with a colon and a space fails" "  key: a: b" "$colon"
lock_tail=$in_unread reject_lock "a plain scalar with a trailing colon fails" "  key: a:" "$colon"
lock_tail=$in_unread reject_lock "an anchor fails" "  key: &a b" "$indicator"
lock_tail=$in_unread reject_lock "a tag fails" "  key: !!str b" "$indicator"
lock_tail=$in_unread reject_lock "an alias fails" "  key: *a" "$indicator"
lock_tail=$in_unread reject_lock "an explicit key fails" "  ? a" "$indicator"
lock_tail=$in_unread reject_lock "a tab in an unread section fails" $'  key:\ta' "expected no tab outside a block scalar" \
  "'  key:\\ta'"
lock_tail=$in_unread reject_lock "text after a quoted value fails" "  key: 'a'b" \
  "expected nothing but a comment after the value"
lock_tail=$in_unread reject_lock "a comment without a space before it fails" "  key: 'a'#b" \
  "expected nothing but a comment after the value"
lock_tail=$'settings:\n  - a: |' reject_lock "a line beside a block scalar's key is not its text" '    b: "' "$closed"
lock_tail=$in_unread reject_lock "a column-0 line continuing a quote fails" 'key: "' "$closed"
lock_tail=$in_unread reject_lock "a comment line indented in an unread section fails" "  # c" "$indicator"
pnpm_project 1.2.3 1.2.3 "$pins"
rich_lock > "$plock"
printf 'note: |\n  a "quote and a [bracket\n    {and: more\n\n  until the indentation ends\nkey: >-\n  folded\nlist:\n  - a: |\n      b: "x\n    c: d # comment\n  - [x, y]  # c\n  - {a: b, c: [d, "e"], u: x.git#abc}\nlead: |2-\n    x "y\n' >> "$plock"
pnpm_enable=true expect "block scalars, flow collections and comments in sections nothing reads pass" 0 "$passed" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
printf '\nsettings:   \n  key: x   # a comment\n  k2: a #b\n  other: {a: b, c: "d"}\n  other2: [a, "b", '"'c'"']\n  p: -x\n  q: it'"'"'s\n' >> "$plock"
pnpm_enable=true expect "plain scalars, trailing spaces and comments in an unread section pass" 0 "$passed" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
printf "\n  'quoted@1\xe2\x80\xa8':\n" >> "$plock"
pnpm_enable=true expect "a quoted key holding U+2028 is one line" 0 "$passed" core_jar dev_jar
reject_file "a lone carriage return fails" $'lockfileVersion: \'9.0\'\r\nimporters: {}\rx: 1' \
  "$plock holds a carriage return without a newline after it."
pnpm_project 1.2.3 1.2.3 "$pins"
printf '\xff\n' > "$plock"
pnpm_enable=true expect "pnpm-lock.yaml: a file that is not UTF-8 fails naming it" 1 "$plock is not valid UTF-8" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins" "$ws_ok"
for file in "$plock" "$pws"; do awk '{ printf "%s\r\n", $0 }' "$file" > "$file.new" && mv "$file.new" "$file"; done
pnpm_enable=true expect "a CRLF checkout of both files passes" 0 "$passed" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins" "$ws_ok"
printf '\xff\n' > "$pws"
pnpm_enable=true expect "pnpm-workspace.yaml: a file that is not UTF-8 fails naming it" 1 "$pws is not valid UTF-8" \
  core_jar dev_jar

# pnpm-workspace.yaml: settings that make pnpm use another lockfile or skip its checks are refused.
for key in gitBranchLockfile mergeGitBranchLockfiles lockfileDir trustLockfile excludeLinksFromLockfile cacheDir \
  storeDir configDependencies pnpmfile; do
  reject_ws "the setting $key fails" $'minimumReleaseAge: 0\n'"$key: x" 2 \
    "expected no $key: pnpm then uses another lockfile or skips checks; remove it" "'$key: x'"
done
reject_ws "a setting with a nested value fails" $'configDependencies:\n  is-odd: 3.0.1' 1 \
  "expected no configDependencies: pnpm then uses another lockfile or skips checks; remove it" "'configDependencies:'"
pnpm_project 1.2.3 1.2.3 "$pins"
printf 'catalog:\n  trustLockfile: true\nlockfile: false\n' > "$pws"
pnpm_enable=true expect "a refused name below another key, and an unrefused setting, pass" 0 "$passed" core_jar dev_jar
# Tolerated shapes of overrides:.
printf -- '---\noverrides:  # note\n  somepkg: 1.2.3   \n  other: 1.0.0  # why\n  # a comment\n  "x y": a b # c\n  %s\n' \
  "'semver@>=7.0.0 <7.8.6': ^7.8.6" > "$pws"
pnpm_enable=true expect "trailing spaces, comments after spaces, inner spaces and an indented comment pass" 0 "$passed" \
  core_jar dev_jar
printf 'overrides: {}  # none\nfoo: 1\n' > "$pws"
pnpm_enable=true expect "an empty flow overrides: with a comment passes" 0 "$passed" core_jar dev_jar
printf 'overrides:\n  semver@>=7.0.0 <7.8.6: ^7.8.6\n' > "$pws"
pnpm_enable=true expect "an unquoted key with inner spaces and a value, as pnpm audit --fix writes them, passes" 0 \
  "$passed" core_jar dev_jar
printf 'overrides:\n  a:b: 1.0.0\n' > "$pws"
pnpm_enable=true expect "a colon inside a plain key passes" 0 "$passed" core_jar dev_jar
printf -- '---\n# c\noverrides: {}\nfoo: 1\n' > "$pws"
pnpm_enable=true expect "an empty flow overrides: passes" 0 "$passed" core_jar dev_jar
printf 'overrides:\n\nfoo: 1\n' > "$pws"
pnpm_enable=true expect "an overrides: without entries passes" 0 "$passed" core_jar dev_jar
ws_col0="expected a blank line, a comment, a list item, --- or a top-level key"
entry="expected an overrides entry 'key': value at one indentation"
one="expected one overrides: with nothing or {} after the colon"
reject_ws "a second document fails" $'foo: 1\n---\noverrides:\n  a: 1.0.0' 2 "expected --- only before the first key" "'---'"
reject_ws "a second --- before the first key fails" $'---\n---\noverrides:' 2 "expected --- only before the first key" "'---'"
reject_ws "a duplicate overrides: fails" $'overrides:\n  a: 1.0.0\noverrides:' 3 "$one" "'overrides:'"
reject_ws "a flow-style overrides: fails" 'overrides: {a: 1.0.0}' 1 "$one" "'overrides: {a: 1.0.0}'"
reject_ws "an anchored overrides: fails" 'overrides: &a' 1 "$indicator" "'overrides: &a'"
reject_ws "an entry under an empty flow overrides: fails" $'overrides: {}\n  a: 1.0.0' 2 "$entry" "'  a: 1.0.0'"
reject_ws "an alias value fails" $'overrides:\n  a: *x' 2 "$entry" "'  a: *x'"
reject_ws "an anchored value fails" $'overrides:\n  a: &x 1.0.0' 2 "$entry" "'  a: &x 1.0.0'"
reject_ws "a flow value fails" $'overrides:\n  a: [1.0.0]' 2 "$entry" "'  a: [1.0.0]'"
reject_ws "a block value fails" $'overrides:\n  a: |\n    1.0.0' 2 "$entry" "'  a: |'"
reject_ws "a nested mapping fails" $'overrides:\n  a:\n    b: 1.0.0' 2 "$entry" "'  a:'"
reject_ws "an entry at another indentation fails" $'overrides:\n  a: 1.0.0\n    b: 1.0.0' 3 "$entry" "'    b: 1.0.0'"
reject_ws "an entry back at a lower indentation fails" $'overrides:\n    a: 1.0.0\n  b: 1.0.0' 3 "$entry" "'  b: 1.0.0'"
reject_ws "an explicit key fails" $'overrides:\n  ? a\n  : 1.0.0' 2 "$entry" "'  ? a'"
reject_ws "a merge key fails" $'overrides:\n  <<: 1.0.0' 2 "$entry" "'  <<: 1.0.0'"
reject_ws "a list item fails" $'overrides:\n  - a' 2 "$entry" "'  - a'"
reject_ws "a backslash in a double-quoted value fails" $'overrides:\n  a: "1.0\\0"' 2 "$entry" "'  a: \"1.0\\\\0\"'"
reject_ws "a backslash in a double-quoted key fails" $'overrides:\n  "a\\x2db": 1.0.0' 2 "$entry" "'  \"a\\\\x2db\": 1.0.0'"
reject_ws "a doubled quote in a single-quoted value fails" $'overrides:\n  a: \'1.0\'\'0\'' 2 "$entry" \
  "\"  a: '1.0''0'\""
reject_ws "a quote left open in a value fails" $'overrides:\n  a: "1.0' 2 "$entry" "'  a: \"1.0'"
reject_ws "a tab in an entry fails" $'overrides:\n\ta: 1.0.0' 2 "$ws_col0" "'\\ta: 1.0.0'"
reject_ws "a quoted top-level key fails" "'overrides':" 1 "$ws_col0" "\"'overrides':\""
reject_ws "a list item after overrides: fails" $'overrides:\n  a: 1.0.0\n- x' 3 "$ws_col0" "'- x'"
reject_ws "a list item before any key fails" '- x' 1 "$ws_col0" "'- x'"
reject_ws "an indented top-level key fails" $'  overrides:\n    a: 1.0.0' 1 \
  "expected a top-level key before an indented line" "'  overrides:'"
reject_ws "a quote left open after a top-level key fails" 'foo: "' 1 "$closed" "'foo: \"'"
reject_ws "a quote left open in an unread section fails" $'foo:\n  bar: \'x' 2 "$closed" "\"  bar: 'x\""
reject_ws "a quote left open in a list item fails" $'foo:\n- "x' 2 "$closed" "'- \"x'"
reject_ws "a flow collection left open fails" 'foo: [a, b' 1 "expected every flow collection closed on its line" \
  "'foo: [a, b'"
pnpm_project 1.2.3 1.2.3 "$pins"
printf 'foo: |\n  "a quote\n  [and a bracket\nbar: [a, "b"]\n' > "$pws"
pnpm_enable=true expect "a block scalar holding a quote in pnpm-workspace.yaml passes" 0 "$passed" core_jar dev_jar
pnpm_project 1.2.3 1.2.3 "$pins"
rich_workspace > "$pws"
pnpm_enable=true expect "the feature-rich workspace file passes" 0 "$passed" core_jar dev_jar

# A tripwire over the parse sites: every zipfile.ZipFile line opens the bytes read_verified_jar
# hashed, so none re-reads a jar by path. read_verified_jar itself, and an opener other than
# zipfile.ZipFile, are left to review.
opened=$(grep -c 'zipfile\.ZipFile(' "$check" || true)
verified=$(grep -c 'zipfile\.ZipFile(io\.BytesIO(read_verified_jar(' "$check" || true)
if [[ $opened -gt 0 && $opened == "$verified" ]]; then
  echo "PASS every zipfile.ZipFile opens verified bytes"
else
  echo "FAIL every zipfile.ZipFile opens verified bytes: $opened opened, $verified from read_verified_jar"
  fails=$((fails + 1))
fi

[[ $fails == 0 ]]
