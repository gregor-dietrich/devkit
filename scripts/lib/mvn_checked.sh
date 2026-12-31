#!/bin/bash

# The Maven every devkit target runs (MVN_CMD, set by get_maven.sh): the pinned launcher
# get_maven.sh exports (MVN_LAUNCHER) with Maven resolver's trusted checksums on, so that a plugin,
# plugin dependency or annotation processor listed in java/checksums/checksums.sha256 fails the
# build when the bytes differ. The keys sit last on the command line, after the call's own
# arguments: of two equal keys the last wins, and the command line beats MAVEN_ARGS and
# .mvn/maven.config, so none of those can override them. Nor can they take the keys out of the
# options: a token in double quotes right after the call's arguments (the end sentinel) ends any
# argument that starts with a double quote but does not end with one, which Maven 3.10.3 would
# otherwise join every later word into, and a token in double quotes first on the command line (the
# start sentinel) is a backstop behind the refusal of a double quote at a word's edge: it ends a
# double quote MAVEN_ARGS opens should this check's split and the launcher's ever differ. The
# launcher reads no mavenrc file (MAVEN_SKIP_RC), which it would source after this check, where one
# can set what is refused here or end the call with 0. A -- in any spelling Maven reads as one
# (after which Maven takes every word for a goal: --, or one after an option's first letter or its
# =, as -B-- or --quiet=--) among the call's arguments or the words of MAVEN_ARGS is refused. The
# words of MAVEN_ARGS are the ones the launcher makes of it: it splits at spaces, tabs and newlines,
# lets a single or double quote group a word, and removes the quotes, so -""X is -X and "-v" is -v.
# A word of MAVEN_ARGS or a line of the .mvn/maven.config Maven will read (the file in the nearest
# directory with a .mvn directory, found as the launcher finds it from the working directory or the
# POM or directory the first -f or --file among the call's own arguments names (the working
# directory when the launcher cannot enter that directory), or in MAVEN_BASEDIR when set and not
# empty; read only when a regular file or a link to one, and an unreadable one fails the call; one
# argument per line, a line ending at a line feed or a carriage return, blank lines and lines
# starting with # skipped, nothing trimmed) is refused when it starts or ends with a double quote,
# which Maven joins with the words after it or strips, or when it is an option that lets a target
# pass while a gate fails: --fail-never, which ignores every failure; --non-recursive, --projects
# and --resume-from, which leave modules unbuilt; and --version, --help, --encrypt-master-password
# and --encrypt-password, which end Maven before any goal runs. Every spelling Maven reads as one of
# them is refused (with one or two dashes, with a value after =, as a one-letter option with more
# text after it, or after another option's first letter or its =: -v, --v, -version, --projects=x,
# -vx, -B-v, --quiet=-v), and the message names the option and where it was found, never the word
# or its value. The call's own arguments are not checked for these: the scripts pass -N, -pl and
# -f themselves. A -D of MAVEN_ARGS or the config file is refused when it sets java.home (the java
# the test forks run) or maven.ext.class.path (an extension loaded from a path, which can end Maven
# with 0 before any goal), written as -D or --define with one or two dashes, the name in the same
# word, after = or in the next word; one joined to another option (-B-D name) is not looked for.
# Otherwise a -D is checked only for a double quote at an edge. -f (#314), -l and a goal word there
# are not refused (docs/contract.md).
# The .mvn/jvm.config in raw_base (the lookup result or MAVEN_BASEDIR before falling back to pwd,
# matching bin/mvn evaluating "$MAVEN_PROJECTBASEDIR/.mvn/jvm.config" directly, so an empty base
# reads /.mvn/jvm.config) is also screened when a regular file or symlink to one (and an unreadable
# one fails the call). Refused: a project path holding |, a backslash or a newline (bin/mvn builds a
# sed command from it whenever it reads the file); NUL bytes; backslashes (which /bin/sh echo can
# expand); a MAVEN_PROJECTBASEDIR reference when the project path holds an & (sed's replacement).
# Lines are joined on CR/LF without stripping #, MAVEN_PROJECTBASEDIR is substituted, and the
# resulting unquoted words (split at spaces and tabs, not globbed here) are screened for: JVM
# exit/help options (-version, -XX:+ReplayCompiles, -Xlog:help ...), --source, @argfiles,
# options-files, agents and another JVM library (-XXaltjvm=, -J-XXaltjvm=), options that load
# classes from a path ahead of Maven's own (-Xbootclasspath*, --patch-module,
# --upgrade-module-path, --module-path, -p), the -D properties maven.conf and maven.ext.class.path
# (classes from a path), java.home (the java the test forks run) and user.dir (the project Maven
# builds), -XX:+UnlockDiagnosticVMOptions and -XX:+UnlockExperimentalVMOptions, glob characters
# (*, ? or [) in a -D property name or, except in a -Xlog: word whose text before the first glob
# character is not a prefix of -Xlog:help, in any other word (a glob in a -D value is fine: the
# expansion keeps the -D<name>= prefix), bare non-option arguments, and space-taking options (the
# module options, -cp, -classpath and --class-path) missing their value.
# The variables MAVEN_OPTS and MAVEN_DEBUG_OPTS (launcher_vars), which the launcher expands unquoted,
# and JAVA_TOOL_OPTIONS, JDK_JAVA_OPTIONS, _JAVA_OPTIONS, OPENJ9_JAVA_OPTIONS and IBM_JAVA_OPTIONS
# (jvm_vars), which java reads, are screened for the same rules, each as its reader splits it, and
# the messages name the variable, never its value. The launcher splits at spaces, tabs and newlines,
# keeps quotes literal and globs (the glob rule applies, and a backslash outside a -D value is
# refused, which bash 5.0 as /bin/sh reads as a pattern character); java splits at any white space
# character (space, \t, \n, \v, \f, \r), lets a single or double quote group a word and removes it,
# and expands no glob (the glob rule does not apply). _JAVA_OPTIONS, OPENJ9_JAVA_OPTIONS and
# IBM_JAVA_OPTIONS (late_vars) may not hold the -D properties java.class.path, classworlds.conf,
# maven.home and maven.multiModuleProjectDirectory either: java applies them after the command line,
# so they override bin/mvn's own words. A JDK_ALTERNATE_VM with any value is refused too: java
# loads another JVM library from it. Every split here is split_words, which does no I/O: a
# here-string needs a temp file, and when bash cannot create it the read fails with errexit off,
# which would let the words through unscreened.
# failIfMissing=false lets what the file does not list (the project's own artifacts) through.
# record=false keeps a record=true of MAVEN_ARGS, .mvn/maven.config or the call's arguments from
# writing what the build resolves instead of verifying it. originAware=false keys the file by path,
# not by repository id, so a mirror cannot bypass it. The basedir is absolute: a relative one
# resolves against the local repository. A missing or empty file fails the build, which it would
# otherwise verify nothing against. scripts/maven_checksums.sh records the file with the same keys
# plus record=true.
# -Ddevkit.jdk.range=[N,N+1) makes the parent's enforcer execution require the JDK major
# JAVA_VERSION (the project Makefile's) names; it too sits last, which beats the POM's default,
# MAVEN_ARGS and the call's arguments. The two logger keys raise maven-compiler-plugin's and
# maven-pmd-plugin's loggers to WARN: -q keeps ERROR only, and only a per-logger key survives it, so
# javac's warnings (under -Werror the reason a build fails) and the PMD and CPD findings the parent
# prints (printFailingErrors) show with file and line. They go on every call that does not ask for
# debug output, so a non-quiet call also sees those two loggers at WARN, and a project's own setting
# of the same keys in MAVEN_ARGS or .mvn/maven.config is overridden; they go before the call's own
# arguments, which may thus set them. Under -X or --debug (one of the call's arguments, or a word of
# MAVEN_ARGS as the launcher splits it) they are left out, so the debug output is complete.
set -euo pipefail
shopt -u nocasematch # an exported BASHOPTS can fold every case and [[ == ]] match

source=${BASH_SOURCE[0]}
dir=$(cd "$(dirname "$source")/../../java/checksums" && pwd)
[[ -s $dir/checksums.sha256 ]] || {
    echo "ERROR: $dir/checksums.sha256 is missing or empty; builds would verify nothing." >&2
    exit 1
}
[[ ${JAVA_VERSION:-} =~ ^[1-9][0-9]*$ ]] || {
    echo "ERROR: JAVA_VERSION in the project Makefile must be a JDK major version such as 25, got '${JAVA_VERSION:-}'." >&2
    exit 1
}
loggers=(
    -Dorg.slf4j.simpleLogger.log.org.apache.maven.plugin.compiler=warn
    -Dorg.slf4j.simpleLogger.log.org.apache.maven.plugins.pmd=warn
)
# jvm_file_re, exit_re and jvm_help_re are copies of scripts/gate.sh's file_re (without -D), exit_re
# and help_re, which scripts/hooks/pre-push.sh duplicates: tests/hooks_test.sh's
# case_jvm_screen_parity pins them to each other.
jvm_file_re='@|-XX:VMOptionsFile=|-XX:Flags=|-Xoptionsfile=|-javaagent:|-agentpath:|-agentlib:|-Xrun|-XXaltjvm=|-J-XXaltjvm='
exit_re='-version|--version|-fullversion|--full-version|-Xinternalversion|-help|--help|-h|-[?]|-X|--help-extra|--dry-run|--list-modules|-d|--describe-module|--validate-modules|-jar|-m|--module|-Xshare:dump|-XX:AOTMode=create|-XX:[+]PrintFlagsInitial|-XX:[+]PrintSharedArchiveAndExit|-XX:[+]JVMCIPrintProperties|-XX:[+]ReplayCompiles'
jvm_exit_re='^('"$exit_re"')(=|$)'
jvm_prefix_re='^('"$jvm_file_re"')'
jvm_help_re='^-[^[:space:]]*[:=]help$'
# the options that make java load classes from a path ahead of Maven's own (jvm only: gate.sh has none)
jvm_code_re='^(-Xbootclasspath|--patch-module(=|$)|--upgrade-module-path(=|$)|--module-path(=|$)|-p$)'
# the switches that unlock HotSpot's diagnostic and experimental options, behind which sit options no
# list here tracks (-XX:+ReplayCompiles ends java with 0, JVMCI loads a native library); HotSpot
# takes them only in this exact spelling
jvm_unlock_re='^-XX:[+](UnlockDiagnosticVMOptions|UnlockExperimentalVMOptions)$'
# the variables bin/mvn's launcher and java read, each screened as its reader splits it
launcher_vars='MAVEN_OPTS MAVEN_DEBUG_OPTS'
jvm_vars='JAVA_TOOL_OPTIONS JDK_JAVA_OPTIONS _JAVA_OPTIONS OPENJ9_JAVA_OPTIONS IBM_JAVA_OPTIONS'
# the jvm_vars java applies after the command line, so a -D in them overrides bin/mvn's own
# -classpath and -D words (the OpenJ9 two are unmeasured, and fail closed); in the others those
# come after
late_vars='_JAVA_OPTIONS OPENJ9_JAVA_OPTIONS IBM_JAVA_OPTIONS'
refuse() { # refuse TEXT: the message on stderr, then the end of the check's subshell
    echo "ERROR: mvn_checked.sh $1" >&2
    exit 1
}
# refused_name NAME: when NAME (an option without its dashes) is one the targets refuse, sets opt to
# the option as the messages name it and kind to why it is refused
refused_name() {
    case $1 in
        fn | fail-never) opt='--fail-never (-fn)' kind=fail ;;
        N | non-recursive) opt='--non-recursive (-N)' kind=narrow ;;
        pl | projects) opt='--projects (-pl)' kind=narrow ;;
        rf | resume-from) opt='--resume-from (-rf)' kind=narrow ;;
        v | version) opt='--version (-v)' kind=exit ;;
        h | help) opt='--help (-h)' kind=exit ;;
        emp | encrypt-master-password) opt='--encrypt-master-password (-emp)' kind=exit ;;
        ep | encrypt-password) opt='--encrypt-password (-ep)' kind=exit ;;
        *) return 1 ;;
    esac
}
# spelled WORD: WORD, which starts with -, up to its first = and without up to two leading dashes, is
# a refused option's name (none holds an = or starts with -)
spelled() {
    local name=${1%%=*}
    name=${name#-}
    refused_name "${name#-}"
}
# refused_word WORD: when Maven would read WORD, which starts with -, as a refused option, sets opt
# and kind
refused_word() {
    local rest
    spelled "$1" && return 0
    # -Nx, -vx and -hx: Maven acts on the one-letter option and takes the rest as more options or
    # ignores it
    if [[ $1 != --* ]]; then
        case ${1:1:1} in N | v | h) refused_name "${1:1:1}" && return 0 ;; esac
    fi
    # what follows the first = (--quiet=-v), and what follows a short option's first letter (-B-v)
    if [[ $1 == *=* ]]; then
        rest=${1#*=}
        if [[ $rest == -* ]] && spelled "$rest"; then return 0; fi
    fi
    if [[ $1 != --* ]]; then
        rest=${1:2}
        if [[ $rest == -* ]] && spelled "$rest"; then return 0; fi
    fi
    return 1
}
# check_define WORD: refuses WORD when it sets one of the two properties below. A lone -D or --define
# leaves the property to the next WORD (want_name).
check_define() {
    local name
    if [[ $want_name == 1 ]]; then
        name=$1 want_name=0
    else
        case $1 in
            -D | --D | -define | --define) want_name=1; return 0 ;;
            --D=* | -define=* | --define=*) name=${1#*=} ;;
            -D*) name=${1#-D} name=${name#=} ;;
            *) return 0 ;;
        esac
    fi
    name=${name%%=*}
    case ${name//[[:space:]]/} in # Maven trims the name
        java.home) refuse "refuses -Djava.home in $src: surefire and failsafe would run the tests on the java it names. Remove it; JAVA_HOME sets the JDK of the whole build." ;;
        maven.ext.class.path) refuse "refuses -Dmaven.ext.class.path in $src: Maven would load an extension from a path before any goal runs, which can end the build with success. Remove it; .mvn/extensions.xml declares an extension." ;;
    esac
}
# check_word WORD: the rules for a word of MAVEN_ARGS or a line of the config file, found in src
# (the name of the source, for the messages) as noun (word or line)
check_word() {
    if [[ $1 == \"* || $1 == *\" ]]; then
        # the config file is parsed on its own: a quote there joins only its later lines
        local forced=''
        [[ $src != MAVEN_ARGS ]] || forced='take in the arguments a target forces or '
        refuse "refuses a $noun of $src that starts or ends with a double quote: Maven would join it with the arguments after it or strip the quote, which can ${forced}hide an option."
    fi
    check_define "$1"
    [[ $1 == -* && $1 != -D* ]] || return 0
    refused_word "$1" || return 0
    case $kind in
        fail) refuse "refuses $opt in $src: Maven would ignore every failure, so a failing gate would pass. Remove it; --fail-at-end still reports every failing module." ;;
        narrow) refuse "refuses $opt in $src: Maven would leave modules unbuilt, so their gates would not run. Remove it; ONLY narrows a target to modules instead." ;;
        *) refuse "refuses $opt in $src: Maven would end before any goal runs, so no gate would run. Remove it." ;;
    esac
}
# scan_word WORD [UNQUOTED]: notes in want_debug that WORD is -X or --debug, and refuses UNQUOTED
# (WORD, unless given: the call's own words are scanned without their quote characters) when Maven
# would read it as a --, which GnuParser splits off -B--, -q--, -B=-- and --quiet=-- too, and after
# which Maven takes every later word, the checksum keys included, for a goal
scan_word() {
    local w=${2-$1}
    case $1 in -X | --debug) want_debug=1 ;; esac
    if [[ $w == -- ]] ||
        { [[ $w == -* && $w != -D* ]] &&
            { [[ $w == *=* && ${w#*=} == -- ]] || [[ $w != --* && ${w:2} == -- ]]; }; }; then
        refuse "refuses --, in any spelling Maven reads as one (-B--, --quiet=--), after which Maven would take its checksum keys for goals."
    fi
}
# args_word WORD: scan_word and check_word for a word of MAVEN_ARGS
args_word() {
    scan_word "$1"
    check_word "$1"
}
# split_words SEPS TEXT [QUOTES]: sets parts to the words of TEXT, split at the characters of SEPS,
# where each character of QUOTES (default none) groups a word and is removed (an unmatched one takes
# the rest; "" is an empty word), byte by byte: no backslash, no expansion, no I/O
split_words() {
    local seps=$1 text=$2 quotes=${3-} word='' in_word=false quote='' c i
    parts=()
    for ((i = 0; i < ${#text}; i++)); do
        c=${text:i:1}
        if [[ -n $quote ]]; then
            if [[ $c == "$quote" ]]; then quote=; else word+=$c; fi
        elif [[ -n $quotes && $quotes == *"$c"* ]]; then
            quote=$c in_word=true
        elif [[ $seps == *"$c"* ]]; then
            if [[ $in_word == true ]]; then parts+=("$word") word='' in_word=false; fi
        else
            word+=$c in_word=true
        fi
    done
    if [[ $in_word == true ]]; then parts+=("$word"); fi
}
# The launcher's own lookup of the project base directory, command for command (bin/mvn of Maven
# 3.10.3): the walk up from the working directory, or from what the first -f or --file argument
# names, to the nearest directory with a .mvn directory. Like the launcher's, they run without
# errexit: a failing cd leaves the base empty there too, which Maven reads as the working directory
# (check_maven_args does the same).
find_file_argument_basedir() (
    set +e
    basedir=$(pwd)
    found_file_switch=0
    for arg in "$@"; do
        if [ ${found_file_switch} -eq 1 ]; then
            if [ -d "${arg}" ]; then
                basedir=$(cd "${arg}" && pwd -P)
            elif [ -f "${arg}" ]; then
                basedir=$(dirname "${arg}")
                basedir=$(cd "${basedir}" && pwd -P)
            fi
            break
        fi
        if [[ $arg == -f || $arg == --file ]]; then
            found_file_switch=1
        fi
    done
    printf '%s\n' "${basedir}"
)
find_maven_basedir() (
    set +e
    basedir=$(find_file_argument_basedir "$@")
    wdir="${basedir}"
    while :; do
        if [ -d "$wdir"/.mvn ]; then
            basedir=$wdir
            break
        fi
        if [ "$wdir" = '/' ]; then
            break
        fi
        wdir=$(cd "$wdir/.."; pwd)
    done
    printf '%s\n' "${basedir}"
)
# src_label BASE NAME: sets src to where the .mvn/NAME of BASE (empty: the launcher's lookup found no
# directory) is read from, for the messages
src_label() {
    if [[ -n $1 && ( $1 == "$(pwd)" || $1 == "$(pwd -P)" ) ]]; then
        src=.mvn/$2
    elif [[ -n ${MAVEN_BASEDIR:-} ]]; then
        src="MAVEN_BASEDIR's .mvn/$2"
    else
        src="the .mvn/$2 of another directory"
    fi
}
# check_jvm_regexes: refuses when the JVM options regular expressions do not work in this bash
check_jvm_regexes() {
    # bash 3.2 reads a regex it cannot compile as no match, so the screens are checked on known
    # positives first.
    if ! { [[ '-version' =~ $jvm_exit_re ]] && [[ '-XX:+ReplayCompiles' =~ $jvm_exit_re ]] &&
        [[ '-javaagent:/x' =~ $jvm_prefix_re ]] && [[ '-XXaltjvm=/x' =~ $jvm_prefix_re ]] &&
        [[ '-J-XXaltjvm=/x' =~ $jvm_prefix_re ]] && [[ '-Xlog:help' =~ $jvm_help_re ]] &&
        [[ '-Xbootclasspath/a:x' =~ $jvm_code_re ]] && [[ '--module-path=x' =~ $jvm_code_re ]] &&
        [[ '-p' =~ $jvm_code_re ]] && [[ ! '-Xmx1g' =~ $jvm_exit_re ]] &&
        [[ ! '-Xmx1g' =~ $jvm_prefix_re ]] && [[ ! '-Xmx1g' =~ $jvm_help_re ]] &&
        [[ ! '-Xmx1g' =~ $jvm_code_re ]] && [[ ! '-Dp=x' =~ $jvm_code_re ]] &&
        [[ '-XX:+UnlockDiagnosticVMOptions' =~ $jvm_unlock_re ]] &&
        [[ ! '-XX:-UnlockDiagnosticVMOptions' =~ $jvm_unlock_re ]]; }; then
        refuse "cannot screen $src: its JVM options regular expressions do not work in this bash."
    fi
}
# check_jvm_words CHECK_GLOB WORD...: the rules of a JVM options word (src names where the words come
# from), for each WORD in turn; CHECK_GLOB 0 skips the glob and backslash rules, for a reader that
# expands no glob
check_jvm_words() {
    local check_glob=$1 word expect_val=0 opt name lit glob
    shift
    for word; do
        if [[ $word =~ $jvm_exit_re ]]; then
            opt=${BASH_REMATCH[1]}
            refuse "refuses $opt in $src: java would end or replace Maven's main class before any goal runs, so no gate would run. Remove it."
        fi
        if [[ $word == --source || $word == --source=* ]]; then
            refuse "refuses --source in $src: java would run a source file instead of Maven, so no gate would run. Remove it."
        fi
        if [[ $word =~ $jvm_prefix_re ]]; then
            opt=${BASH_REMATCH[1]%[:=]}
            refuse "refuses ${opt/#@/@argfile} in $src: java would read options from a file, load an agent or load another JVM before Maven runs. Remove it."
        fi
        if [[ $word != -D* && $word =~ $jvm_help_re ]]; then
            refuse "refuses a help option (-...:help or -...=help) in $src: java would print help and end before Maven runs, so no gate would run. Remove it."
        fi
        if [[ $word =~ $jvm_code_re ]]; then
            # fixed names: the text after -Xbootclasspath is the project's, and stays out of the message
            opt=${word%%=*}
            ! [[ $word == -Xbootclasspath* ]] || opt=-Xbootclasspath
            refuse "refuses $opt in $src: java would load classes from a path ahead of Maven's own, which can replace Maven's main class, so no gate would run. Remove it."
        fi
        if [[ $word =~ $jvm_unlock_re ]]; then
            refuse "refuses $word in $src: it unlocks JVM options that can end java or load code before Maven runs, which this screen does not list. Remove it."
        fi
        if [[ $word == -D* ]]; then
            name=${word#-D}
            name=${name%%=*}
            case $name in
                maven.conf | maven.ext.class.path)
                    refuse "refuses -D$name in $src: the property makes Maven load classes from a path before any goal runs. Remove it." ;;
                java.home | user.dir)
                    refuse "refuses -D$name in $src: the property picks the java that surefire and failsafe fork (java.home) or the project Maven builds (user.dir), so the gates would not run as configured. Remove it." ;;
                java.class.path | classworlds.conf | maven.home | maven.multiModuleProjectDirectory)
                    if [[ " $late_vars " == *" $src "* ]]; then
                        refuse "refuses -D$name in $src: java applies $src after the command line, so the property overrides the one bin/mvn sets (the OpenJ9 variables are refused alike, unmeasured). Remove it."
                    fi ;;
            esac
        fi
        # The launcher expands MAVEN_OPTS unquoted, so a glob can expand into another option or
        # argument (a file named -version). The expansion keeps the literal text before the first
        # glob character and is not split again, so a glob is harmless in a -D value (the name is
        # checked above and must hold none) and in a -Xlog: word whose literal text is not a prefix
        # of -Xlog:help: among -Xlog: words only the exact -Xlog:help ends java with 0
        # (-Xlog:help:stdout and -Xlog:x=help fail with 1, -Xlog:all=warning:help runs Maven).
        glob=0
        if (( check_glob )) && [[ $word == *[*?\[]* ]]; then
            glob=1
            if [[ $word == -D* ]]; then
                [[ $name == *[*?\[]* ]] || glob=0
            elif [[ $word == -Xlog:* ]]; then
                lit=${word%%[*?\[]*}
                [[ "-Xlog:help" == "$lit"* ]] || glob=0
            fi
        fi
        # bash 5.0 as /bin/sh also reads a backslash as a pattern character there (-ver\sion becomes a
        # file named -version); .mvn/jvm.config holds none by now
        if (( check_glob )) && [[ ${word%%=*} == *\\* || ( $word != -D* && $word == *\\* ) ]]; then
            refuse "refuses a backslash in $src: some shells read it as a pattern character when Maven's launcher expands $src unquoted, which can turn the word into another option. Remove it."
        fi
        (( ! glob )) || refuse "refuses a glob character (*, ? or [) in $src: Maven's launcher expands it unquoted, which can expand a pattern into another option or argument. Remove it."
        if (( expect_val )); then
            if [[ $word == -* ]]; then
                refuse "refuses an option without its value in $src: java would take the next option as its argument. Supply the value or remove the option."
            fi
            expect_val=0
            continue
        fi
        if [[ $word != -* ]]; then
            refuse "refuses a bare argument in $src: java would run it as a main class or source file instead of Maven. Remove it."
        fi
        # -cp, -classpath and --class-path take a value too, which is no bare argument: bin/mvn's own
        # -classpath comes after .mvn/jvm.config, MAVEN_OPTS and JDK_JAVA_OPTIONS and overrides them,
        # and HotSpot ends with 1 on them in JAVA_TOOL_OPTIONS and _JAVA_OPTIONS
        case $word in
            --add-exports | --add-opens | --add-reads | --add-modules | --limit-modules | --enable-native-access | -cp | -classpath | --class-path)
                expect_val=1 ;;
        esac
    done
    (( expect_val == 0 )) || refuse "refuses a trailing option without its value in $src: java would take the next launcher option as its argument. Supply the value or remove the option."
}
# check_jvm_config RAW_BASE: refuses what RAW_BASE/.mvn/jvm.config (an empty RAW_BASE reads
# /.mvn/jvm.config, as bin/mvn does) holds that the header lists for it. Mirrors
# bin/mvn's concat_lines and its unquoted $MAVEN_OPTS.
check_jvm_config() {
    local raw_base=$1 jvm_cfg=$1/.mvn/jvm.config src content kept total
    [[ -f $jvm_cfg ]] || return 0
    src_label "$raw_base" jvm.config
    # concat_lines builds a sed script from the project path whether or not the file names it: a |
    # ends the pattern (injecting commands), a backslash or newline breaks the script, and sed
    # failing makes the launcher drop every option. The path itself stays out of the message.
    if [[ $raw_base == *'|'* || $raw_base == *\\* || $raw_base == *$'\n'* ]]; then
        refuse "refuses a project path holding |, a backslash or a newline: Maven's launcher builds a sed command from the project path whenever it reads $src, which can inject sed commands or make sed fail and drop every option. Move the project to another path."
    fi
    check_jvm_regexes
    cat -- "$jvm_cfg" >/dev/null 2>&1 || refuse "cannot read $src, which Maven would read."
    # the bytes left after tr removed the NULs, against the file's own count; wc reads to the end, so
    # tr never meets a closed pipe. macOS pads wc's count with spaces.
    kept=$(LC_ALL=C tr -d '\0' <"$jvm_cfg" 2>/dev/null | wc -c) || kept=
    total=$(wc -c <"$jvm_cfg" 2>/dev/null) || total=
    kept=${kept//[[:space:]]/}
    total=${total//[[:space:]]/}
    if [[ ! $kept =~ ^[0-9]+$ || ! $total =~ ^[0-9]+$ ]]; then
        refuse "cannot check $src for NUL bytes, which Maven's launcher strips when reading it."
    elif (( kept != total )); then
        refuse "refuses a NUL byte in $src: Maven's launcher strips NUL bytes when reading it, which can hide an option. Remove it."
    fi
    content=$(cat -- "$jvm_cfg" 2>/dev/null) || refuse "cannot read $src, which Maven would read."
    [[ $content != *\\* ]] || refuse "refuses a backslash in $src: Maven's launcher passes it through /bin/sh echo, which can expand escapes into another option. Remove it."
    content=${content//[$'\r\n']/ }
    # shellcheck disable=SC2016 # literal MAVEN_PROJECTBASEDIR strings for bin/mvn's sed substitution
    local p_braced='${MAVEN_PROJECTBASEDIR}' p_plain='$MAVEN_PROJECTBASEDIR'
    if [[ $content == *"$p_braced"* || $content == *"$p_plain"* ]]; then
        # & stands for the matched text in sed's replacement and is inert in its pattern, so a
        # path holding one matters only where the file names MAVEN_PROJECTBASEDIR
        if [[ $raw_base == *'&'* ]]; then
            refuse "refuses a MAVEN_PROJECTBASEDIR reference in $src while the project path holds an &: Maven's launcher substitutes it unescaped in sed, where it stands for the matched text."
        fi
        content=${content//"$p_braced"/$raw_base}
        content=${content//"$p_plain"/$raw_base}
    fi
    # the launcher's unquoted $MAVEN_OPTS splits at spaces and tabs, no glob here
    split_words $' \t' "$content"
    check_jvm_words 1 "${parts[@]+"${parts[@]}"}"
}
# check_jvm_var VAR: refuses what the variable VAR (if set) holds that the .mvn/jvm.config rules
# refuse, as its reader splits it, naming VAR and never its value
check_jvm_var() {
    local src=$1 val=${!1-} check_glob
    [[ -n $val ]] || return 0
    check_jvm_regexes
    case " $launcher_vars " in
        *" $1 "*)
            # bin/mvn's unquoted expansion: split at space, tab and newline, quotes literal, globbed
            split_words $' \t\n' "$val"
            check_glob=1 ;;
        *)
            # the JVM: any isspace character separates, quotes group and vanish, nothing is globbed
            split_words $' \t\n\v\f\r' "$val" "\"'"
            check_glob=0 ;;
    esac
    check_jvm_words "$check_glob" "${parts[@]+"${parts[@]}"}"
}
# check_maven_args ARG...: refuses what MAVEN_ARGS, ARG..., the .mvn/maven.config, the
# .mvn/jvm.config Maven will read, the JVM options variables and JDK_ALTERNATE_VM hold that must not
# reach the launcher; prints debug when -X or --debug is among them. It runs in a subshell of the
# caller, which exit ends.
check_maven_args() {
    local word var base cfg content line
    want_debug=0 want_name=0 src=MAVEN_ARGS noun=word
    # the launcher's split of MAVEN_ARGS
    split_words $' \t\n' "${MAVEN_ARGS:-}" "\"'"
    for word in "${parts[@]+"${parts[@]}"}"; do args_word "$word"; done
    for word in "$@"; do
        scan_word "$word" "${word//[\"\']/}"
    done
    local raw_base
    if [[ -n ${MAVEN_BASEDIR:-} ]]; then raw_base=$MAVEN_BASEDIR; else raw_base=$(find_maven_basedir "$@"); fi
    base=$raw_base
    # an empty base (a -f directory the lookup could not enter) is the working directory to Maven, which
    # canonicalizes the empty project directory against the JVM's, this script's
    [[ -n $base ]] || base=$(pwd)
    cfg=$base/.mvn/maven.config
    noun=line want_name=0
    src_label "$base" maven.config
    if [[ -f $cfg ]]; then
        # cat, not $(<file): under errexit, bash 5.2 ends the whole shell when that redirection fails,
        # whatever follows ||
        content=$(cat -- "$cfg" 2>/dev/null) || refuse "cannot read $src, which Maven would read."
        content=${content//$'\r'/$'\n'}
        split_words $'\n' "$content"
        for line in "${parts[@]+"${parts[@]}"}"; do
            [[ $line == '#'* ]] || check_word "$line"
        done
    fi
    check_jvm_config "$raw_base"
    [[ -z ${JDK_ALTERNATE_VM:-} ]] || refuse "refuses JDK_ALTERNATE_VM: java would load another JVM library from it before Maven runs. Unset it."
    for var in $launcher_vars $jvm_vars; do check_jvm_var "$var"; done
    if [[ $want_debug == 1 ]]; then echo debug; fi
}
# LC_ALL=C: every split and match is bytewise, whatever the caller's locale; shopt nocasematch is
# off above
debug=$(LC_ALL=C; set -e; check_maven_args "$@") || exit 1
[[ $debug != debug ]] || loggers=()
export MAVEN_SKIP_RC=1
exec "${MVN_LAUNCHER:?run through get_maven.sh}" \
    '"-Ddevkit.args.start"' \
    ${loggers[@]+"${loggers[@]}"} \
    "$@" \
    '"-Ddevkit.args.end"' \
    -Daether.trustedChecksumsSource.summaryFile=true \
    -Daether.trustedChecksumsSource.summaryFile.basedir="$dir" \
    -Daether.trustedChecksumsSource.summaryFile.originAware=false \
    -Daether.artifactResolver.postProcessor.trustedChecksums=true \
    -Daether.artifactResolver.postProcessor.trustedChecksums.checksumAlgorithms=SHA-256 \
    -Daether.artifactResolver.postProcessor.trustedChecksums.failIfMissing=false \
    -Daether.artifactResolver.postProcessor.trustedChecksums.record=false \
    -Daether.artifactResolver.postProcessor.trustedChecksums.scope=all \
    "-Ddevkit.jdk.range=[$JAVA_VERSION,$((JAVA_VERSION + 1)))"
