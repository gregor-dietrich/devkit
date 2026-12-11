#!/usr/bin/env bash
# Hermetic tests for scripts/lib/mvn_checked.sh's JAVA_VERSION handling, logger keys, argument
# order, refusal of -- (in every spelling Maven reads as one) and of the Maven options in MAVEN_ARGS
# and .mvn/maven.config that let a gate fail unseen: a stub MVN_LAUNCHER logs its arguments. No
# Maven, no network. Every case runs in a scratch directory with MAVEN_BASEDIR at another, so the
# launcher's walk up from the working directory never runs, unless the case sets MAVEN_BASEDIR empty
# and names its own project directory. Prints PASS/FAIL per case.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
script=$root/scripts/lib/mvn_checked.sh
# shellcheck disable=SC2016 # the stub expands its own variables
printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"$LOG"\n' >"$work/mvn"
chmod +x "$work/mvn"
mkdir "$work/cwd" "$work/base"
cwd=$work/cwd # where each case runs; MAVEN_BASEDIR='' (empty) lets the launcher's walk find a .mvn/ instead
unset MAVEN_ARGS
export LOG=$work/log MVN_LAUNCHER=$work/mvn MAVEN_BASEDIR=$work/base

run() { # run JAVA_VERSION [CMD...]: the script (or CMD) with that JAVA_VERSION, in cwd; sets rc, err; LOG holds the launcher's arguments
  local jv=$1
  shift
  : >"$LOG"
  rc=0
  (cd "$cwd" && JAVA_VERSION=$jv "${@:-$script}" 2>"$work/err") || rc=$?
  err=$(<"$work/err")
}
fails=0
t() { # t NAME COMMAND...: report whether COMMAND succeeds
  local name=$1
  shift
  if "$@"; then
    echo "PASS $name"
  else
    echo "FAIL $name (rc=$rc, stderr: $err, launcher got: $(<"$LOG"))"
    fails=$((fails + 1))
  fi
}
passes_range() { run 25 && grep -qxF -- '-Ddevkit.jdk.range=[25,26)' "$LOG"; }
rejects() { # rejects VALUE: exit 1, the message quoting VALUE, the launcher never run
  run "$1"
  [[ $rc == 1 && $err == *"got '$1'"* && ! -s $LOG ]]
}
# A project Makefile's profile line with a trailing comment must reach the script as 25.
strips_comment() {
  # shellcheck disable=SC2016 # make expands $(DEVKIT)
  printf 'JAVA_VERSION := 25   # LTS\nPROJECT := t\nDEVKIT := %s\ninclude $(DEVKIT)/make/common.mk\ninclude $(DEVKIT)/make/java-maven.mk\nprobe:\n\t@%s x\n' "$root" "$script" >"$work/Makefile"
  run '' make -s -C "$work" probe && grep -qxF -- '-Ddevkit.jdk.range=[25,26)' "$LOG"
}

t "1 JAVA_VERSION=25 passes -Ddevkit.jdk.range=[25,26)" passes_range
t "2 an empty JAVA_VERSION fails, launcher not run" rejects ''
t "3 25.0 fails, launcher not run" rejects '25.0'
t "4 025 fails, launcher not run" rejects '025'
t "5 an unstripped '25 ' fails, quoted in the message" rejects '25 '
t "6 a trailing comment on the Makefile's JAVA_VERSION line reaches the script as 25" strips_comment

# argv_is EXPECT MAVEN_ARGS ARG...: with MAVEN_ARGS set for the call, the launcher gets exactly
# the token that closes a double quote MAVEN_ARGS left open, the logger keys (yes) or none (no),
# then ARG..., then the token that closes a double quote ARG... left open, then the resolver keys
# and the JDK range in their order, which thus win over ARG...
argv_is() {
  local expect=$1 margs=$2 loggers=() trailing
  shift 2
  [[ $expect == no ]] || loggers=(
    -Dorg.slf4j.simpleLogger.log.org.apache.maven.plugin.compiler=warn
    -Dorg.slf4j.simpleLogger.log.org.apache.maven.plugins.pmd=warn
  )
  trailing=(
    '"-Ddevkit.args.end"'
    -Daether.trustedChecksumsSource.summaryFile=true
    "-Daether.trustedChecksumsSource.summaryFile.basedir=$root/java/checksums"
    -Daether.trustedChecksumsSource.summaryFile.originAware=false
    -Daether.artifactResolver.postProcessor.trustedChecksums=true
    -Daether.artifactResolver.postProcessor.trustedChecksums.checksumAlgorithms=SHA-256
    -Daether.artifactResolver.postProcessor.trustedChecksums.failIfMissing=false
    -Daether.artifactResolver.postProcessor.trustedChecksums.record=false
    -Daether.artifactResolver.postProcessor.trustedChecksums.scope=all
    '-Ddevkit.jdk.range=[25,26)'
  )
  MAVEN_ARGS=$margs run 25 "$script" "$@"
  [[ $rc == 0 ]] && diff <(printf '%s\n' '"-Ddevkit.args.start"' ${loggers[@]+"${loggers[@]}"} "$@" "${trailing[@]}") "$LOG"
}
# refuses_dashdash MAVEN_ARGS ARG...: exit 1 naming --, the launcher never run
refuses_dashdash() {
  local margs=$1
  shift
  MAVEN_ARGS=$margs run 25 "$script" "$@"
  [[ $rc == 1 && $err == *"refuses --"* && ! -s $LOG ]]
}
t "7 a plain call passes both logger keys, its arguments, the resolver keys and the JDK range, in that order" argv_is yes '' compile
t "8 -X in the arguments passes neither logger key" argv_is no '' -X compile
t "9 --debug in the arguments passes neither logger key" argv_is no '' --debug compile
t "10 MAVEN_ARGS='-B -X' passes neither logger key" argv_is no '-B -X' compile
t "11 -Xmx1g in MAVEN_ARGS is not -X: both logger keys passed" argv_is yes '-Xmx1g' compile
t "12 -XX and -Xfoo arguments are not -X: both logger keys passed" argv_is yes '' -XX -Xfoo compile
t "13 a call's own resolver keys and JDK range come before the wrapper's, which win" argv_is yes '' \
  -Daether.artifactResolver.postProcessor.trustedChecksums=false \
  -Daether.artifactResolver.postProcessor.trustedChecksums.record=true '-Ddevkit.jdk.range=[1,2)' compile
t "14 an argument opening a double quote is passed as is, the closing token after it" argv_is yes '' compile '"-Dx=a' 'b"'
t "15 -- among the arguments is refused" refuses_dashdash '' compile --
t "16 a quoted \"--\" among the arguments is refused" refuses_dashdash '' compile '"--"'
t "17 -- in MAVEN_ARGS, quoted as the launcher unquotes it, is refused" refuses_dashdash "-B '--'" compile

# refused MAVEN_ARGS OPT [ARG...]: exit 1 naming OPT as found in MAVEN_ARGS, the launcher never run
refused() {
  local margs=$1 opt=$2
  shift 2
  MAVEN_ARGS=$margs run 25 "$script" "$@"
  [[ $rc == 1 && $err == *"refuses $opt in MAVEN_ARGS: "* && ! -s $LOG ]]
}
n=17
tn() { # tn NAME COMMAND...: t, numbered on from 17
  n=$((n + 1))
  t "$n $1" "${@:2}"
}
for margs in -B-- -q-- -B=-- --quiet=--; do
  tn "MAVEN_ARGS '$margs' is refused as a --" refuses_dashdash "$margs" compile
done
tn "the call's own -B-- is refused as a --" refuses_dashdash '' compile -B--
tn "the call's own --quiet=-- is refused as a --" refuses_dashdash '' compile --quiet=--
tn "-Dx=-- and --settings=a=-- in MAVEN_ARGS are not a --" argv_is yes '-Dx=-- --settings=a=--' compile
tn "the call's own -Dx=-- and --settings=a=-- are not a --" argv_is yes '' -Dx=-- --settings=a=-- compile
while IFS='|' read -r margs opt; do
  tn "MAVEN_ARGS '$margs' is refused as $opt" refused "$margs" "$opt"
done <<'EOF'
-fn|--fail-never (-fn)
--fail-never|--fail-never (-fn)
--fn|--fail-never (-fn)
-fail-never|--fail-never (-fn)
-B -fn|--fail-never (-fn)
-N|--non-recursive (-N)
--N|--non-recursive (-N)
-Nx|--non-recursive (-N)
--non-recursive|--non-recursive (-N)
-pl core|--projects (-pl)
--pl core|--projects (-pl)
-pl=core|--projects (-pl)
--projects=core|--projects (-pl)
-rf :app|--resume-from (-rf)
--resume-from=:app|--resume-from (-rf)
-v|--version (-v)
--v|--version (-v)
-vx|--version (-v)
-hv|--help (-h)
-version|--version (-v)
--version=1|--version (-v)
-emp x|--encrypt-master-password (-emp)
--emp x|--encrypt-master-password (-emp)
-ep x|--encrypt-password (-ep)
--help|--help (-h)
-help|--help (-h)
-h|--help (-h)
-hx|--help (-h)
-v=x|--version (-v)
--encrypt-password x|--encrypt-password (-ep)
-encrypt-password x|--encrypt-password (-ep)
-B-fn|--fail-never (-fn)
-e-fn|--fail-never (-fn)
--quiet=-fn|--fail-never (-fn)
-q--fail-never|--fail-never (-fn)
-B-pl|--projects (-pl)
-B-v|--version (-v)
-X-v|--version (-v)
-q-v|--version (-v)
--quiet=-v|--version (-v)
-q--version|--version (-v)
-""v|--version (-v)
"-v"|--version (-v)
'-v'|--version (-v)
EOF
tn "MAVEN_ARGS words split at a tab" refused $'-B\t-fn' '--fail-never (-fn)'
tn "MAVEN_ARGS words split at a newline" refused $'-B\n-fn' '--fail-never (-fn)'
tn "a refusal in MAVEN_ARGS comes first whatever the call's own arguments are" refused '-fn' '--fail-never (-fn)' compile -X
secret_not_printed() {
  MAVEN_ARGS=--encrypt-master-password=SECRET run 25 "$script"
  [[ $rc == 1 && $err == *"refuses --encrypt-master-password (-emp) in MAVEN_ARGS: "* && $err != *SECRET* && ! -s $LOG ]]
}
tn "the value of --encrypt-master-password=SECRET is not printed" secret_not_printed
# quote_refused MAVEN_ARGS: exit 1 with the quote message, the launcher never run
quote_refused() {
  MAVEN_ARGS=$1 run 25 "$script"
  [[ $rc == 1 && $err == *"refuses a word of MAVEN_ARGS that starts or ends with a double quote"* && ! -s $LOG ]]
}
tn "a MAVEN_ARGS word that starts with a double quote is refused" quote_refused "'\"-Dx'"
tn "a MAVEN_ARGS word that starts and ends with a double quote is refused" quote_refused "'\"-v\"'"
tn "a MAVEN_ARGS word that ends with a double quote is refused" quote_refused "'-v\"'"
tn "a single-quoted -\"\"v in MAVEN_ARGS is not refused: Maven rejects it" argv_is yes "'-\"\"v'" compile
tn "-\"\"X in MAVEN_ARGS is -X for the launcher: neither logger key passed" argv_is no '-""X' compile
tn "an empty quoted MAVEN_ARGS word passes" argv_is yes "''" compile
tn "options Maven accepts pass through MAVEN_ARGS" argv_is yes \
  "--fail-at-end -ff -V -B -q -e -o -U -ntp -T 1C -T1C -Pprod -P-prof -s x --settings=x -Dk=v -Dexec.args=-v -qv -ev -Pv -sv clean '-- x'" \
  compile
tn "the call's own -N, -pl, -f and --fail-at-end are not refused" argv_is yes '' -N -pl x -f p --fail-at-end compile

# mkproj CONTENT: sets proj to a new directory in the scratch directory whose .mvn/maven.config
# holds CONTENT (printf %b)
mkproj() {
  proj=$(mktemp -d "$work/p.XXXXXX")
  mkdir "$proj/.mvn"
  printf '%b' "$1" >"$proj/.mvn/maven.config"
}
# cfg_refused CONTENT OPT SOURCE: with a project directory holding CONTENT as its .mvn/maven.config
# as the working directory, exit 1 naming OPT as found in SOURCE, the launcher never run
cfg_refused() {
  mkproj "$1"
  cwd=$proj MAVEN_BASEDIR='' run 25 "$script"
  [[ $rc == 1 && $err == *"refuses $2 in $3: "* && ! -s $LOG ]]
}
while IFS='|' read -r content opt; do
  tn "a .mvn/maven.config holding '$content' is refused as $opt" cfg_refused "$content" "$opt" .mvn/maven.config
done <<'EOF'
-fn\n|--fail-never (-fn)
-pl\ncore\n|--projects (-pl)
-pl=core\n|--projects (-pl)
--v\n|--version (-v)
-B-v\n|--version (-v)
-q\r-v\n|--version (-v)
--quiet\r-fn\n|--fail-never (-fn)
-rf\n:app\n|--resume-from (-rf)
-rf\n|--resume-from (-rf)
-h\n|--help (-h)
-ep\n|--encrypt-password (-ep)
#comment\n-N\n|--non-recursive (-N)
\n\n-emp\n|--encrypt-master-password (-emp)
EOF
cfg_quote() {
  mkproj '"-v"\n'
  cwd=$proj MAVEN_BASEDIR='' run 25 "$script"
  [[ $rc == 1 && $err == *"refuses a line of .mvn/maven.config that starts or ends with a double quote"* && ! -s $LOG ]]
}
tn 'a .mvn/maven.config line "-v" is refused for its quotes' cfg_quote
cfg_basedir_label() { # MAVEN_BASEDIR names the project; the working directory has no .mvn/
  mkproj '-fn\n'
  MAVEN_BASEDIR=$proj run 25 "$script"
  [[ $rc == 1 && $err == *"refuses --fail-never (-fn) in MAVEN_BASEDIR's .mvn/maven.config: "* && ! -s $LOG ]]
}
tn "MAVEN_BASEDIR's .mvn/maven.config is read and named as such" cfg_basedir_label
cfg_parent_label() { # the nearest .mvn/ is a parent directory's
  mkproj '-fn\n'
  mkdir "$proj/sub"
  cwd=$proj/sub MAVEN_BASEDIR='' run 25 "$script"
  [[ $rc == 1 && $err == *"refuses --fail-never (-fn) in the .mvn/maven.config of another directory: "* && ! -s $LOG ]]
}
tn "a parent directory's .mvn/maven.config is read when the working directory has no .mvn/" cfg_parent_label
cfg_shadowed() { # the working directory's own .mvn/ hides the parent's
  mkproj '-fn\n'
  mkdir -p "$proj/sub/.mvn"
  cwd=$proj/sub MAVEN_BASEDIR='' argv_is yes '' compile
}
tn "the working directory's own .mvn/ shadows a parent's .mvn/maven.config" cfg_shadowed
cfg_f_dir() { # cfg_f_dir FLAG [FILE]: FLAG names the project (or FILE in it); the working directory has no .mvn/
  mkproj '-fn\n'
  touch "$proj/pom.xml"
  MAVEN_BASEDIR='' run 25 "$script" "$1" "$proj${2:+/$2}" compile
  [[ $rc == 1 && $err == *"refuses --fail-never (-fn) in the .mvn/maven.config of another directory: "* && ! -s $LOG ]]
}
tn "-f DIR moves the lookup to DIR" cfg_f_dir -f
tn "-f DIR/pom.xml moves the lookup to DIR" cfg_f_dir -f pom.xml
tn "--file DIR moves the lookup to DIR" cfg_f_dir --file
cfg_f_clean() { # a -f naming a clean project hides the working directory's bad .mvn/maven.config
  mkproj '-fn\n'
  local bad=$proj
  mkproj '\n'
  cwd=$bad MAVEN_BASEDIR='' argv_is yes '' -f "$proj" compile
}
tn "-f to a project with a clean .mvn/maven.config passes though the working directory's is bad" cfg_f_clean
cfg_f_missing() { # a -f naming nothing leaves the lookup at the working directory
  mkproj '-fn\n'
  cwd=$proj MAVEN_BASEDIR='' run 25 "$script" -f "$proj/none" compile
  [[ $rc == 1 && $err == *"refuses --fail-never (-fn) in .mvn/maven.config: "* && ! -s $LOG ]]
}
tn "a -f naming a missing file leaves the lookup at the working directory" cfg_f_missing
cfg_empty_base() { # cfg_empty_base MODE: the -f directory cannot be entered, so Maven reads the working directory's file
  mkproj '-fn\n'
  local bad=-d
  if [[ $1 == noaccess ]]; then bad=noaccess; fi
  mkdir "$proj/$bad"
  [[ $1 != noaccess ]] || chmod 000 "$proj/$bad"
  cwd=$proj MAVEN_BASEDIR='' run 25 "$script" -f "$bad" compile
  [[ $1 != noaccess ]] || chmod 700 "$proj/$bad"
  [[ $rc == 1 && $err == *"refuses --fail-never (-fn) in .mvn/maven.config: "* && ! -s $LOG ]]
}
tn "a -f naming a directory called -d, which cd rejects, leaves the lookup at the working directory" cfg_empty_base dash
if [[ $(id -u) == 0 ]]; then
  echo "SKIP a -f naming a directory without search permission (running as root: mode 000 still enters)"
else
  tn "a -f naming a directory without search permission leaves the lookup at the working directory" cfg_empty_base noaccess
fi
cfg_symlinked_cwd() { # the project's own file is not "another directory" when the working directory is a link to it
  mkproj '-fn\n'
  touch "$proj/pom.xml"
  ln -s "$proj" "$proj.link"
  cwd=$proj.link MAVEN_BASEDIR='' run 25 "$script" -f pom.xml compile
  [[ $rc == 1 && $err == *"refuses --fail-never (-fn) in .mvn/maven.config: "* && ! -s $LOG ]]
}
tn "a symlinked working directory's own .mvn/maven.config is not labelled another directory" cfg_symlinked_cwd
cfg_skipped() { # cfg_skipped KIND: a .mvn/maven.config that is no regular file is not read
  mkproj ''
  rm "$proj/.mvn/maven.config"
  case $1 in fifo) mkfifo "$proj/.mvn/maven.config" ;; dir) mkdir "$proj/.mvn/maven.config" ;; esac
  cwd=$proj MAVEN_BASEDIR='' argv_is yes '' compile
}
tn "a FIFO at .mvn/maven.config is skipped" cfg_skipped fifo
tn "a directory at .mvn/maven.config is skipped" cfg_skipped dir
cfg_unreadable() {
  mkproj '-B\n'
  chmod 000 "$proj/.mvn/maven.config"
  cwd=$proj MAVEN_BASEDIR='' run 25 "$script"
  chmod 600 "$proj/.mvn/maven.config"
  [[ $rc == 1 && $err == *"cannot read .mvn/maven.config, which Maven would read."* && $err != *"$proj"* && ! -s $LOG ]]
}
if [[ $(id -u) == 0 ]]; then
  echo "SKIP an unreadable .mvn/maven.config is refused (running as root: mode 000 still reads)"
else
  tn "an unreadable .mvn/maven.config is refused, its path not printed" cfg_unreadable
fi
cfg_passes() { # cfg_passes CONTENT: a .mvn/maven.config holding CONTENT (printf %b) passes
  mkproj "$1"
  cwd=$proj MAVEN_BASEDIR='' argv_is yes '' compile
}
tn "a .mvn/maven.config comment line passes" cfg_passes '#-v\n'
tn "a .mvn/maven.config comment line ending in a double quote passes" cfg_passes '#say "x"\n'
tn "an empty .mvn/maven.config line passes" cfg_passes '\n-B\n\n'
tn "a -D value that looks like an option passes in .mvn/maven.config" cfg_passes '-Dx=-v\n'
tn "-T and 1C on separate .mvn/maven.config lines pass" cfg_passes '-T\n1C\n'
tn "an empty .mvn/maven.config passes" cfg_passes ''

[[ $fails == 0 ]] || {
  echo "$fails case(s) failed"
  exit 1
}
