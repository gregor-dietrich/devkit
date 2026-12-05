#!/usr/bin/env bash
# Tests for scripts/java/parent_check.py: per case, a temp project (pom.xml,
# devkit.toml pinned to devkit's parent version, optionally modules and other
# in-project poms, some behind symlinks), fresh or the previous case's with one
# pom rewritten, checked against this checkout's java/parent/pom.xml, or
# against a copy declaring another version, or against a fake devkit tree with
# derived parent POMs. No Maven, no network. Prints PASS/FAIL per case.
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

# list_module PATH...: list the modules PATH... in one <modules> block of the root pom (their poms are written by pom_at);
# its sed treats &, | and \ specially, so a case escapes them
list_module() {
  local modules='' path
  for path in "$@"; do modules+="<module>$path</module>"; done
  sed "s|</project>|<modules>$modules</modules></project>|" "$proj/pom.xml" >"$proj/pom.xml.new"
  mv "$proj/pom.xml.new" "$proj/pom.xml"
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
# java_src DIR: a source file under the project's DIR
java_src() {
  mkdir -p "$proj/$1"
  echo 'package x;' >"$proj/$1/X.java"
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
# packages VALUE: a root on devkit's parent whose annotated packages are VALUE, its sources under com/example
packages() {
  project "$(parent)$own<properties><nullaway.annotated.packages>$1</nullaway.annotated.packages></properties>"
  java_src src/main/java/com/example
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
first="when both are built, Maven reads it locally by the first of these paths only"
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
expect "the same layout with an empty relativePath passes, as nothing is walked" 0 "$passed"
pom_at group/app "$(other_parent my.app other '<relativePath>..</relativePath>')<artifactId>app</artifactId>"
expect "a relativePath to a pom with other coordinates passes" 0 "$passed"
pom_at group/app "$(other_parent my.app group '<relativePath>../../../outside/pom.xml</relativePath>')<artifactId>app</artifactId>"
mkdir -p "$work/outside"
printf '<project>%s</project>\n' "<groupId>my.app</groupId><artifactId>group</artifactId>$hook" >"$work/outside/pom.xml"
expect "a relativePath that leaves the project passes, whatever the pom there holds" 0 "$passed"
rm -rf "$work/outside"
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
expect "an absolute relativePath is appended to the module's directory, so it reaches nothing and passes" 0 "$passed"
module_on_mid '<relativePath>&#160;../mid/pom.xml</relativePath>'
pom_at mid "$mid$hook"
expect "an in-project relativePath with a leading no-break space reaches nothing, Maven keeping it, and is not walked" 0 "$passed"
module_on_mid '<relativePath>../mid/pom.xml</relativePath>'
pom_at mid "$mid<version>2</version>$hook"
expect "a parent whose literal version differs from the one asked for is not walked" 0 "$passed"
pom_at mid "$(other_parent my.app my-app '' 2)$mid$hook"
expect "a candidate without a version takes its <parent>'s, and is not walked when that differs" 0 "$passed"
module_on_mid '<relativePath>../mid/pom.xml</relativePath>' '[1,2)'
pom_at mid "$mid<version>1</version>$hook"
expect "a parent version range that includes the candidate's version is walked" 14 "in mid/pom.xml $hooked"
module_on_mid '<relativePath>../mid/pom.xml</relativePath>' 1
pom_at mid "$(other_parent my.app my-app)$mid$hook"
expect "a candidate without a version takes its <parent>'s, and is walked when it matches" 14 "in mid/pom.xml $hooked"
module_on_mid '<relativePath>../mid</relativePath>' 1
pom_at mid "$mid$hook"
expect "a relativePath naming a directory reaches its pom.xml, which is walked" 14 "in mid/pom.xml $hooked"
module_on_mid '<relativePath>../mid/pom.xml</relativePath>' 1
pom_at mid "$(other_parent my.app my-app '<relativePath>../pom.xml</relativePath>')<artifactId>mid</artifactId>$hook"
expect "a candidate without a groupId takes its <parent>'s, and is walked when it matches" 14 "in mid/pom.xml $hooked"
project "$(parent)$own"
module "<parent><artifactId>mid</artifactId><version>1</version><relativePath>../mid/pom.xml</relativePath></parent><artifactId>app-api</artifactId>"
pom_at mid "$mid$hook"
expect "a <parent> without a groupId is not walked" 0 "$passed"
pom_at mid "<artifactId>mid</artifactId>$hook"
expect "a <parent> without a groupId does not match a candidate without one either" 0 "$passed"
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
sinks=$(sed -n "s|^ *<systemPropertyVariables><$key>\\([^<]*\\)</$key></systemPropertyVariables>\$|\\1|p" "$root/java/parent/pom.xml")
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
which drops find-sec-bugs' JBoss Logging sinks; drop the override, or keep $sinks in the ':'-joined value of <$key>."
in_module "$(spotbugs '<jvmArgs>-Xss4m -Xmx1g</jvmArgs>')"
expect "SpotBugs <jvmArgs> with other flags passes" 0 "$passed"
in_module "$(spotbugs "<jvmArgs>-Xss4m -D$key=own.txt|CRLF_INJECTION_LOGS</jvmArgs>")"
expect "SpotBugs <jvmArgs> setting the sinks property fails" 14 \
  "app-api/pom.xml sets -D$key in spotbugs-maven-plugin <jvmArgs>, which the parent's <systemPropertyVariables> entry defeats; \
move a sink file into the value of <systemPropertyVariables><$key>, joined to the parent's with ':'."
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
project "$(parent)$own"
module "$(parent "$version" "../$vpath" $v)$own<properties><devkit.spotbugs.filters>,x.xml</devkit.spotbugs.filters></properties>"
expect "a module on the Vaadin parent setting devkit.spotbugs.filters fails" 14 \
  "<devkit.spotbugs.filters> in app-api/pom.xml is a hook of devkit's derived parents, not an override point; remove it." "$dk"
nullaway="app-api/pom.xml: NullAway's annotated packages (nullaway.annotated.packages) are my.app, but no source under app-api/src/main/java lies in them"
project "$(parent)$own"
java_src src/main/java/com/example/app
expect "sources outside the default annotated packages fail" 14 \
  "pom.xml: NullAway's annotated packages (nullaway.annotated.packages) are my.app, but no source under src/main/java lies in them, so NullAway checks none of its code; set <nullaway.annotated.packages> to the package prefix of the code."
packages com.example
expect "sources under a set annotated package pass" 0 "$passed"
project "$(parent)$own"
java_src src/main/java/my/app
expect "sources under the groupId prefix pass" 0 "$passed"
packages org.other,com.example
expect "sources under one prefix of a list pass" 0 "$passed"
packages "\${other.prefix}"
expect "an annotated packages value set from another property is not checked" 0 "$passed"
packages .,/etc,a..b
expect "annotated packages that are no package prefix name no sources" 14 \
  "pom.xml: NullAway's annotated packages (nullaway.annotated.packages) are .,/etc,a..b, but no source under src/main/java"
module_on_mid '<relativePath>../mid/pom.xml</relativePath>' "$version"
pom_at mid "$(parent "$version" "$mpath")$mid"
java_src app-api/src/main/java/com/example
expect "a module inheriting devkit through an unlisted in-project parent, with sources outside the packages, fails" 14 "$nullaway"
pom_at mid "$(parent "$version" "$mpath")$mid<properties><nullaway.annotated.packages>com.example</nullaway.annotated.packages></properties>"
expect "the same module passes when that parent sets the packages to the sources' prefix" 0 "$passed"
project "$(parent)$own"
module "$(other_parent org.example foreign)$own"
java_src app-api/src/main/java/com/example
expect "a module with a foreign parent and sources outside its groupId is not checked" 0 "$passed"
whitespace="which holds whitespace"
packages 'com.example, other'
expect "a space before a later entry fails, as Error Prone splits its argument on it" 14 "$whitespace"
packages 'com.example,x -Xep:NullAway:OFF'
expect "annotated packages carrying an Error Prone flag fail" 14 "$whitespace"
packages "\${a},x -Xep:NullAway:OFF"
expect "a property in the packages does not hide whitespace after it" 14 "$whitespace"
packages '&#160;com.example'
expect "a no-break space in the packages is whitespace, Maven keeping it" 14 "$whitespace"
packages 'com.example, x'
printf '@org.jspecify.annotations.NullMarked\npackage com.example;\n' >"$proj/src/main/java/com/example/package-info.java"
expect "whitespace in the packages fails beside a @NullMarked package-info.java" 14 "$whitespace"
project "$(parent)$own<properties><nullaway.annotated.packages>a b</nullaway.annotated.packages></properties>"
expect "whitespace in the packages fails in a pom without main sources" 14 "$whitespace"
project "$(parent)$own<properties><nullaway.excluded.field.annotations>a.B c.D</nullaway.excluded.field.annotations></properties>"
expect "whitespace in the excluded field annotations fails" 14 "<nullaway.excluded.field.annotations> is 'a.B c.D', $whitespace"
packages ''
expect "empty annotated packages fail, naming them empty" 14 "annotated packages (nullaway.annotated.packages) are empty, but no source"
# twice_packages FIRST LAST: a root whose <properties> hold two nullaway.annotated.packages entries
twice_packages() {
  packages "$1</nullaway.annotated.packages><nullaway.annotated.packages>$2"
}
twice_packages com.example org.other
expect "two annotated packages entries, the last naming none of the sources, fail as Maven takes the last" 14 \
  "annotated packages (nullaway.annotated.packages) are org.other, but no source under src/main/java"
twice_packages org.other com.example
expect "two annotated packages entries, the last naming the sources, pass" 0 "$passed"
project "$(parent)$own"
mkdir -p "$proj/src/main/java"
echo 'module x { }' >"$proj/src/main/java/module-info.java"
expect "a module whose only source is module-info.java has nothing for NullAway to check" 0 "$passed"
project "$(parent)$own"
java_src src/main/java/com/example
printf '@org.jspecify.annotations.NullMarked\npackage com.example;\n' >"$proj/src/main/java/com/example/package-info.java"
expect "sources under a @NullMarked package-info.java are checked anyway and pass" 0 "$passed"
printf '// @org.jspecify.annotations.NullMarked\npackage com.example;\n' >"$proj/src/main/java/com/example/package-info.java"
expect "a package-info.java with @NullMarked only in a comment does not count" 14 "annotated packages (nullaway.annotated.packages) are my.app, but no source under src/main/java"
project "$(parent)$own"
mkdir -p "$proj/src/main/java/com/example"
echo 'package com.example;' >"$proj/src/main/java/com/example/package-info.java"
expect "a module whose only source is a package-info.java outside the packages has nothing for NullAway to check" 0 "$passed"
project "$(parent)$own"
java_src src/main/java/com/example
mkdir -p "$proj/src/main/java/my/app"
echo 'package my.app;' >"$proj/src/main/java/my/app/package-info.java"
expect "a package-info.java in an annotated package is no source there, its classes lying elsewhere" 14 \
  "annotated packages (nullaway.annotated.packages) are my.app, but no source under src/main/java"
project "$(parent)$own"
mkdir -p "$proj/src/main/java/com/example/sub"
echo 'package com.example.sub;' >"$proj/src/main/java/com/example/sub/X.java"
printf '@org.jspecify.annotations.NullMarked\npackage com.example;\n' >"$proj/src/main/java/com/example/package-info.java"
expect "a @NullMarked package-info.java covers its own package only, not the classes of a subpackage" 14 \
  "annotated packages (nullaway.annotated.packages) are my.app, but no source under src/main/java"
project "$(parent)$own"
java_src src/main/java/com/example
echo '@org.jspecify.annotations.NullMarked module x { }' >"$proj/src/main/java/module-info.java"
expect "sources under a @NullMarked module-info.java are checked anyway and pass" 0 "$passed"
fake_release
derived quarkus devkit-quarkus-parent de.vptr.devkit:devkit-parent "$version" ../parent/pom.xml \
  '<quarkus.platform.version>1</quarkus.platform.version><nullaway.annotated.packages>com.example</nullaway.annotated.packages>'
project "$(parent "$version" "$qpath" $q)$own"
java_src src/main/java/com/example
expect "a root on the Quarkus parent takes the annotated packages the Quarkus parent sets" 0 "$passed" "$dk"
fake_release
module_on_mid '<relativePath>../mid/pom.xml</relativePath>' "$version" '<groupId>com.example</groupId>'
pom_at mid "$(parent "$version" "$mpath")$mid"
java_src app-api/src/main/java/com/example
expect "\${project.groupId} in the annotated packages is the checked pom's own groupId" 0 "$passed"
sed '/<nullaway.annotated.packages>/d' "$root/java/parent/pom.xml" >"$dk/java/parent/pom.xml"
project "$(parent)$own"
java_src src/main/java/x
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
project "$(parent)$own<profiles><profile><id>p</id>$hook</profile></profiles>"
expect "a root profile setting devkit.pmd.ruleset fails" 14 \
  "<devkit.pmd.ruleset> in pom.xml is a hook of devkit's derived parents, not an override point; remove it." "$dk"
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
