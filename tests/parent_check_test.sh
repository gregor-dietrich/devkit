#!/usr/bin/env bash
# Tests for scripts/java/parent_check.py: per case, a temp project (pom.xml,
# devkit.toml pinned to devkit's parent version, optionally modules and other
# poms, in the project or outside it, some behind symlinks), fresh or the
# previous case's with one pom rewritten, checked against this checkout's
# java/parent/pom.xml, or against a copy declaring another version, or against
# a fake devkit tree with derived parent POMs. No Maven, no network. Prints
# PASS/FAIL per case.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=SCRIPTDIR/../scripts/lib/tree.sh
. "$root/scripts/lib/tree.sh"
check=$root/scripts/java/parent_check.py
# Physical: the scripts report resolved paths, and macOS's TMPDIR is under the
# /var -> /private/var symlink. Two steps, so set -e catches a failed mktemp.
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
trap 'rm -rf "$work"' EXIT
proj=$work/proj
dk=$work/dk
version=$(parent_version "$root")
fails=0

# parent [VERSION [RELATIVE-PATH [GROUP:ARTIFACT]]]: a <parent> block, devkit's by default
parent() {
  local coordinate=${3:-de.vptr.devkit:devkit-parent}
  printf '<parent><groupId>%s</groupId><artifactId>%s</artifactId>' "${coordinate%:*}" "${coordinate#*:}"
  printf '<version>%s</version><relativePath>%s</relativePath></parent>' \
    "${1:-$version}" "${2-.devkit/java/parent/pom.xml}"
}
own='<groupId>my.app</groupId><artifactId>my-app</artifactId>'

# project BODY [XMLNS]: a fresh project whose root pom is BODY in the POM
# namespace (XMLNS, when given, replaces the attribute), pinned to v$version.
project() {
  rm -rf "$proj"
  mkdir -p "$proj"
  printf '<project%s>%s</project>\n' "${2- xmlns=\"http://maven.apache.org/POM/4.0.0\"}" "$1" >"$proj/pom.xml"
  printf '[devkit]\nversion = "v%s"\n' "$version" >"$proj/devkit.toml"
}

# derived NAME ARTIFACT UP-COORD VERSION RELATIVE-PATH PROPERTY: the fake devkit tree's java/NAME/pom.xml,
# artifact ARTIFACT, inheriting UP-COORD; its <properties> hold PROPERTY (an XML element) when given
derived() {
  mkdir -p "$dk/java/$1"
  printf '<project xmlns="http://maven.apache.org/POM/4.0.0">%s<groupId>de.vptr.devkit</groupId>' \
    "$(parent "$4" "$5" "$3")" >"$dk/java/$1/pom.xml"
  printf '<artifactId>%s</artifactId><properties>%s</properties></project>\n' "$2" "${6-}" >>"$dk/java/$1/pom.xml"
}
# fake_release: the fake devkit tree $dk with this checkout's parent and both derived parents, consistent
fake_release() {
  rm -rf "$dk"
  mkdir -p "$dk/java/parent"
  cp "$root/java/parent/pom.xml" "$dk/java/parent/pom.xml"
  derived quarkus devkit-quarkus-parent de.vptr.devkit:devkit-parent "$version" ../parent/pom.xml \
    '<quarkus.platform.version>1</quarkus.platform.version>'
  derived vaadin devkit-vaadin-parent de.vptr.devkit:devkit-quarkus-parent "$version" ../quarkus/pom.xml \
    '<vaadin.version>1</vaadin.version><vaadin.node.version>1</vaadin.node.version>'
}

# root_append XML: XML at the end of the root pom; its sed treats &, | and \ specially, so a case escapes them
root_append() {
  sed "s|</project>|$1</project>|" "$proj/pom.xml" >"$proj/pom.xml.new"
  mv "$proj/pom.xml.new" "$proj/pom.xml"
}
# list_module PATH...: list the modules PATH... in one <modules> block of the root pom (their poms are written by pom_at),
# escaped as for root_append
list_module() {
  local modules='' path
  for path in "$@"; do modules+="<module>$path</module>"; done
  root_append "<modules>$modules</modules>"
}
# pom_at DIR BODY: the pom of DIR below the project, whatever lists or inherits it
pom_at() {
  mkdir -p "$proj/$1"
  printf '<project xmlns="http://maven.apache.org/POM/4.0.0">%s</project>\n' "$2" >"$proj/$1/pom.xml"
}
# module BODY: add module app-api, whose pom is BODY
module() { list_module app-api; pom_at app-api "$1"; }
# other_parent GROUP ARTIFACT [RELATIVE-PATH-XML [VERSION]]: a <parent> of the given coordinates, with no relativePath
# unless given, at version 1 unless given
other_parent() {
  printf '<parent><groupId>%s</groupId><artifactId>%s</artifactId><version>%s</version>%s</parent>' \
    "$1" "$2" "${4:-1}" "${3-}"
}
# hook: a property no pom below devkit's parent may set
hook='<properties><devkit.pmd.ruleset>x.xml</devkit.pmd.ruleset></properties>'
hooked="is a hook of devkit's derived parents"
mid="<groupId>my.app</groupId><artifactId>mid</artifactId>"
# module_on_mid RELATIVE-PATH-XML [VERSION [EXTRA]]: a project whose module app-api has the parent mid at VERSION, EXTRA
# before the module's end (mid's pom is written by pom_at)
module_on_mid() {
  project "$(parent)$own"
  module "$(other_parent my.app mid "$1" "${2-}")<artifactId>app-api</artifactId>${3-}"
}
# packages VALUE: a root on devkit's parent whose annotated packages are VALUE
packages() {
  project "$(parent)$own<properties><nullaway.annotated.packages>$1</nullaway.annotated.packages></properties>"
}

# compiler_args ATTRIBUTES: a <build> whose compiler plugin sets <compilerArgs ATTRIBUTES>
compiler_args() {
  printf '<build><plugins><plugin><artifactId>maven-compiler-plugin</artifactId><configuration>'
  printf '<compilerArgs%s><arg>-Xlint:none</arg></compilerArgs></configuration></plugin></plugins></build>' "$1"
}

# spotbugs CONFIG: a <build> whose SpotBugs plugin has the <configuration> CONFIG
spotbugs() {
  printf '<build><plugins><plugin><artifactId>spotbugs-maven-plugin</artifactId>'
  printf '<configuration>%s</configuration></plugin></plugins></build>' "$1"
}

# expect LABEL WANT-STATUS WANT-TEXT [DEVKIT]: run the check; the output must be one line holding WANT-TEXT
expect() {
  local out rc=0
  out=$(PROJECT_ROOT=$proj DEVKIT=${4:-$root} python3 "$check" 2>&1) || rc=$?
  if [[ $rc == "$2" && $out == *"$3"* && $out != *Traceback* && $out != *$'\n'* ]]; then
    echo "PASS $1"
  else
    echo "FAIL $1: exit $rc, want $2 and '$3' in:"
    printf '%s\n' "$out"
    fails=$((fails + 1))
  fi
}
passed="devkit parent version check passed. ($version == v$version)"
required="does not inherit a devkit parent (de.vptr.devkit:devkit-parent, devkit-quarkus-parent or devkit-vaadin-parent), which devkit requires since v0.2.0"

project "$(parent)$own"
expect "devkit's parent at the pinned version passes" 0 "$passed"
PYTHONSAFEPATH=1 expect "the check runs under PYTHONSAFEPATH=1" 0 "$passed"
project "$(parent)$own" ""
expect "a pom without the POM namespace passes" 0 "$passed"
project "$own"
expect "a pom without <parent> fails" 14 "$required"
project "$(parent "$version" .devkit/java/parent/pom.xml org.example:other-parent)$own"
expect "another parent fails" 14 "$required"
project "$(parent "$version" '&#160;.devkit/java/parent/pom.xml')$own"
expect "a relativePath with a leading no-break space fails, Maven keeping it" 14 \
  "pom.xml's <parent><relativePath> must be .devkit/java/parent/pom.xml, not "
project "$(parent "$version" ../pom.xml)$own"
expect "another relativePath fails" 14 "makes Maven look de.vptr.devkit:devkit-parent up in remote repositories"
project "$(parent "$version" "")$own"
expect "an empty relativePath fails" 14 "not empty or absent"
project "<parent><groupId>de.vptr.devkit</groupId><artifactId>devkit-parent</artifactId><p:version xmlns:p=\"http://maven.apache.org/POM/4.0.0\">$version</p:version><relativePath>.devkit/java/parent/pom.xml</relativePath></parent>$own"
expect "a prefixed <version> of the devkit parent is none to Maven, and is named so, not as None" 14 \
  "inherits de.vptr.devkit:devkit-parent with no <version>, but devkit.toml pins v$version"
project "$(parent 0.0.0)$own"
expect "a parent version off the pin fails" 14 "but devkit.toml pins v$version; set <parent><version>$version</version>"
# shellcheck disable=SC2016 # a literal Maven property
project "$(parent '${revision}')$own"
expect "a \${revision} parent version fails" 14 "set <parent><version>$version</version>"
mkdir -p "$work/devkit/java/parent"
sed "s|^  <version>$version</version>$|  <version>0.0.0</version>|" "$root/java/parent/pom.xml" \
  >"$work/devkit/java/parent/pom.xml"
dk=$work/devkit derived quarkus devkit-quarkus-parent de.vptr.devkit:devkit-parent 0.0.0 ../parent/pom.xml
dk=$work/devkit derived vaadin devkit-vaadin-parent de.vptr.devkit:devkit-quarkus-parent 0.0.0 ../quarkus/pom.xml
project "$(parent)$own"
expect "a pin whose parent POM declares another version fails" 14 \
  "the pinned tag does not match its parent POM" "$work/devkit"
project "$(parent)<artifactId>my-app</artifactId>"
expect "a root pom without its own groupId fails" 14 "has no <groupId> of its own"
project "$(parent)$own<properties><checkstyle.version>1.0</checkstyle.version></properties>"
expect "the root pom redefining a tool version fails" 14 \
  "partial migration: remove <checkstyle.version> from pom.xml; the parent owns it"
mpath=../.devkit/java/parent/pom.xml
project "$(parent)$own"
module "$(parent "$version" "$mpath")$own"
expect "a module inheriting devkit's parent by its own path passes" 0 "$passed"
project "$(parent)$own"
module "$(parent "$version" "$mpath")$own<modules><module>api</module></modules>"
mkdir -p "$proj/app-api/api"
printf '<project>%s%s</project>\n' "$(parent "$version" ../.devkit/java/parent/pom.xml)" "$own" >"$proj/app-api/api/pom.xml"
expect "a nested module inheriting devkit's parent by the path from a module fails" 14 \
  "app-api/api/pom.xml's <parent><relativePath> must be ../../.devkit/java/parent/pom.xml"
symlinked="app-api/pom.xml lies in or below a symlinked directory: from there"
project "$(parent)$own"
mkdir -p "$proj/x/app-api"
ln -s x/app-api "$proj/app-api"
module "$(parent "$version" "$mpath")$own"
expect "a module behind a link that changes depth, inheriting devkit's parent by the path from its link, fails" 14 "$symlinked"
project "$(parent)$own"
mkdir -p "$proj/x/app-api"
ln -s x/app-api "$proj/app-api"
module "$(parent "$version" ../../.devkit/java/parent/pom.xml)$own"
expect "a module behind a link that changes depth, inheriting devkit's parent by its physical path, fails the same way" 14 "$symlinked"
project "$(parent)$own"
mkdir -p "$proj/real"
ln -s real "$proj/lnk"
list_module lnk/app-api
pom_at real/app-api "$(parent "$version" ../../.devkit/java/parent/pom.xml)$own"
expect "a module in a real directory below a link at the same depth passes, as Maven resolves its parent" 0 "$passed"
project "$(parent)$own"
mkdir -p "$proj/realmod"
ln -s realmod "$proj/app-api"
list_module app-api
pom_at realmod "$(parent "$version" "$mpath")$own"
expect "a module that is a link at the same depth passes, as Maven resolves its parent" 0 "$passed"
project "$(parent)$own"
list_module a
pom_at a "$(other_parent my.app mid '<relativePath>../sub/lnk/pom.xml</relativePath>')<artifactId>a</artifactId>"
pom_at real/deep/mid "$(parent "$version" ../../../.devkit/java/parent/pom.xml)$mid<version>1</version>"
mkdir -p "$proj/sub"
ln -s ../real/deep/mid "$proj/sub/lnk"
expect "an unlisted parent reached through a symlinked relativePath, on devkit's parent by its real path, fails" 14 \
  "sub/lnk/pom.xml lies in or below a symlinked directory"
parents="reaches the parent my.app:"
first="when both are built, Maven reads it locally by the first of these paths only and looks it up"
for order in "a m" "m a"; do
  project "$(parent)$own"
  # shellcheck disable=SC2086 # the order is two words
  list_module $order
  pom_at a "$(other_parent my.app p '<relativePath>../p/pom.xml</relativePath>')<groupId>my.app</groupId><artifactId>a</artifactId>"
  pom_at p "$(parent "$version" "$mpath")<groupId>my.app</groupId><artifactId>p</artifactId><version>1</version>"
  pom_at m "$(other_parent my.app a '<relativePath>../x/alink/pom.xml</relativePath>')<artifactId>m</artifactId>"
  mkdir -p "$proj/x"
  ln -s ../a "$proj/x/alink"
  ln -s ../p "$proj/x/p"
  expect "a parent reached by one path from one module and by another through a link from another fails, modules '$order'" 14 \
    "x/alink/pom.xml (the pom file a/pom.xml) ${parents}p:1 at x/p/pom.xml, and a/pom.xml at p/pom.xml: $first"
done
project "$(parent)$own"
list_module m1 m2
pom_at a "$(parent "$version" "$mpath")<groupId>my.app</groupId><artifactId>a</artifactId><version>1</version>"
pom_at m1 "$(other_parent my.app a '<relativePath>../a/pom.xml</relativePath>')<artifactId>m1</artifactId>"
pom_at m2 "$(other_parent my.app a '<relativePath>../alink/pom.xml</relativePath>')<artifactId>m2</artifactId>"
ln -s a "$proj/alink"
expect "a parent reached by two paths at the same depth, one through a link, fails" 14 \
  "m2/pom.xml ${parents}a:1 at alink/pom.xml, and m1/pom.xml at a/pom.xml"
project "$(parent)$own"
list_module m1 m2
for n in 1 2; do
  pom_at "p$n" "$(parent "$version" "$mpath")<groupId>my.app</groupId><artifactId>p</artifactId><version>1</version>"
  pom_at "m$n" "$(other_parent my.app p "<relativePath>../p$n/pom.xml</relativePath>")<artifactId>m$n</artifactId>"
done
expect "two pom files with one parent's coordinates, each the parent of a module, fail" 14 \
  "m2/pom.xml ${parents}p:1 at p2/pom.xml, and m1/pom.xml at p1/pom.xml"
project "$(parent)$own"
list_module a
pom_at a "$(other_parent my.app a '<relativePath>lnk/pom.xml</relativePath>')<groupId>my.app</groupId><artifactId>a</artifactId>"
ln -s . "$proj/a/lnk"
expect "a pom whose parent is itself through a link (lnk -> .) terminates, refused" 14 "${parents}a:1 at a/lnk/lnk/pom.xml"
# vr_parents ASKED1 ASKED2 VERSION1 PATH2: modules m1 and m2 whose parent my.app:p asks version ASKED1 by ../p1 and
# ASKED2 by PATH2; p1 is the parent's pom at VERSION1 (the file PATH2 names is written by the case)
vr_parents() {
  project "$(parent)$own"
  list_module m1 m2
  pom_at m1 "$(other_parent my.app p '<relativePath>../p1/pom.xml</relativePath>' "$1")<artifactId>m1</artifactId>"
  pom_at m2 "$(other_parent my.app p "<relativePath>$4</relativePath>" "$2")<artifactId>m2</artifactId>"
  pom_at p1 "$(parent "$version" "$mpath")<groupId>my.app</groupId><artifactId>p</artifactId><version>$3</version>"
}
vr_parents '[1,2)' '[1,2)' 1 ../p2/pom.xml
pom_at p2 "$(parent "$version" "$mpath")<groupId>my.app</groupId><artifactId>p</artifactId><version>1.5</version>"
expect "two modules asking one parent range, by two files holding its coordinates, fail" 14 \
  "m2/pom.xml ${parents}p:[1,2) at p2/pom.xml, and m1/pom.xml at p1/pom.xml: $first"
vr_parents 1 '[1,2)' 1 ../plink/pom.xml
ln -s p1 "$proj/plink"
expect "a parent asked as p:1 by a file and as p:[1,2) by a link to it passes, Maven keying on what is asked" 0 "$passed"
vr_parents 1 '[1,2)' 1 ../p2/pom.xml
pom_at p2 "$(parent "$version" "$mpath")<groupId>my.app</groupId><artifactId>p</artifactId><version>1</version>"
expect "two files holding one parent's coordinates, asked as p:1 and as p:[1,2), pass" 0 "$passed"
project "$(parent)$own"
list_module a b/c
pom_at a "$(other_parent my.app p '<relativePath>../p/pom.xml</relativePath>')<artifactId>a</artifactId>"
pom_at b/c "$(other_parent my.app p '<relativePath>../../p/pom.xml</relativePath>')<artifactId>c</artifactId>"
pom_at p "$(parent "$version" "$mpath")<groupId>my.app</groupId><artifactId>p</artifactId><version>1</version>"
expect "two modules at different depths reaching one parent by different written paths to one file pass" 0 "$passed"
project "$(parent)$own"
list_module x/app-api
pom_at x/app-api "$(parent "$version" ../../.devkit/java/parent/pom.xml)$own"
expect "a module in a real directory passes" 0 "$passed"
project "$(parent)$own"
list_module x/app-api lnk
pom_at x/app-api "$(parent "$version" ../../.devkit/java/parent/pom.xml)$own"
ln -s x/app-api "$proj/lnk"
twice="are one pom file"
expect "the same module also listed through a link that changes depth, a second project to Maven, fails" 14 \
  "lnk/pom.xml and x/app-api/pom.xml $twice, x/app-api/pom.xml, reached through a symlink: when both are built, Maven fails on it"
project "$(parent)$own"
list_module app-api lnk
pom_at app-api "$(parent "$version" "$mpath")$own"
ln -s app-api "$proj/lnk"
expect "the same module also listed through a link at the same depth fails, as Maven fails it as duplicated" 14 \
  "lnk/pom.xml and app-api/pom.xml $twice"
project "$(parent)$own"
list_module a x/lnk
pom_at a "<groupId>my.app</groupId><artifactId>a</artifactId><modules><module>sub</module></modules>"
pom_at a/sub "$(parent "$version" ../../.devkit/java/parent/pom.xml)$own"
mkdir -p "$proj/x"
ln -s ../a "$proj/x/lnk"
expect "an aggregator also listed through a link that changes depth fails before Maven looks devkit's parent up for its module" \
  14 "x/lnk/pom.xml and a/pom.xml $twice"
project "$(parent)$own"
ln -s . "$proj/self"
list_module self
expect "a root listing itself through a link terminates, refused as the root's pom again" 14 "self/pom.xml and pom.xml $twice"
mkdir -p "$work/real"
ln -s real "$work/alias"
proj=$work/real/proj project "$(parent)$own"
proj=$work/real/proj module "$(parent "$version" "$mpath")$own"
proj=$work/alias/proj expect "a project reached through a symlinked ancestor passes" 0 "$passed"
rm -rf "$work/real" "$work/alias"
project "$(parent)$own"
list_module a b
pom_at a "$(parent "$version" "$mpath")$own"
mkdir -p "$proj/b"
ln -s ../a/pom.xml "$proj/b/pom.xml"
expect "a module directory whose pom is a file link to another module's pom fails as one pom built twice" 14 \
  "b/pom.xml and a/pom.xml $twice"
project "$(parent)$own"
list_module a group
pom_at a "$(other_parent my.app agg '<relativePath>../alink/pom.xml</relativePath>')<artifactId>a</artifactId>"
pom_at group "<groupId>my.app</groupId><artifactId>group</artifactId><modules><module>agg</module></modules>"
pom_at group/agg "<groupId>my.app</groupId><artifactId>agg</artifactId><modules><module>child</module></modules>"
pom_at group/agg/child "$(parent "$version" ../../../.devkit/java/parent/pom.xml)$own"
ln -s group/agg "$proj/alink"
expect "the modules of a pom reached only as a parent are not walked, as Maven does not build them" 0 "$passed"
project "$(parent)$own"
list_module a
pom_at a "$(other_parent my.app agg '<relativePath>../agg/pom.xml</relativePath>')<artifactId>a</artifactId>"
pom_at agg "<groupId>my.app</groupId><artifactId>agg</artifactId><modules><module>\${m}</module></modules>"
expect "a module holding a property in a pom reached only as a parent is not refused, as it is not walked" 0 "$passed"
config='<build><plugins><plugin><artifactId>x</artifactId><configuration><modules>'
project "$(parent)$own$config<module>\${x}</module></modules></configuration></plugin></plugins></build>"
expect "a plugin configuration holding <modules><module> with a property is no module of the project" 0 "$passed"
project "$(parent)$own$config<module>sub</module></modules></configuration></plugin></plugins></build>"
pom_at sub "<project>"
expect "a plugin configuration's <module> naming a directory with a broken pom is not walked" 0 "$passed"
project "$(parent)$own"
list_module a/b/../c
mkdir -p "$proj/a" "$proj/z/w"
ln -s ../z/w "$proj/a/b"
ln -s c "$proj/a/c"
pom_at z/c "$(parent "$version" ../../.devkit/java/parent/pom.xml)$own"
expect "a module path through a symlink loop fails, naming it, with no traceback" 14 "a/c/pom.xml: "
project "$(parent)$own"
module "$(other_parent my.app mid '<relativePath>../a/b/../c/pom.xml</relativePath>')<artifactId>app-api</artifactId>"
mkdir -p "$proj/a" "$proj/z/w"
ln -s ../z/w "$proj/a/b"
ln -s c "$proj/a/c"
pom_at z/c "$mid"
expect "a relativePath through a symlink loop fails, naming it, with no traceback, before the pom is read" 14 "a/c/pom.xml: "
project "$(parent)$own"
list_module loop
ln -s loop "$proj/loop"
expect "a module that is a symlink to itself fails where the file system cannot stat it, naming it" 14 "cannot read loop: "
project "$(parent)$own"
module "$(parent)$own"
expect "a module inheriting devkit's parent by the root's path fails" 14 \
  "app-api/pom.xml's <parent><relativePath> must be $mpath, not .devkit/java/parent/pom.xml"
project "$(parent)$own"
module "$(parent "$version" "")$own"
expect "a module inheriting devkit's parent with an empty relativePath fails" 14 \
  "app-api/pom.xml's <parent><relativePath> must be $mpath, not empty or absent"
project "$(parent)$own"
module "$(parent 0.0.0 "$mpath")$own"
expect "a module inheriting devkit's parent off the pin fails" 14 \
  "app-api/pom.xml inherits de.vptr.devkit:devkit-parent 0.0.0, but devkit.toml pins v$version"
project "$(parent)$own"
module "$(parent "$version" "$mpath")<artifactId>app-api</artifactId>"
expect "a module inheriting devkit's parent without its own groupId fails" 14 \
  "app-api/pom.xml has no <groupId> of its own"
project "$(parent)$own"
module "$(parent "$version" ../pom.xml "my.app:my-app")<artifactId>app-api</artifactId>"
expect "a module inheriting the project's root pom gets no devkit-parent rules" 0 "$passed"
project "$(parent)$own"
module "$(other_parent my.app intermediate '<relativePath>../intermediate/pom.xml</relativePath>')<artifactId>app-api</artifactId>"
pom_at intermediate "<groupId>my.app</groupId><artifactId>intermediate</artifactId>$hook"
expect "an unlisted pom a module reaches by an explicit relativePath is checked" 14 \
  "<devkit.pmd.ruleset> in intermediate/pom.xml $hooked"
project "$(parent)$own"
list_module group/app
pom_at group/app "$(other_parent my.app group)<artifactId>app</artifactId>"
pom_at group "<groupId>my.app</groupId><artifactId>group</artifactId>$hook"
expect "an unlisted pom a module reaches by the default ../pom.xml is checked" 14 \
  "<devkit.pmd.ruleset> in group/pom.xml $hooked"
pom_at group/app "$(other_parent my.app group '<relativePath/>')<artifactId>app</artifactId>"
expect "the same layout with an empty relativePath passes when nothing reaches the parent: an accepted limit" 0 "$passed"
pom_at group/app "$(other_parent my.app other '<relativePath>..</relativePath>')<artifactId>app</artifactId>"
expect "a relativePath to a pom with other coordinates passes" 0 "$passed"
pom_at group/app "$(other_parent my.app group '<relativePath>../../../outside/pom.xml</relativePath>')<artifactId>app</artifactId>"
mkdir -p "$work/outside"
printf '<project>%s</project>\n' "<groupId>my.app</groupId><artifactId>group</artifactId>$hook" >"$work/outside/pom.xml"
expect "a relativePath that leaves the project for a pom Maven reads as the parent passes, its hook not walked" 0 "$passed"
rm -rf "$work/outside"
pom_at group/app "$(other_parent my.app group '<relativePath/>')<artifactId>app</artifactId>"
pom_at group "<groupId>my.app</groupId><artifactId>group</artifactId>"
list_module group
expect "the same layout with the parent listed as a module fails, Maven looking it up in a repository" 14 \
  "group/app/pom.xml asks for the parent my.app:group:1, which group/pom.xml holds in the project, but Maven does not read it there (its <relativePath> is empty)"
pom_at group/app "$(other_parent my.app group '<relativePath>../../../outside/pom.xml</relativePath>')<artifactId>app</artifactId>"
mkdir -p "$work/outside"
printf '<project>%s</project>\n' "<groupId>my.app</groupId><artifactId>group</artifactId>" >"$work/outside/pom.xml"
expect "a relativePath that leaves the project for a pom Maven reads as the parent passes, though a project pom holds it" 0 "$passed"
printf '<project>%s</project>\n' "<groupId>my.app</groupId><artifactId>other</artifactId>" >"$work/outside/pom.xml"
expect "a relativePath that leaves the project for a pom with other coordinates fails, a project pom holding the parent" 14 \
  "but Maven does not read it there (it is my.app:other, not the asked my.app:group); its <relativePath> reaches $work/outside/pom.xml, outside the project"
printf '<project>%s</project>\n' "<groupId>my.app</groupId><artifactId>group</artifactId><version>2</version>" >"$work/outside/pom.xml"
expect "a relativePath that leaves the project for the parent's pom of another version fails" 14 \
  "(its version is 2, not the asked 1); its <relativePath> reaches $work/outside/pom.xml, outside the project"
rm -rf "$work/outside"
# An outside parent Maven reads is followed along its own outside <parent>s: one inheriting a devkit parent is refused,
# parent_check not knowing which devkit copy Maven reads from there.
via_outside='<relativePath>../../outside/pom.xml</relativePath>'
outside_pom() { # DIR BODY
  mkdir -p "$work/$1"
  printf '<project>%s</project>\n' "$2" >"$work/$1/pom.xml"
}
fixture_via_link='<relativePath>../.devkit/tests/fixtures/java-monolith/pom.xml</relativePath>'
project "$(parent)$own"
ln -s "$root" "$proj/.devkit"
# shellcheck disable=SC2016 # a literal Maven property
module "$(other_parent devkit.fixture java-monolith "$fixture_via_link" '${revision}')<artifactId>app-api</artifactId>"
expect "a parent that is devkit's own test fixture, reached through .devkit, fails on the groupId of its parent alone" 14 \
  "app-api/pom.xml's <relativePath> for its parent devkit.fixture:java-monolith:\${revision} reaches .devkit/tests/fixtures/java-monolith/pom.xml, outside the project, which inherits a devkit parent: "
project "$(parent)$own"
module "$(other_parent devkit.fixture p "$via_outside")<artifactId>app-api</artifactId>"
outside_pom outside "$(parent 1 .devkit/java/parent/pom.xml)<groupId>devkit.fixture</groupId><artifactId>p</artifactId>"
expect "an outside parent that inherits a devkit parent fails, naming the project pom and the outside pom once" 14 \
  "app-api/pom.xml's <relativePath> for its parent devkit.fixture:p:1 reaches $work/outside/pom.xml, outside the project, which inherits a devkit parent: parent_check reads no pom outside the project for the rules on a project pom's content and cannot tell which devkit copy Maven reads through one, so it refuses every such chain, one that comes back into the project included; inherit devkit's parent through the project's own .devkit/java/parent/pom.xml, with no pom outside the project in between."
outside_pom outside "$(other_parent devkit.fixture q '<relativePath>../outside2/pom.xml</relativePath>')<groupId>devkit.fixture</groupId><artifactId>p</artifactId>"
outside_pom outside2 "<groupId>devkit.fixture</groupId><artifactId>q</artifactId><version>1</version>"
expect "an outside parent whose own outside parent has no devkit parent passes" 0 "$passed"
outside_pom outside2 "$(parent 1 .devkit/java/parent/pom.xml)<groupId>devkit.fixture</groupId><artifactId>q</artifactId><version>1</version>"
expect "an outside parent whose own outside parent inherits a devkit parent fails, naming that pom" 14 \
  "reaches $work/outside/pom.xml, outside the project, and $work/outside2/pom.xml, which a <relativePath> on the chain reaches, inherits a devkit parent"
outside_pom outside2 "$(other_parent devkit.fixture p '<relativePath>../outside/pom.xml</relativePath>')<groupId>devkit.fixture</groupId><artifactId>q</artifactId><version>1</version>"
expect "outside parents that inherit one another in a cycle, with no devkit parent, pass" 0 "$passed"
printf '<!DOCTYPE project><project/>\n' >"$work/outside/pom.xml"
way_out="fix that pom, or point app-api/pom.xml's <relativePath> at a pom in the project."
expect "an outside parent with a DOCTYPE fails, naming the way out" 14 \
  "$work/outside/pom.xml declares a DOCTYPE, whose entities and attribute defaults Maven does not apply; $way_out"
printf '<project' >"$work/outside/pom.xml"
expect "an outside parent that is malformed XML fails, naming the project pom and the way out" 14 \
  "app-api/pom.xml's <relativePath> for its parent devkit.fixture:p:1 reaches $work/outside/pom.xml, outside the project: cannot read $work/outside/pom.xml: "
expect "an outside parent that is malformed XML fails, naming the way out" 14 "; $way_out"
printf '<project>&bogus;</project>\n' >"$work/outside/pom.xml"
expect "an outside parent with an undefined entity fails, naming the way out" 14 \
  "cannot read $work/outside/pom.xml: the entity &bogus; is undefined; $way_out"
rm -rf "$work/outside" "$work/outside2"
p_gav='<groupId>devkit.fixture</groupId><artifactId>p</artifactId><version>1</version>'
q_gav='<groupId>devkit.fixture</groupId><artifactId>q</artifactId><version>1</version>'
outside_rel() { printf '<relativePath>../%s/pom.xml</relativePath>' "$1"; }
# via_outside_p [VERSION]: a project whose module app-api asks devkit.fixture:p at VERSION (1) from the pom outside
via_outside_p() {
  project "$(parent)$own"
  module "$(other_parent devkit.fixture p "$via_outside" "${1-}")<artifactId>app-api</artifactId>"
}
no_tell="parent_check cannot tell whether Maven reads it there (it compares no range like [1,2),[3,4) with the version 1)"
via_outside_p '[1,2),[3,4)'
outside_pom outside "$(parent 1 .devkit/java/parent/pom.xml)$p_gav"
inherits_here="outside the project, which inherits a devkit parent: parent_check reads no pom"
expect "a range parent_check cannot compare, asked of an outside pom that inherits a devkit parent, fails on that parent" 14 "$inherits_here"
outside_pom outside "$p_gav"
expect "a range parent_check cannot compare, asked of an outside pom that inherits nothing, no project pom holding it, passes" 0 "$passed"
list_module p
pom_at p "$p_gav"
expect "the same outside pom, its coordinates held by a project pom, fails, naming the holder" 14 \
  "app-api/pom.xml asks for the parent devkit.fixture:p:[1,2),[3,4), which p/pom.xml holds in the project, but $no_tell; its <relativePath> reaches $work/outside/pom.xml, outside the project: if Maven skips it, a copy Maven looks up in a repository can look a devkit parent up remotely; point the <relativePath> at p/pom.xml and ask for the version it declares as a literal."
via_outside_p
outside_pom outside "$(other_parent devkit.fixture q "$(outside_rel outside2)" '[1,2),[3,4)')$p_gav"
outside_pom outside2 "$q_gav"
expect "a range parent_check cannot compare, asked by an outside pom of the next outside pom, no project pom holding it, passes" 0 "$passed"
outside_pom outside2 "$(parent 1 .devkit/java/parent/pom.xml)$q_gav"
expect "the same next outside pom, inheriting a devkit parent, fails on that parent, naming it" 14 \
  "and $work/outside2/pom.xml, which a <relativePath> on the chain reaches, inherits a devkit parent: "
# A chain hop whose range parent_check cannot compare is followed as if Maven reads it, and refused where a project pom
# holds its coordinates, since Maven may skip it and look a copy up in a repository.
unclear_q='[1,2),[3,4)'
lookup_tail="Maven looks up in a repository can look a devkit parent up remotely"
lookup="a copy $lookup_tail"
via_outside_p
outside_pom outside "$(other_parent devkit.fixture q "$(outside_rel outside2)" "$unclear_q")$p_gav"
outside_pom outside2 "$q_gav"
list_module q
pom_at q "$q_gav"
expect "a chain hop with a range parent_check cannot compare, its coordinates held by a project pom, fails, naming the pom it is reached from" 14 \
  "$work/outside/pom.xml (on the chain from app-api/pom.xml's <relativePath>) asks for the parent devkit.fixture:q:$unclear_q, which q/pom.xml holds in the project, but parent_check cannot tell"
expect "that chain hop is refused as a copy Maven may look up, with the project pom's way out too" 14 \
  "if Maven skips it, a copy $lookup_tail; point the <relativePath> at q/pom.xml and ask for the version it declares as a literal; or point app-api/pom.xml's <relativePath> at a pom in the project."
# The same hop back into the project, at an unlisted pom: the pom itself holds the coordinates, so the way out is its
# version.
via_outside_p
outside_pom outside "$(other_parent devkit.fixture q '<relativePath>../proj/q/pom.xml</relativePath>' "$unclear_q")$p_gav"
pom_at q "$q_gav"
expect "an unclear range asked of an unlisted pom in the project, from an outside pom, fails, naming the pom itself" 14 \
  "which q/pom.xml holds in the project, but parent_check cannot tell"
expect "that refusal asks for the version as a literal, and gives the project pom's way out too" 14 \
  "$lookup_tail; ask for the version it declares as a literal; or point app-api/pom.xml's <relativePath> at a pom in the project."
rm -rf "$work/outside" "$work/outside2"
# One unclear range asked at two files: Maven may read the first only and look the other up.
project "$(parent)$own"
list_module m1 m2
for n in 1 2; do
  pom_at "m$n" "$(other_parent devkit.fixture o "<relativePath>../../outside$n/pom.xml</relativePath>" "$unclear_q")<artifactId>m$n</artifactId>"
  outside_pom "outside$n" "<groupId>devkit.fixture</groupId><artifactId>o</artifactId><version>1</version>"
done
expect "an unclear range asked at two files fails, Maven reading the first only, if at all" 14 \
  "reaches the parent devkit.fixture:o:$unclear_q at"
expect "an unclear range asked at two files names the doubt" 14 \
  "by the first of these paths only, if at all, and looks it up"
rm -rf "$work/outside1" "$work/outside2"
# Only the first edge unclear: m1, walked first, asks at a file whose version the range cannot be compared with, m2 at
# one inside it.
project "$(parent)$own"
list_module m1 m2
for n in 1 2; do
  pom_at "m$n" "$(other_parent devkit.fixture o "<relativePath>../../outside$n/pom.xml</relativePath>" '[1,2)')<artifactId>m$n</artifactId>"
done
outside_pom outside1 "<groupId>devkit.fixture</groupId><artifactId>o</artifactId><version>1.0-SNAPSHOT</version>"
outside_pom outside2 "<groupId>devkit.fixture</groupId><artifactId>o</artifactId><version>1</version>"
expect "a range unclear at the first file only and clear at the second, asked at both, names the doubt" 14 \
  "by the first of these paths only, if at all, and looks it up"
rm -rf "$work/outside1" "$work/outside2"
# R2: a chain that comes back into the project is refused at the first pom of it inheriting a devkit parent, listed or not.
via_outside_p
pom_at q "$(parent "$version" "$mpath")$q_gav"
outside_pom outside "$(other_parent devkit.fixture q '<relativePath>../proj/q/pom.xml</relativePath>')$p_gav"
inherits_devkit="which a <relativePath> on the chain reaches, inherits a devkit parent: "
expect "an outside parent whose parent is an unlisted pom in the project inheriting devkit's parent, correctly, fails, naming it" 14 \
  "app-api/pom.xml's <relativePath> for its parent devkit.fixture:p:1 reaches $work/outside/pom.xml, outside the project, and q/pom.xml, $inherits_devkit"
outside_pom outside "$(other_parent my.app my-app '<relativePath>../proj/pom.xml</relativePath>' "$version")$p_gav"
expect "an outside parent whose parent is the root pom fails too, though the root reads devkit's parent from the project's own .devkit (an over-refusal)" 14 \
  "and pom.xml, $inherits_devkit"
outside_pom outside "$(other_parent devkit.fixture q '<relativePath>../proj/q/pom.xml</relativePath>')$p_gav"
pom_at q "$(other_parent devkit.fixture r '<relativePath>../../outside2/pom.xml</relativePath>')$q_gav"
outside_pom outside2 "$(parent 1 .devkit/java/parent/pom.xml)<groupId>devkit.fixture</groupId><artifactId>r</artifactId><version>1</version>"
expect "an outside parent, a pom in the project with no devkit parent and another outside pom that inherits one fail, naming the last" 14 \
  "outside the project, and $work/outside2/pom.xml, $inherits_devkit"
rm -rf "$work/outside" "$work/outside2"
# R3 and R4: the parents of the chain poms are read like those of the project's.
for order in "m1 m2" "m2 m1"; do
  project "$(parent)$own"
  # shellcheck disable=SC2086 # the order is two words
  list_module $order
  pom_at q "$(parent "$version" "$mpath")$q_gav"
  pom_at m1 "$(other_parent devkit.fixture q '<relativePath>../q/pom.xml</relativePath>')<artifactId>m1</artifactId>"
  pom_at m2 "$(other_parent devkit.fixture p '<relativePath>../../outside/pom.xml</relativePath>')<artifactId>m2</artifactId>"
  outside_pom outside "$(other_parent devkit.fixture q "$(outside_rel outside2)")$p_gav"
  outside_pom outside2 "$q_gav"
  expect "a parent asked at a project pom by one module and at an outside copy by the parent of another fails, modules '$order'" 14 \
    "reaches the parent devkit.fixture:q:1 at"
  rm -rf "$work/outside" "$work/outside2"
done
via_outside_root() { # RELATIVE-PATH-XML [VERSION]: the outside parent asks the root's coordinates (the root has version 1)
  project "$(parent)$own<version>1</version>"
  module "$(other_parent devkit.fixture p "$via_outside")<artifactId>app-api</artifactId>"
  outside_pom outside "$(other_parent my.app my-app "$1" "${2-}")$p_gav"
}
holds_root="$work/outside/pom.xml (on the chain from app-api/pom.xml's <relativePath>) asks for the parent my.app:my-app:"
via_outside_root '<relativePath/>'
expect "an outside parent asking for the root's coordinates with an empty relativePath fails, naming the root and the project pom" 14 \
  "${holds_root}1, which pom.xml holds in the project, but Maven does not read it there (its <relativePath> is empty): a copy Maven looks up in a repository can look a devkit parent up remotely; point the <relativePath> at pom.xml and ask for the version it declares as a literal; or point app-api/pom.xml's <relativePath> at a pom in the project."
via_outside_root "<relativePath>../proj/pom.xml</relativePath>" 2
expect "an outside parent asking for the root's coordinates at another version fails" 14 \
  "${holds_root}2, which pom.xml holds in the project, but Maven does not read it there (its version is 1, not the asked 2)"
via_outside_root "$(outside_rel nowhere)"
expect "an outside parent asking for the root's coordinates by a path that reaches nothing fails" 14 \
  "${holds_root}1, which pom.xml holds in the project, but Maven does not read it there (its <relativePath> '../nowhere/pom.xml' reaches no pom)"
# R35: a chain hop Maven does not read, whose parent no project pom holds, is a foreign parent.
via_outside_p
outside_pom outside "$(other_parent org.example foreign "$(outside_rel outside2)")$p_gav"
outside_pom outside2 "<groupId>org.example</groupId><artifactId>foreign</artifactId><version>2</version>"
expect "an outside parent whose own parent Maven skips for another version, held by no project pom, passes" 0 "$passed"
outside_pom outside "$(other_parent org.example foreign "$(outside_rel nowhere)")$p_gav"
expect "an outside parent whose own relativePath reaches nothing, the parent held by no project pom, passes" 0 "$passed"
# R6: a pom further up the chain that cannot be read names the project pom to change.
via_outside_p
outside_pom outside "$(other_parent devkit.fixture q "$(outside_rel outside2)")$p_gav"
mkdir -p "$work/outside2"
printf '<project' >"$work/outside2/pom.xml"
expect "an outside parent's outside parent that is malformed XML fails, naming the project pom, the chain and the way out" 14 \
  "app-api/pom.xml's <relativePath> for its parent devkit.fixture:p:1 reaches $work/outside/pom.xml, outside the project, and a <relativePath> on the chain reaches $work/outside2/pom.xml: cannot read $work/outside2/pom.xml: "
expect "an outside parent's outside parent that is malformed XML fails, naming the way out" 14 "; $way_out"
rm -rf "$work/outside" "$work/outside2"
# Two paths to one parent, one of them outside the project, are two files whichever way: Maven reads the parent locally
# by the first child's only.
two_paths() { # CHILD-PATH...: modules m1, m2... each asking devkit.fixture:p:1 by its path
  local n=0 path
  project "$(parent)$own"
  for path in "$@"; do
    n=$((n + 1))
    pom_at "m$n" "$(other_parent devkit.fixture p "<relativePath>$path</relativePath>")<artifactId>m$n</artifactId>"
  done
  list_module $(seq -f 'm%g' 1 $#)
}
pom_at_outside() { outside_pom "$1" "$p_gav"; }
pom_at_outside outside
pom_at_outside outside3
two_paths ../p/pom.xml ../../outside/pom.xml
pom_at p "$p_gav"
expect "a parent asked at a project pom by one child and at a copy outside the project by another fails" 14 \
  "reaches the parent devkit.fixture:p:1 at"
two_paths ../../outside/pom.xml ../p/pom.xml
pom_at p "$p_gav"
expect "the same two children in the other order fail too" 14 "reaches the parent devkit.fixture:p:1 at"
two_paths ../../outside/pom.xml ../../outside3/pom.xml
expect "a parent asked at two different files outside the project fails" 14 "reaches the parent devkit.fixture:p:1 at"
two_paths ../../outside/pom.xml ../../outside/pom.xml
expect "a parent asked twice at one file outside the project passes" 0 "$passed"
two_paths ../../outside/pom.xml
expect "a child asking a parent at a copy outside the project alone passes" 0 "$passed"
two_paths ../p/pom.xml
pom_at p "$p_gav"
expect "a child asking a parent at a project pom alone passes" 0 "$passed"
rm -rf "$work/outside" "$work/outside3"
# A groupId or artifactId written with ${ is compared by Maven as text, so Maven skips the pom: it holds the parent
# whenever the other coordinate matches.
p_by_path() { # P-BODY: a module asking devkit.fixture:p:1 at ../p/pom.xml, where p is BODY
  project "$(parent)$own"
  module "$(other_parent devkit.fixture p '<relativePath>../p/pom.xml</relativePath>')<artifactId>app-api</artifactId>"
  pom_at p "$1"
}
write_p="; write the groupId and artifactId of p/pom.xml literally."
p_skipped='which p/pom.xml holds in the project, but Maven does not read it there'
# shellcheck disable=SC2016 # literal Maven properties
{
  p_by_path '<groupId>${g}</groupId><artifactId>p</artifactId><version>1</version><properties><g>devkit.fixture</g></properties>'
  expect "a parent whose groupId is a property holds the asked parent and is skipped" 14 "$p_skipped (it is \${g}:p, not the asked devkit.fixture:p): $lookup$write_p"
  p_by_path "$(other_parent org.x y '<relativePath/>')"'<groupId>${project.parent.groupId}</groupId><artifactId>p</artifactId>'
  expect "a parent whose groupId is its parent's, written as a property, fails" 14 "$p_skipped (it is \${project.parent.groupId}:p, not the asked devkit.fixture:p): $lookup$write_p"
  p_by_path '<groupId>devkit.fixture</groupId><artifactId>${a}</artifactId><version>1</version><properties><a>p</a></properties>'
  expect "a parent whose artifactId is a property holds the asked parent and is skipped" 14 "$p_skipped (it is devkit.fixture:\${a}, not the asked devkit.fixture:p): $lookup$write_p"
  p_by_path '<groupId>other</groupId><artifactId>${a}</artifactId><version>1</version><properties><a>p</a></properties>'
  expect "a parent whose artifactId is a property but whose groupId differs holds nothing and passes" 0 "$passed"
}
# The way out follows the pom the path is pointed at: one Maven would skip too is asked to be written out.
project "$(parent)$own"
module "$(other_parent devkit.fixture p '<relativePath/>')<artifactId>app-api</artifactId>"
list_module p
# shellcheck disable=SC2016 # literal Maven properties
pom_at p '<groupId>${g}</groupId><artifactId>p</artifactId><version>1</version><properties><g>devkit.fixture</g></properties>'
expect "an empty relativePath, the holder a listed pom with a property groupId, is told to write its coordinates" 14 \
  "point the <relativePath> at p/pom.xml and write its groupId and artifactId literally."
pom_at p '<groupId>devkit.fixture</groupId><artifactId>p</artifactId><version/>'
expect "an empty relativePath, the holder a listed pom with an empty version, is told to give it a version" 14 \
  "point the <relativePath> at p/pom.xml, give it a version and ask for it as a literal."
project "$(parent)$own"
module "$(other_parent org.example foreign)$own"
expect "a module whose parent is a foreign pom passes" 0 "$passed"
project "$(parent)$own<profiles><profile><id>p</id><modules><module>app-api</module></modules></profile></profiles>"
pom_at app-api "$(parent "$version" "$mpath")$own$hook"
expect "a module listed in a profile is walked" 14 "in app-api/pom.xml $hooked"
project "$(parent)$own"
list_module app-api/pom.xml
pom_at app-api "$(parent "$version" "$mpath")$own"
expect "a module named by its pom file passes" 0 "$passed"
pom_at app-api "$(parent "$version" "$mpath")$own$hook"
expect "a module named by its pom file is walked" 14 "in app-api/pom.xml $hooked"
project "$(parent)$own"
module "$(parent "$version" "$mpath")$own<modules><module>..</module></modules>"
expect "a module cycle passes" 0 "$passed"
project "$(parent)$own"
list_module 'sub\\app-api'
pom_at sub/app-api "$(parent "$version" ../../.devkit/java/parent/pom.xml)$own$hook"
expect "a module path with a backslash is read as a separator and walked" 14 "in sub/app-api/pom.xml $hooked"
project "$(parent)$own<properties><m>app-api</m></properties>"
list_module "\${m}"
pom_at app-api "$(parent "$version" "$mpath")$own"
expect "a module holding a property, which Maven expands, is refused" 14 "lists the module \${m}, which Maven expands"
project "$(parent)$own"
list_module "\${m}\\&#10;x"
expect "a module text with a line break is reported on one ERROR line, the break escaped" 14 "lists the module \${m}\\nx,"
module_on_mid '<relativePath>..\mid\pom.xml</relativePath>'
pom_at mid "$mid$hook"
expect "a relativePath with backslashes is read as a separator and walked" 14 "in mid/pom.xml $hooked"
module_on_mid "<relativePath>$proj/mid/pom.xml</relativePath>"
pom_at mid "$mid$hook"
expect "an absolute relativePath is appended to the module's directory, so it reaches nothing, and the unlisted parent passes: an accepted limit" 0 "$passed"
module_on_mid '<relativePath>&#160;../mid/pom.xml</relativePath>'
pom_at mid "$mid$hook"
expect "an in-project relativePath with a leading no-break space reaches nothing, Maven keeping it, and the unlisted parent passes: an accepted limit" 0 "$passed"
module_on_mid '<relativePath>../mid/pom.xml</relativePath>'
pom_at mid "$mid<version>2</version>$hook"
expect "a parent whose literal version differs from the one asked for is not read by Maven, and fails" 14 \
  "app-api/pom.xml asks for the parent my.app:mid:1, which mid/pom.xml holds in the project, but Maven does not read it there (its version is 2, not the asked 1)"
pom_at mid "$(other_parent my.app my-app '' 2)$mid$hook"
expect "a candidate without a version takes its <parent>'s, and fails when that differs" 14 \
  "mid/pom.xml holds in the project, but Maven does not read it there (its version is 2, not the asked 1)"
module_on_mid '<relativePath>../mid/pom.xml</relativePath>' '[1,2)'
pom_at mid "$mid<version>1</version>$hook"
expect "a parent version range that includes the candidate's version is walked" 14 "in mid/pom.xml $hooked"
module_on_mid '<relativePath>../mid/pom.xml</relativePath>' 1
root_append '<version>1</version>'
pom_at mid "$(other_parent my.app my-app)$mid$hook"
expect "a candidate without a version takes its <parent>'s, and is walked when it matches" 14 "in mid/pom.xml $hooked"
module_on_mid '<relativePath>../mid</relativePath>' 1
pom_at mid "$mid$hook"
expect "a relativePath naming a directory reaches its pom.xml, which is walked" 14 "in mid/pom.xml $hooked"
module_on_mid '<relativePath>../mid/pom.xml</relativePath>' 1
root_append '<version>1</version>'
pom_at mid "$(other_parent my.app my-app '<relativePath>../pom.xml</relativePath>')<artifactId>mid</artifactId>$hook"
expect "a candidate without a groupId takes its <parent>'s, and is walked when it matches" 14 "in mid/pom.xml $hooked"
project "$(parent)$own"
module "<parent><artifactId>mid</artifactId><version>1</version><relativePath>../mid/pom.xml</relativePath></parent><artifactId>app-api</artifactId>"
pom_at mid "$mid$hook"
expect "a <parent> without a groupId is not walked" 0 "$passed"
pom_at mid "<artifactId>mid</artifactId>$hook"
expect "a <parent> without a groupId does not match a candidate without one either" 0 "$passed"
pom_at app-api "<parent><groupId>my.app</groupId><artifactId>mid</artifactId><relativePath>../mid/pom.xml</relativePath></parent><artifactId>app-api</artifactId>"
pom_at mid "$mid<version>2</version>$hook"
expect "a <parent> without a version is read as the pom it reaches, whatever that pom's version (Maven fails the build on it)" 14 \
  "in mid/pom.xml $hooked"
# A parent in the project that Maven does not read there is looked up in a repository (#319): the child is refused when
# a pom of the project holds the parent's groupId and artifactId.
skips='but Maven does not read it there'
mid_gav='app-api/pom.xml asks for the parent my.app:mid:1, which mid/pom.xml holds in the project, '
module_on_mid '<relativePath/>'
list_module mid
pom_at mid "$mid<version>1</version>"
expect "an empty relativePath asking for a parent the project holds fails" 14 \
  "$mid_gav$skips (its <relativePath> is empty)"
module_on_mid '<relativePath>../other/pom.xml</relativePath>'
list_module mid
pom_at mid "$mid<version>1</version>"
pom_at other "<groupId>my.app</groupId><artifactId>other</artifactId><version>1</version>"
expect "a relativePath to a pom with other coordinates, the parent held elsewhere in the project, fails" 14 \
  "$mid_gav$skips (its <relativePath> reaches other/pom.xml, with other coordinates)"
module_on_mid '<relativePath>../mid/pom.xml</relativePath>'
pom_at mid "$mid<version/>"
expect "a parent whose <version/> is empty, not listed as a module, fails" 14 "$mid_gav$skips (its version is empty, not the asked 1): $lookup; give mid/pom.xml a version and ask for it as a literal."
list_module mid
expect "a parent whose <version/> is empty, listed as a module, fails too, though Maven fails loudly" 14 \
  "$mid_gav$skips (its version is empty, not the asked 1)"
module_on_mid '<relativePath>../mid/pom.xml</relativePath>' "\${v}"
pom_at mid "$mid<version>1</version>"
expect "a parent asked as a property, of a literal version, fails, though Maven fails loudly" 14 \
  "$skips (its version is 1, not the asked \${v})"
for order in "m1 m2" "m2 m1"; do
  project "$(parent)$own"
  # shellcheck disable=SC2086 # the order is two words
  list_module $order
  pom_at m1 "$(other_parent my.app mid '<relativePath>../nowhere/pom.xml</relativePath>')<artifactId>m1</artifactId>"
  pom_at m2 "$(other_parent my.app mid '<relativePath>../mid/pom.xml</relativePath>')<artifactId>m2</artifactId>"
  pom_at mid "$mid<version>1</version>"
  expect "a module asking for a parent by a relativePath that reaches nothing fails, another reading it, modules '$order'" 14 \
    "m1/pom.xml asks for the parent my.app:mid:1, which mid/pom.xml holds in the project, $skips (its <relativePath> '../nowhere/pom.xml' reaches no pom)"
done
module_on_mid '<relativePath>../mid/pom.xml</relativePath>' '[2,3)'
pom_at mid "$mid<version>1</version>"
expect "a parent version range that excludes the candidate's version fails" 14 "$skips (its version 1 is outside [2,3))"
module_on_mid '<relativePath>../mid/pom.xml</relativePath>'
pom_at mid "$mid<version>\${v}</version>"
expect "a parent whose version is a property, asked as a literal, fails" 14 "$mid_gav$skips (its version is \${v}, not the asked 1)"
pom_at mid "<groupId/><artifactId>mid</artifactId><version>1</version>"
expect "a parent with an empty <groupId/> fails" 14 "$mid_gav$skips (it is empty:mid, not the asked my.app:mid): $lookup; write the groupId and artifactId of mid/pom.xml literally."
module_on_mid '<relativePath>../mid/pom.xml</relativePath>' "\${revision}"
pom_at mid "$mid<version>\${revision}</version>"
expect "\${revision} asked of a parent that holds \${revision} is read locally and passes" 0 "$passed"
pom_at mid "$mid<version>\${revision}</version>$hook"
expect "\${revision} asked of a parent that holds \${revision} is walked" 14 "in mid/pom.xml $hooked"
for range in '[1.0,2)' '(,1]' '[1,)' '[,]' '(,)' '[1.0.0]'; do
  module_on_mid '<relativePath>../mid/pom.xml</relativePath>' "$range"
  pom_at mid "$mid<version>1</version>$hook"
  expect "the version range $range contains a parent's version 1 and is walked" 14 "in mid/pom.xml $hooked"
done
for range in '(1,2)' '[1.0.1,2)' '(,1)' '[1.1]'; do
  module_on_mid '<relativePath>../mid/pom.xml</relativePath>' "$range"
  pom_at mid "$mid<version>1</version>"
  expect "the version range $range excludes a parent's version 1 and fails" 14 "$skips (its version 1 is outside $range)"
done
for pair in '[1,2),[3,4)|1' '[1,2)|1.0-SNAPSHOT' '[1,2)|1.x' '[a,2)|1' '(1)|1' '[1,2|1' '[]|1' '[1,b)|1'; do
  module_on_mid '<relativePath>../mid/pom.xml</relativePath>' "${pair%|*}"
  pom_at mid "$mid<version>${pair#*|}</version>"
  expect "the version range ${pair%|*} of a parent's version ${pair#*|}, which parent_check cannot compare, fails" 14 \
    "parent_check cannot tell whether Maven reads it there (it compares no range like ${pair%|*} with the version ${pair#*|}): if Maven skips it, $lookup; ask for the version it declares as a literal."
done
# A range with a space Java's trim keeps (U+00A0), which Maven reads as an interval that matches nothing, or a bound past
# Python's limit on an int's digits: refused, as parent_check cannot compare it.
nbsp='&#160;'
nines=$(printf '9%.0s' {1..5000})
for range in "[1${nbsp},2)" "[1&nbsp;,2)" "[${nbsp}1]" "[1,${nbsp}2)" "[1,${nines})"; do
  module_on_mid '<relativePath>../mid/pom.xml</relativePath>' "$range"
  pom_at mid "$mid<version>1</version>"
  expect "the version range ${range:0:12} holding a non-ASCII space or 5000 digits is one parent_check cannot compare, and fails" 14 \
    "parent_check cannot tell whether Maven reads it there"
done
# A path is tested as Java's file system does: a . after a file name reaches nothing, a trailing / is dropped.
module_on_mid '<relativePath>../mid/pom.xml/.</relativePath>'
list_module mid
pom_at mid "$mid<version>1</version>"
expect "a relativePath with a . after the pom's file name reaches nothing, the parent held in the project, and fails" 14 \
  "$mid_gav$skips (its <relativePath> '../mid/pom.xml/.' reaches no pom)"
for path in ../mid/pom.xml/ ../mid ../mid/. ../mid/../mid/pom.xml; do
  module_on_mid "<relativePath>$path</relativePath>"
  list_module mid
  pom_at mid "$mid<version>1</version>"
  expect "a relativePath $path reaches the parent's pom, which Maven reads, and passes" 0 "$passed"
done
project "$(parent)$own"
list_module a
pom_at a "$(other_parent my.app b '<relativePath>../b/pom.xml</relativePath>')<groupId>my.app</groupId><artifactId>a</artifactId>"
pom_at b "$(other_parent my.app a '<relativePath>../a/pom.xml</relativePath>')<groupId>my.app</groupId><artifactId>b</artifactId>"
expect "a cycle through <parent> terminates and passes" 0 "$passed"
project "$(parent)$own"
module '<properties><checkstyle.version>1.0</checkstyle.version></properties>'
expect "a module pom redefining a tool version fails" 14 \
  "partial migration: remove <checkstyle.version> from app-api/pom.xml"
project "$(parent)$own"
module "<profiles><profile><id>p</id>$(compiler_args '')</profile></profiles>"
expect "<compilerArgs> without append in a module's profile fails" 14 \
  'app-api/pom.xml sets maven-compiler-plugin <compilerArgs> without combine.children="append"'
project "$(parent)$own$(compiler_args ' combine.children="append"')"
expect "<compilerArgs> with append passes" 0 "$passed"
project "$(parent)$own$(spotbugs '<properties><checkstyle.version>1.0</checkstyle.version></properties>')"
expect "a plugin <configuration> holding <properties> with a property the parent owns is no property of the pom" 0 "$passed"
plugins='<plugin><groupId>x</groupId><artifactId>y</artifactId><version>1</version></plugin>'
project "$(parent)$own$(spotbugs "<plugins>$plugins</plugins>")"
expect "SpotBugs <plugins> without append fails" 14 \
  'pom.xml sets spotbugs-maven-plugin <plugins> without combine.children="append"; Maven merges it with the parent'"'"'s by position and its plugin replaces find-sec-bugs'
project "$(parent)$own$(spotbugs "<plugins combine.children=\"append\">$plugins</plugins>")"
expect "SpotBugs <plugins> with append passes" 0 "$passed"
key=findsecbugs.injection.customconfigfile.CrlfLogInjectionDetector
sinks=$(sed -n "s|^ *<$key>\\([^<]*\\)</$key>\$|\\1|p" "$root/java/parent/pom.xml")
# sysprops [ATTRIBUTES] ENTRIES: a SpotBugs <configuration> whose <systemPropertyVariables ATTRIBUTES> holds ENTRIES
sysprops() { spotbugs "<systemPropertyVariables$1>$2</systemPropertyVariables>"; }
in_module() { # BUILD: BUILD in a module's profile
  project "$(parent)$own"
  module "<profiles><profile><id>p</id>$1</profile></profiles>"
}
in_module "$(sysprops '' '<foo>bar</foo>')"
expect "SpotBugs <systemPropertyVariables> with another key passes" 0 "$passed"
in_module "$(sysprops '' "<$key>$sinks:own.txt|CRLF_INJECTION_LOGS</$key>")"
expect "SpotBugs <systemPropertyVariables> joining its own sinks file to the parent's passes" 0 "$passed"
in_module "$(sysprops ' combine.self="override"' "<$key>$sinks</$key>")"
expect "SpotBugs <systemPropertyVariables> override that keeps the parent's sinks passes" 0 "$passed"
in_module "$(sysprops '' "<$key>own.txt|CRLF_INJECTION_LOGS</$key>")"
expect "SpotBugs <systemPropertyVariables> sinks entry without the parent's value, in a module's profile, fails" 14 \
  "app-api/pom.xml sets spotbugs-maven-plugin <$key> without the parent's $sinks"
in_module "$(sysprops '' "<$key>&#160;$sinks</$key>")"
expect "SpotBugs <systemPropertyVariables> sinks entry with a no-break space before the parent's value fails, Maven keeping it" 14 \
  "without the parent's $sinks"
in_module "$(sysprops '' "<$key></$key>")"
expect "SpotBugs <systemPropertyVariables> with an empty sinks entry fails" 14 \
  "sets spotbugs-maven-plugin <$key> without the parent's $sinks; it replaces the parent's value and drops find-sec-bugs' \
JBoss Logging sinks, so keep that entry in the ':'-joined value."
in_module "$(sysprops ' combine.self="override"' '<foo>bar</foo>')"
expect "SpotBugs <systemPropertyVariables> override without a sinks entry fails" 14 \
  "app-api/pom.xml sets spotbugs-maven-plugin <systemPropertyVariables> with combine.self=\"override\" and without <$key>, \
which drops find-sec-bugs' JBoss Logging sinks; drop the override."
in_module "$(spotbugs '<jvmArgs>-Xss4m -Xmx1g</jvmArgs>')"
expect "SpotBugs <jvmArgs> with other flags passes" 0 "$passed"
in_module "$(spotbugs "<jvmArgs>-Xss4m -D$key=own.txt|CRLF_INJECTION_LOGS</jvmArgs>")"
expect "SpotBugs <jvmArgs> setting the sinks property fails" 14 \
  "app-api/pom.xml sets -D$key in spotbugs-maven-plugin <jvmArgs>, which the parent's <systemPropertyVariables> entry defeats; \
move a sink file into the value of <systemPropertyVariables><$key>, joined to the parent's with ':'."
# The other names the parent's <systemPropertyVariables> sets: find-sec-bugs' options that can hide a finding
for option in taint.customconfigfile jstlsafe.customregexfile taint.taintedmainargument taint.workaroundvisitinvokedynamic; do
  option=findsecbugs.$option
  in_module "$(spotbugs "<jvmArgs>-Xss4m -D$option=x</jvmArgs>")"
  expect "SpotBugs <jvmArgs> setting $option fails" 14 \
    "app-api/pom.xml sets -D$option in spotbugs-maven-plugin <jvmArgs>, which the parent's <systemPropertyVariables> entry \
defeats; set it in <systemPropertyVariables> instead."
done
in_module "$(sysprops '' '<findsecbugs.taint.customconfigfile>own.txt</findsecbugs.taint.customconfigfile>')"
expect "SpotBugs <systemPropertyVariables> setting a find-sec-bugs option the parent sets passes" 0 "$passed"
# Surefire's and failsafe's <excludedEnvironmentVariables>: the parent's has text, beside which Maven ignores elements
dropped_vars() { # PLUGIN ATTRIBUTES VALUE
  echo "<build><plugins><plugin><artifactId>maven-$1-plugin</artifactId><configuration><excludedEnvironmentVariables$2>$3</excludedEnvironmentVariables></configuration></plugin></plugins></build>"
}
for plugin in surefire failsafe; do
  in_module "$(dropped_vars "$plugin" '' '<v>FOO</v>')"
  expect "$plugin <excludedEnvironmentVariables> as nested elements, in a module's profile, fails" 14 \
    "app-api/pom.xml sets maven-$plugin-plugin <excludedEnvironmentVariables> as nested elements, which Maven ignores beside \
devkit's list; write it as one comma-separated string that also names the parent's variables."
done
in_module "$(dropped_vars surefire '' 'FOO,JAVA_TOOL_OPTIONS')"
expect "surefire <excludedEnvironmentVariables> as a string passes" 0 "$passed"
in_module "$(dropped_vars surefire ' combine.self="override"' '<v>FOO</v>')"
expect "surefire <excludedEnvironmentVariables> as nested elements that override the parent's list passes" 0 "$passed"
project "$(parent)$own$(spotbugs '<jvmArgs>-Xmx1g</jvmArgs>' | sed 's|<configuration>|<configuration combine.self="override">|')"
expect "SpotBugs <configuration> with combine.self=override fails" 14 \
  "pom.xml sets spotbugs-maven-plugin <configuration> with combine.self=\"override\"; it drops the parent's whole configuration \
(find-sec-bugs, its JBoss Logging sinks, the baseline), so drop the override."
project "$(parent)$own$(compiler_args ' combine.self="override" combine.children="append"')"
expect "<compilerArgs> with combine.self=override fails" 14 \
  "pom.xml sets maven-compiler-plugin <compilerArgs> with combine.self=\"override\"; it drops the parent's list whatever \
combine.children says; drop the override and use combine.children=\"append\"."
project "$(parent)$own$(spotbugs "<plugins combine.self=\"override\" combine.children=\"append\">$plugins</plugins>")"
expect "SpotBugs <plugins> with combine.self=override fails" 14 \
  'pom.xml sets spotbugs-maven-plugin <plugins> with combine.self="override"'
fake_release
q=de.vptr.devkit:devkit-quarkus-parent
v=de.vptr.devkit:devkit-vaadin-parent
qpath=.devkit/java/quarkus/pom.xml
vpath=.devkit/java/vaadin/pom.xml
unknown="which is none of devkit's parents; Maven would look it up remotely."
project "$(parent "$version" "$qpath" $q)$own"
expect "a root inheriting the Quarkus parent passes" 0 "$passed" "$dk"
project "$(parent "$version" "$vpath" $v)$own"
expect "a root inheriting the Vaadin parent passes" 0 "$passed" "$dk"
project "$(parent)$own"
module "$(parent "$version" "../$qpath" $q)$own"
expect "a module inheriting the Quarkus parent by its own path passes" 0 "$passed" "$dk"
project "$(parent "$version" "$qpath" $q)$own"
module "$(parent "$version" "../$vpath" $v)$own"
expect "a module inheriting the Vaadin parent under a Quarkus root passes" 0 "$passed" "$dk"
project "$(parent "$version" .devkit/java/parent/pom.xml $q)$own"
expect "a root inheriting the Quarkus parent by the base parent's path fails" 14 \
  "pom.xml's <parent><relativePath> must be $qpath, not .devkit/java/parent/pom.xml" "$dk"
project "$(parent)$own"
module "$(parent "$version" "$mpath" $q)$own"
expect "a module inheriting the Quarkus parent by the base parent's path fails" 14 \
  "app-api/pom.xml's <parent><relativePath> must be ../$qpath, not $mpath" "$dk"
project "$(parent "$version" "$qpath" $v)$own"
expect "a root inheriting the Vaadin parent by the Quarkus parent's path fails" 14 \
  "pom.xml's <parent><relativePath> must be $vpath, not $qpath" "$dk"
project "$(parent)$own"
module "$(parent "$version" "../$vpath" $q)$own"
expect "a module inheriting the Quarkus parent by the Vaadin parent's path fails" 14 \
  "app-api/pom.xml's <parent><relativePath> must be ../$qpath, not ../$vpath" "$dk"
project "$(parent 0.0.0 "$qpath" $q)$own"
expect "a root inheriting the Quarkus parent off the pin fails" 14 \
  "pom.xml inherits $q 0.0.0, but devkit.toml pins v$version" "$dk"
project "$(parent)$own"
module "$(parent 0.0.0 "../$qpath" $q)$own"
expect "a module inheriting the Quarkus parent off the pin fails" 14 \
  "app-api/pom.xml inherits $q 0.0.0, but devkit.toml pins v$version" "$dk"
project "$(parent)$own"
module "$(parent 0.0.0 "../$vpath" $v)$own"
expect "a module inheriting the Vaadin parent off the pin fails" 14 \
  "app-api/pom.xml inherits $v 0.0.0, but devkit.toml pins v$version" "$dk"
project "$(parent "$version" "$qpath" $q)<artifactId>my-app</artifactId>"
expect "a root inheriting the Quarkus parent without its own groupId fails" 14 "has no <groupId> of its own" "$dk"
project "$(parent "$version" "$qpath" de.vptr.devkit:devkit-nope)$own"
expect "a root inheriting an unknown de.vptr.devkit artifact fails" 14 \
  "pom.xml's <parent> names de.vptr.devkit:devkit-nope, $unknown" "$dk"
project "$(parent)$own"
module "$(parent "$version" "../$qpath" de.vptr.devkit:devkit-nope)$own"
expect "a module inheriting an unknown de.vptr.devkit artifact fails" 14 \
  "app-api/pom.xml's <parent> names de.vptr.devkit:devkit-nope, $unknown" "$dk"
project "$(parent)$own"
module "<parent><groupId>de.vptr.devkit</groupId><version>$version</version></parent>$own"
expect "a module whose de.vptr.devkit <parent> has no artifactId fails, showing it as ?" 14 \
  "app-api/pom.xml's <parent> names de.vptr.devkit:?, $unknown"
project "$own"
expect "a root without <parent> fails, naming the shipped parents" 14 \
  "does not inherit a devkit parent (de.vptr.devkit:devkit-parent, devkit-quarkus-parent or devkit-vaadin-parent)" "$dk"
rm "$dk/java/quarkus/pom.xml"
expect "a release without its Quarkus parent fails" 14 \
  "devkit's java/quarkus/pom.xml is missing: a defective devkit release; pin another one." "$dk"
rm "$dk/java/parent/pom.xml"
expect "a release without its base parent fails" 14 "devkit's java/parent/pom.xml is missing: a defective devkit release" "$dk"

defective() { # CASE-LABEL WANT-TEXT: the project inherits the base parent, checked against the tree fake_release left
  project "$(parent)$own"
  expect "$1" 14 "devkit v$version's $2: a defective devkit release; pin another one." "$dk"
}
fake_release
derived quarkus devkit-quarkus-parent de.vptr.devkit:devkit-parent 0.0.0 ../parent/pom.xml
defective "a Quarkus parent off the pin fails" \
  "java/quarkus/pom.xml does not inherit de.vptr.devkit:devkit-parent $version through ../parent/pom.xml"
fake_release
derived quarkus devkit-quarkus-parent de.vptr.devkit:devkit-parent "$version" ../../parent/pom.xml
defective "a Quarkus parent with another relativePath fails" \
  "java/quarkus/pom.xml does not inherit de.vptr.devkit:devkit-parent $version through ../parent/pom.xml"
fake_release
derived quarkus devkit-quarkus-parent org.example:other "$version" ../parent/pom.xml
defective "a Quarkus parent that inherits another parent fails" \
  "java/quarkus/pom.xml does not inherit de.vptr.devkit:devkit-parent $version through ../parent/pom.xml"
fake_release
derived vaadin devkit-vaadin-parent de.vptr.devkit:devkit-parent "$version" ../parent/pom.xml
defective "a Vaadin parent that skips the Quarkus parent fails" \
  "java/vaadin/pom.xml does not inherit $q $version through ../quarkus/pom.xml"
fake_release
derived vaadin devkit-vaadin-parent $q 0.0.0 ../quarkus/pom.xml
defective "a Vaadin parent off the pin fails" \
  "java/vaadin/pom.xml does not inherit $q $version through ../quarkus/pom.xml"
fake_release
sed 's|<parent>.*</parent>||' "$dk/java/vaadin/pom.xml" >"$dk/java/vaadin/pom.xml.new"
mv "$dk/java/vaadin/pom.xml.new" "$dk/java/vaadin/pom.xml"
defective "a Vaadin parent without a <parent> fails" \
  "java/vaadin/pom.xml does not inherit $q $version through ../quarkus/pom.xml"
fake_release
sed 's|</parent>|</parent><version>1</version>|' "$dk/java/quarkus/pom.xml" >"$dk/java/quarkus/pom.xml.new"
mv "$dk/java/quarkus/pom.xml.new" "$dk/java/quarkus/pom.xml"
defective "a Quarkus parent declaring its own <version> fails" "java/quarkus/pom.xml declares a <version> of its own"
fake_release
sed 's|</parent><groupId>de.vptr.devkit</groupId>|</parent>|' "$dk/java/quarkus/pom.xml" >"$dk/java/quarkus/pom.xml.new"
mv "$dk/java/quarkus/pom.xml.new" "$dk/java/quarkus/pom.xml"
defective "a Quarkus parent without its own <groupId> fails" "java/quarkus/pom.xml declares no <groupId> of its own"
fake_release
sed 's|<parent>.*</parent>||' "$dk/java/quarkus/pom.xml" >"$dk/java/quarkus/pom.xml.new"
mv "$dk/java/quarkus/pom.xml.new" "$dk/java/quarkus/pom.xml"
defective "a Quarkus parent without a <parent> fails" \
  "java/quarkus/pom.xml does not inherit de.vptr.devkit:devkit-parent $version through ../parent/pom.xml"
fake_release
sed "s|</project>|$(compiler_args '')</project>|" "$dk/java/quarkus/pom.xml" >"$dk/java/quarkus/pom.xml.new"
mv "$dk/java/quarkus/pom.xml.new" "$dk/java/quarkus/pom.xml"
project "$(parent)$own"
expect "a Quarkus parent setting <compilerArgs> without append fails" 14 \
  'java/quarkus/pom.xml sets maven-compiler-plugin <compilerArgs> without combine.children="append"; Maven merges it with the parent'"'"'s by position and drops the inherited -Werror, Error Prone or NullAway; devkit'"'"'s own java/quarkus/pom.xml: a defective devkit release; pin another one.' "$dk"
sed "s|<compilerArgs>|<compilerArgs combine.children=\"append\">|" "$dk/java/quarkus/pom.xml" >"$dk/java/quarkus/pom.xml.new"
mv "$dk/java/quarkus/pom.xml.new" "$dk/java/quarkus/pom.xml"
expect "a Quarkus parent setting <compilerArgs> with append passes" 0 "$passed" "$dk"
fake_release
sed "s|</project>|$(compiler_args '')</project>|" "$dk/java/vaadin/pom.xml" >"$dk/java/vaadin/pom.xml.new"
mv "$dk/java/vaadin/pom.xml.new" "$dk/java/vaadin/pom.xml"
project "$(parent)$own"
expect "a Vaadin parent setting <compilerArgs> without append fails" 14 \
  'java/vaadin/pom.xml sets maven-compiler-plugin <compilerArgs> without combine.children="append"' "$dk"
fake_release
sed "s|</project>|$(spotbugs '<jvmArgs>-Xss4m</jvmArgs>' | sed 's|<configuration>|<configuration combine.self="override">|')</project>|" \
  "$dk/java/quarkus/pom.xml" >"$dk/java/quarkus/pom.xml.new"
mv "$dk/java/quarkus/pom.xml.new" "$dk/java/quarkus/pom.xml"
expect "a Quarkus parent overriding SpotBugs' <configuration> fails" 14 \
  'java/quarkus/pom.xml sets spotbugs-maven-plugin <configuration> with combine.self="override"; it drops the parent'"'"'s whole configuration (find-sec-bugs, its JBoss Logging sinks, the baseline); devkit'"'"'s own java/quarkus/pom.xml: a defective devkit release; pin another one.' "$dk"

fake_release
owned_qv='<quarkus.platform.version>2</quarkus.platform.version>'
owned_vv='<vaadin.version>2</vaadin.version>'
project "$(parent)$own<properties>$owned_qv$owned_vv</properties>"
expect "a project on the base parent alone may define the derived parents' versions" 0 "$passed" "$dk"
project "$(parent "$version" "$qpath" $q)$own<properties>$owned_qv</properties>"
expect "a root inheriting the Quarkus parent defining quarkus.platform.version fails" 14 \
  "partial migration: remove <quarkus.platform.version> from pom.xml; the parent owns it" "$dk"
project "$(parent)$own<properties>$owned_qv</properties>"
module "$(parent "$version" "../$qpath" $q)$own"
expect "a base root defining quarkus.platform.version beside a Quarkus module fails" 14 \
  "partial migration: remove <quarkus.platform.version> from pom.xml" "$dk"
project "$(parent "$version" "$qpath" $q)$own<properties>$owned_vv</properties>"
expect "a root inheriting the Quarkus parent may define vaadin.version" 0 "$passed" "$dk"
project "$(parent "$version" "$vpath" $v)$own<properties>$owned_vv</properties>"
expect "a root inheriting the Vaadin parent defining vaadin.version fails" 14 \
  "partial migration: remove <vaadin.version> from pom.xml; the parent owns it" "$dk"
owned_nv='<vaadin.node.version>2</vaadin.node.version>'
project "$(parent "$version" "$vpath" $v)$own<properties>$owned_nv</properties>"
expect "a root inheriting the Vaadin parent defining vaadin.node.version fails" 14 \
  "partial migration: remove <vaadin.node.version> from pom.xml; the parent owns it" "$dk"
project "$(parent "$version" "$qpath" $q)$own<properties>$owned_vv</properties>"
module "$(parent "$version" "../$vpath" $v)$own"
expect "a root on the Quarkus parent defining vaadin.version beside a Vaadin module fails" 14 \
  "partial migration: remove <vaadin.version> from pom.xml" "$dk"
project "$(parent)$own<properties>$owned_vv</properties>"
module "$(parent "$version" "../$vpath" $v)$own"
expect "a base root defining vaadin.version beside a Vaadin module fails" 14 \
  "partial migration: remove <vaadin.version> from pom.xml" "$dk"
project "$(parent "$version" "$vpath" $v)$own<properties>$owned_qv</properties>"
expect "a root inheriting the Vaadin parent defining quarkus.platform.version fails" 14 \
  "partial migration: remove <quarkus.platform.version> from pom.xml; the parent owns it" "$dk"
project "$(parent)$own<properties>$owned_qv</properties>"
module "$(parent "$version" "../$vpath" $v)$own"
expect "a root defining quarkus.platform.version beside a Vaadin module fails" 14 \
  "partial migration: remove <quarkus.platform.version> from pom.xml" "$dk"
project "$(parent)$own"
module "$(parent "$version" "$mpath")$own<properties>$owned_vv</properties>"
expect "a module on the base parent alone may define vaadin.version" 0 "$passed" "$dk"
module_on_mid '<relativePath>../mid/pom.xml</relativePath>' "$version" "<properties>$owned_qv</properties>"
pom_at mid "$(parent "$version" "../$qpath" $q)$mid"
expect "a module on the Quarkus parent through an unlisted in-project parent defining quarkus.platform.version fails" 14 \
  "partial migration: remove <quarkus.platform.version> from app-api/pom.xml" "$dk"
project "$(parent)$own$hook"
expect "a root on the base parent setting devkit.pmd.ruleset fails" 14 \
  "<devkit.pmd.ruleset> in pom.xml is a hook of devkit's derived parents, not an override point; remove it." "$dk"
ssd='<build><scriptSourceDirectory>x</scriptSourceDirectory></build>'
project "$(parent)$own$ssd"
expect "a root setting build/scriptSourceDirectory passes: make audit takes a module's directory from its pom, never from this" 0 "$passed" "$dk"
# hp_plugin BODY [GROUPID [ARTIFACTID]]: a plugin element, the help plugin by default
hp_plugin() { printf '<plugin><groupId>%s</groupId><artifactId>%s</artifactId>%s</plugin>' "${2-org.apache.maven.plugins}" "${3-maven-help-plugin}" "$1"; }
# hp_in WHERE PLUGIN: PLUGIN in WHERE, one of build, pluginManagement or a profile's of either
hp_in() {
  case $1 in
    build) printf '<build><plugins>%s</plugins></build>' "$2" ;;
    managed) printf '<build><pluginManagement><plugins>%s</plugins></pluginManagement></build>' "$2" ;;
    profile) printf '<profiles><profile><id>p</id><build><plugins>%s</plugins></build></profile></profiles>' "$2" ;;
    profile_managed) printf '<profiles><profile><id>p</id><build><pluginManagement><plugins>%s</plugins></pluginManagement></build></profile></profiles>' "$2" ;;
  esac
}
hp="org.apache.maven.plugins:maven-help-plugin"
hp_tail="make audit reads the effective POM this plugin writes, and a project's"
project "$(parent)$own$(hp_in build "$(hp_plugin '')")"
expect "a bare declaration of the help plugin passes" 0 "$passed" "$dk"
project "$(parent)$own$(hp_in build "$(hp_plugin '<version>1</version><executions><execution><id>x</id><goals><goal>effective-pom</goal></goals></execution></executions>')")"
expect "a version and an execution of the help plugin without configuration pass" 0 "$passed" "$dk"
for where in build managed profile profile_managed; do
  project "$(parent)$own$(hp_in $where "$(hp_plugin '<configuration><projects>x</projects></configuration>')")"
  expect "a configuration of the help plugin ($where) fails" 14 "pom.xml sets the <configuration> of $hp: $hp_tail <configuration> for it would change what it writes; remove the <configuration>" "$dk"
  project "$(parent)$own$(hp_in $where "$(hp_plugin '<executions><execution><configuration><artifact>x</artifact></configuration></execution></executions>')")"
  expect "an execution's configuration of the help plugin ($where) fails" 14 "pom.xml sets the <configuration> of $hp" "$dk"
  project "$(parent)$own$(hp_in $where "$(hp_plugin '<dependencies><dependency><groupId>g</groupId><artifactId>a</artifactId><version>1</version></dependency></dependencies>')")"
  expect "dependencies of the help plugin ($where) fail" 14 "pom.xml sets the <dependencies> of $hp: $hp_tail <dependencies> for it would change what it writes; remove the <dependencies>" "$dk"
done
project "$(parent)$own$(hp_in build "$(hp_plugin '<configuration/>' ' org.apache.maven.plugins ' ' maven-help-plugin ')")"
expect "a help plugin with padded coordinates fails" 14 "pom.xml sets the <configuration> of $hp" "$dk"
project "$(parent)$own$(hp_in build '<plugin><artifactId>maven-help-plugin</artifactId><configuration/></plugin>')"
expect "a help plugin of the default group, written without it, fails" 14 "pom.xml sets the <configuration> of $hp" "$dk"
project "$(parent)$own$(hp_in build "$(hp_plugin '<configuration/>' org.other)")"
expect "another group's maven-help-plugin is another plugin" 0 "$passed" "$dk"
project "$(parent)$own$(hp_in build "$(hp_plugin '<configuration/>' "\${g}")")"
expect "a groupId written with a property may be the help plugin" 14 "pom.xml sets the <configuration> of $hp" "$dk"
project "$(parent)$own$(hp_in build "$(hp_plugin '<configuration/>' "\${g}" maven-compiler-plugin)")"
expect "a groupId written with a property does not make another artifact the help plugin" 0 "$passed" "$dk"
project "$(parent)$own$(hp_in build "$(hp_plugin '<configuration/>' org.apache.maven.plugins "\${a}")")"
expect "an artifactId written with a property may be the help plugin" 14 "pom.xml sets the <configuration> of $hp" "$dk"
project "$(parent)$own$(hp_in build "$(hp_plugin '<configuration/>' "\${g}" "\${a}")")"
expect "a plugin written with a property in both coordinates may be the help plugin" 14 "pom.xml sets the <configuration> of $hp" "$dk"
project "$(parent)$own$(hp_in build "$(hp_plugin '<configuration/>' '' maven-help-plugin)")"
expect "an empty groupId is no help plugin, as Maven reads it" 0 "$passed" "$dk"
cdx_plugin() { hp_plugin "$1" org.cyclonedx cyclonedx-maven-plugin; }
project "$(parent)$own$(hp_in build "$(cdx_plugin '<executions><execution><id>x</id><goals><goal>makeAggregateBom</goal></goals></execution></executions>')")"
expect "a CycloneDX plugin without a version or configuration passes" 0 "$passed" "$dk"
for kind in version configuration dependencies; do
  project "$(parent)$own$(hp_in profile_managed "$(cdx_plugin "<$kind/>")")"
  expect "a <$kind> of the CycloneDX plugin fails" 14 "pom.xml sets the <$kind> of org.cyclonedx:cyclonedx-maven-plugin: make audit reads the SBOM this plugin writes" "$dk"
done
project "$(parent)$own"
module "$(parent "$version" "../$vpath" $v)$own$(hp_in managed "$(hp_plugin '<configuration/>')")"
expect "a module configuring the help plugin fails" 14 "app-api/pom.xml sets the <configuration> of $hp" "$dk"
project "$(parent)$own"
module "$(parent "$version" "../$vpath" $v)$own<properties><devkit.spotbugs.filters>,x.xml</devkit.spotbugs.filters></properties>"
expect "a module on the Vaadin parent setting devkit.spotbugs.filters fails" 14 \
  "<devkit.spotbugs.filters> in app-api/pom.xml is a hook of devkit's derived parents, not an override point; remove it." "$dk"
# The platform and flatten: devkit's Quarkus and Vaadin parents own their versions, its parent flatten's settings.
quarkus_root() { project "$(parent "$version" "$qpath" $q)$own${1-}"; }
vaadin_root() { project "$(parent "$version" "$vpath" $v)$own${1-}"; }
qp="io.quarkus.platform:quarkus-maven-plugin"
vp="com.vaadin:vaadin-maven-plugin"
quarkus_plugin() { hp_plugin "$1" "${2-io.quarkus.platform}" quarkus-maven-plugin; }
vaadin_plugin() { hp_plugin "$1" com.vaadin vaadin-maven-plugin; }
# The refusals of a platform's plugin, PLATFORM being Quarkus or Vaadin: versioned_fail PATH PLATFORM COORDINATE, of a
# <version>; undeclared_fail PATH PLATFORM COORDINATE, of a declaration in a pom not inheriting PLATFORM's parent;
# alias_fail PATH [ARTIFACT [TAIL]], of io.quarkus's plugin. TAIL, also the first two's last argument, ends the message.
moves() {
  printf "devkit's %s parent sets %s-maven-plugin's version, which moves with a devkit release" \
    "$1" "$(tr '[:upper:]' '[:lower:]' <<<"$1")"
}
versioned_fail() {
  printf '%s sets the <version> of %s: %s; remove the <version> (a bare declaration stays allowed%s).' \
    "$1" "$3" "$(moves "$2")" "${4-}"
}
undeclared_fail() {
  printf '%s declares %s: %s, and this pom does not inherit that parent; remove the declaration (a module that needs the plugin inherits the %s parent%s).' \
    "$1" "$3" "$(moves "$2")" "$2" "${4-}"
}
alias_fail() {
  printf '%s declares io.quarkus:%s, whose version devkit'"'"'s Quarkus parent does not set: it sets that of %s, which moves with a devkit release; write io.quarkus.platform as the <groupId>, without a <version>%s.' \
    "$1" "${2-quarkus-maven-plugin}" "$qp" "${3-}"
}
for where in build managed profile profile_managed; do
  quarkus_root "$(hp_in $where "$(quarkus_plugin '<version>1</version>')")"
  expect "a version of the Quarkus plugin ($where) fails" 14 "$(versioned_fail pom.xml Quarkus $qp)" "$dk"
done
quarkus_root "$(hp_in build "$(quarkus_plugin '<configuration/><executions/>')")"
expect "a Quarkus plugin without a version passes" 0 "$passed" "$dk"
vaadin_root "$(hp_in build "$(quarkus_plugin '<version>1</version>')")"
expect "a version of the Quarkus plugin under the Vaadin parent fails" 14 "$(versioned_fail pom.xml Quarkus $qp)" "$dk"
for version_xml in '' '<version>1</version>'; do
  quarkus_root "$(hp_in build "$(quarkus_plugin "$version_xml" io.quarkus)")"
  expect "io.quarkus's Quarkus plugin fails on the Quarkus parent, ${version_xml:-without a version}" 14 "$(alias_fail pom.xml)" "$dk"
  project "$(parent)$own$(hp_in build "$(quarkus_plugin "$version_xml")")"
  module "$(parent "$version" "../$qpath" $q)$own"
  expect "the Quarkus plugin in a base root beside a Quarkus module fails, ${version_xml:-without a version}" 14 \
    "$(undeclared_fail pom.xml Quarkus $qp)" "$dk"
  quarkus_root "$(hp_in build "$(vaadin_plugin "$version_xml")")"
  module "$(parent "$version" "../$vpath" $v)$own"
  expect "the Vaadin plugin in a Quarkus root beside a Vaadin module fails, ${version_xml:-without a version}" 14 \
    "$(undeclared_fail pom.xml Vaadin $vp)" "$dk"
done
project "$(parent)$own$(hp_in build "$(quarkus_plugin '<version>1</version>' io.quarkus)")"
module "$(parent "$version" "../$qpath" $q)$own"
expect "io.quarkus's Quarkus plugin in a base root beside a Quarkus module fails as undeclarable there" 14 \
  "$(undeclared_fail pom.xml Quarkus io.quarkus:quarkus-maven-plugin)" "$dk"
# A coordinate written with ${ counts as the plugin, and the message names the way out for another one.
another="; if it is another plugin, write its coordinates literally"
# shellcheck disable=SC2016 # literal Maven properties
own_plugin='${project.groupId}:${project.artifactId}-plugin'
project "$(parent)$own$(hp_in build "$(hp_plugin '' "${own_plugin%:*}" "${own_plugin#*:}")")"
module "$(parent "$version" "../$qpath" $q)$own"
expect "a plugin written with properties in a base root beside a Quarkus module fails, naming the way out" 14 \
  "$(undeclared_fail pom.xml Quarkus "$own_plugin" "$another")" "$dk"
quarkus_root "$(hp_in build "$(hp_plugin '' "${own_plugin%:*}" "${own_plugin#*:}")")"
expect "a plugin written with properties and no version passes on the Quarkus parent" 0 "$passed" "$dk"
quarkus_root "$(hp_in build "$(hp_plugin '<version>1</version>' io.quarkus.platform "${own_plugin#*:}")")"
expect "a version of a plugin written with a property fails on the Quarkus parent, naming the way out" 14 \
  "$(versioned_fail pom.xml Quarkus "io.quarkus.platform:${own_plugin#*:}" "$another")" "$dk"
quarkus_root "$(hp_in build "$(hp_plugin '' io.quarkus "${own_plugin#*:}")")"
expect "a plugin of io.quarkus written with a property fails, naming it as written and the way out" 14 \
  "$(alias_fail pom.xml "${own_plugin#*:}" "$another")" "$dk"
project "$(parent)$own$(hp_in build "$(quarkus_plugin '<version>1</version>')")"
expect "a project with no Quarkus parent may set the Quarkus plugin's version" 0 "$passed" "$dk"
# foreign_beside PARENT-PATH COORDINATE BODY: a base root whose module app-api, on a foreign parent, holds BODY, beside
# app-ui on the devkit parent COORDINATE
foreign_beside() {
  project "$(parent)$own"
  list_module app-api app-ui
  pom_at app-api "$(other_parent org.example foreign)$own$3"
  pom_at app-ui "$(parent "$version" "../$1" "$2")$own"
}
foreign_beside $qpath $q "$(hp_in build "$(quarkus_plugin '<version>1</version>')")"
expect "a version of the Quarkus plugin in a module on a foreign parent fails" 14 \
  "$(undeclared_fail app-api/pom.xml Quarkus $qp)" "$dk"
foreign_beside $qpath $q "$(hp_in build "$(quarkus_plugin '')")"
expect "a bare Quarkus plugin in a module on a foreign parent passes" 0 "$passed" "$dk"
foreign_beside $vpath $v "$(hp_in build "$(vaadin_plugin '<version>1</version>')")"
expect "a version of the Vaadin plugin in a module on a foreign parent fails" 14 \
  "$(undeclared_fail app-api/pom.xml Vaadin $vp)" "$dk"
foreign_beside $vpath $v "$(hp_in build "$(vaadin_plugin '')")"
expect "a bare Vaadin plugin in a module on a foreign parent passes" 0 "$passed" "$dk"
vaadin_root "$(hp_in profile "$(vaadin_plugin '<version>1</version>')")"
expect "a version of the Vaadin plugin fails" 14 "$(versioned_fail pom.xml Vaadin $vp)" "$dk"
vaadin_root "$(hp_in build "$(vaadin_plugin '<configuration/>')")"
expect "a Vaadin plugin without a version passes" 0 "$passed" "$dk"
quarkus_root "$(hp_in build "$(vaadin_plugin '<version>1</version>')")"
expect "a project with no Vaadin parent may set the Vaadin plugin's version" 0 "$passed" "$dk"
fp="org.codehaus.mojo:flatten-maven-plugin"
flatten_plugin() { hp_plugin "$1" org.codehaus.mojo flatten-maven-plugin; }
# flatten_fail PATH KIND [TAIL]: the refusal of PATH's flatten <KIND>
flatten_fail() {
  printf '%s sets the <%s> of %s: devkit'"'"'s parent configures the pom this plugin publishes, and a project'"'"'s <%s> would change that; remove the <%s> (a bare declaration stays allowed%s).' \
    "$1" "$2" "$fp" "$2" "$2" "${3-}"
}
project "$(parent)$own$(hp_in build "$(hp_plugin '<executions/>' "${own_plugin%:*}" "${own_plugin#*:}")")"
expect "<executions> of a plugin written with properties fail as flatten's, naming the way out" 14 \
  "$(flatten_fail pom.xml executions "$another")" "$dk"
project "$(parent)$own$(hp_in build "$(flatten_plugin '')")"
expect "a bare declaration of the flatten plugin passes" 0 "$passed" "$dk"
for where in build managed profile profile_managed; do
  project "$(parent)$own$(hp_in $where "$(flatten_plugin '<version>1</version>')")"
  expect "a version of the flatten plugin ($where) fails" 14 "$(flatten_fail pom.xml version)" "$dk"
done
project "$(parent)$own$(hp_in build "$(flatten_plugin '<configuration><flattenMode>bom</flattenMode></configuration>')")"
expect "a configuration of the flatten plugin fails" 14 "$(flatten_fail pom.xml configuration)" "$dk"
project "$(parent)$own$(hp_in build "$(flatten_plugin '<executions><execution><configuration/></execution></executions>')")"
expect "an execution's configuration of the flatten plugin fails" 14 "$(flatten_fail pom.xml configuration)" "$dk"
project "$(parent)$own$(hp_in build "$(flatten_plugin '<executions><execution><id>flatten</id><phase>none</phase></execution></executions>')")"
expect "an execution of the flatten plugin fails" 14 "$(flatten_fail pom.xml executions)" "$dk"
configured_flatten=$(hp_in build "$(flatten_plugin '<configuration/>')")
project "$(parent)$own"
module "$(other_parent org.example foreign)$own$configured_flatten"
expect "a module on a foreign parent may configure flatten" 0 "$passed" "$dk"
module_on_mid '<relativePath>../mid/pom.xml</relativePath>' "$version" "$configured_flatten"
pom_at mid "$(parent "$version" "$mpath")$mid"
expect "a module configuring flatten below an in-project parent that inherits devkit's fails" 14 \
  "$(flatten_fail app-api/pom.xml configuration)" "$dk"
# bom GROUP ARTIFACT [VERSION [SCOPE]]: a managed dependency, a BOM import by default, without a <version> at ''
bom() {
  printf '<dependency><groupId>%s</groupId><artifactId>%s</artifactId>%s<type>pom</type><scope>%s</scope></dependency>' \
    "$1" "$2" "${3:+<version>$3</version>}" "${4-import}"
}
managed() { printf '<dependencyManagement><dependencies>%s</dependencies></dependencyManagement>' "$1"; }
profile_managed_bom() { printf '<profiles><profile><id>p</id>%s</profile></profiles>' "$(managed "$1")"; }
# quarkus_bom_fail PATH GROUP [ARTIFACT [TAIL]]: the refusal of PATH's import of GROUP:ARTIFACT, TAIL inside the closing
# parenthesis
quarkus_bom_fail() {
  printf '%s imports %s:%s: devkit'"'"'s Quarkus parent imports quarkus-bom at quarkus.platform.version, which moves with a devkit release; remove the import (a module that needs the BOM inherits the Quarkus parent%s).' \
    "$1" "$2" "${3-quarkus-bom}" "${4-}"
}
literally="; if it is another BOM, write its coordinates literally"
# shellcheck disable=SC2016 # a literal Maven property
platform='${quarkus.platform.version}'
for group in io.quarkus.platform io.quarkus; do
  quarkus_root "$(managed "$(bom $group quarkus-bom "$platform")")"
  expect "an import of $group:quarkus-bom fails, even at the platform property" 14 "$(quarkus_bom_fail pom.xml $group)" "$dk"
done
quarkus_root "$(profile_managed_bom "$(bom io.quarkus.platform quarkus-bom 1)")"
expect "a profile's import of quarkus-bom fails" 14 "$(quarkus_bom_fail pom.xml io.quarkus.platform)" "$dk"
# shellcheck disable=SC2016 # literal Maven properties
quarkus_root "$(managed "$(bom '${quarkus.platform.group-id}' '${quarkus.platform.artifact-id}' 1)")"
# shellcheck disable=SC2016 # a literal Maven property
expect "a BOM import written with properties in both coordinates may be quarkus-bom" 14 \
  "$(quarkus_bom_fail pom.xml '${quarkus.platform.group-id}' '${quarkus.platform.artifact-id}' "$literally")" "$dk"
# shellcheck disable=SC2016 # literal Maven properties
quarkus_root "$(managed "$(bom '${project.groupId}' '${project.artifactId}-bom' 1)")"
# shellcheck disable=SC2016 # literal Maven properties
expect "a project's BOM written with properties in both coordinates fails, naming it as written and the way out" 14 \
  "$(quarkus_bom_fail pom.xml '${project.groupId}' '${project.artifactId}-bom' "$literally")" "$dk"
vaadin_root "$(managed "$(bom io.quarkus.platform quarkus-bom 1)")"
expect "an import of quarkus-bom under the Vaadin parent fails" 14 "$(quarkus_bom_fail pom.xml io.quarkus.platform)" "$dk"
quarkus_root "$(managed "$(bom io.quarkus.platform quarkus-bom 1 compile)")"
expect "a managed quarkus-bom that is no import passes" 0 "$passed" "$dk"
project "$(parent)$own$(managed "$(bom io.quarkus.platform quarkus-bom 1)$(bom io.quarkus.platform quarkus-camel-bom 1)")"
expect "a project with no Quarkus parent may import the Quarkus platform's BOMs" 0 "$passed" "$dk"
project "$(parent)$own$(managed "$(bom io.quarkus.platform quarkus-bom 1)")"
module "$(parent "$version" "../$qpath" $q)$own"
expect "a base root importing quarkus-bom beside a Quarkus module fails" 14 "$(quarkus_bom_fail pom.xml io.quarkus.platform)" "$dk"
project "$(parent)$own"
list_module app-api app-ui
pom_at app-api "$(parent "$version" "$mpath")$own$(managed "$(bom io.quarkus.platform quarkus-bom 1)")"
pom_at app-ui "$(parent "$version" "../$qpath" $q)$own"
expect "a base module importing quarkus-bom beside a Quarkus module fails" 14 \
  "$(quarkus_bom_fail app-api/pom.xml io.quarkus.platform)" "$dk"
member="pom.xml imports io.quarkus.platform:quarkus-camel-bom at"
member_tail="a Quarkus platform BOM must move with devkit's Quarkus parent; set its <version> to $platform (a module that needs the BOM inherits the Quarkus parent)."
quarkus_root "$(managed "$(bom io.quarkus.platform quarkus-camel-bom 1)")"
expect "a platform member BOM at a literal version fails" 14 "$member 1: $member_tail" "$dk"
vaadin_root "$(managed "$(bom io.quarkus.platform quarkus-camel-bom 1)")"
expect "a platform member BOM at a literal version fails under the Vaadin parent" 14 "$member 1: $member_tail" "$dk"
quarkus_root "$(managed "$(bom io.quarkus.platform quarkus-camel-bom '')")"
expect "a platform member BOM without a version fails" 14 "$member no version: $member_tail" "$dk"
quarkus_root "$(managed "$(bom io.quarkus.platform quarkus-camel-bom "$platform")")"
expect "a platform member BOM at the platform property passes" 0 "$passed" "$dk"
# shellcheck disable=SC2016 # literal Maven properties
quarkus_root "$(managed "$(bom '${project.groupId}' my-bom 1)")"
expect "a project's own \${project.groupId} BOM passes" 0 "$passed" "$dk"
# shellcheck disable=SC2016 # a literal Maven property
vaadin_root "$(managed "$(bom '${project.groupId}' my-bom 1)")"
expect "a project's own \${project.groupId} BOM passes under the Vaadin parent" 0 "$passed" "$dk"
vaadin_tail="devkit's Vaadin parent imports Vaadin's BOMs at vaadin.version, which moves with a devkit release; remove the import (a module that needs the BOM inherits the Vaadin parent)."
# shellcheck disable=SC2016 # a literal Maven property
vaadin_root "$(managed "$(bom com.vaadin vaadin-bom '${vaadin.version}')")"
expect "an import of vaadin-bom fails, even at the Vaadin property" 14 "pom.xml imports com.vaadin:vaadin-bom: $vaadin_tail" "$dk"
vaadin_root "$(profile_managed_bom "$(bom com.vaadin vaadin-spring-bom 1)")"
expect "a profile's import of another com.vaadin BOM fails" 14 "pom.xml imports com.vaadin:vaadin-spring-bom: $vaadin_tail" "$dk"
quarkus_root "$(managed "$(bom com.vaadin vaadin-bom 1)")"
expect "a project with no Vaadin parent may import vaadin-bom" 0 "$passed" "$dk"
project "$(parent)$own$(managed "$(bom com.vaadin vaadin-bom 1)")"
module "$(parent "$version" "../$vpath" $v)$own"
expect "a base root importing vaadin-bom beside a Vaadin module fails" 14 "pom.xml imports com.vaadin:vaadin-bom: $vaadin_tail" "$dk"
for pair in quarkus.platform.group-id=io.quarkus.platform quarkus.platform.artifact-id=quarkus-bom; do
  property=${pair%=*}
  quarkus_root "<properties><$property>x</$property></properties>"
  expect "a root inheriting the Quarkus parent defining $property fails" 14 \
    "pom.xml defines <$property>: devkit's Quarkus parent names the platform literally; write ${pair#*=} where a pom refers to it, then remove the property." "$dk"
  quarkus_root "<profiles><profile><id>p</id><properties><$property>x</$property></properties></profile></profiles>"
  expect "a profile of a Quarkus root defining $property fails" 14 "pom.xml defines <$property>: " "$dk"
  project "$(parent)$own<properties><$property>x</$property></properties>"
  expect "a project on the base parent alone may define $property" 0 "$passed" "$dk"
done
packages org.other,net.other
mkdir -p "$proj/src/main/java/com/example"
echo 'package com.example;' >"$proj/src/main/java/com/example/X.java"
expect "sources outside the annotated packages pass parent_check (make lint judges them)" 0 "$passed"
whitespace="which holds whitespace"
project "$(parent)$own"
module "$(other_parent org.example foreign)$own<properties><nullaway.annotated.packages>a b</nullaway.annotated.packages></properties>"
expect "a module with a foreign parent is not checked for whitespace" 0 "$passed"
packages 'com.example, other'
expect "a space before a later entry fails, as Error Prone splits its argument on it" 14 "$whitespace"
packages 'com.example,x -Xep:NullAway:OFF'
expect "annotated packages carrying an Error Prone flag fail" 14 "$whitespace"
packages "\${a},x -Xep:NullAway:OFF"
expect "a property in the packages does not hide whitespace after it" 14 "$whitespace"
packages '&#160;com.example'
expect "a no-break space in the packages is whitespace, Maven keeping it" 14 "$whitespace"
project "$(parent)$own<properties><nullaway.excluded.field.annotations>a.B c.D</nullaway.excluded.field.annotations></properties>"
expect "whitespace in the excluded field annotations fails" 14 "<nullaway.excluded.field.annotations> is 'a.B c.D', $whitespace"
# twice_packages FIRST LAST: a root whose <properties> hold two nullaway.annotated.packages entries
twice_packages() {
  packages "$1</nullaway.annotated.packages><nullaway.annotated.packages>$2"
}
twice_packages com.example 'a b'
expect "two annotated packages entries, the last holding whitespace, fail as Maven takes the last" 14 \
  "<nullaway.annotated.packages> is 'a b', $whitespace"
twice_packages 'a b' com.example
expect "two annotated packages entries, only the first holding whitespace, pass" 0 "$passed"
fake_release
sed '/<nullaway.annotated.packages>/d' "$root/java/parent/pom.xml" >"$dk/java/parent/pom.xml"
project "$(parent)$own"
expect "a release whose parents define no annotated packages is defective" 14 \
  "devkit v$version's parents define no <nullaway.annotated.packages>: a defective devkit release; pin another one." "$dk"
fake_release
proj=$work/co:lon project "$(parent)$own"
proj=$work/co:lon expect "a project path with ':' fails, as find-sec-bugs would silently not load" 14 \
  "the project path $work/co:lon contains ':'"
proj="$work/am&p" project "$(parent)$own"
proj="$work/am&p" expect "a project path with '&' fails, as the Vaadin parent's filtered PMD ruleset would be malformed XML" 14 \
  "the project path $work/am&p contains '&'"
proj="$work/lt<x" project "$(parent)$own"
proj="$work/lt<x" expect "a project path with '<' fails" 14 "the project path $work/lt<x contains '<'"
proj="$work/q\"x" project "$(parent)$own"
proj="$work/q\"x" expect "a project path with '\"' fails" 14 "the project path $work/q\"x contains '\"'"
proj="$work/bs\\x" project "$(parent)$own"
proj="$work/bs\\x" expect "a project path with '\\' fails, as the Java build would read it as a path separator" 14 \
  "the project path $work/bs\\x contains '\\'"
proj="$work/hash#x" project "$(parent)$own"
proj="$work/hash#x" expect "a project path with '#' fails, as license's file:// URI would truncate it" 14 \
  "the project path $work/hash#x contains '#'"
proj="$work/q?x" project "$(parent)$own"
proj="$work/q?x" expect "a project path with '?' fails" 14 "the project path $work/q?x contains '?'"
proj="$work/pct%x" project "$(parent)$own"
proj="$work/pct%x" expect "a project path with '%' fails" 14 "the project path $work/pct%x contains '%'"
project "$(parent)$own<profiles><profile><id>p</id>$hook</profile></profiles>"
expect "a root profile setting devkit.pmd.ruleset fails" 14 \
  "<devkit.pmd.ruleset> in pom.xml is a hook of devkit's derived parents, not an override point; remove it." "$dk"
# raw_pom PRELUDE BODY: the project's root pom with PRELUDE (an XML declaration or DOCTYPE) before <project>
raw_pom() {
  project "$2"
  printf '%s<project xmlns="http://maven.apache.org/POM/4.0.0">%s</project>\n' "$1" "$2" >"$proj/pom.xml"
}
doctype="declares a DOCTYPE, whose entities and attribute defaults Maven does not apply; remove it."
raw_pom '<!DOCTYPE project [<!ENTITY e "x">]>' "$(parent)$own"
expect "a DOCTYPE with an entity fails" 14 "pom.xml $doctype"
raw_pom '<!DOCTYPE project [<!ATTLIST compilerArgs combine.children CDATA "append">]>' "$(parent)$own$(compiler_args '')"
expect "a DOCTYPE defaulting combine.children, which Maven does not apply, fails" 14 "pom.xml $doctype"
raw_pom '<!DOCTYPE project>' "$(parent)$own"
expect "a bare DOCTYPE fails" 14 "pom.xml $doctype"
project "$(parent)$own"
list_module app-api
mkdir -p "$proj/app-api"
printf '<!DOCTYPE project>\n<project>%s%s</project>\n' "$(parent "$version" "$mpath")" "$own" >"$proj/app-api/pom.xml"
expect "a DOCTYPE in a module's pom fails" 14 "app-api/pom.xml $doctype"
# The HTML entities Maven's reader resolves are resolved, an undefined one is refused.
project "$(parent)$own<name>a&nbsp;b &eacute; &apos;</name>"
expect "an HTML entity in a project pom's text passes" 0 "$passed"
project "$(parent)$own"
printf '<?xml version="1.0" encoding="ISO-8859-1"?><project>%s%s<name>&eacute;\xe9</name></project>\n' "$(parent)" "$own" >"$proj/pom.xml"
expect "an HTML entity in an ISO-8859-1 pom passes" 0 "$passed"
project "$(parent)$own<name>&bogus;</name>"
expect "an undefined entity in a project pom's text fails, naming it" 14 "cannot read pom.xml: the entity &bogus; is undefined"
raw_pom '<?xml version="1.0" standalone="yes"?>' "$(parent)$own<name>&nbsp;</name>"
expect "an HTML entity in a standalone=\"yes\" pom fails (an over-refusal), saying so" 14 \
  'cannot read pom.xml: it declares standalone="yes" and uses an entity, which parent_check cannot resolve there (Maven does); drop standalone="yes" or write the character itself.'
raw_pom '<?xml version="1.0" standalone="yes"?>' "$(parent)$own"
expect "a standalone=\"yes\" pom without an entity passes" 0 "$passed"
# prefixed ELEMENT [NAMESPACE]: stdin with <ELEMENT> and </ELEMENT> prefixed x: (declaring NAMESPACE on the opening tag)
prefixed() { sed "s|<$1\\([ >]\\)|<x:$1 xmlns:x=\"${2-urn:x}\"\\1|; s|</$1>|</x:$1>|"; }
for uri in urn:x http://maven.apache.org/POM/4.0.0; do
  project "$(parent | prefixed relativePath "$uri")$own"
  expect "a prefixed <relativePath> ($uri) on devkit's parent is no <relativePath>, as Maven rejects it, and fails" 14 \
    "pom.xml's <parent><relativePath> must be .devkit/java/parent/pom.xml, not empty or absent"
done
project "$(parent)$own<properties><x:checkstyle.version xmlns:x=\"urn:x\">1.0</x:checkstyle.version></properties>"
expect "a prefixed tool version is no <checkstyle.version> property, as Maven reads it, and passes" 0 "$passed"
project "$(parent)$own$(compiler_args '' | prefixed compilerArgs)"
expect "a prefixed <compilerArgs> is no <compilerArgs> of Maven's and passes" 0 "$passed"
project "$(parent)$own$(sysprops '' "<x:$key xmlns:x=\"urn:x\">own.txt</x:$key>")"
expect "a prefixed sinks entry is no sinks entry of Maven's and passes" 0 "$passed"
project "$(parent)$own$(sysprops ' combine.self="override"' "<x:$key xmlns:x=\"urn:x\">$sinks</x:$key>")"
expect "a prefixed sinks entry beside an override that drops the real one fails" 14 \
  "with combine.self=\"override\" and without <$key>"
project "$(parent)$own<x:a/>"
expect "an undeclared prefix parses and passes" 0 "$passed"
project "$(parent)$own"
printf '<pom:project xmlns:pom="http://maven.apache.org/POM/4.0.0">%s%s</pom:project>\n' "$(parent | sed 's|<\([a-z]\)|<pom:\1|g; s|</\([a-z]\)|</pom:\1|g')" "$own" >"$proj/pom.xml"
expect "a fully prefixed pom, which Maven fails on, is refused" 14 "does not inherit a devkit parent"
project "$(parent)$own"
printf '<?xml version="1.0" encoding="x-nope"?><project/>\n' >"$proj/pom.xml"
expect "an unknown encoding fails as a pom that cannot be read" 14 "cannot read pom.xml: "
: >"$proj/pom.xml"
expect "an empty pom.xml fails as a pom that cannot be read" 14 "cannot read pom.xml: "
printf '<?xml version="1.0" encoding="Shift_JIS"?><project/>\n' >"$proj/pom.xml"
expect "a multi-byte encoding fails as a pom that cannot be read, with no traceback" 14 "cannot read pom.xml: "
climb=$(printf '../%.0s' {1..80})
project "$(parent)$own"
list_module "${climb}x"
expect "a module climbing above / fails, as Maven keeps the extra .. in its path" 14 \
  "climbs above /, which depends on the checkout's depth; remove the extra '..' segments."
project "$(parent)$own"
list_module "app-api/${climb}x"
expect "a module climbing above / after descending fails" 14 "climbs above /"
module_on_mid "<relativePath>${climb}x/pom.xml</relativePath>"
expect "a relativePath climbing above / fails, as it reads the target of the checkout's depth" 14 \
  "the path ${climb}x/pom.xml from app-api climbs above /"
module_on_mid "<relativePath>../../../x/pom.xml</relativePath>"
expect "a relativePath that leaves the project without climbing above / passes" 0 "$passed"
# shellcheck disable=SC2016 # a literal Maven property
module_on_mid '<relativePath>../${x}/pom.xml</relativePath>'
mkdir -p "$proj/\${x}"
# shellcheck disable=SC2016 # a literal Maven property
pom_at '${x}' "$mid$hook"
# shellcheck disable=SC2016 # a literal Maven property
expect "a relativePath holding \${ names the directory literally, as Maven does not expand it, and is walked" 14 \
  'in ${x}/pom.xml '"$hooked"
# profile_packages PROFILE-ID NAME VALUE: a root with a profile PROFILE-ID setting the NullAway property NAME to VALUE
profile_packages() {
  project "$(parent)$own<profiles><profile><id>$1</id><properties><$2>$3</$2></properties></profile></profiles>"
}
profile_packages p1 nullaway.annotated.packages 'a b'
expect "whitespace in a profile's annotated packages fails, naming the profile" 14 \
  "pom.xml: <nullaway.annotated.packages> is 'a b' in the profile p1, $whitespace"
profile_packages p2 nullaway.excluded.field.annotations 'a.B c.D'
expect "whitespace in a profile's excluded field annotations fails, naming the profile" 14 \
  "pom.xml: <nullaway.excluded.field.annotations> is 'a.B c.D' in the profile p2, $whitespace"
project "$(parent)$own<profiles><profile><properties><nullaway.annotated.packages>a b</nullaway.annotated.packages></properties></profile></profiles>"
expect "whitespace in a profile without an <id> fails, naming it '?'" 14 \
  "pom.xml: <nullaway.annotated.packages> is 'a b' in the profile ?, $whitespace"
profile_packages p3 nullaway.annotated.packages 'com.example,other'
expect "a profile's annotated packages without whitespace pass" 0 "$passed"
project "$(parent)$own"
module "$(parent "$version" "$mpath")$own<profiles><profile><id>q</id><properties><nullaway.annotated.packages>a b</nullaway.annotated.packages></properties></profile></profiles>"
expect "whitespace in a module's profile is refused too" 14 "app-api/pom.xml: <nullaway.annotated.packages> is 'a b' in the profile q"
module_on_mid '<relativePath>../mid/pom.xml</relativePath>' 1
pom_at mid "$(parent "$version" "$mpath")$mid<version>1</version><profiles><profile><id>q</id><properties><nullaway.annotated.packages>a b</nullaway.annotated.packages></properties></profile></profiles>"
expect "whitespace in the profile of a parent no <modules> lists, which a module inherits through, is refused" 14 \
  "mid/pom.xml: <nullaway.annotated.packages> is 'a b' in the profile q"
module_on_mid '<relativePath>../mid/pom.xml</relativePath>' 1
pom_at mid "$(parent "$version" "$mpath")$mid<version>1</version><properties><nullaway.annotated.packages>a b</nullaway.annotated.packages></properties>"
expect "whitespace in a project parent that a module inherits through fails, naming the parent's pom" 14 \
  "mid/pom.xml: <nullaway.annotated.packages> is 'a b', $whitespace"
in_module "$(sysprops '' "<$key>own.txt</$key><$key>$sinks</$key>")"
expect "a duplicate sinks entry, the first dropping the parent's value, fails" 14 "without the parent's $sinks"
in_module "$(sysprops '' "<$key>$sinks</$key><$key>own.txt</$key>")"
expect "a duplicate sinks entry, the last dropping the parent's value, fails" 14 "without the parent's $sinks"
in_module "$(sysprops '' "<$key>$sinks</$key><$key>$sinks:own.txt</$key>")"
expect "a duplicate sinks entry, each keeping the parent's value, passes" 0 "$passed"
project "$(parent)$own"
rm "$proj/pom.xml"
expect "a missing pom.xml fails" 14 "cannot read pom.xml"
project "$(parent)$own"
echo '<project>' >"$proj/pom.xml"
expect "a malformed pom.xml fails" 14 "cannot read pom.xml"
project "$(parent)$own"
printf '[devkit]\nurl = "x"\n' >"$proj/devkit.toml"
expect "devkit.toml without a [devkit] version fails" 14 "devkit.toml has no [devkit] version"

[[ $fails == 0 ]]
