#!/usr/bin/env bash
# Hermetic tests for scripts/java/audit.py (the last section judges osv-scanner's report: an SBOM, a report and an effective POM written
# inline): a temp project whose devkit.toml holds the [[java.audit.skipped]]
# entries under test, and effective POMs (the shape of maven-help-plugin:effective-pom's output, trimmed) written
# inline: one <project>, or the <projects> of a reactor, and beside them the poms of the project on disk (bare coordinates,
# the root listing each module), which audit.py matches each project to by its names: the directory of a project is its
# pom's, and nothing in the effective POM says otherwise. Each rule has a case that fails and one that passes beside it, and
# each message is matched. No Maven, no network. Prints PASS/FAIL per case.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(cd "$(mktemp -d)" && pwd -P) # the real path: audit.py compares directories
trap 'rm -rf -- "${work:?}"' EXIT
fails=0
NS=http://maven.apache.org/POM/4.0.0

# dc CONFIG [EXECUTION...]: a dependency-check-maven plugin entry with the plugin-level configuration CONFIG and the executions
dc() {
  local config=$1 executions=
  shift
  (($#)) && executions="<executions>$*</executions>"
  printf '<plugin><groupId>org.owasp</groupId><artifactId>dependency-check-maven</artifactId><configuration>%s</configuration>%s</plugin>' "$config" "$executions"
}
# execution ID CONFIG: an execution
execution() { printf '<execution><id>%s</id><configuration>%s</configuration></execution>' "$1" "$2"; }
# build PLUGINS [MANAGED]: the plugins, and in pluginManagement the managed ones, for a project's <build>
build() { printf '<plugins>%s</plugins>%s' "$1" "${2:+<pluginManagement><plugins>$2</plugins></pluginManagement>}"; }
# project G:A [PARENT [BODY [BUILD]]]: a <project> element, as help:effective-pom writes it, with BODY (properties, modules)
# beside its <build> and BUILD in it
project() {
  printf '<project xmlns="%s"><groupId>%s</groupId><artifactId>%s</artifactId>%s<build>%s</build>%s</project>' \
    "$NS" "${1%%:*}" "${1#*:}" "${2:+<parent><groupId>${2%%:*}</groupId><artifactId>${2#*:}</artifactId></parent>}" "${4-}" "${3-}"
}
# disk_pom GA [MODULES]: a pom of bare coordinates, which lists the MODULES
disk_pom() { printf '<project><groupId>%s</groupId><artifactId>%s</artifactId>%s</project>\n' "${1%%:*}" "${1#*:}" "${2:+<modules>$2</modules>}"; }
# reactor NAME RECORD...: $work/NAME.xml, the <projects> of a reactor (which maven-help-plugin writes without a namespace around
# projects with one), in the order given, and the directory $work/NAME.d the root lies in, which check-poms runs in. A RECORD is
# DIR|GROUP:ARTIFACT|PARENT|BODY|BUILD: the project's directory below NAME.d ("." for the root), its coordinates, its parent's
# coordinates (empty for none), what it adds beside and inside its <build>. Each record has a pom of its coordinates there (a
# second one in a directory is pom-N.xml), and the first record of the directory "." is the root pom, which lists the others
# (the root's coordinates are $ROOT when no record is the root).
reactor() {
  local name=$1 xml='' dir ga parent body build file n listed='' rootga=$ROOT here path
  shift
  rm -rf "$work/$name.d"
  mkdir "$work/$name.d"
  for record; do
    IFS='|' read -r dir ga parent body build <<<"$record"
    here=$work/$name.d/$dir
    mkdir -p "$here"
    xml+=$(project "$ga" "$parent" "$body" "$build")
    file=pom.xml n=0
    while [[ -e $here/$file ]]; do n=$((n + 1)) && file=pom-$n.xml; done
    disk_pom "$ga" >"$here/$file"
    if [[ $dir == . && $file == pom.xml ]]; then
      rootga=$ga
    else
      path=$dir/$file
      [[ $dir != . ]] || path=$file
      [[ $file != pom.xml ]] || path=${path%/pom.xml}
      listed+="<module>$path</module>"
    fi
  done
  printf '<projects>%s</projects>\n' "$xml" >"$work/$name.xml"
  disk_pom "$rootga" "$listed" >"$work/$name.d/pom.xml"
}
# mods DIR...: a <modules> list
mods() { printf '<modules>'; printf '<module>%s</module>' "$@"; printf '</modules>'; }
# rec DIR GA PARENT [BODY [BUILD]]: a RECORD
rec() { printf '%s|%s|%s|%s|%s' "$1" "$2" "$3" "${4-}" "${5-}"; }
SKIP='<properties><dependency-check.skip>true</dependency-check.skip></properties>'
ROOT=my.app:root
# pom NAME XML: $work/NAME.xml
pom() { printf '%s\n' "$2" >"$work/$1.xml"; }

# one NAME PARAM VALUE: a project whose root plugin entry sets the one parameter
one() { pom "$1" "$(project $ROOT '' '' "$(build "$(dc "<$2>$3</$2>")")")"; }
# the single projects below lie in $work, whose root pom is this
disk_pom $ROOT >"$work/pom.xml"
pom clean "$(project $ROOT)"
pom bare "$(project $ROOT '' '' "$(build '<plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-jar-plugin</artifactId><configuration><skip>true</skip></configuration></plugin>')")"

# entry MODULE [REASON]: a [[java.audit.skipped]] entry
entry() { printf '[[java.audit.skipped]]\nmodule = "%s"\nreason = "%s"\n' "$1" "${2-why not}"; }

# expect LABEL WANT-RC TOML -- ARG... -- WANT-TEXT...: audit.py ARG... in a project whose devkit.toml holds TOML; the
# output (both streams) must hold every WANT-TEXT (one starting with ! must not be in it), and no traceback.
expect() {
  local label=$1 want=$2 toml=$3 args=() out rc=0 text ok=true cwd=${CWD:-$work}
  shift 4
  while [[ $1 != -- ]]; do args+=("$1") && shift; done
  shift
  printf '[devkit]\nversion = "v0"\n%s\n' "$toml" >"$cwd/devkit.toml"
  out=$(cd "$cwd" && PROJECT_ROOT=$cwd python3 -I "$root/scripts/java/audit.py" "${args[@]}" 2>&1) || rc=$?
  for text in "$@"; do
    if [[ $text == '!'* ]]; then [[ $out != *"${text:1}"* ]] || ok=false; else [[ $out == *"$text"* ]] || ok=false; fi
  done
  if [[ $rc == "$want" && $ok == true && $out != *Traceback* ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label: exit $rc, want $want and each of [$*] in:"
    printf '%s\n' "$out"
    fails=$((fails + 1))
  fi
}
# judged LABEL WANT-RC TOML POM -- WANT-TEXT...: check-poms over $work/POM.xml
judged() {
  local label=$1 want=$2 toml=$3 file=$4
  shift 5
  # a reactor is judged in the directory of its poms
  if [[ -d $work/$file.d ]]; then CWD=$work/$file.d; fi
  expect "$label" "$want" "$toml" -- check-poms "$work/$file.xml" -- "$@"
  CWD=
}

# check-config
expect "check-config passes with no table" 0 "" -- check-config -- "[java.audit]: 0 skipped modules accepted."
expect "check-config counts a module, in the singular" 0 "$(entry my.app:a)" -- check-config -- "[java.audit]: 1 skipped module accepted."
expect "check-config counts entries" 0 "$(entry my.app:a)
$(entry my.app:b)" -- check-config -- "[java.audit]: 2 skipped modules accepted."
expect "check-config rejects a module twice" 1 "$(entry my.app:a)
$(entry my.app:a)" -- check-config -- "ERROR: [[java.audit.skipped]] in devkit.toml accepts my.app:a twice; remove one entry."
expect "check-config rejects a blank reason" 1 "$(entry my.app:a ' ')" -- check-config -- \
  "ERROR: [[java.audit.skipped]] in devkit.toml entry 1 (my.app:a) needs a reason saying why the module is not audited."
expect "check-config rejects a reason that is no string" 1 '[[java.audit.skipped]]
module = "my.app:a"
reason = 1' -- check-config -- "needs a reason"
expect "check-config rejects a missing reason" 1 '[[java.audit.skipped]]
module = "my.app:a"' -- check-config -- "entry 1 sets no reason; it needs module and reason."
expect "check-config rejects a missing module" 1 '[[java.audit.skipped]]
reason = "r"' -- check-config -- "entry 1 sets no module; it needs module and reason."
expect "check-config rejects an unknown entry key" 1 '[[java.audit.skipped]]
module = "my.app:a"
reason = "r"
until = "2027-01-01"' -- check-config -- "entry 1 sets unknown key(s) until; it reads only module and reason."
for bad in 'a' 'a:' ':b' 'a:b:c' 'a b:c' 'my.app/x:y'; do
  expect "check-config rejects the module '$bad'" 1 "$(entry "$bad")" -- check-config -- "entry 1: module must be groupId:artifactId, not '$bad'."
done
expect "check-config rejects a module that is no string" 1 '[[java.audit.skipped]]
module = 1
reason = "r"' -- check-config -- "module must be groupId:artifactId, not 1."
expect "check-config rejects an unknown table key" 1 '[java.audit]
other = []' -- check-config -- "[java.audit] in devkit.toml sets unknown key(s) other; it reads only skipped and accepted."
expect "check-config prints an unknown key through printable()" 1 '[java.audit]
"x\ty" = 1' -- check-config -- 'unknown key(s) x\ty; it reads only skipped and accepted.'
expect "check-config rejects an audit that is not a table" 1 '[java]
audit = 1' -- check-config -- "[java.audit] in devkit.toml must be a table."
expect "check-config rejects skipped that is not an array of tables" 1 '[java.audit]
skipped = "my.app:a"' -- check-config -- "[[java.audit.skipped]] in devkit.toml must be an array of tables, each with a module and a reason, e.g."
expect "check-config rejects an unknown key of [java]" 1 '[java]
other = 1' -- check-config -- "[java] in devkit.toml sets unknown key(s) other; it reads only audit and unused-methods."
expect "check-config accepts the other [java] table beside" 0 '[java.unused-methods]' -- check-config -- "0 skipped modules"
expect "an unknown command is a usage error" 2 "" -- nope -- "usage: audit.py {check-config|check-poms EFFECTIVE_POM|check-db ZIP|excluded|judge "
expect "check-poms without a file is a usage error" 2 "" -- check-poms -- "usage: audit.py"
expect "check-poms validates the entries first" 1 "$(entry my.app:a '')" -- check-poms "$work/clean.xml" -- "needs a reason" "!Audit setup"

# a build that passes
judged "a project with no plugin entry passes" 0 "" clean -- "Audit setup: no setting or module leaves dependencies unaudited beyond the 0 accepted."
judged "another plugin's skip is not read" 0 "" bare -- "Audit setup"

# the root's eight settings: each fails on another value than its default, naming the setting, its property and what it does
setting() { # NAME PARAM BAD GOOD PROPERTY EFFECT
  one "bad-$1" "$2" "$3"
  one "good-$1" "$2" "$4"
  judged "the root's $2 set to '$3' fails" 1 "" "bad-$1" -- \
    "ERROR: the root module $ROOT sets $2 to '$3' in the configuration of dependency-check-maven, which $6; make audit sets the property $5, and this element can override it: remove it" \
    "To fix: remove the settings and skips of the root named above" "!Audit setup"
  judged "the root's $2 set to its default '$4' passes" 0 "" "good-$1" -- "Audit setup"
  one "empty-$1" "$2" ""
  judged "the root's $2 left empty is the default" 0 "" "empty-$1" -- "Audit setup"
}
setting fail failOnError false true failOnError "lets the audit pass when dependency-check fails, a failed NVD update included"
setting runtime skipRuntimeScope true false skipRuntimeScope "leaves the runtime-scope dependencies unaudited"
setting provided skipProvidedScope true false skipProvidedScope "leaves the provided-scope dependencies unaudited"
setting system skipSystemScope true false skipSystemScope "leaves the system-scope dependencies unaudited"
setting type skipArtifactType jar '' skipArtifactType "leaves every dependency of the listed artifact types unaudited"
setting jar jarAnalyzerEnabled false true jarAnalyzerEnabled "turns off the analyzer that identifies jar files, so dependencies go unaudited"
setting scan scanDependencies false true odc.dependencies.scan "leaves the dependencies unaudited"
setting excludes excludes '*:*' '' odc.excludes "leaves the dependencies matching the patterns unaudited"
one spaced failOnError '  FALSE '
judged "a value is compared stripped of XML whitespace and case-insensitively: ' FALSE ' fails failOnError" 1 "" spaced -- "sets failOnError to 'FALSE'"
one upper failOnError ' TRUE '
judged "' TRUE ' is the default of failOnError" 0 "" upper -- "Audit setup"
one default_scope skipRuntimeScope ' False'
judged "' False' is the default of skipRuntimeScope" 0 "" default_scope -- "Audit setup"
one list excludes '<exclude>org.a:*</exclude><exclude> </exclude><exclude>org.b:*</exclude>'
judged "excludes as a list fails, its text empty and the child elements named" 1 "" list -- "sets excludes to '' (it has attributes or child elements)"
one blanklist excludes '<exclude> </exclude><exclude/>'
judged "excludes as a list of blank entries fails too: a list is never read" 1 "" blanklist -- "sets excludes to '' (it has attributes or child elements)"
one commas excludes ' , ,'
judged "excludes as text of blank comma-separated entries fails: only empty text passes" 1 "" commas -- "sets excludes to ', ,'"
one csv excludes 'org.a:*, org.b:*'
judged "excludes as comma-separated text fails, naming each" 1 "" csv -- "sets excludes to 'org.a:*, org.b:*'"
one typelist skipArtifactType 'jar,pom'
judged "skipArtifactType lists its values" 1 "" typelist -- "sets skipArtifactType to 'jar,pom'"
pom two "$(project $ROOT '' '' "$(build "$(dc '<failOnError>false</failOnError><skipRuntimeScope>true</skipRuntimeScope>')")")"
judged "every setting of the root is reported, with one To fix line" 1 "" two -- "sets failOnError to" "sets skipRuntimeScope to" "$(printf 'To fix: remove the settings and skips of the root named above (no entry accepts them).')"
pom managed "$(project $ROOT '' '' "$(build '' "$(dc '<skipArtifactType>jar</skipArtifactType>')")")"
judged "the root's pluginManagement entry counts when build/plugins has none" 1 "" managed -- "sets skipArtifactType to 'jar'"
pom plugins_win "$(project $ROOT '' '' "$(build "$(dc '')" "$(dc '<skipArtifactType>jar</skipArtifactType>')")")"
judged "the root's build/plugins entry is the effective one, not the managed one beside it" 0 "" plugins_win -- "Audit setup"
pom entries "$(project $ROOT '' '' "$(build "$(dc '')$(dc '<skipArtifactType>jar</skipArtifactType>' "$(execution default-cli '<failOnError>false</failOnError>')")")")"
judged "every build/plugins entry of the plugin counts, not the first only" 1 "" entries -- "sets skipArtifactType to 'jar'" "sets failOnError to 'false'"
pom entries_managed "$(project $ROOT '' '' "$(build '' "$(dc '')$(dc '<skipArtifactType>jar</skipArtifactType>')")")"
judged "every pluginManagement entry counts when build/plugins has none" 1 "" entries_managed -- "sets skipArtifactType to 'jar'"
pom cli "$(project $ROOT '' '' "$(build "$(dc '' "$(execution default-cli '<skipArtifactType>jar</skipArtifactType>')")")")"
judged "the root's default-cli execution counts" 1 "" cli -- "sets skipArtifactType to 'jar'"
pom cli_managed "$(project $ROOT '' '' "$(build '' "$(dc '' "$(execution default-cli '<excludes><exclude>*:*</exclude></excludes>')")")")"
judged "the root's default-cli execution in pluginManagement counts" 1 "" cli_managed -- "sets excludes to '' (it has attributes or child elements)"
pom cli_resets "$(project $ROOT '' '' "$(build "$(dc '<skipArtifactType>jar</skipArtifactType>' "$(execution default-cli '<skipArtifactType></skipArtifactType>')")")")"
judged "no merging is read: a plugin-level value stays judged beside an empty default-cli element" 1 "" cli_resets -- "sets skipArtifactType to 'jar'"
pom cli_after "$(project $ROOT '' '' "$(build "$(dc '<failOnError>true</failOnError>' "$(execution default-cli '<failOnError>false</failOnError>')")")")"
judged "a default-cli value fails beside a plugin-level default" 1 "" cli_after -- "sets failOnError to 'false'"
pom twice "$(project $ROOT '' '' "$(build "$(dc '<failOnError>true</failOnError><failOnError>false</failOnError>')")")"
judged "a doubled element fails, the second holding the non-default value" 1 "" twice -- "sets failOnError to 'false'"
pom twice_rev "$(project $ROOT '' '' "$(build "$(dc '<failOnError>false</failOnError><failOnError>true</failOnError>')")")"
judged "a doubled element fails, the first holding the non-default value: no last-wins" 1 "" twice_rev -- "sets failOnError to 'false'"
pom attr "$(project $ROOT '' '' "$(build "$(dc '<scanDependencies combine.self="override" default-value="false"/>')")")"
judged "an attribute can set a value: an empty element with one fails, saying so" 1 "" attr -- "sets scanDependencies to '' (it has attributes or child elements)"
pom attr_default "$(project $ROOT '' '' "$(build "$(dc '<scanDependencies default-value="false">true</scanDependencies>')")")"
judged "an attribute fails beside the default text too" 1 "" attr_default -- "sets scanDependencies to 'true' (it has attributes or child elements)"
pom xmlns_setting "$(project $ROOT '' '' "$(build "$(dc '<scanDependencies xmlns="urn:x">false</scanDependencies>')")")"
judged "an xmlns on a setting is an attribute: Maven ignores the namespace, so the value counts" 1 "" xmlns_setting -- "sets scanDependencies to 'false' (it has attributes or child elements)"
pom xmlns_skip "$(project $ROOT '' '' "$(build "$(dc '<skip xmlns="urn:x">true</skip>')")")"
judged "an xmlns on skip is read as skip" 1 "" xmlns_skip -- "sets skip to 'true' (it has attributes or child elements)"
nbsp=$(printf '\302\240')
pom nbsp "$(project $ROOT '' '' "$(build "$(dc "<scanDependencies>true${nbsp}</scanDependencies>")")")"
judged "a U+00A0 after true is no whitespace to Maven: the value is not the default" 1 "" nbsp -- "sets scanDependencies to 'true"
pom nbsp_entity "$(project $ROOT '' '' "$(build "$(dc '<scanDependencies>true&nbsp;</scanDependencies>')")")"
judged "an HTML entity is resolved as Maven's reader does: &nbsp; after true is not the default" 1 "" nbsp_entity -- "sets scanDependencies to 'true"
printf '<!DOCTYPE project [<!ENTITY e "false">]>%s' "$(project $ROOT)" >"$work/doctype.xml"
judged "a DOCTYPE is refused" 1 "" doctype -- "ERROR: devkit cannot read the effective POM Maven wrote (" "declares a DOCTYPE"
pom refset "$(project $ROOT '' '' "$(build "$(dc '<skip>false</skip><failOnError/><excludes></excludes>')")")"
judged "empty elements and skip false are the defaults" 0 "" refset -- "Audit setup"
for name in project reactorProjects session; do
  pom "ro-$name" "$(project $ROOT '' '' "$(build "$(dc "<$name>x</$name>")")")"
  judged "the root's configuration may not set $name" 1 "" "ro-$name" -- "ERROR: the root module $ROOT sets $name in the configuration of dependency-check-maven, a parameter the plugin reads from the build"
done
pom other_exec "$(project $ROOT '' '' "$(build "$(dc '' "$(execution other '<skipArtifactType>jar</skipArtifactType>')")")")"
judged "an execution that is not default-cli is not read" 0 "" other_exec -- "Audit setup"
one rskip skip true
judged "the root's plugin <skip> fails" 1 "" rskip -- "ERROR: the root module $ROOT sets skip to 'true' in the configuration of dependency-check-maven, which leaves the whole build unaudited; remove it"
one rskip_off skip false
judged "the root's plugin <skip>false passes" 0 "" rskip_off -- "Audit setup"
pom rprop "$(project $ROOT '' "$SKIP")"
judged "the root's property dependency-check.skip fails" 1 "" rprop -- \
  "ERROR: the root module $ROOT sets the property dependency-check.skip, which makes the goal itself skip the whole build; remove it" "!every module inherits"
pom rprop_upper "$(project $ROOT '' '<properties><dependency-check.skip> TRUE </dependency-check.skip></properties>')"
judged "the property is true in any case" 1 "" rprop_upper -- "sets the property dependency-check.skip"
pom rprop_off "$(project $ROOT '' '<properties><dependency-check.skip>false</dependency-check.skip></properties>')"
judged "the property false passes" 0 "" rprop_off -- "Audit setup"
judged "an entry cannot accept the root's setting" 1 "$(entry $ROOT)" two -- "sets failOnError to" "stale [[java.audit.skipped]] entry, module $ROOT is the root module, which make audit never accepts skipped"
pom key "$(project $ROOT '' '' "$(build "$(dc '<nvdApiKey>sentinel-secret</nvdApiKey><failOnError>false</failOnError><nvdApiKeyEnvironmentVariable>NVD_KEY</nvdApiKeyEnvironmentVariable>')")")"
judged "a configuration value other than the eight settings' is printed in no message" 1 "" key -- "sets failOnError" "!sentinel-secret" "!NVD_KEY"

# modules
SKIPOFF='<properties><dependency-check.skip>false</dependency-check.skip></properties>'
RT=$(rec . $ROOT '' "$(mods mod)")
# one_module NAME BODY [BUILD]: the root lists one module, whose parent is the root and whose BODY and BUILD are given
one_module() { reactor "$1" "$RT" "$(rec mod my.app:mod $ROOT "$2" "${3-}")"; }
one_module mod_prop "$SKIP"
judged "a module whose property skips fails when no entry accepts it" 1 "" mod_prop -- \
  "ERROR: module my.app:mod skips dependency-check (dependency-check.skip or <skip>), so make audit leaves it out, and no [[java.audit.skipped]] entry in devkit.toml accepts it" \
  "To fix: audit the module, or accept its skip with a [[java.audit.skipped]] entry (module, reason) in devkit.toml (.devkit/docs/contract.md, \"make audit\")." "!Modules make audit leaves out"
judged "a skipped module an entry accepts passes, and its reason is printed" 0 "$(entry my.app:mod 'test data only')" mod_prop -- \
  "Modules make audit leaves out (devkit.toml):" "  my.app:mod: test data only" "beyond the 1 accepted"
one_module mod_plugin '' "$(build "$(dc '<skip>True</skip>')")"
judged "a module whose plugin-level <skip> is true in any case skips, and an entry accepts it" 0 "$(entry my.app:mod)" mod_plugin -- "my.app:mod: why not"
judged "a module whose plugin-level <skip> is true fails without an entry" 1 "" mod_plugin -- "ERROR: module my.app:mod skips"
one_module mod_skip_attr '' "$(build "$(dc '<skip xmlns="urn:x">false</skip>')")"
judged "a module's <skip> with an attribute skips: its value is not read" 1 "" mod_skip_attr -- "ERROR: module my.app:mod skips"
one_module mod_skip_nbsp '' "$(build "$(dc "<skip>true${nbsp}</skip>")")"
judged "a module's <skip> that is not the default skips, a U+00A0 after true included" 1 "" mod_skip_nbsp -- "ERROR: module my.app:mod skips"
one_module mod_skip_twice '' "$(build "$(dc '<skip>false</skip><skip>true</skip>')")"
judged "a module's doubled <skip> skips when any of them does" 1 "" mod_skip_twice -- "ERROR: module my.app:mod skips"
one_module mod_cli '' "$(build "$(dc '' "$(execution default-cli '<skip>true</skip>')")")"
judged "a module's default-cli <skip> is not read (isConfiguredToSkip reads the plugin level)" 0 "" mod_cli -- "Audit setup"
one_module mod_managed '' "$(build '' "$(dc '<skip>true</skip>')")"
judged "a module's <skip> in pluginManagement alone is not read" 0 "" mod_managed -- "Audit setup"
one_module mod_false "$SKIPOFF"
judged "a module whose property is false does not skip" 0 "" mod_false -- "Audit setup"
judged "an entry for a module that does not skip is stale" 1 "$(entry my.app:mod)" mod_false -- \
  "ERROR: stale [[java.audit.skipped]] entry, module my.app:mod does not skip dependency-check" "To fix: remove the stale entries from devkit.toml."
judged "an entry for a module of no build is stale" 1 "$(entry my.app:gone)" mod_false -- \
  "ERROR: stale [[java.audit.skipped]] entry, module my.app:gone names no module of the build"
judged "an entry for a single-project build's module is stale" 1 "$(entry my.app:gone)" clean -- "module my.app:gone names no module of the build"
judged "an unaccepted module and a stale entry are both reported, one To fix line each kind" 1 "$(entry my.app:gone)" mod_prop -- \
  "ERROR: module my.app:mod skips" "ERROR: stale [[java.audit.skipped]] entry" "To fix: audit the module, or accept its skip with a [[java.audit.skipped]] entry (module, reason) in devkit.toml (.devkit/docs/contract.md, \"make audit\"); remove the stale entries from devkit.toml."

# which modules the plugin collects (AggregateMojo.getDescendants): the left-out ones fail, and no entry accepts them
CORE=$(rec core my.app:core $ROOT "$SKIP")
left_out() { # PARENT: the message of a module sub whose parent is PARENT and which nothing audited lists
  printf 'ERROR: module my.app:sub does not skip dependency-check, but make audit leaves it out: its parent %s is neither the root nor an audited module, and no audited module lists its directory in <modules>; no entry accepts it' "$1"
}
reactor flat "$(rec . $ROOT '' "$(mods core leaf)")" "$CORE" "$(rec leaf my.app:leaf my.app:core "$SKIPOFF")"
judged "a module whose parent skips passes when the root lists it" 0 "$(entry my.app:core)" flat -- "beyond the 1 accepted"
judged "an entry cannot accept the module the plugin does audit" 1 "$(entry my.app:core)
$(entry my.app:leaf)" flat -- "stale [[java.audit.skipped]] entry, module my.app:leaf does not skip"
reactor nested "$(rec . $ROOT '' "$(mods core)")" "$(rec core my.app:core $ROOT "$SKIP$(mods sub)")" "$(rec core/sub my.app:sub my.app:core)"
judged "a module under a skipped lister, whose parent is that skipped module, is left out: fails, saying why" 1 "$(entry my.app:core)" nested -- \
  "$(left_out my.app:core)" "To fix: move the skip into the modules that need it, or list the modules left out by their directory in <modules> of the root or of an audited module" "!ERROR: module my.app:core skips"
judged "an entry cannot accept a left-out module" 1 "$(entry my.app:core)
$(entry my.app:sub)" nested -- "$(left_out my.app:core)" "stale [[java.audit.skipped]] entry, module my.app:sub does not skip dependency-check"
reactor nested_root "$(rec . $ROOT '' "$(mods core)")" "$(rec core my.app:core $ROOT "$SKIP$(mods sub)")" "$(rec core/sub my.app:sub $ROOT)"
judged "a module under a skipped lister whose parent is the root passes" 0 "$(entry my.app:core)" nested_root -- "beyond the 1 accepted"
reactor nested_out "$(rec . $ROOT '' "$(mods core)")" "$(rec core my.app:core $ROOT "$SKIP$(mods sub)")" "$(rec core/sub my.app:sub my.other:agg)"
judged "a module under a skipped lister whose parent is outside the reactor is left out" 1 "$(entry my.app:core)" nested_out -- "$(left_out my.other:agg)"
reactor nested_none "$(rec . $ROOT '' "$(mods core)")" "$(rec core my.app:core $ROOT "$SKIP$(mods sub)")" "$(rec core/sub my.app:sub '')"
judged "a module with no parent, under a skipped lister, is left out, saying it has none" 1 "$(entry my.app:core)" nested_none -- \
  "ERROR: module my.app:sub does not skip dependency-check, but make audit leaves it out: it has no parent, and no audited module lists its directory in <modules>"
reactor listed_by_collected "$(rec . $ROOT '' "$(mods a)")" "$(rec a my.app:a $ROOT "$(mods b)")" "$(rec a/b my.app:sub my.other:agg)"
judged "a module a collected module lists passes, whatever its parent" 0 "" listed_by_collected -- "Audit setup"
reactor grandchild "$(rec . $ROOT '' "$(mods a s)")" "$(rec a my.app:a $ROOT)" "$(rec s my.app:s $ROOT "$SKIP$(mods b c)")" \
  "$(rec s/b my.app:b my.app:a)" "$(rec s/c my.app:c my.app:b)"
judged "a grandchild through a collected module passes, though only a skipped module lists it" 0 "$(entry my.app:s)" grandchild -- "beyond the 1 accepted"
# the plugin's passes follow the order of the effective POM, which is the reactor's: b (listed by a) precedes a in the file
reactor order_late "$(rec . $ROOT '' "$(mods s)")" "$(rec s/a/b my.app:b my.other:agg)" "$(rec s my.app:s $ROOT "$SKIP$(mods a)")" "$(rec s/a my.app:a $ROOT "$(mods b)")"
judged "one pass: with nothing collected at first, a module a collected one lists, but before it in the file, is left out" 1 "$(entry my.app:s)" order_late -- \
  "ERROR: module my.app:b does not skip dependency-check, but make audit leaves it out: its parent my.other:agg is neither the root nor"
reactor order_early "$(rec . $ROOT '' "$(mods s)")" "$(rec s my.app:s $ROOT "$SKIP$(mods a)")" "$(rec s/a my.app:a $ROOT "$(mods b)")" "$(rec s/a/b my.app:b my.other:agg)"
judged "the same modules with the lister first in the file: the pass collects both" 0 "$(entry my.app:s)" order_early -- "beyond the 1 accepted"
reactor order_again "$(rec . $ROOT '' "$(mods x s)")" "$(rec x my.app:x $ROOT)" "$(rec s my.app:s $ROOT "$SKIP$(mods c b a)")" \
  "$(rec s/c my.app:c my.app:b)" "$(rec s/b my.app:b my.app:a)" "$(rec s/a my.app:a $ROOT)"
judged "another pass runs while the last one added something and the set began non-empty: a chain against the file's order is collected" 0 "$(entry my.app:s)" order_again -- "beyond the 1 accepted"
reactor pom_path "$(rec . $ROOT '' "$(mods core)")" "$(rec core my.app:core $ROOT "$SKIP$(mods sub/pom.xml)")" "$(rec core/sub my.app:sub my.other:agg)"
judged "a module a skipped lister names by its pom file is not listed for the plugin: left out with a parent outside" 1 "$(entry my.app:core)" pom_path -- "$(left_out my.other:agg)"
reactor pom_path_root "$(rec . $ROOT '' "$(mods core)")" "$(rec core my.app:core $ROOT "$SKIP$(mods sub/pom.xml)")" "$(rec core/sub my.app:sub $ROOT)"
judged "a module named by its pom file passes when its parent is the root" 0 "$(entry my.app:core)" pom_path_root -- "beyond the 1 accepted"
reactor pom_path_only "$(rec . $ROOT '' "$(mods core/pom.xml)")" "$(rec core my.app:core my.other:agg)"
judged "a root's pom-file entry does not list the module for the plugin" 1 "" pom_path_only -- "ERROR: module my.app:core does not skip dependency-check, but make audit leaves it out"
reactor dotdot "$(rec . $ROOT '' "$(mods a/../core)")" "$(rec core my.app:core my.other:agg)" "$(rec a my.app:a $ROOT)"
judged "a '..' in an entry is resolved: it lists the module by its directory" 0 "" dotdot -- "Audit setup"
reactor slash "$(rec . $ROOT '' "$(mods core/)")" "$(rec core my.app:core my.other:agg)"
judged "a trailing slash in an entry is no difference" 0 "" slash -- "Audit setup"
reactor linked "$(rec . $ROOT '' "$(mods link)")" "$(rec link my.app:core my.other:agg)"
mv "$work/linked.d/link" "$work/linked.d/real" && ln -s real "$work/linked.d/link"
judged "a module listed through a symbolic link is not listed: the canonical path differs from its directory, so it is left out" 1 "" linked -- \
  "ERROR: module my.app:core does not skip dependency-check, but make audit leaves it out"
reactor sibling "$(rec . $ROOT '' "$(mods mod other)")" "$(rec mod my.app:mod $ROOT "$SKIP")" "$(rec other my.app:other $ROOT)"
judged "a sibling of a skipped module is audited" 0 "$(entry my.app:mod)" sibling -- "beyond the 1 accepted"
reactor root_skip_child "$(rec . $ROOT '' "$SKIP$(mods child)")" "$(rec child my.app:child $ROOT "$SKIPOFF")"
judged "a module that resets the root's property is audited: only the root fails" 1 "" root_skip_child -- "sets the property dependency-check.skip" "!my.app:child"
reactor skip_both "$(rec . $ROOT '' "$(mods core leaf)")" "$CORE" "$(rec leaf my.app:leaf my.app:core "$SKIP")"
judged "a module that skips beside a skipped parent is an accepted skip" 0 "$(entry my.app:core)
$(entry my.app:leaf)" skip_both -- "beyond the 2 accepted"
reactor nothing_skips "$(rec . $ROOT '' "$(mods x)")" "$(rec x my.app:x my.other:agg)" "$(rec y my.app:y my.other:agg)"
judged "a module left out although nothing skips is named, with both ways out" 1 "" nothing_skips -- \
  "ERROR: module my.app:y does not skip dependency-check, but make audit leaves it out: its parent my.other:agg is neither" \
  "or list the modules left out by their directory in <modules> of the root or of an audited module"

# which project is the root, and where a project lies: from the poms on disk, by the names written in them
# disk_root NAME [MODULES]: the root pom of reactor NAME again, with the MODULES (<module> elements)
disk_root() { disk_pom $ROOT "${2-}" >"$work/$1.d/pom.xml"; }
reactor root_second "$(rec x my.app:x $ROOT)" "$(rec . $ROOT '' "$(mods x)" "$(build "$(dc '<failOnError>false</failOnError>')")")"
judged "a root that is not the first project is found by its pom, and its settings are judged" 1 "" root_second -- \
  "ERROR: the root module $ROOT sets failOnError to 'false'" "!module my.app:x"
reactor two_roots "$(rec . $ROOT '')" "$(rec . my.app:twin $ROOT)"
judged "a second pom file in the root's directory is a module like another: the root is ./pom.xml itself" 0 "" two_roots -- "Audit setup"
# shellcheck disable=SC2016 # a literal ${ in a coordinate
disk_pom 'my.app:${a}' '<module>pom-1.xml</module>' >"$work/two_roots.d/pom.xml"
judged "a root pom whose names stand for another project's too matches both: fails, naming the poms" 1 "" two_roots -- \
  "ERROR: module my.app:twin matches several poms of the project by the names written in them: pom.xml, pom-1.xml"
reactor wild "$(rec . $ROOT '' "$(mods x)")" "$(rec x my.app:x_2 $ROOT)"
# shellcheck disable=SC2016
disk_pom 'my.app:x_${v}' >"$work/wild.d/x/pom.xml"
judged "a \${...} in a pom's artifactId stands for any text, the rest is literal: x_\${v} is x_2" 0 "" wild -- "Audit setup"
# shellcheck disable=SC2016
disk_pom '${g}:x_2' >"$work/wild.d/x/pom.xml"
judged "a \${...} that is a pom's whole groupId stands for any group" 0 "" wild -- "Audit setup"
# shellcheck disable=SC2016
disk_pom 'my.app:x-${v}' >"$work/wild.d/x/pom.xml"
judged "the literal part has to match: x-\${v} is not x_2, so the module matches no pom" 1 "" wild -- \
  "ERROR: module my.app:x_2 matches no pom of the project by its groupId and artifactId, so make audit cannot tell which directory it is."
disk_pom 'other:x_2' >"$work/wild.d/x/pom.xml"
judged "the groupId has to match as well" 1 "" wild -- "ERROR: module my.app:x_2 matches no pom"
reactor beside_wild "$(rec . $ROOT '' "$(mods a b)")" "$(rec a my.app:foo_2.13 $ROOT)" "$(rec b my.app:foo-bar $ROOT)"
# shellcheck disable=SC2016
disk_pom 'my.app:foo_${v}' >"$work/beside_wild.d/a/pom.xml"
judged "foo_\${v} beside foo-bar: each project matches its own pom only" 0 "" beside_wild -- "Audit setup"
reactor stand_for "$(rec . $ROOT '' "$(mods x y)")" "$(rec x my.app:x $ROOT)" "$(rec y my.app:y $ROOT)"
# shellcheck disable=SC2016
disk_pom 'my.app:${p}x' >"$work/stand_for.d/y/pom.xml"
judged "two poms that can stand for one project fail: the project matches several, their locations named" 1 "" stand_for -- \
  "ERROR: module my.app:x matches several poms of the project by the names written in them: x/pom.xml, y/pom.xml"
reactor one_pom "$(rec . $ROOT '' "$(mods x)")" "$(rec x my.app:x_1 $ROOT)" "$(rec x my.app:x_2 $ROOT)"
# shellcheck disable=SC2016
disk_pom 'my.app:x_${v}' >"$work/one_pom.d/x/pom.xml"
rm "$work/one_pom.d/x/pom-1.xml"
disk_root one_pom '<module>x</module>'
judged "two projects that match one pom fail, naming both" 1 "" one_pom -- "ERROR: modules my.app:x_1 and my.app:x_2 both match x/pom.xml"
# the reproduced bypass: m claims core's directory by <scriptSourceDirectory>, and a pom there can stand for m's name
reactor claim "$(rec . $ROOT '' "$(mods m core)")" \
  "$(rec m my.app:m $ROOT "$SKIP" "<scriptSourceDirectory>$work/claim.d/core/src/main/scripts</scriptSourceDirectory>")" "$(rec core my.app:core $ROOT)"
# shellcheck disable=SC2016
disk_pom 'my.app:m${decoy.id}' >"$work/claim.d/core/pom.xml"
judged "a module that sets <scriptSourceDirectory> to another's directory, with a pom there standing for its name, matches two poms" 1 "$(entry my.app:m)" claim -- \
  "ERROR: module my.app:m matches several poms of the project by the names written in them: m/pom.xml, core/pom.xml"
reactor claim_free "$(rec . $ROOT '' "$(mods m)")" "$(rec m my.app:m $ROOT "$SKIP" "<scriptSourceDirectory>$work/claim_free.d/core</scriptSourceDirectory>")"
judged "a module may set <scriptSourceDirectory>: it is read for nothing, and the module is judged where its pom is" 1 "" claim_free -- "ERROR: module my.app:m skips"
judged "the same module, once an entry accepts its skip, passes" 0 "$(entry my.app:m)" claim_free -- "beyond the 1 accepted"
# the second variant: an alias pom of m's names in a profile that is never active
reactor alias "$(rec . $ROOT '' "$(mods m)")" "$(rec m my.app:m $ROOT "$SKIP")"
mkdir "$work/alias.d/alias"
disk_pom my.app:m >"$work/alias.d/alias/pom.xml"
printf '<project><groupId>my.app</groupId><artifactId>root</artifactId><modules><module>m</module></modules><profiles><profile><id>p</id><modules><module>alias</module></modules></profile></profiles></project>\n' >"$work/alias.d/pom.xml"
judged "an alias pom of a module's names in a profile fails: the module matches two poms" 1 "$(entry my.app:m)" alias -- \
  "ERROR: module my.app:m matches several poms of the project by the names written in them: m/pom.xml, alias/pom.xml"
# a groupId inherited from a parent in a repository is that pom's own, which the <parent> need not name: m is other:m, and the
# pom that names other:m literally must not be taken for it
reactor inherited "$(rec . $ROOT '' "$(mods m d)")" "$(rec m other:m acme:p)" "$(rec d my.app:d $ROOT)"
printf '<project><parent><groupId>acme</groupId><artifactId>p</artifactId><version>1</version><relativePath/></parent><artifactId>m</artifactId></project>\n' \
  >"$work/inherited.d/m/pom.xml"
judged "a groupId inherited from a parent in a repository stands for any: the module matches its own pom" 0 "" inherited -- "Audit setup"
disk_pom other:m >"$work/inherited.d/d/pom-b.xml"
disk_root inherited '<module>m</module><module>d</module><module>d/pom-b.xml</module>'
judged "a pom that names the inherited groupId literally is no way past the module's own pom: it matches both" 1 "" inherited -- \
  "ERROR: module other:m matches several poms of the project by the names written in them: m/pom.xml, d/pom-b.xml"
# a parent read in the project gives the groupId it writes, so modules of one artifactId in two groups stay apart
reactor groups "$(rec . $ROOT '' "$(mods a b)")" "$(rec a one:a $ROOT "$(mods api)")" "$(rec b two:b $ROOT "$(mods api)")" \
  "$(rec a/api one:api one:a)" "$(rec b/api two:api two:b)"
for dir in a b; do
  group=$([[ $dir == a ]] && echo one || echo two)
  printf '<project><groupId>%s</groupId><artifactId>%s</artifactId><version>1</version><modules><module>api</module></modules></project>\n' "$group" $dir >"$work/groups.d/$dir/pom.xml"
  printf '<project><parent><groupId>%s</groupId><artifactId>%s</artifactId><version>1</version></parent><artifactId>api</artifactId></project>\n' "$group" $dir >"$work/groups.d/$dir/api/pom.xml"
done
disk_root groups '<module>a</module><module>b</module>'
judged "modules of one artifactId that inherit two groupIds from parents in the project match their own poms" 0 "" groups -- "Audit setup"
# the plugin compares a parent's version too: agg:9 from a repository is not the audited agg
reactor parent_version "$(rec . $ROOT '' "$(mods agg x/pom-1.xml)")" "$(rec agg my.app:agg $ROOT '<version>1</version>')" "$(rec x my.app:x my.app:agg)"
judged "a module whose parent has an audited module's names, but not its version, is left out" 1 "" parent_version -- \
  "ERROR: module my.app:x does not skip dependency-check, but make audit leaves it out: its parent my.app:agg is neither"
sed -i 's|<artifactId>agg</artifactId></parent>|<artifactId>agg</artifactId><version>1</version></parent>|' "$work/parent_version.xml"
judged "the same module passes with the version" 0 "" parent_version -- "Audit setup"
reactor ghost "$(rec . $ROOT '' "$(mods x)")" "$(rec x my.app:x $ROOT)"
rm "$work/ghost.d/x/pom.xml"
disk_root ghost
judged "a module without a pom.xml matches no pom" 1 "" ghost -- "ERROR: module my.app:x matches no pom of the project"
reactor twins "$(rec . $ROOT '' "$(mods x y)")" "$(rec x my.app:x $ROOT)" "$(rec y my.app:x $ROOT)"
judged "two projects of one groupId:artifactId fail, naming it" 1 "" twins -- "ERROR: the effective POM holds two projects named my.app:x" "give one another artifactId" "!dependency-check's report"
reactor twin_versions "$(rec . $ROOT '' "$(mods x)")" "$(rec x my.app:x $ROOT)" "$(rec x my.app:x $ROOT "$SKIP")"
judged "a twin that skips is no way past an entry for the first: fails as a twin" 1 "$(entry my.app:x)" twin_versions -- "ERROR: the effective POM holds two projects named my.app:x"
reactor no_root "$(rec x my.app:x '')"
judged "a reactor in which no project is ./pom.xml fails" 1 "" no_root -- "ERROR: no project of the effective POM is ./pom.xml"
pom foreign "$(project my.app:foreign)"
judged "a single project that is no pom of the build fails: a foreign <artifact> is no root" 1 "" foreign -- "ERROR: module my.app:foreign matches no pom of the project"
reactor beside "$(rec . $ROOT '' "$(mods core core2)")" "$(rec core my.app:core $ROOT "$SKIP")" "$(rec core2 my.app:core2 $ROOT)"
judged "modules in separate directories beside the root pass" 0 "$(entry my.app:core)" beside -- "beyond the 1 accepted"
reactor same_dir "$(rec . $ROOT '' "$(mods core core/pom-b.xml)")" "$(rec core my.app:core $ROOT)" "$(rec core my.app:core-b $ROOT)"
judged "two modules in one directory (modules that are pom files beside each other) are fine" 0 "" same_dir -- "Audit setup"

# the file
printf '' >"$work/empty.xml"
printf 'not xml at all' >"$work/garbage.xml"
printf '<project xmlns="%s"><groupId>x</groupId>' "$NS" >"$work/truncated.xml"
printf '<project><groupId>x</groupId><artifactId>y</artifactId></project>' >"$work/nons.xml"
printf '<projects></projects>' >"$work/noprojects.xml"
printf '<projects xmlns="%s">%s</projects>' "$NS" "$(project $ROOT)" >"$work/nsprojects.xml"
printf '<settings xmlns="%s"></settings>' "$NS" >"$work/settings.xml"
printf '<projects xmlns="%s"><extra/></projects>' "$NS" >"$work/extra.xml"
printf '<project xmlns="%s"><artifactId>y</artifactId></project>' "$NS" >"$work/nogroup.xml"
printf '<project xmlns="%s"><groupId>g</groupId><artifactId>a</artifactId><parent><groupId>g</groupId></parent></project>' "$NS" >"$work/badparent.xml"
for name in empty garbage truncated; do
  judged "an effective POM that is $name fails with an ERROR line" 1 "" $name -- "ERROR: devkit cannot read the effective POM Maven wrote (" "see Maven's output above."
done
expect "a missing effective POM fails with an ERROR line" 1 "" -- check-poms "$work/missing.xml" -- "ERROR: devkit cannot read the effective POM Maven wrote ("
judged "a <projects> with an xmlns attribute is read too" 0 "" nsprojects -- "Audit setup"
judged "a project without the POM namespace is read as written: namespaces are no part of a tag" 1 "" nons -- "ERROR: module x:y matches no pom of the project"
for name in noprojects settings extra; do
  judged "an effective POM that is '$name' fails as unexpected" 1 "" $name -- "ERROR: the effective POM is not a project or a list of projects; its format changed under devkit."
done
for name in nogroup badparent; do
  judged "a project without a groupId or artifactId ($name) fails" 1 "" $name -- "holds a project or parent without a groupId or artifactId; its format changed under devkit."
done
reactor ctrl "$(rec . $ROOT '' "$(mods a)")" "$(rec a "my.app:a"$'\t'"b" $ROOT "$SKIP")"
judged "a name from the POM is printed with its control characters escaped" 1 "" ctrl -- 'module my.app:a\tb skips'

# [[java.audit.accepted]] entries
acc() { printf '[[java.audit.accepted]]\npackage = "%s"\nid = "%s"\nreason = "%s"\n' "$1" "$2" "${3-why not}"; }
expect "check-config accepts an accepted entry" 0 "$(acc lib:x GHSA-aaaa-bbbb-cccc)" -- check-config -- "0 skipped modules accepted."
expect "check-config rejects a package that is no groupId:artifactId" 1 "$(acc lib GHSA-aaaa-bbbb-cccc)" -- check-config -- "entry 1: package must be groupId:artifactId, not 'lib'."
expect "check-config rejects an id that is no advisory id" 1 "$(acc lib:x nope)" -- check-config -- "entry 1 (lib:x): id must be an advisory id such as GHSA-xxxx-xxxx-xxxx or CVE-2026-1, not 'nope'."
expect "check-config rejects a blank accepted reason" 1 "$(acc lib:x CVE-2026-1 ' ')" -- check-config -- "entry 1 (CVE-2026-1 on lib:x) needs a reason saying why the advisory is accepted."
expect "check-config rejects a missing id" 1 '[[java.audit.accepted]]
package = "lib:x"
reason = "r"' -- check-config -- "[[java.audit.accepted]] in devkit.toml entry 1 sets no id; it needs package, id and reason."
expect "check-config rejects an unknown accepted key" 1 '[[java.audit.accepted]]
package = "lib:x"
id = "CVE-2026-1"
reason = "r"
until = "x"' -- check-config -- "entry 1 sets unknown key(s) until; it reads only package, id and reason."
expect "check-config rejects accepted that is not an array of tables" 1 '[java.audit]
accepted = "x"' -- check-config -- "[[java.audit.accepted]] in devkit.toml must be an array of tables, each with package, id and reason, e.g."
expect "check-config rejects an advisory accepted twice, whatever its case" 1 "$(acc lib:x CVE-2026-1)
$(acc lib:x cve-2026-1)" -- check-config -- "accepts cve-2026-1 on lib:x twice (entries 1 and 2); remove one."
expect "check-config takes a package exactly: another case is another package" 0 "$(acc lib:x CVE-2026-1)
$(acc lib:X CVE-2026-1)" -- check-config -- "0 skipped modules accepted."

# excluded, check-db
expect "excluded lists the artifactIds, sorted and once" 0 "$(entry my.app:b)
$(entry my.app:a)
$(entry other:a)" -- excluded -- "a,b"
expect "excluded is empty without entries" 0 "" -- excluded -- "!:"
expect "excluded fails on a bad entry" 1 "$(entry my.app:a)
$(entry my.app:a)" -- excluded -- "twice"
python3 -I -c "
import sys, zipfile
with zipfile.ZipFile(sys.argv[1] + '/good.zip', 'w') as z: z.writestr('x.json', '{}')
zipfile.ZipFile(sys.argv[1] + '/empty.zip', 'w').close()
" "$work"
printf 'not a zip' >"$work/bad.zip"
expect "check-db accepts a zip with an entry" 0 "" -- check-db "$work/good.zip" --
expect "check-db fails an empty zip" 2 "" -- check-db "$work/empty.zip" -- "ERROR: the OSV database is an empty zip archive."
expect "check-db fails a file that is no zip" 2 "" -- check-db "$work/bad.zip" -- "ERROR: the OSV database is no zip archive"
expect "check-db fails a missing file" 2 "" -- check-db "$work/none.zip" -- "ERROR: the OSV database is no zip archive"

# judge: an effective POM (the root my.app:root and its modules), an SBOM and osv-scanner's report
OUT=$work/out.xml
# osvreactor NAME CVSS [DIR GA]...: the root, which sets failBuildOnCVSS to CVSS (not at all when empty), and the modules
osvreactor() {
  local name=$1 cvss=$2 records=() listed=()
  shift 2
  while (($#)); do records+=("$(rec "$1" "$2" $ROOT)") && listed+=("$1") && shift 2; done
  reactor "$name" "$(rec . $ROOT '' "$(mods ${listed[@]+"${listed[@]}"})" "$(build "$(dc "${cvss:+<failBuildOnCVSS>$cvss</failBuildOnCVSS>}")")")" ${records[@]+"${records[@]}"}
}
osvreactor osv0 "" a my.app:a
osvreactor osv_one ""
# sbom FILE G:A:V...: the root in metadata.component, the others as components (G:A:V:CLASSIFIER adds a classifier to the purl)
sbom() {
  python3 -I - "$@" <<'EOF'
import json, sys
def comp(spec):
    g, a, v, *c = spec.split(":")
    return {"type": "library", "group": g, "name": a, "version": v, "purl": f"pkg:maven/{g}/{a}@{v}?{'classifier=' + c[0] + '&' if c else ''}type=jar"}
doc = {"bomFormat": "CycloneDX", "metadata": {"component": {"group": "my.app", "name": "root", "version": "1", "purl": "pkg:maven/my.app/root@1?type=pom"}},
       "components": [comp(spec) for spec in sys.argv[2:]]}
open(sys.argv[1], "w").write(json.dumps(doc))
EOF
}
# report FILE SPEC...: osv-scanner's JSON; a SPEC is G:A:V, or G:A:V=IDS/ALIASES/SCORE (comma separated lists; an empty SCORE is unscored;
# several groups of one package are joined with ;)
report() {
  python3 -I - "$@" <<'EOF'
import json, sys
packages = []
for spec in sys.argv[2:]:
    head, _, groups = spec.partition("=")
    g, a, v = head.split(":")
    package = {"package": {"name": f"{g}:{a}", "version": v, "ecosystem": "Maven", "purl": f"pkg:maven/{g}/{a}@{v}?type=jar"}}
    for group in filter(None, groups.split(";")):
        ids, aliases, score = group.split("/")
        package.setdefault("vulnerabilities", []).extend({"id": i, "aliases": aliases.split(",")} for i in ids.split(","))
        package.setdefault("groups", []).append({"ids": ids.split(","), "aliases": sorted({*ids.split(","), *aliases.split(",")}), "max_severity": score})
    packages.append(package)
open(sys.argv[1], "w").write(json.dumps({"results": [{"source": {"path": "bom.cdx.json", "type": "sbom"}, "packages": packages}]}))
EOF
}
# osv LABEL WANT-RC TOML OSV-RC -- WANT-TEXT...: judge the reactor $EFF (osv0) with the SBOM $SB, the report $RP and the project's
# suppressions $PJ, which write $OUT
osv() {
  local label=$1 want=$2 toml=$3 rc=$4
  shift 5
  CWD=$work/${EFF:-osv0}.d expect "$label" "$want" "$toml" -- judge "$work/${EFF:-osv0}.xml" "${SB:-$work/sb.json}" "$rc" "${RP:-$work/rp.json}" "${PJ-}" "$OUT" -- "$@"
}
# out LABEL TEXT: $OUT holds TEXT; out_not LABEL TEXT: it does not
out() { if [[ $(<"$OUT") == *"$2"* ]]; then echo "PASS $1"; else printf 'FAIL %s: no %s in:\n%s\n' "$1" "$2" "$(<"$OUT")"; fails=$((fails + 1)); fi; }
out_not() { if [[ $(<"$OUT") != *"$2"* ]]; then echo "PASS $1"; else printf 'FAIL %s: %s in:\n%s\n' "$1" "$2" "$(<"$OUT")"; fails=$((fails + 1)); fi; }
GHSA='GHSA-aaaa-bbbb-cccc'
sbom "$work/sb.json" my.app:a:1 lib:x:1.0 lib:y:2.0
report "$work/rp.json" my.app:a:1 lib:x:1.0 lib:y:2.0
osv "a clean run passes and counts the matched packages" 0 "" 0 -- "OSV: 2 packages matched, no finding at or above failBuildOnCVSS 0 beyond the 0 accepted (0 below it)."
out "a clean run writes an empty suppression file in namespace 1.3" '<suppressions xmlns="https://jeremylong.github.io/DependencyCheck/dependency-suppression.1.3.xsd">'
out_not "a clean run writes no rule" "<suppress "
sbom "$work/sb1.json" my.app:a:1 lib:x:1.0
report "$work/rp1.json" my.app:a:1 lib:x:1.0
SB=$work/sb1.json RP=$work/rp1.json osv "a package is counted in the singular" 0 "" 0 -- "OSV: 1 package matched"
sbom "$work/sbnomod.json" lib:x:1.0
SB=$work/sbnomod.json osv "a module of the effective POM the SBOM lacks cannot be judged" 2 "" 0 -- "ERROR: the SBOM lacks the module my.app:a of the build" "The OSV check was not made."

# findings and entries
report "$work/rpf.json" my.app:a:1 "lib:x:1.0=$GHSA/CVE-2026-1/7.5" lib:y:2.0
RP=$work/rpf.json
osv "a finding no entry accepts fails, with its ids, aliases and score" 1 "" 1 -- \
  "ERROR: lib:x 1.0: $GHSA (aliases CVE-2026-1; score 7.5): OSV finding at or above failBuildOnCVSS 0, not accepted in devkit.toml" "To fix: upgrade the package, or accept the advisory with an [[java.audit.accepted]] entry"
osv "an entry by CVE alias, in any case, accepts the group and is listed with its reason" 0 "$(acc lib:x cve-2026-1 'not reachable')" 1 -- \
  "Accepted OSV advisories (devkit.toml):" "  lib:x 1.0: $GHSA (aliases CVE-2026-1; score 7.5): not reachable" "OSV: 2 packages matched, no finding at or above failBuildOnCVSS 0 beyond the 1 accepted"
out "an accepted finding is suppressed for its CVE" '<suppress base="true"><packageUrl>pkg:maven/lib/x@1.0</packageUrl><cve>CVE-2026-1</cve></suppress>'
out "an accepted finding is suppressed for its other id" "<suppress base=\"true\"><packageUrl>pkg:maven/lib/x@1.0</packageUrl><vulnerabilityName>$GHSA</vulnerabilityName></suppress>"
out_not "no rule names a package that was not accepted" "lib/y"
osv "an entry by the advisory's own id accepts it too" 0 "$(acc lib:x "$GHSA")" 1 -- "1 accepted"
osv "an entry of another package does not accept it" 1 "$(acc lib:y "$GHSA")" 1 -- "ERROR: lib:x 1.0" "ERROR: stale [[java.audit.accepted]] entry, no OSV finding of the build matches: $GHSA on lib:y"
osv "a package is compared exactly: another case is another package" 1 "$(acc lib:X "$GHSA")" 1 -- "not accepted in devkit.toml" "stale"
osv "an entry for no finding is stale" 1 "$(acc lib:x "$GHSA")
$(acc lib:y CVE-2026-9)" 1 -- "ERROR: stale [[java.audit.accepted]] entry, no OSV finding of the build matches: CVE-2026-9 on lib:y" "To fix: remove the stale entries from devkit.toml."
osv "a finding two entries accept fails" 1 "$(acc lib:x "$GHSA")
$(acc lib:x CVE-2026-1)" 1 -- "ERROR: lib:x 1.0: $GHSA (aliases CVE-2026-1; score 7.5) is accepted by 2 entries ($GHSA, CVE-2026-1); keep one" "To fix: keep one [[java.audit.accepted]] entry per finding."
osv "an invalid entry fails the judgement as the config does" 1 "$(acc lib:x nope)" 1 -- "id must be an advisory id"
report "$work/rp2.json" my.app:a:1 "lib:x:1.0=$GHSA/CVE-2026-1/7.5;GHSA-dddd-eeee-ffff/CVE-2026-2/4.0" lib:y:2.0
RP=$work/rp2.json osv "an entry accepts one group of a package and not the other" 1 "$(acc lib:x CVE-2026-1)" 1 -- "GHSA-dddd-eeee-ffff (aliases CVE-2026-2; score 4)" "!$GHSA ("
# one advisory on two versions of a package is two findings and two rules
sbom "$work/sbv.json" my.app:a:1 lib:x:1.0 lib:x:1.1
report "$work/rpv.json" my.app:a:1 "lib:x:1.0=$GHSA/CVE-2026-1/7.5" "lib:x:1.1=$GHSA/CVE-2026-1/7.5"
SB=$work/sbv.json RP=$work/rpv.json osv "an entry accepts the advisory on every version" 0 "$(acc lib:x CVE-2026-1)" 1 -- "lib:x 1.0" "lib:x 1.1" "2 packages matched"
out "a rule names version 1.0" "<packageUrl>pkg:maven/lib/x@1.0</packageUrl>"
out "a rule names version 1.1" "<packageUrl>pkg:maven/lib/x@1.1</packageUrl>"
# a classifier makes no other package: the rule has no qualifier
sbom "$work/sbc.json" my.app:a:1 lib:x:1.0 lib:x:1.0:sources
SB=$work/sbc.json osv "a component with a classifier is the same package" 0 "$(acc lib:x CVE-2026-1)" 1 -- "1 package matched"
out_not "a rule carries no purl qualifier" "@1.0?"
# a vulnerability in no group is a finding without a score
python3 -I -c "
import json, sys
d = json.load(open(sys.argv[1]))
for r in d['results']:
    for p in r['packages']:
        p.pop('groups', None)
json.dump(d, open(sys.argv[2], 'w'))
" "$work/rpf.json" "$work/rpg.json"
RP=$work/rpg.json osv "a vulnerability in no group fails, with no score" 1 "" 1 -- "ERROR: lib:x 1.0: $GHSA (aliases CVE-2026-1; no score)"
# a finding on a module of the build is a finding like any other
report "$work/rpo.json" "my.app:a:1=$GHSA/CVE-2026-1/9" lib:x:1.0 lib:y:2.0
RP=$work/rpo.json osv "a finding on a module of the build is a finding" 1 "" 1 -- "ERROR: my.app:a 1: $GHSA"
RP=$work/rpf.json

# the threshold: failBuildOnCVSS of the root's effective configuration; a score at or above it fails
report "$work/rpt.json" my.app:a:1 "lib:x:1.0=$GHSA/CVE-2026-1/7.0" lib:y:2.0
for case in "7.0|1|failBuildOnCVSS 7" "7.1|0|1 below it" "6.9|1|failBuildOnCVSS 6.9" "7|1|failBuildOnCVSS 7" " 7 |1|failBuildOnCVSS 7" "0|1|failBuildOnCVSS 0" \
  "|1|failBuildOnCVSS 0" "10|0|1 below it" "11|0|1 below it" "7.0f|1|failBuildOnCVSS 7" "7e0|1|failBuildOnCVSS 7"; do
  IFS='|' read -r threshold want text <<<"$case"
  osvreactor osv_t "$threshold" a my.app:a
  EFF=osv_t RP=$work/rpt.json osv "threshold '$threshold': a finding scored 7.0 exits $want" "$want" "" 1 -- "$text"
done
report "$work/rptf.json" my.app:a:1 "lib:x:1.0=$GHSA/CVE-2026-1/7" lib:y:2.0
osvreactor osv_t 7.00000001 a my.app:a
EFF=osv_t RP=$work/rptf.json osv "scores and threshold are floats: a threshold a float cannot tell from the score is met" 1 "" 1 -- "ERROR: lib:x 1.0"
# 7.1 is no exact binary fraction: threshold and score are both floats, so they are equal
report "$work/rpt2.json" my.app:a:1 "lib:x:1.0=$GHSA/CVE-2026-1/7.1" lib:y:2.0
osvreactor osv_t 7.1 a my.app:a
EFF=osv_t RP=$work/rpt2.json osv "a score equal to a threshold that is no exact binary fraction fails" 1 "" 1 -- "failBuildOnCVSS 7.1"
report "$work/rpt3.json" my.app:a:1 "lib:x:1.0=$GHSA/CVE-2026-1/10" lib:y:2.0
osvreactor osv_t 10 a my.app:a
EFF=osv_t RP=$work/rpt3.json osv "a score of 10 meets a threshold of 10" 1 "" 1 -- "failBuildOnCVSS 10"
osvreactor osv_t 10.5 a my.app:a
EFF=osv_t RP=$work/rpt3.json osv "above 10 nothing fails" 0 "" 1 -- "1 below it"
report "$work/rpu.json" my.app:a:1 "lib:x:1.0=$GHSA/CVE-2026-1/" lib:y:2.0
osvreactor osv_t 9 a my.app:a
EFF=osv_t RP=$work/rpu.json osv "a finding without a score fails whatever the threshold" 1 "" 1 -- "ERROR: lib:x 1.0: $GHSA (aliases CVE-2026-1; no score)"
osvreactor osv_t 11 a my.app:a
EFF=osv_t RP=$work/rpu.json osv "an unscored finding passes only above 10, where nothing fails" 0 "" 1 -- "1 below it"
osvreactor osv_t abc a my.app:a
EFF=osv_t osv "a threshold that is no number cannot be judged" 2 "" 1 -- "ERROR: the effective POM of the root sets failBuildOnCVSS to 'abc', which is no number."
for bad in NaN Infinity 0x1p3 "1 2"; do
  osvreactor osv_t "$bad" a my.app:a
  EFF=osv_t osv "the threshold '$bad' is no number" 2 "" 1 -- "is no number."
done
# the goal runs from the command line, as the execution default-cli: its value beats the plugin level's
reactor osv_cli "$(rec . $ROOT '' "$(mods a)" "$(build "$(dc '<failBuildOnCVSS>0</failBuildOnCVSS>' "$(execution default-cli '<failBuildOnCVSS>9</failBuildOnCVSS>')")")")" "$(rec a my.app:a $ROOT)"
EFF=osv_cli RP=$work/rpt.json osv "the default-cli execution's threshold beats the plugin level's" 0 "" 1 -- "failBuildOnCVSS 9"
reactor osv_two "$(rec . $ROOT '' "$(mods a)" "$(build "$(dc '<failBuildOnCVSS>0</failBuildOnCVSS>' "$(execution default-cli '<failBuildOnCVSS>9</failBuildOnCVSS><failBuildOnCVSS>8</failBuildOnCVSS>')")")")" "$(rec a my.app:a $ROOT)"
EFF=osv_two osv "two thresholds that differ cannot be judged" 2 "" 1 -- "sets failBuildOnCVSS in more than one way"

# osv-scanner's exit status and report
osv "an exit status of 2 cannot be judged" 2 "" 2 -- "ERROR: osv-scanner failed (exit 2; 0 and 1 are its results, 128 an SBOM with no package)" "The OSV check was not made."
osv "an exit status of 127 cannot be judged" 2 "" 127 -- "exit 127"
osv "an exit status that is no number cannot be judged" 2 "" "x y" -- "exit x y"
osv "an exit status of 0 with findings in the report contradicts it" 2 "" 0 -- "osv-scanner exited 0, but its report holds findings"
RP=$work/rp.json osv "an exit status of 1 with no finding in the report contradicts it" 2 "" 1 -- "osv-scanner exited 1, but its report holds no finding"
RP=$work/missing.json osv "a missing report cannot be judged" 2 "" 1 -- "ERROR: devkit cannot read osv-scanner's report ("
printf '' >"$work/empty.json"
RP=$work/empty.json osv "an empty report cannot be judged" 2 "" 0 -- "devkit cannot read osv-scanner's report"
printf '{"results": []}' >"$work/norep.json"
RP=$work/norep.json osv "a report with no result leaves out the packages: cannot be judged" 2 "" 0 -- "osv-scanner's report leaves out 2 packages of the SBOM: lib:x 1.0, lib:y 2.0."
printf '[]' >"$work/arr.json"
RP=$work/arr.json osv "a report that is no object cannot be judged" 2 "" 0 -- "has no list of results"
report "$work/rpl.json" my.app:a:1 lib:x:1.0
RP=$work/rpl.json osv "a package of the SBOM the report leaves out cannot be judged" 2 "$(acc lib:z CVE-2026-9)" 0 -- "leaves out 1 package of the SBOM: lib:y 2.0."
printf '{"results":[{"packages":[{"package":{"name":"lib:x","version":"1.0"},"groups":[{"ids":["%s"],"aliases":[],"max_severity":"high"}]}]}]}' "$GHSA" >"$work/sev.json"
RP=$work/sev.json osv "a max_severity that is no number cannot be judged" 2 "" 1 -- "a max_severity that is no number"
report "$work/rpm.json" my.app:a:1 lib:x:1.0 lib:y:2.0 "lib:other:3=$GHSA/CVE-2026-1/9"
RP=$work/rpm.json osv "a finding on a package the SBOM does not list cannot be judged" 2 "" 1 -- "holds findings on lib:other 3, which the SBOM does not list"

# the SBOM
SB=$work/missing.json osv "a missing SBOM cannot be judged, and is no finding" 2 "" 0 -- "ERROR: devkit cannot read the SBOM Maven wrote ("
printf '' >"$work/empty.json"
SB=$work/empty.json osv "an empty SBOM cannot be judged" 2 "" 0 -- "ERROR: devkit cannot read the SBOM Maven wrote ("
printf '{"bomFormat":"CycloneDX","components":[{"type":"library","name":"x","purl":"pkg:maven/lib/x@1.0"}]}' >"$work/nov.json"
SB=$work/nov.json osv "a component without a version cannot be judged" 2 "" 0 -- "ERROR: the SBOM holds the component x without a version"
printf '{"bomFormat":"CycloneDX","components":[{"type":"library","name":"x\\ty","version":"1","purl":"pkg:npm/x@1"}]}' >"$work/nop.json"
SB=$work/nop.json osv "a component without a Maven purl cannot be judged, its name escaped" 2 "" 0 -- 'ERROR: the SBOM holds the component x\ty without a Maven purl'
printf '{"bomFormat":"CycloneDX","components":[{"type":"library","name":"x","version":"2","purl":"pkg:maven/lib/x@1"}]}' >"$work/vm.json"
SB=$work/vm.json osv "a component whose purl gives another version cannot be judged" 2 "" 0 -- "a version its purl does not give"
printf '{"components":[]}' >"$work/nobom.json"
SB=$work/nobom.json osv "a document that is no CycloneDX SBOM cannot be judged" 2 "" 0 -- "the SBOM is no CycloneDX document"
printf '{"bomFormat":"CycloneDX","components":[{"type":"library","name":"x","version":"1","purl":"pkg:maven/lib/x@1","components":[{"name":"n","version":"1"}]}]}' >"$work/nest.json"
SB=$work/nest.json osv "a nested component is read too" 2 "" 0 -- "the SBOM holds the component n without a Maven purl"
printf '{"bomFormat":"CycloneDX","components":[{"type":"library","name":"x","version":"1\xc3\xa9","purl":"pkg:maven/lib/x@1\xc3\xa9"}]}' >"$work/uni.json"
SB=$work/uni.json osv "a component with a purl of more than printable ASCII cannot be judged" 2 "" 0 -- "a purl of more than printable ASCII"
# exit status 128: the SBOM has no package at all
printf '{"bomFormat":"CycloneDX","metadata":{"component":{"group":"my.app","name":"root","version":"1","purl":"pkg:maven/my.app/root@1?type=pom"}}}' >"$work/zero.json"
# a root that declares dependencies: cyclonedx-maven-plugin writes the SBOM without those Maven could not resolve, and exits 0
dep() { printf '<dependency><groupId>%s</groupId><artifactId>%s</artifactId><version>1</version>%s</dependency>' "$1" "$2" "${3:+<scope>$3</scope>}"; }
reactor osv_deps "$(rec . $ROOT '' "<dependencies>$(dep old lib)$(dep junit junit test)$(dep own embed embedded)</dependencies>")"
EFF=osv_deps SB=$work/zero.json RP=$work/missing.json osv "an SBOM without the dependencies the root declares cannot be judged, though the scanner found no package" 2 "" 128 -- \
  "ERROR: the SBOM holds fewer dependencies than my.app:root declares" "!0 packages matched"
python3 -I - "$work/relocated.json" <<'EOF'
import json, sys
root, dep = "pkg:maven/my.app/root@1?type=pom", "pkg:maven/new/lib@1?type=jar"
json.dump({"bomFormat": "CycloneDX", "metadata": {"component": {"name": "root", "version": "1", "purl": root}},
           "components": [{"name": "lib", "version": "1", "purl": dep}],
           "dependencies": [{"ref": root, "dependsOn": [dep]}, {"ref": dep}]}, open(sys.argv[1], "w"))
EOF
report "$work/relocated-report.json" new:lib:1
EFF=osv_deps SB=$work/relocated.json RP=$work/relocated-report.json osv "a relocated dependency counts, one in test scope or a scope of its own is not expected" 0 "" 0 -- "OSV: 1 package matched"
# a relocated dependency declared beside its new coordinates: both resolve to the one artifact the SBOM holds
reactor osv_both "$(rec . $ROOT '' "<dependencies>$(dep old lib)$(dep new lib)</dependencies>")"
EFF=osv_both SB=$work/relocated.json RP=$work/relocated-report.json osv "a relocated dependency beside its new coordinates cannot be judged, naming that remedy" 2 "" 0 -- \
  "ERROR: the SBOM holds fewer dependencies than my.app:root declares," "remove the redundant declaration."
EFF=osv_one SB=$work/zero.json RP=$work/missing.json osv "an exit status of 128 passes for an SBOM with no component, and reads no report" 0 "" 128 -- "OSV: 0 packages matched"
out "an exit status of 128 writes the suppression file too" "<suppressions"
# the dependencies a module other than the root declares count too, and so does the scope provided
reactor osv_core "$(rec . $ROOT '' "$(mods core)")" "$(rec core my.app:core $ROOT "<dependencies>$(dep old lib)</dependencies>")"
sbom "$work/sbcore.json" my.app:core:1
EFF=osv_core SB=$work/sbcore.json osv "a module other than the root, whose declared dependency the SBOM lacks, cannot be judged" 2 "" 0 -- \
  "ERROR: the SBOM holds fewer dependencies than my.app:core declares,"
reactor osv_ab "$(rec . $ROOT '' "$(mods a b)")" "$(rec a my.app:a $ROOT "<dependencies>$(dep old lib)</dependencies>")" "$(rec b my.app:b $ROOT "<dependencies>$(dep old lib)</dependencies>")"
sbom "$work/sbab.json" my.app:a:1 my.app:b:1
EFF=osv_ab SB=$work/sbab.json osv "two modules whose declared dependencies the SBOM lacks are named together, in the plural" 2 "" 0 -- \
  "ERROR: the SBOM holds fewer dependencies than my.app:a, my.app:b declare,"
reactor osv_prov "$(rec . $ROOT '' "$(mods core)")" "$(rec core my.app:core $ROOT "<dependencies>$(dep old lib provided)</dependencies>")"
EFF=osv_prov SB=$work/sbcore.json osv "a dependency in provided scope the SBOM lacks cannot be judged" 2 "" 0 -- \
  "ERROR: the SBOM holds fewer dependencies than my.app:core declares,"
# a malformed list of dependencies in the SBOM
for bad in '{}' '[{"ref": "pkg:maven/my.app/a@1?type=jar", "dependsOn": 1}]'; do
  python3 -I - "$work/sbbad.json" "$bad" <<'EOF2'
import json, sys
json.dump({"bomFormat": "CycloneDX", "dependencies": json.loads(sys.argv[2])}, open(sys.argv[1], "w"))
EOF2
  SB=$work/sbbad.json osv "an SBOM whose dependencies are $bad cannot be judged" 2 "" 0 -- "ERROR: the SBOM holds a malformed list of dependencies"
done
EFF=osv_one osv "an exit status of 128 with components in the SBOM cannot be judged" 2 "" 128 -- "osv-scanner found no package (exit 128), but the SBOM holds 3 components."
sbom "$work/mods.json" my.app:a:1
SB=$work/mods.json RP=$work/missing.json osv "an exit status of 128 with only a module as a component cannot be judged" 2 "" 128 -- "holds 1 component."
SB=$work/zero.json RP=$work/missing.json osv "an exit status of 128 with a module missing from the SBOM cannot be judged" 2 "" 128 -- "ERROR: the SBOM lacks the module my.app:a"
SB=$work/zero.json RP=$work/missing.json osv "an exit status of 0 with no component and a module missing cannot be judged" 2 "" 0 -- "ERROR: the SBOM lacks the module my.app:a"

# accepted skipped modules, and the artifactId the plugin matches a module by (a dependency of that artifactId stays in the SBOM)
sbom "$work/sbskip.json" lib:x:1.0 lib:y:2.0
SB=$work/sbskip.json RP=$work/rp.json osv "an accepted skipped module's absence from the SBOM is no failure" 0 "$(entry my.app:a)" 0 -- "OSV: 2 packages matched"
SB=$work/sbskip.json RP=$work/rp.json osv "a module that is not accepted and missing cannot be judged" 2 "" 0 -- "ERROR: the SBOM lacks the module my.app:a"
osvreactor osv_sh "" a my.app:a b other.app:a
EFF=osv_sh SB=$work/sbskip.json RP=$work/rp.json osv "a module sharing an artifactId with an accepted skipped one is left out too: fails, naming it" 1 "$(entry my.app:a)" 0 -- \
  "ERROR: module other.app:a shares its artifactId with a module [[java.audit.skipped]] accepts" "To fix: give the module an artifactId no accepted skipped module has." "!module my.app:a shares" "!lacks"
EFF=osv_sh SB=$work/sbskip.json osv "with no accepted module the missing modules are what cannot be judged" 2 "" 0 -- "ERROR: the SBOM lacks the modules my.app:a, other.app:a of the build"

# cannot be judged wins over what the project has to act on
osv "cannot be judged wins over a finding no entry accepts" 2 "" 0 -- "osv-scanner exited 0, but its report holds findings" "!not accepted"
osv "cannot be judged wins over an invalid entry" 2 "$(acc lib:x nope)" 2 -- "osv-scanner failed (exit 2" "!advisory id"
SB=$work/missing.json osv "an unreadable SBOM wins over a stale entry" 2 "$(acc lib:x CVE-2026-9)" 1 -- "devkit cannot read the SBOM" "!stale"
SB=$work/sbskip.json osv "a missing module wins over a finding no entry accepts" 2 "" 1 -- "ERROR: the SBOM lacks the module my.app:a" "!not accepted"

# the suppression file: the project's own rules are kept as written, the generated ones follow in its namespace
NS13=https://jeremylong.github.io/DependencyCheck/dependency-suppression.1.3.xsd
ns() { echo "https://jeremylong.github.io/DependencyCheck/dependency-suppression.$1.xsd"; }
body='<!-- a comment with </suppressions> in it -->
  <suppress><notes>a &gt; b</notes><cpe>cpe:/a:x:y</cpe></suppress>'
for v in 1.3 1.4; do
  printf '<?xml version="1.0" encoding="UTF-8"?>\n<suppressions xmlns="%s">\n  %s\n</suppressions>\n' "$(ns "$v")" "$body" >"$work/proj$v.xml"
  PJ=$work/proj$v.xml osv "the project's file of namespace $v is read" 0 "$(acc lib:x CVE-2026-1)" 1 -- "1 accepted"
  out "namespace $v is kept" "xmlns=\"$(ns "$v")\""
  out "the project's rules stay, as written ($v)" "$body"
  out "the generated rule follows ($v)" "<suppress base=\"true\"><packageUrl>pkg:maven/lib/x@1.0</packageUrl><cve>CVE-2026-1</cve></suppress>"
  if [[ $(tail -c 16 "$OUT") == "</suppressions>" ]]; then echo "PASS the file ends with the closing tag ($v)"; else echo "FAIL the file ends with the closing tag ($v)"; fails=$((fails + 1)); fi
done
sed "s|1\.3|1.2|" "$work/proj1.3.xml" >"$work/proj1.2.xml"
PJ=$work/proj1.2.xml osv "the project's file of namespace 1.2 is read" 0 "$(acc lib:x CVE-2026-1)" 1 -- "1 accepted"
out "an older namespace becomes 1.3, which has the packageUrl" "xmlns=\"$NS13\""
out_not "no older namespace is left" "1.2.xsd"
PJ=$work/proj1.2.xml RP=$work/rp.json osv "with no rule the project's file is copied as it is" 0 "" 0 -- "OSV: 2 packages matched"
if cmp -s "$work/proj1.2.xml" "$OUT"; then echo "PASS a file nothing matched is copied byte for byte"; else echo "FAIL a file nothing matched is copied byte for byte"; fails=$((fails + 1)); fi
PJ=$work/none.xml osv "a project's file that does not exist is none" 0 "$(acc lib:x CVE-2026-1)" 1 -- "1 accepted"
out "without a project file the namespace is 1.3" "xmlns=\"$NS13\""
printf '<s:suppressions xmlns:s="%s"><s:suppress><s:cpe>x</s:cpe></s:suppress></s:suppressions>' "$(ns 1.4)" >"$work/projp.xml"
PJ=$work/projp.xml osv "a prefixed project file is read" 0 "$(acc lib:x CVE-2026-1)" 1 -- "1 accepted"
out "generated rules take the prefix" "<s:suppress base=\"true\"><s:packageUrl>pkg:maven/lib/x@1.0</s:packageUrl><s:cve>CVE-2026-1</s:cve></s:suppress>"
out "the end tag follows the rules" "</s:vulnerabilityName></s:suppress></s:suppressions>"
printf '<suppressions xmlns="%s" note=">"/>' "$(ns 1.4)" >"$work/proje.xml"
PJ=$work/proje.xml osv "an empty root element is read" 0 "$(acc lib:x CVE-2026-1)" 1 -- "1 accepted"
out "an empty root gets an end tag after the rules" "</vulnerabilityName></suppress>
</suppressions>"
printf '<suppressions><suppress><cpe>x</cpe></suppress></suppressions>' >"$work/projn.xml"
PJ=$work/projn.xml osv "a project file with no namespace is read" 0 "$(acc lib:x CVE-2026-1)" 1 -- "1 accepted"
out "it gets namespace 1.3" "<suppressions xmlns=\"$NS13\">"
printf '<suppressions xmlns="http://other/ns"></suppressions>' >"$work/projo.xml"
PJ=$work/projo.xml osv "a project file of another namespace cannot be judged" 2 "$(acc lib:x CVE-2026-1)" 1 -- "is in the namespace http://other/ns, which dependency-check does not read"
printf '<other/>' >"$work/projr.xml"
PJ=$work/projr.xml osv "a project file with another root cannot be judged" 2 "$(acc lib:x CVE-2026-1)" 1 -- "has the root element other, not suppressions"
printf '<?xml version="1.0"?><!DOCTYPE suppressions><suppressions/>' >"$work/projd.xml"
PJ=$work/projd.xml osv "a project file with a DOCTYPE cannot be judged" 2 "$(acc lib:x CVE-2026-1)" 1 -- "declares a DOCTYPE"
printf '<suppressions' >"$work/projb.xml"
PJ=$work/projb.xml osv "a project file that is no XML cannot be judged" 2 "$(acc lib:x CVE-2026-1)" 1 -- "the project's suppression file is no XML"
if cmp -s "$work/projb.xml" "$OUT"; then echo "PASS OUT holds the project's file even when it cannot be judged"; else echo "FAIL OUT holds the project's file even when it cannot be judged"; fails=$((fails + 1)); fi
for enc in x-unknown utf-7; do
  printf '<?xml version="1.0" encoding="%s"?><suppressions/>' "$enc" >"$work/proje-$enc.xml"
  PJ=$work/proje-$enc.xml osv "a project file in the encoding $enc, which expat cannot read, is no XML" 2 "$(acc lib:x CVE-2026-1)" 1 -- "the project's suppression file is no XML"
done
unset PJ

# what comes from outside is escaped in the rules and printed through printable
sbom "$work/sbe.json" my.app:a:1 'lib:x:1.0&x'
python3 -I - "$work" <<'EOF'
import json, sys
w = sys.argv[1]
d = json.load(open(w + "/rpf.json"))
packages = d["results"][0]["packages"]
packages[1]["package"]["version"] = "1.0&x"
del packages[2]
json.dump(d, open(w + "/rpe.json", "w"))
packages[1]["groups"][0]["aliases"] += ["X<y>&z", "a\tb"]
json.dump(d, open(w + "/rpx.json", "w"))
EOF
SB=$work/sbe.json RP=$work/rpe.json osv "an accepted finding on a version with an ampersand" 0 "$(acc lib:x CVE-2026-1)" 1 -- "1 accepted"
out "the rule's packageUrl is XML-escaped" "<packageUrl>pkg:maven/lib/x@1.0&amp;x</packageUrl>"
PJ=$work/proj1.4.xml SB=$work/sbe.json RP=$work/rpe.json osv "an accepted finding on a version with an ampersand, in the project's file" 0 "$(acc lib:x CVE-2026-1)" 1 -- "1 accepted"
out "the rule's packageUrl is XML-escaped in the project's file too" "<packageUrl>pkg:maven/lib/x@1.0&amp;x</packageUrl>"
unset PJ
SB=$work/sbe.json RP=$work/rpx.json osv "an alias that is no safe name is no rule, and no failure" 0 "$(acc lib:x CVE-2026-1)" 1 -- "1 accepted"
out_not "an alias with markup is not written" "X&lt;"
out_not "an alias with a control character is not written" $'\t'
SB=$work/sbe.json RP=$work/rpx.json osv "an alias with a control character is printed escaped" 1 "" 1 -- 'a\tb'
printf '[[java.audit.accepted]]\npackage = "lib:x"\nid = "CVE-2026-1"\nreason = "a\\tb"\n' >"$work/tab.toml"
osv "a reason is printed through printable" 0 "$(<"$work/tab.toml")" 1 -- 'a\tb'

# a stable order: by package, version and ids
report "$work/rps.json" my.app:a:1 "lib:y:2.0=GHSA-zzzz-bbbb-cccc/CVE-2026-3/5;GHSA-aaaa-bbbb-cccc/CVE-2026-2/5" "lib:x:1.0=$GHSA/CVE-2026-1/5"
printf '[devkit]\nversion = "v0"\n' >"$work/osv0.d/devkit.toml"
order=$(cd "$work/osv0.d" && PROJECT_ROOT=$work/osv0.d python3 -I "$root/scripts/java/audit.py" judge "$work/osv0.xml" "$work/sb.json" 1 "$work/rps.json" "" "$OUT" 2>&1 | grep -o 'ERROR: lib:[xy] [0-9.]*: GHSA-[a-z]*' | tr '\n' '|') || true
want="ERROR: lib:x 1.0: GHSA-aaaa|ERROR: lib:y 2.0: GHSA-aaaa|ERROR: lib:y 2.0: GHSA-zzzz|"
if [[ $order == "$want" ]]; then echo "PASS findings come out sorted by package, version and ids"; else echo "FAIL findings order: $order"; fails=$((fails + 1)); fi

[[ $fails == 0 ]]
