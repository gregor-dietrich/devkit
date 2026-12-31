#!/usr/bin/env bash
# Hermetic tests for scripts/lib/mvn_checked.sh's JAVA_VERSION handling, logger keys, argument
# order, MAVEN_SKIP_RC, refusal of -- (in every spelling Maven reads as one), of the Maven options
# and -D properties in MAVEN_ARGS and .mvn/maven.config that let a gate fail unseen, and of the JVM
# options and launcher hazards in .mvn/jvm.config and in the JVM options variables: a stub
# MVN_LAUNCHER logs its arguments. No Maven, no network. Every case runs in a scratch directory with
# MAVEN_BASEDIR at another, so the launcher's walk up from the working directory never runs, unless
# the case sets MAVEN_BASEDIR empty and names its own project directory. Prints PASS/FAIL per case.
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
unset MAVEN_ARGS MAVEN_OPTS MAVEN_DEBUG_OPTS JDK_ALTERNATE_VM JAVA_TOOL_OPTIONS JDK_JAVA_OPTIONS _JAVA_OPTIONS OPENJ9_JAVA_OPTIONS IBM_JAVA_OPTIONS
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
# define_refused MAVEN_ARGS NAME: refused as -DNAME, the value (SECRET) not printed
define_refused() { refused "$1" "-D$2" compile && [[ $err != *SECRET* ]]; }
for name in java.home maven.ext.class.path; do
  for margs in "-D$name=SECRET" "-D $name=SECRET" "--define $name=SECRET" "--define=$name=SECRET" "-define $name=SECRET" \
    "-define=$name=SECRET" "-D=$name=SECRET" "--D $name=SECRET" "--D=$name=SECRET" "-D$name" "'-D $name =SECRET'" "-Dk=v -B -D$name=SECRET"; do
    tn "MAVEN_ARGS '$margs' is refused as -D$name" define_refused "$margs" "$name"
  done
done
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
tn "a -D of another name, or with a refused name in its value, passes through MAVEN_ARGS" argv_is yes \
  '-Djava.home.x=1 -Dx=java.home=1 -D k=v --define k=v java.home -D x' compile
rc_skipped() { # with an empty MAVEN_SKIP_RC, the launcher gets a 1
  # shellcheck disable=SC2016 # the stub expands its own variables
  printf '#!/bin/sh\nprintf "%%s\\n" "$MAVEN_SKIP_RC" >"$LOG"\n' >"$work/mvn-rc"
  chmod +x "$work/mvn-rc"
  MAVEN_SKIP_RC='' MVN_LAUNCHER=$work/mvn-rc run 25
  [[ $rc == 0 && $(<"$LOG") == 1 ]]
}
tn "the launcher gets MAVEN_SKIP_RC=1 over an empty one, so it reads no mavenrc" rc_skipped
tn "the call's own -N, -pl, -f and --fail-at-end are not refused" argv_is yes '' -N -pl x -f p --fail-at-end compile

# mkproj FILE CONTENT: sets proj to a new directory in the scratch directory whose .mvn/FILE
# (maven.config or jvm.config) holds CONTENT (printf %b)
mkproj() {
  proj=$(mktemp -d "$work/p.XXXXXX")
  mkdir "$proj/.mvn"
  printf '%b' "$2" >"$proj/.mvn/$1"
}
# cfg_refused FILE CONTENT OPT [SOURCE]: with a project directory holding CONTENT as its .mvn/FILE
# as the working directory, exit 1 naming OPT as found in SOURCE (default: .mvn/FILE), the launcher
# never run
cfg_refused() {
  mkproj "$1" "$2"
  cwd=$proj MAVEN_BASEDIR='' run 25 "$script"
  [[ $rc == 1 && $err == *"refuses $3 in ${4:-.mvn/$1}: "* && ! -s $LOG ]]
}
while IFS='|' read -r content opt; do
  tn "a .mvn/maven.config holding '$content' is refused as $opt" cfg_refused maven.config "$content" "$opt"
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
-Djava.home=x\n|-Djava.home
-B\n-Dmaven.ext.class.path=x\n|-Dmaven.ext.class.path
-D maven.ext.class.path=x\n|-Dmaven.ext.class.path
-D\nmaven.ext.class.path=x\n|-Dmaven.ext.class.path
--define\n#comment\njava.home=x\n|-Djava.home
--define=java.home=x\n|-Djava.home
EOF
cfg_quote() { # a .mvn/maven.config line wrapped in double quotes is refused for its quotes
  mkproj maven.config '"-v"\n'
  cwd=$proj MAVEN_BASEDIR='' run 25 "$script"
  [[ $rc == 1 && $err == *"refuses a line of .mvn/maven.config that starts or ends with a double quote"* && ! -s $LOG ]]
}
tn 'a .mvn/maven.config line "-v" is refused for its quotes' cfg_quote
# cfg_basedir_label FILE CONTENT OPT: MAVEN_BASEDIR names the project; the working directory has no .mvn/
cfg_basedir_label() {
  mkproj "$1" "$2"
  MAVEN_BASEDIR=$proj run 25 "$script"
  [[ $rc == 1 && $err == *"refuses $3 in MAVEN_BASEDIR's .mvn/$1: "* && ! -s $LOG ]]
}
tn "MAVEN_BASEDIR's .mvn/maven.config is read and named as such" cfg_basedir_label maven.config '-fn\n' '--fail-never (-fn)'
# cfg_parent_label FILE CONTENT OPT: the nearest .mvn/ is a parent directory's
cfg_parent_label() {
  mkproj "$1" "$2"
  mkdir "$proj/sub"
  cwd=$proj/sub MAVEN_BASEDIR='' run 25 "$script"
  [[ $rc == 1 && $err == *"refuses $3 in the .mvn/$1 of another directory: "* && ! -s $LOG ]]
}
tn "a parent directory's .mvn/maven.config is read when the working directory has no .mvn/" cfg_parent_label maven.config '-fn\n' '--fail-never (-fn)'
# cfg_shadowed FILE CONTENT: the working directory's own .mvn/ hides the parent's bad .mvn/FILE
cfg_shadowed() {
  mkproj "$1" "$2"
  mkdir -p "$proj/sub/.mvn"
  cwd=$proj/sub MAVEN_BASEDIR='' argv_is yes '' compile
}
tn "the working directory's own .mvn/ shadows a parent's .mvn/maven.config" cfg_shadowed maven.config '-fn\n'
# cfg_f_dir FILE CONTENT OPT FLAG [POM]: FLAG names the project (or POM in it); the working directory has no .mvn/
cfg_f_dir() {
  mkproj "$1" "$2"
  touch "$proj/pom.xml"
  MAVEN_BASEDIR='' run 25 "$script" "$4" "$proj${5:+/$5}" compile
  [[ $rc == 1 && $err == *"refuses $3 in the .mvn/$1 of another directory: "* && ! -s $LOG ]]
}
tn "-f DIR moves the lookup to DIR" cfg_f_dir maven.config '-fn\n' '--fail-never (-fn)' -f
tn "-f DIR/pom.xml moves the lookup to DIR" cfg_f_dir maven.config '-fn\n' '--fail-never (-fn)' -f pom.xml
tn "--file DIR moves the lookup to DIR" cfg_f_dir maven.config '-fn\n' '--fail-never (-fn)' --file
# cfg_f_clean FILE CONTENT: a -f naming a clean project hides the working directory's bad .mvn/FILE
cfg_f_clean() {
  mkproj "$1" "$2"
  local bad=$proj
  mkproj "$1" '\n'
  cwd=$bad MAVEN_BASEDIR='' argv_is yes '' -f "$proj" compile
}
tn "-f to a project with a clean .mvn/maven.config passes though the working directory's is bad" cfg_f_clean maven.config '-fn\n'
# cfg_f_missing FILE CONTENT OPT: a -f naming nothing leaves the lookup at the working directory
cfg_f_missing() {
  mkproj "$1" "$2"
  cwd=$proj MAVEN_BASEDIR='' run 25 "$script" -f "$proj/none" compile
  [[ $rc == 1 && $err == *"refuses $3 in .mvn/$1: "* && ! -s $LOG ]]
}
tn "a -f naming a missing file leaves the lookup at the working directory" cfg_f_missing maven.config '-fn\n' '--fail-never (-fn)'
cfg_empty_base() { # cfg_empty_base MODE: the -f directory cannot be entered, so Maven reads the working directory's file
  mkproj maven.config '-fn\n'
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
# cfg_symlinked_cwd FILE CONTENT OPT: the project's own file is not "another directory" when the working directory is a link to it
cfg_symlinked_cwd() {
  mkproj "$1" "$2"
  touch "$proj/pom.xml"
  ln -s "$proj" "$proj.link"
  cwd=$proj.link MAVEN_BASEDIR='' run 25 "$script" -f pom.xml compile
  [[ $rc == 1 && $err == *"refuses $3 in .mvn/$1: "* && ! -s $LOG ]]
}
tn "a symlinked working directory's own .mvn/maven.config is not labelled another directory" cfg_symlinked_cwd maven.config '-fn\n' '--fail-never (-fn)'
cfg_skipped() { # cfg_skipped FILE KIND: a .mvn/FILE that is no regular file is not read
  mkproj "$1" ''
  rm "$proj/.mvn/$1"
  case $2 in fifo) mkfifo "$proj/.mvn/$1" ;; dir) mkdir "$proj/.mvn/$1" ;; esac
  cwd=$proj MAVEN_BASEDIR='' argv_is yes '' compile
}
tn "a FIFO at .mvn/maven.config is skipped" cfg_skipped maven.config fifo
tn "a directory at .mvn/maven.config is skipped" cfg_skipped maven.config dir
# cfg_unreadable FILE CONTENT: a .mvn/FILE without read permission is refused, its path not printed
cfg_unreadable() {
  mkproj "$1" "$2"
  chmod 000 "$proj/.mvn/$1"
  cwd=$proj MAVEN_BASEDIR='' run 25 "$script"
  chmod 600 "$proj/.mvn/$1"
  [[ $rc == 1 && $err == *"cannot read .mvn/$1, which Maven would read."* && $err != *"$proj"* && ! -s $LOG ]]
}
if [[ $(id -u) == 0 ]]; then
  echo "SKIP an unreadable .mvn/maven.config is refused (running as root: mode 000 still reads)"
else
  tn "an unreadable .mvn/maven.config is refused, its path not printed" cfg_unreadable maven.config '-B\n'
fi
cfg_passes() { # cfg_passes FILE CONTENT: a .mvn/FILE holding CONTENT (printf %b) passes
  mkproj "$1" "$2"
  cwd=$proj MAVEN_BASEDIR='' argv_is yes '' compile
}
tn "a .mvn/maven.config comment line passes" cfg_passes maven.config '#-v\n'
tn "a .mvn/maven.config comment line ending in a double quote passes" cfg_passes maven.config '#say "x"\n'
tn "an empty .mvn/maven.config line passes" cfg_passes maven.config '\n-B\n\n'
tn "a -D value that looks like an option passes in .mvn/maven.config" cfg_passes maven.config '-Dx=-v\n'
tn "-T and 1C on separate .mvn/maven.config lines pass" cfg_passes maven.config '-T\n1C\n'
tn "an empty .mvn/maven.config passes" cfg_passes maven.config ''
define_across_sources() { # a lone -D ending MAVEN_ARGS does not reach into .mvn/maven.config
  mkproj maven.config 'java.home=x\n'
  cwd=$proj MAVEN_BASEDIR='' argv_is yes -D compile
}
tn "a lone -D at the end of MAVEN_ARGS leaves the first .mvn/maven.config line alone" define_across_sources

# jvm_secret_refused CONTENT OPT SECRET: cfg_refused on a .mvn/jvm.config that also checks SECRET is not printed
jvm_secret_refused() {
  cfg_refused jvm.config "$1" "$2" && [[ $err != *"$3"* ]]
}
for opt in -version --version -fullversion --full-version -Xinternalversion \
  -help --help -h '-?' -X --help-extra --dry-run --list-modules -d \
  --describe-module --validate-modules -jar -m --module -Xshare:dump \
  -XX:AOTMode=create -XX:+PrintFlagsInitial -XX:+PrintSharedArchiveAndExit \
  -XX:+JVMCIPrintProperties -XX:+ReplayCompiles; do
  tn "a .mvn/jvm.config holding '$opt' is refused as $opt" cfg_refused jvm.config "$opt" "$opt"
done
tn "the value of --describe-module=java.base in .mvn/jvm.config is not printed" \
  jvm_secret_refused '--describe-module=java.base' '--describe-module' 'java.base'
tn "the value of --module=SECRET_MOD in .mvn/jvm.config is not printed" \
  jvm_secret_refused '--module=SECRET_MOD' '--module' 'SECRET_MOD'
tn "a .mvn/jvm.config holding '--source 25' is refused as --source" cfg_refused jvm.config '--source 25' '--source'
tn "a .mvn/jvm.config holding '--source=25' is refused as --source" cfg_refused jvm.config '--source=25' '--source'
while IFS='|' read -r word opt; do
  tn "a .mvn/jvm.config holding '$word' is refused as $opt without printing its path" \
    jvm_secret_refused "$word" "$opt" 'SECRET_PATH'
done <<'EOF'
@SECRET_PATH|@argfile
-XX:VMOptionsFile=SECRET_PATH|-XX:VMOptionsFile
-XX:Flags=SECRET_PATH|-XX:Flags
-Xoptionsfile=SECRET_PATH|-Xoptionsfile
-javaagent:SECRET_PATH|-javaagent
-agentpath:SECRET_PATH|-agentpath
-agentlib:SECRET_PATH|-agentlib
-XrunSECRET_PATH|-Xrun
EOF
for opt in -Xlog:help -XX:StartFlightRecording:help -XX:StartFlightRecording=help; do
  tn "a .mvn/jvm.config holding '$opt' is refused as a help option" \
    cfg_refused jvm.config "$opt" 'a help option (-...:help or -...=help)'
done
tn "the value of -Xfoo=SECRET_VAL:help in .mvn/jvm.config is not printed" \
  jvm_secret_refused '-Xfoo=SECRET_VAL:help' 'a help option (-...:help or -...=help)' 'SECRET_VAL'
for sep in ' ' '\t' '\r' '\r\n'; do
  tn "a .mvn/jvm.config holding '-Xmx64m${sep}-version' is refused as -version" \
    cfg_refused jvm.config "-Xmx64m${sep}-version" '-version'
done
tn "a .mvn/jvm.config holding a NUL byte is refused" cfg_refused jvm.config '-ver\000sion' 'a NUL byte'
# jvm_big_nul: a NUL byte near the start of a file over 128 KiB, past a pipe's buffer, is still
# refused as a NUL byte, not as a failed check
jvm_big_nul() {
  mkproj jvm.config '-Xmx1g\000\n'
  head -c 200000 /dev/zero | tr '\0' ' ' >>"$proj/.mvn/jvm.config"
  cwd=$proj MAVEN_BASEDIR='' run 25 "$script"
  [[ $rc == 1 && $err == *"refuses a NUL byte in .mvn/jvm.config: "* && $err != *"cannot check"* && ! -s $LOG ]]
}
tn "a NUL byte near the start of a .mvn/jvm.config over 128 KiB is refused as a NUL byte" jvm_big_nul
tn 'a .mvn/jvm.config holding -ver\0163ion is refused as a backslash' cfg_refused jvm.config '-ver\\0163ion' 'a backslash'
tn 'a .mvn/jvm.config holding -Dfoo=a\b is refused as a backslash' cfg_refused jvm.config '-Dfoo=a\\b' 'a backslash'
for word in '-[v]ersion' '-versio*' '-versio?' '--add-exports foo*' '-Xlog:*' '-Xlog:h*' '-Xlog:[h]elp' \
  '-Dmaven.con?=x' '-D*=x' '-Dmaven.conf[=x'; do
  tn "a .mvn/jvm.config holding '$word' is refused as a glob character" \
    cfg_refused jvm.config "$word" 'a glob character (*, ? or [)'
done
# Each option that makes java load classes from a path ahead of Maven's own, in every spelling, is
# refused by the name the message prints (-Xbootclasspath for all of its forms).
while IFS='|' read -r word opt; do
  tn "a .mvn/jvm.config holding '$word' is refused as $opt, which loads classes ahead of Maven's own" \
    jvm_secret_refused "$word" "$opt" 'SECRET'
done <<'EOF'
-Xbootclasspath:x|-Xbootclasspath
-Xbootclasspath/a:x|-Xbootclasspath
-Xbootclasspath/p:x|-Xbootclasspath
-Xbootclasspath|-Xbootclasspath
-XbootclasspathSECRET|-Xbootclasspath
--patch-module=java.base=x|--patch-module
--patch-module java.base=x|--patch-module
--upgrade-module-path=x|--upgrade-module-path
--upgrade-module-path x|--upgrade-module-path
--module-path=x|--module-path
--module-path x|--module-path
-p x|-p
EOF
# The switches that unlock HotSpot's diagnostic and experimental options are refused; -XX:- turns
# them off and passes.
for word in -XX:+UnlockDiagnosticVMOptions -XX:+UnlockExperimentalVMOptions; do
  tn "a .mvn/jvm.config holding '$word' is refused as $word" cfg_refused jvm.config "$word" "$word"
done
tn "a .mvn/jvm.config holding '-XX:-UnlockDiagnosticVMOptions' passes" cfg_passes jvm.config '-XX:-UnlockDiagnosticVMOptions\n'
# The -D properties that make Maven load classes from a path before any goal runs are refused by
# exact name, with or without a value.
for word in -Dmaven.conf=x -Dmaven.conf -Dmaven.conf= -Dmaven.ext.class.path=x -Dmaven.ext.class.path; do
  tn "a .mvn/jvm.config holding '$word' is refused as ${word%%=*}" cfg_refused jvm.config "$word" "${word%%=*}"
done
# shellcheck disable=SC2016 # literal MAVEN_PROJECTBASEDIR references in jvm.config
tn 'a .mvn/jvm.config referencing ${MAVEN_PROJECTBASEDIR} on a safe path passes' \
  cfg_passes jvm.config '-XX:HeapDumpPath=${MAVEN_PROJECTBASEDIR}/h\n'
# shellcheck disable=SC2016 # literal MAVEN_PROJECTBASEDIR reference in jvm.config
tn 'a .mvn/jvm.config referencing $MAVEN_PROJECTBASEDIR on a safe path passes' \
  cfg_passes jvm.config '-XX:HeapDumpPath=$MAVEN_PROJECTBASEDIR/h\n'
# jvm_basedir_split CONTENT: a project path holding " -version" is split by an unquoted MAVEN_PROJECTBASEDIR reference in CONTENT, so it is refused as -version
jvm_basedir_split() {
  local dir
  dir=$(mktemp -d "$work/p.XXXXXX")/'bad -version'
  mkdir -p "$dir/.mvn"
  printf '%s\n' "$1" >"$dir/.mvn/jvm.config"
  cwd=$dir MAVEN_BASEDIR='' run 25 "$script"
  [[ $rc == 1 && $err == *"refuses -version in .mvn/jvm.config: "* && ! -s $LOG ]]
}
# shellcheck disable=SC2016 # literal MAVEN_PROJECTBASEDIR reference in jvm.config
tn 'a project path containing " -version" splits ${MAVEN_PROJECTBASEDIR} and is refused as -version' \
  jvm_basedir_split '-XX:HeapDumpPath=${MAVEN_PROJECTBASEDIR}'
# shellcheck disable=SC2016 # literal MAVEN_PROJECTBASEDIR reference in jvm.config
tn 'a project path containing " -version" splits $MAVEN_PROJECTBASEDIR and is refused as -version' \
  jvm_basedir_split '-XX:HeapDumpPath=$MAVEN_PROJECTBASEDIR'
# jvm_basedir_meta CHAR CONTENT MODE: a project directory whose name holds CHAR (and the marker
# SECRET), with CONTENT as its .mvn/jvm.config, as the working directory. MODE refuse: refused for
# a MAVEN_PROJECTBASEDIR reference with an & in the path; path: refused for the path (| \ or a
# newline), which the message does not print; empty: passes
jvm_basedir_meta() {
  local dir
  dir=$(mktemp -d "$work/bad${1}SECRET.XXXXXX")
  mkdir "$dir/.mvn"
  printf '%s\n' "$2" >"$dir/.mvn/jvm.config"
  if [[ -n $3 ]]; then
    cwd=$dir MAVEN_BASEDIR='' run 25 "$script"
    case $3 in
      refuse) [[ $rc == 1 && $err == *"refuses a MAVEN_PROJECTBASEDIR reference in .mvn/jvm.config while the project path holds an &: "* && ! -s $LOG ]] ;;
      path) [[ $rc == 1 && $err == *"refuses a project path holding |, a backslash or a newline: "* && $err == *"whenever it reads .mvn/jvm.config"* && $err != *SECRET* && ! -s $LOG ]] ;;
    esac
  else
    cwd=$dir MAVEN_BASEDIR='' argv_is yes '' compile
  fi
}
# shellcheck disable=SC2016 # literal MAVEN_PROJECTBASEDIR references in jvm.config
tn 'a project path containing | refuses ${MAVEN_PROJECTBASEDIR} in .mvn/jvm.config' \
  jvm_basedir_meta '|' '-XX:HeapDumpPath=${MAVEN_PROJECTBASEDIR}/h' path
# shellcheck disable=SC2016 # literal MAVEN_PROJECTBASEDIR reference in jvm.config
tn 'a project path containing & refuses $MAVEN_PROJECTBASEDIR in .mvn/jvm.config' \
  jvm_basedir_meta '&' '-XX:HeapDumpPath=$MAVEN_PROJECTBASEDIR/h' refuse
# bin/mvn builds its sed script from the project path whether or not the file names it
tn 'a project path containing | is refused although .mvn/jvm.config does not reference MAVEN_PROJECTBASEDIR' \
  jvm_basedir_meta '|' '-Xmx1g' path
tn 'a project path containing a backslash is refused although .mvn/jvm.config does not reference MAVEN_PROJECTBASEDIR' \
  jvm_basedir_meta "\\" '-Xmx1g' path
tn 'a project path containing a newline is refused although .mvn/jvm.config does not reference MAVEN_PROJECTBASEDIR' \
  jvm_basedir_meta $'\n' '-Xmx1g' path
tn 'a project path that injects sed commands (x|g;s#Xmx1g#version#;s|a|b) is refused' \
  jvm_basedir_meta 'x|g;s#Xmx1g#version#;s|a|b' '-Xmx1g' path
tn 'a project path containing & passes when .mvn/jvm.config does not reference MAVEN_PROJECTBASEDIR' \
  jvm_basedir_meta '&' '-Xmx1g' ''
# the path check applies only where the file is read
jvm_path_no_file() {
  local dir
  dir=$(mktemp -d "$work/bad|SECRET.XXXXXX")
  mkdir "$dir/.mvn"
  cwd=$dir MAVEN_BASEDIR='' argv_is yes '' compile
}
tn 'a project path containing | passes when there is no .mvn/jvm.config' jvm_path_no_file
for word in 'Ok.java' 'com.example.Main' '# comment' '# -version' '-cp . Main'; do
  tn "a .mvn/jvm.config holding '$word' is refused as a bare argument" \
    cfg_refused jvm.config "$word" 'a bare argument'
done
tn "a trailing --add-exports at EOF in .mvn/jvm.config is refused" \
  cfg_refused jvm.config '--add-exports' 'a trailing option without its value'
tn "a trailing -cp at EOF in .mvn/jvm.config is refused" \
  cfg_refused jvm.config '-Xmx1g -cp' 'a trailing option without its value'
for word in '--add-exports -Xmx1g' '-cp -Xmx1g' '-classpath -Xmx1g' '--class-path -Xmx1g'; do
  tn "a .mvn/jvm.config holding '$word' is refused as an option without its value" \
    cfg_refused jvm.config "$word" 'an option without its value'
done
tn "a .mvn/jvm.config holding '--add-exports -version' is refused as -version" \
  cfg_refused jvm.config '--add-exports -version' '-version'
tn "MAVEN_BASEDIR's .mvn/jvm.config is read and named as such" cfg_basedir_label jvm.config '-version\n' -version
tn "a parent directory's .mvn/jvm.config is read when the working directory has no .mvn/" cfg_parent_label jvm.config '-version\n' -version
tn "the working directory's own .mvn/ shadows a parent's .mvn/jvm.config" cfg_shadowed jvm.config '-version\n'
tn "-f DIR moves the .mvn/jvm.config lookup to DIR" cfg_f_dir jvm.config '-version\n' -version -f
tn "-f DIR/pom.xml moves the .mvn/jvm.config lookup to DIR" cfg_f_dir jvm.config '-version\n' -version -f pom.xml
tn "--file DIR moves the .mvn/jvm.config lookup to DIR" cfg_f_dir jvm.config '-version\n' -version --file
tn "-f to a project with a clean .mvn/jvm.config passes though the working directory's is bad" cfg_f_clean jvm.config '-version\n'
tn "a -f naming a missing file leaves the .mvn/jvm.config lookup at the working directory" cfg_f_missing jvm.config '-version\n' -version
# jvm_empty_base MODE: the -f directory cannot be entered, so the launcher's lookup result is empty and
# the working directory's bad .mvn/jvm.config is not read (unlike maven.config, which Maven reads there)
jvm_empty_base() {
  mkproj jvm.config '-version\n'
  local bad=-d status=0
  if [[ $1 == noaccess ]]; then bad=noaccess; fi
  mkdir "$proj/$bad"
  [[ $1 != noaccess ]] || chmod 000 "$proj/$bad"
  cwd=$proj MAVEN_BASEDIR='' argv_is yes '' -f "$bad" compile || status=$?
  [[ $1 != noaccess ]] || chmod 700 "$proj/$bad"
  return "$status"
}
tn "a -f naming a directory called -d leaves the launcher's lookup result empty, so cwd's bad .mvn/jvm.config is not read" jvm_empty_base dash
if [[ $(id -u) == 0 ]]; then
  echo "SKIP a -f naming a directory without search permission leaves the launcher's lookup result empty for .mvn/jvm.config (running as root: mode 000 still enters)"
else
  tn "a -f naming a directory without search permission leaves the launcher's lookup result empty, so cwd's bad .mvn/jvm.config is not read" jvm_empty_base noaccess
fi
tn "a symlinked working directory's own .mvn/jvm.config is not labelled another directory" cfg_symlinked_cwd jvm.config '-version\n' -version
tn "a FIFO at .mvn/jvm.config is skipped" cfg_skipped jvm.config fifo
tn "a directory at .mvn/jvm.config is skipped" cfg_skipped jvm.config dir
if [[ $(id -u) == 0 ]]; then
  echo "SKIP an unreadable .mvn/jvm.config is refused (running as root: mode 000 still reads)"
else
  tn "an unreadable .mvn/jvm.config is refused, its path not printed" cfg_unreadable jvm.config '-Xmx1g\n'
fi
# jvm_passes_fixture: the java-monolith fixture's .mvn/jvm.config passes
jvm_passes_fixture() {
  mkproj jvm.config ''
  cp "$root/tests/fixtures/java-monolith/.mvn/jvm.config" "$proj/.mvn/jvm.config"
  cwd=$proj MAVEN_BASEDIR='' argv_is yes '' compile
}
tn "java-monolith's .mvn/jvm.config passes" jvm_passes_fixture
for opt in \
  '--add-exports=jdk.compiler/com.sun.tools.javac.api=ALL-UNNAMED' \
  '--add-reads java.base=ALL-UNNAMED' \
  '--add-reads=java.base=ALL-UNNAMED' \
  '--add-modules java.se' \
  '--add-modules=java.se' \
  '--limit-modules java.se' \
  '--limit-modules=java.se' \
  '--enable-native-access ALL-UNNAMED' \
  '--enable-native-access=ALL-UNNAMED' \
  '-Xmx1g -Dfile.encoding=UTF-8 -Dfoo=help -Dprop=[1,2) -Dfilter=*.xml -showversion --disable-@files' \
  '-Xlog:gc*:stdout' \
  '-Dfoo=[1,2)' \
  '-Dmaven.config.x=1' \
  '-Dmaven.conf.x=1' \
  '-cp x' \
  '-classpath x' \
  '--class-path x' \
  '--class-path=x'; do
  tn "a .mvn/jvm.config holding '$opt' passes" cfg_passes jvm.config "$opt\n"
done
tn "an empty .mvn/jvm.config passes" cfg_passes jvm.config ''
tn "a whitespace-only .mvn/jvm.config passes" cfg_passes jvm.config '   \t\r\n'
# jvm_nul_shim TOOL BODY: a project with a clean .mvn/jvm.config, run with a TOOL (tr or wc) that
# BODY replaces, which makes the NUL-byte check itself fail
jvm_nul_shim() {
  local shim
  shim=$(mktemp -d "$work/shim.XXXXXX")
  printf '#!/bin/sh\n%s\n' "$2" >"$shim/$1"
  chmod +x "$shim/$1"
  mkproj jvm.config '-Xmx1g\n'
  cwd=$proj MAVEN_BASEDIR='' PATH=$shim:$PATH run 25 "$script"
  [[ $rc == 1 && $err == *"cannot check .mvn/jvm.config for NUL bytes"* && $err != *"a NUL byte in"* && ! -s $LOG ]]
}
tn "a tr that fails is refused as a failed NUL check, not as a NUL byte" jvm_nul_shim tr 'exit 1'
tn "a wc that fails is refused as a failed NUL check, not as a NUL byte" jvm_nul_shim wc 'exit 1'
tn "a wc that prints no count is refused as a failed NUL check, not as a NUL byte" jvm_nul_shim wc 'echo x'

# The JVM options variables get the .mvn/jvm.config rules, each as its reader splits it: the
# launcher's MAVEN_OPTS and MAVEN_DEBUG_OPTS at space, tab and newline with literal quotes and
# globbing, the JVM's five at any white space with quotes grouping and no glob.
launcher_vars='MAVEN_OPTS MAVEN_DEBUG_OPTS'
jvm_vars='JAVA_TOOL_OPTIONS JDK_JAVA_OPTIONS _JAVA_OPTIONS OPENJ9_JAVA_OPTIONS IBM_JAVA_OPTIONS'
late_vars='_JAVA_OPTIONS OPENJ9_JAVA_OPTIONS IBM_JAVA_OPTIONS' # java applies these after the command line
# var_refused VAR VALUE OPT [SECRET]: with VAR holding VALUE, exit 1 naming OPT as found in VAR,
# SECRET (if given) not printed, the launcher never run
var_refused() {
  local -x "$1=$2"
  run 25 "$script"
  [[ $rc == 1 && $err == *"refuses $3 in $1: "* && ! -s $LOG && ( -z ${4:-} || $err != *"$4"* ) ]]
}
var_passes() { # var_passes VAR VALUE: with VAR holding VALUE, the call passes
  local -x "$1=$2"
  argv_is yes '' compile
}
for var in $launcher_vars $jvm_vars; do
  tn "$var=-version is refused as -version" var_refused "$var" '-version' '-version'
  tn "$var=-Xmx1g passes" var_passes "$var" '-Xmx1g'
  tn "an empty $var passes" var_passes "$var" ''
  tn "$var holding the launcher's own --sun-misc-unsafe-memory-access=allow passes" \
    var_passes "$var" '--sun-misc-unsafe-memory-access=allow -Xmx1g'
  tn "$var holding '--add-exports x=ALL-UNNAMED' passes" var_passes "$var" '--add-exports x=ALL-UNNAMED'
  tn "$var holding '-Dhttp.nonProxyHosts=*.x' passes" var_passes "$var" '-Dhttp.nonProxyHosts=*.x'
  tn "a $var of space, tab and newline only passes" var_passes "$var" $' \t\n'
  for word in java.home user.dir; do
    tn "$var holding -D$word=SECRET_VAL is refused as -D$word" var_refused "$var" "-D$word=SECRET_VAL" "-D$word" SECRET_VAL
    tn "$var holding -D$word is refused as -D$word" var_refused "$var" "-D$word" "-D$word"
  done
  for word in -XXaltjvm -J-XXaltjvm; do
    tn "$var holding $word=SECRET_VAL is refused as $word" var_refused "$var" "$word=SECRET_VAL" "$word" SECRET_VAL
  done
  for word in java.class.path classworlds.conf maven.home maven.multiModuleProjectDirectory; do
    if [[ " $late_vars " == *" $var "* ]]; then
      tn "$var holding -D$word=SECRET_VAL is refused as -D$word" var_refused "$var" "-D$word=SECRET_VAL" "-D$word" SECRET_VAL
    else
      tn "$var holding -D$word=x passes: bin/mvn's own words come after it" var_passes "$var" "-D$word=x"
    fi
  done
done
# the four properties a late variable refuses are inert in .mvn/jvm.config, which comes before bin/mvn's own words
for word in java.class.path classworlds.conf maven.home maven.multiModuleProjectDirectory; do
  tn "a .mvn/jvm.config holding -D$word=x passes" cfg_passes jvm.config "-D$word=x\n"
done
for word in java.home user.dir; do
  tn "a .mvn/jvm.config holding -D$word=x is refused as -D$word" cfg_refused jvm.config "-D$word=x" "-D$word"
done
for word in -XXaltjvm -J-XXaltjvm; do
  tn "a .mvn/jvm.config holding $word=x is refused as $word" cfg_refused jvm.config "$word=x" "$word"
done
# jdk_vm_refused VALUE: JDK_ALTERNATE_VM, a path to another JVM, is refused whatever it holds, by name
jdk_vm_refused() {
  local -x JDK_ALTERNATE_VM=$1
  run 25 "$script"
  [[ $rc == 1 && $err == *"refuses JDK_ALTERNATE_VM: "* && $err != *SECRET_VAL* && ! -s $LOG ]]
}
tn "JDK_ALTERNATE_VM holding a path is refused by name, not by value" jdk_vm_refused /SECRET_VAL
tn "JDK_ALTERNATE_VM holding a space is refused" jdk_vm_refused ' '
tn "an empty JDK_ALTERNATE_VM passes" var_passes JDK_ALTERNATE_VM ''
# one variable of each reader holds every rule class of the .mvn/jvm.config cases
for var in MAVEN_OPTS JAVA_TOOL_OPTIONS; do
  while IFS='|' read -r word opt secret; do
    tn "$var holding '$word' is refused as $opt" var_refused "$var" "$word" "$opt" "$secret"
  done <<'EOF'
-XX:+ReplayCompiles|-XX:+ReplayCompiles|
--module=SECRET_MOD|--module|SECRET_MOD
--source 25|--source|
-javaagent:SECRET_PATH|-javaagent|SECRET_PATH
@SECRET_PATH|@argfile|SECRET_PATH
-Xlog:help|a help option (-...:help or -...=help)|
-Xfoo=SECRET_VAL:help|a help option (-...:help or -...=help)|SECRET_VAL
-Xbootclasspath/a:SECRET_PATH|-Xbootclasspath|SECRET_PATH
-p x|-p|
-XX:+UnlockDiagnosticVMOptions|-XX:+UnlockDiagnosticVMOptions|
-Dmaven.conf=x|-Dmaven.conf|
-Dmaven.ext.class.path=x|-Dmaven.ext.class.path|
foo|a bare argument|
--add-exports -Xmx1g|an option without its value|
--add-exports -version|-version|
-Xmx1g --add-exports|a trailing option without its value|
-Xmx1g -cp|a trailing option without its value|
EOF
done
# the JVM's split: any white space separates, quotes group and vanish anywhere in a word
for var in $jvm_vars; do
  tn "a $var of white space only passes" var_passes "$var" $' \t\n\v\f\r'
  tn "$var holding a quoted \"-Xlog:help\" is refused as a help option" \
    var_refused "$var" '"-Xlog:help"' 'a help option (-...:help or -...=help)'
  tn "$var holding -Xlog:\"help\" is refused as a help option" \
    var_refused "$var" '-Xlog:"help"' 'a help option (-...:help or -...=help)'
  tn "$var holding a quoted '-version' is refused as -version" var_refused "$var" "'-version'" '-version'
  tn "$var holding an unmatched quote before -version is refused as -version" \
    var_refused "$var" '-Xmx1g "-version' '-version'
  tn "$var holding an empty quoted word is refused as a bare argument" \
    var_refused "$var" '-Xmx1g ""' 'a bare argument'
  for sep in $'\v' $'\f' $'\r' $'\n' $'\t'; do
    tn "$var holding -Xmx1g and -version around a separator (octal $(printf %o "'$sep")) is refused as -version" \
      var_refused "$var" "-Xmx1g${sep}-version" '-version'
  done
  tn "$var holding -Dx=\"a b\" passes" var_passes "$var" '-Dx="a b"'
  tn "$var holding a glob in a non -D word passes: the JVM expands none" var_passes "$var" '-Xfoo?'
  tn "$var holding a backslash in a non -D word passes: the JVM expands none" var_passes "$var" '-Xfoo\b'
done
# the launcher's split: space, tab and newline only, quotes literal, globs expanded
# glob_message VAR: the glob refusal names the launcher's unquoted expansion, not MAVEN_OPTS alone
glob_message() {
  var_refused "$1" '-versio?' 'a glob character (*, ? or [)' && [[ $err == *"launcher expands it unquoted"* ]]
}
for var in $launcher_vars; do
  tn "$var holding a glob is refused with the launcher's unquoted expansion as the reason" glob_message "$var"
  tn "$var holding -Xmx1g and -version on two lines is refused as -version" \
    var_refused "$var" $'-Xmx1g\n-version' '-version'
  tn "$var holding -Xmx1g and -version around a tab is refused as -version" \
    var_refused "$var" $'-Xmx1g\t-version' '-version'
  tn "$var holding -versio? is refused as a glob character" \
    var_refused "$var" '-versio?' 'a glob character (*, ? or [)'
  # bash 5.0 as /bin/sh expands it into a file named -version
  tn "$var holding -ver\\sion is refused as a backslash" var_refused "$var" '-ver\sion' 'a backslash'
  tn "$var holding a backslash in a -D name is refused" var_refused "$var" '-Dmaven\.conf=x' 'a backslash'
  tn "$var holding a backslash in a -D value passes" var_passes "$var" '-Dx=a\b=c'
  tn "$var holding a quoted \"-version\" is refused as a bare argument: the quotes are literal" \
    var_refused "$var" '"-version"' 'a bare argument'
  tn "$var holding -Xmx1g and -version around a vertical tab passes: one word" \
    var_passes "$var" $'-Xmx1g\v-version'
  tn "$var holding -Dx=\"a b\" is refused: the launcher splits it at the space" \
    var_refused "$var" '-Dx="a b"' 'a bare argument'
done

# The screen reads its words with no here-string, which needs a temp file: when bash cannot create
# one (TMPDIR unwritable) the read fails with errexit off and the words go through unscreened.
no_here_string() { ! command grep -q '<<' "$script"; }
tn "mvn_checked.sh holds no here-string and no here-document" no_here_string
# big_refused SOURCE: with TMPDIR unwritable and a word that ends java after over 64 KiB of white
# space (a here-string goes through a temp file above a pipe's capacity), -version is still refused
big_refused() {
  local pad
  pad=$(head -c 100000 /dev/zero | tr '\0' "${2:- }"; echo .)
  pad=${pad%.}
  case $1 in
    MAVEN_OPTS) MAVEN_OPTS="$pad-version" TMPDIR=/proc run 25 "$script" ;;
    jvm.config) mkproj jvm.config "$pad-version\n" && cwd=$proj MAVEN_BASEDIR='' TMPDIR=/proc run 25 "$script" ;;
    maven.config) mkproj maven.config "$pad-version\n" && cwd=$proj MAVEN_BASEDIR='' TMPDIR=/proc run 25 "$script" ;;
  esac
  [[ $rc == 1 && $err == *"refuses "*"-v"*" in "* && ! -s $LOG ]]
}
if (TMPDIR=/proc /bin/bash -c ': <<<"$1"' _ "$(head -c 100000 /dev/zero | tr '\0' a)") 2>/dev/null; then
  echo "SKIP a failing temp file cannot open the screen (this bash falls back to another directory, as it does for a user other than root, or reads a here-string without a temp file)"
else
  tn "an unwritable TMPDIR cannot open the screen of a big MAVEN_OPTS" big_refused MAVEN_OPTS
  tn "an unwritable TMPDIR cannot open the screen of a big .mvn/jvm.config" big_refused jvm.config
  tn "an unwritable TMPDIR cannot open the screen of a big .mvn/maven.config" big_refused maven.config $'\n'
fi

[[ $fails == 0 ]] || {
  echo "$fails case(s) failed"
  exit 1
}
