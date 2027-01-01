#!/bin/bash -p
# make gate: run the push gate (`make lint-repo test`, the stages
# scripts/hooks/pre-push.sh runs) and, when it passes, record HEAD in the git
# directory (`git rev-parse --git-path devkit-verified-head`, per worktree).
# pre-push skips a HEAD it recorded while the tree is still strictly clean
# (docs/contract.md, Git hooks). A record is made only when nothing could make
# the verdict about another tree than the commit HEAD names:
#   - the project is the git top level, whose gate pre-push runs;
#   - HEAD exists, and the ref backend lets us see it move (files, with a
#     readable HEAD reflog), since a run that moved HEAD verified no single
#     commit;
#   - the tree was strictly clean at the start and at the end, so the verdict
#     is about the commit, not about edits or untracked files (read without
#     fsmonitor or the untracked cache, with git's local environment variables
#     (`git rev-parse --local-env-vars`) unset);
#   - no tracked file's filter attribute names a driver with a clean or process
#     command, and none has the ident attribute, which can make an edited file
#     read as clean;
#   - no replace ref (refs/replace/, in a submodule too) hides an edit: the
#     status reads with replacement off, in submodules by core.useReplaceRefs;
#   - git ignores none of the .mvn/ files Maven reads, and none of them, nor
#     .mvn itself, is a link, whose target can differ per machine: a tree that
#     is clean by git's account would hide both;
#   - git ignores none of the files pytest reads (its configuration, coverage's
#     and every conftest.py outside the directories it skips);
#   - every makefile make reads, devkit's own apart, is a regular file of the
#     project git tracks, and make can list them;
#   - no POM profile has an <activation> on an environment variable or a file,
#     and no POM is one git ignores, that could differ from a fresh checkout of
#     HEAD;
#   - every settings file .mvn/maven.config names that sets profile properties
#     or activates a profile it does not define is a regular file of the project
#     git tracks, and each one it names can be read, its path holding no property
#     but ${user.home} and ${session.rootDirectory};
#   - no environment variable (BASH_ENV among them), mavenrc file, user-level
#     core extensions file or settings.xml profile property that can skip or
#     deselect tests or skew coverage is set.
# Recording never changes the exit status: it is the stages'. bash 3.2 (macOS).
# Privileged mode first (#!/bin/bash -p): the script's own shell imports no
# exported function (BASH_FUNC_<name>%%) and sources no BASH_ENV, so every
# builtin below is genuine, but a -p shell still passes the BASH_FUNC_
# variables on to every bash it starts, where they are imported again. The six
# lines: (1) refuse a run without -p: [[ -o privileged ]] tests the option,
# which no pattern match or nocasematch can fold, and the ${:?} expansion error
# ends a non-interactive shell before any function could run; (2-4) collect
# every environment entry starting with BASH_FUNC_ (the %% format and the older
# () one). Where /proc/self/environ is a regular, readable file (Linux), the
# read builtin reads it NUL-separated, so no value can hide or spoof a name and no external
# tool runs (uutils' env aborts on a value that is not UTF-8). Elsewhere (macOS,
# BSD) env lists them: every real entry starts a line of its output, so none
# hides, and a multi-line value can only add a spoofed name; a non-function
# variable whose value holds a line starting BASH_FUNC_...= makes it refuse
# there, accepted as failing closed. A /proc file that then fails to open, a
# failed env or a failed here-string refuses (a read error after a successful
# open does not: it ends the loop as its end would).
# (5) restart once through env without them, as /bin/bash -p -- "$0", so $0 is
# never an env operand (a path holding = would be taken for an assignment) and
# needs no exec bit: the DEVKIT_UNEXPORTED marker turns an env that ignored -u,
# a spoofed name that is no variable, or a marker preset beside an exported
# function into a refusal rather than an exec loop. The refusal catches a shell started without -p; in such a
# start $BASH_ENV has already run, and an exported SHELLOPTS naming privileged
# passes the check: neither is guarded (deliberate state: docs/contract.md,
# "Git hooks"). (6) drop the helpers. They stay before set -u, which an empty
# array breaks in bash 3.2. Duplicated in scripts/hooks.sh (its own and the
# hooks').
[[ -o privileged ]] || { dk_e=; dk_e=${dk_e:?"run $0 by its path or with bash -p, so it imports no exported shell function"}; }
dk_strip=(); dk_env=/proc/self/environ
if [[ -f $dk_env && -r $dk_env ]]; then while IFS= read -r -d "" dk_var; do [[ $dk_var != BASH_FUNC_*=* ]] || dk_strip+=(-u "${dk_var%%=*}"); done < "$dk_env" || { echo "ERROR: $dk_env could not be read, so the exported shell functions (BASH_FUNC_*) cannot be listed; refusing to run." >&2; exit 1; }
else dk_env=$(env) || { echo "ERROR: env failed, so the exported shell functions (BASH_FUNC_*) cannot be listed; refusing to run." >&2; exit 1; }; while IFS= read -r dk_var; do [[ $dk_var != BASH_FUNC_*=* ]] || dk_strip+=(-u "${dk_var%%=*}"); done <<< "$dk_env" || { echo "ERROR: the environment could not be listed, so the exported shell functions (BASH_FUNC_*) cannot be listed; refusing to run." >&2; exit 1; }; fi
[[ ${#dk_strip[@]} == 0 ]] || { [[ -z ${DEVKIT_UNEXPORTED-} ]] || { echo "ERROR: an exported shell function (BASH_FUNC_*) is still in the environment after the restart without them, or DEVKIT_UNEXPORTED was set; refusing to run." >&2; exit 1; }; exec env "${dk_strip[@]}" DEVKIT_UNEXPORTED=1 /bin/bash -p -- "$0" "$@"; }
unset dk_e dk_strip dk_env dk_var DEVKIT_UNEXPORTED
set -uo pipefail
shopt -u nocasematch # an exported BASHOPTS can fold every case and [[ == ]] match

cd "$PROJECT_ROOT" || exit 1
# As scripts/hooks/pre-push.sh: the stages and the screens see the repository as
# a plain shell would (GIT_DIR, GIT_INDEX_FILE, GIT_CONFIG_PARAMETERS ... could
# point git at another tree or inject filter or fsmonitor configuration).
while IFS= read -r var; do
    unset "$var"
done < <(git rev-parse --local-env-vars)

if [[ -n "${ONLY-}" ]]; then
    echo "ERROR: make gate runs the whole push gate and records the result; unset ONLY (it is '$ONLY')." >&2
    exit 2
fi

# pathspec_git ARG...: git with the caller's pathspec switches off, so a path or
# glob means what it says (the GIT_*_PATHSPECS variables are read as booleans).
# Duplicated in scripts/hooks/pre-push.sh.
pathspec_git() {
    GIT_LITERAL_PATHSPECS=0 GIT_GLOB_PATHSPECS=0 GIT_NOGLOB_PATHSPECS=0 GIT_ICASE_PATHSPECS=0 git "$@"
}

# project_file PATH: PATH, as written from the top level, is a regular file git
# tracks in the project or in a submodule of it: not a link nor reached through
# one (git drops a/.. as text, so link/../x goes by x), nor below .git or outside
# the project, nor flagged skip-worktree or assume-unchanged (any tag but H),
# which strictly_clean does not see in a submodule. git fails for a path outside,
# so a failure counts as no.
# Duplicated in scripts/hooks/pre-push.sh.
project_file() {
    [[ -f "$1" && ! -L "$1" && "$(pathspec_git ls-files -v --recurse-submodules -- ":(literal)$1" 2> /dev/null)" == 'H '* ]]
}

# strictly_clean: no change, untracked file or dirty submodule (ignored files
# are fine) and no assume-unchanged or skip-worktree entry; a failing git
# command is not clean. The status call reads the tree itself: no fsmonitor
# hook and no untracked cache (either can hide an edit or a new file), and no
# index write (--no-optional-locks), and no replace refs (also in submodules:
# core.useReplaceRefs travels in the environment where GIT_NO_REPLACE_OBJECTS
# does not). It runs a second time against a throwaway index read from HEAD, so
# no stat validated under an earlier conversion hides an edit. A clean filter or
# the ident attribute can still hide one: clean_filters screens for that.
# A status that prints anything on stderr (a directory it cannot read, a failing
# clean filter, an unreadable exclude file) is not clean. Of a
# submodule whose working tree it cannot read, or whose object store lacks a
# blob, git status says nothing: accepted limits (docs/contract.md).
# Duplicated in scripts/hooks/pre-push.sh, which stays self-contained. Its status
# overrides are copied into scripts/tag.sh, scripts/branch.sh,
# scripts/release.sh and scripts/hooks/pre-push.sh's tree_status read: change
# them together.
# No `ls-files | grep -q`: grep's early exit would SIGPIPE it.
strictly_clean() {
    local status files tmp rc
    status=$(git --no-replace-objects -c core.useReplaceRefs=false --no-optional-locks -c core.fsmonitor=false -c core.untrackedCache=false \
        status --porcelain --untracked-files=all --ignore-submodules=none 2>&1) || return 1
    [[ -z "$status" ]] || return 1
    files=$(pathspec_git ls-files -v -- :/ 2> /dev/null) || return 1
    ! grep -q '^[a-zS]' <<< "$files" || return 1
    # The same status against a throwaway index read from HEAD: with no stat
    # to trust, git hashes every tracked file anew, through the conversions
    # now in force, so a stat that a clean filter since removed once validated
    # cannot hide an edit. GIT_INDEX_FILE is set for these two calls only. The
    # index lives in the git directory (TMPDIR could be in the work tree), and
    # read-tree runs no hook (post-index-change could rewrite the index).
    tmp=$(mktemp -d "$(git rev-parse --absolute-git-dir)/devkit-index.XXXXXX") || return 1
    status=$(
        export GIT_INDEX_FILE="$tmp/index"
        {
            git --no-replace-objects -c core.useReplaceRefs=false -c core.hooksPath=/dev/null read-tree HEAD &&
                git --no-replace-objects -c core.useReplaceRefs=false --no-optional-locks -c core.fsmonitor=false -c core.untrackedCache=false \
                    status --porcelain --untracked-files=all --ignore-submodules=none
        } 2>&1
    ) && rc=0 || rc=$?
    rm -rf -- "$tmp"
    [[ $rc == 0 && -z "$status" ]]
}

# clean_filters: sets clean_filtered to the drivers (a line each, first seen
# first; <submodule path>:<driver> for an initialized submodule's own files and
# configuration) that the filter attribute of some tracked path names and that
# have filter.<driver>.clean or .process configured, and to "ident attribute"
# (likewise prefixed) for a tracked path with the ident attribute set: git
# status hashes such a file through the filter, or collapses $Id: ... $ to
# $Id$, which can make an edit read as clean. Fails when git does (status 2,
# with unlisted holding the paths, when a gitlink has no .gitmodules entry:
# git submodule foreach cannot list them). No -z for check-attr: --stdin
# unquotes the C-quoted lines ls-files prints, and a line is `path: attribute:
# value`, so the attribute and value are the last two ": "-separated fields.
# pipefail is set in the substitution because pre-push.sh sets none.
# Duplicated in scripts/hooks/pre-push.sh.
clean_filters() {
    local attrs line value attr driver kind label key dir subs rec path top seen=$'\n' listed=$'\n'
    clean_filtered="" unlisted=""
    top=$(git rev-parse --show-toplevel 2> /dev/null) || return 1
    while IFS= read -r -d '' rec; do
        path=${rec#*$'\n'}
        listed="$listed$path"$'\n'
    done < <(git config -z -f "$top/.gitmodules" --get-regexp '^submodule\..*\.path$' 2> /dev/null)
    rec=$(exec 2> /dev/null; set -o pipefail; pathspec_git ls-files -s -z --full-name -- :/ | tr '\0' '\n') || return 1
    while IFS= read -r line; do
        [[ "$line" == 160000\ * ]] || continue
        path=${line#*$'\t'}
        [[ "$listed" == *$'\n'"$path"$'\n'* ]] || unlisted="${unlisted:+$unlisted$'\n'}$path"
    done <<< "$rec"
    [[ -z "$unlisted" ]] || return 2
    # shellcheck disable=SC2016 # $displaypath is for the shell git runs
    subs=$(git submodule foreach --quiet --recursive 'printf "%s\n" "$displaypath"' 2> /dev/null) || return 1
    while IFS= read -r dir; do
        [[ -n "$dir" ]] || continue
        attrs=$(exec 2> /dev/null; set -o pipefail; pathspec_git -C "$dir" ls-files -- :/ | git -C "$dir" check-attr -a --stdin |
            { grep -E ': (filter|ident): ' || [[ $? == 1 ]]; }) || return 1
        while IFS= read -r line; do
            value=${line##*: }
            attr=${line%: *}
            attr=${attr##*: }
            label=ident\ attribute
            case $attr in
                # Only an empty value is skipped: check-attr prints set and unset for a bare or
                # negated attribute and for a driver so named alike, and git matches the literal value.
                filter) driver=$value; [[ -n "$driver" ]] || continue; label=$driver; key=$dir$'\t'$driver ;;
                ident) [[ "$value" == set ]] || continue; driver=""; key=$dir$'\t\t' ;;
                *) continue ;;
            esac
            [[ "$dir" == . ]] || label=$dir:$label
            [[ "$seen" != *$'\n'"$key"$'\n'* ]] || continue
            seen="$seen$key"$'\n'
            if [[ -z "$driver" ]]; then
                clean_filtered="${clean_filtered:+$clean_filtered$'\n'}$label"
                continue
            fi
            # exit 1: not set; anything else is a failure.
            for kind in clean process; do
                git -C "$dir" config --get "filter.$driver.$kind" > /dev/null 2>&1
                case $? in
                    0) clean_filtered="${clean_filtered:+$clean_filtered$'\n'}$label"; break ;;
                    1) ;;
                    *) return 1 ;;
                esac
            done
        done <<< "$attrs"
    done <<< ".${subs:+$'\n'$subs}"
}

# ignored_mvn: sets mvn_ignored to the ignored ones (a line each) among the three
# files under .mvn/ Maven reads whether git tracks them or not (not
# .mvn/wrapper/), which strictly_clean counts as clean. Fails when git does.
# Duplicated in scripts/hooks/pre-push.sh, which only warns.
ignored_mvn() {
    mvn_ignored=$(pathspec_git ls-files --others --ignored --exclude-standard -- .mvn/maven.config .mvn/extensions.xml .mvn/jvm.config 2> /dev/null)
}

# linked_mvn: sets mvn_linked to those of .mvn and the three files above that are
# symlinks, wherever they lead: git tracks the link, not what it leads to, so an
# ignored target or one outside the repository differs per machine in a clean
# tree, and ignored_mvn's listing does not look through .mvn.
# Duplicated in scripts/hooks/pre-push.sh, which only warns.
linked_mvn() {
    local path
    mvn_linked=""
    for path in .mvn .mvn/maven.config .mvn/extensions.xml .mvn/jvm.config; do
        [[ ! -L $path ]] || mvn_linked="${mvn_linked:+$mvn_linked, }$path"
    done
}

# ambient_makefiles: sets mk_ambient to those (a line each) of the makefiles
# make reads for the stages that are not a project_file, devkit's own (the same
# file as .devkit/make/<base name>) apart; a name holding a space splits into
# words. make lists them through the target gate-makefiles (make/common.mk)
# with the stages' cleared environment; -o takes both stages as done, so no
# stage recipe runs. A condition that tests for a stage's goal reads as in the
# stages; one that filters those goals out, or compares the whole list, also
# sees gate-makefiles. Fails when make does and when it lists nothing.
# Duplicated in scripts/hooks/pre-push.sh, which only warns.
ambient_makefiles() {
    mk_ambient=""
    # Before the locals: one would hide the exported variable of its name from make (see env_hits).
    mk_listing=$(env -u ONLY -u MAKEFLAGS -u MFLAGS -u GNUMAKEFLAGS -u MAKELEVEL -u MAKEFILES \
        make --no-print-directory -o lint-repo -o test lint-repo test gate-makefiles 2> /dev/null < /dev/null) || return 1
    local line name names=()
    while IFS= read -r line; do
        [[ $line != 'devkit-makefiles: '* ]] || read -ra names <<< "$line"
    done <<< "$mk_listing"
    [[ ${#names[@]} -gt 1 ]] || return 1 # the first word is the marker
    for name in "${names[@]:1}"; do
        [[ "$name" -ef .devkit/make/${name##*/} ]] || project_file "$name" || mk_ambient="${mk_ambient:+$mk_ambient$'\n'}$name"
    done
}

# pytest_skips DIR MODE: pytest does not enter DIR (a path ending in /, or empty
# for the top level) inside its nearest pyproject directory, by ignored_pytest's
# members. MODE is conftest (the test*/ shortcut applies), module, or marker
# (DIR is the environment a marker file makes: its own name is tested, not its
# markers).
# Duplicated in scripts/hooks/pre-push.sh.
pytest_skips() {
    local dir=$1 rel acc comp
    while [[ "$members" != *$'\n'"/$dir"$'\n'* ]]; do
        dir=${dir%/}
        dir=${dir%"${dir##*/}"}
    done
    rel=${1#"$dir"}
    [[ "$2" != conftest || "$rel" != test*/ || "$rel" == */*/ ]] || return 1
    acc=$dir
    while [[ "$rel" == */* ]]; do
        comp=${rel%%/*}
        rel=${rel#*/}
        acc="$acc$comp/"
        case "$comp" in
            .* | venv | build | dist | node_modules | *.egg | _darcs | CVS | '{arch}' | __pycache__) return 0 ;;
        esac
        [[ "$2" == marker && -z "$rel" ]] || [[ ! -f "${acc}pyvenv.cfg" && ! -f "${acc}conda-meta/history" ]] || return 0
    done
    return 1
}

# ignored_pytest: sets pytest_ignored to the ignored ones (a line each, in git's
# order) among the files pytest reads whether git tracks them or not, which
# strictly_clean counts as clean. Only a project with a tracked root
# pyproject.toml is screened. A pyproject directory is one holding a tracked
# pyproject.toml. What counts:
# - in each pyproject directory and each directory above one, up to the top
#   level: pytest's configuration files and coverage's (.coveragerc,
#   .coveragerc.toml);
# - a conftest.py, except one below a directory pytest does not enter inside
#   its pyproject directory: a default norecursedirs one (.*, venv, build,
#   dist, node_modules, *.egg, _darcs, CVS, {arch}), __pycache__ or a virtual
#   environment (a regular file pyvenv.cfg or conda-meta/history in it). One
#   in a pyproject directory or above it always counts, as does a pyproject
#   directory's test*/conftest.py: pytest loads those at startup;
# - a test module (test_*.py, *_test.py, pytest's default python_files),
#   except one below such a directory;
# - a pyvenv.cfg or conda-meta/history that makes a directory a virtual
#   environment pytest skips (not the top level; not below such a directory,
#   nor one named like a skipped one) when that directory holds a tracked
#   file: a real environment never does.
# The project's own norecursedirs, testpaths, python_files and collect_ignore
# are not read. A listed directory (a trailing slash) is a nested repository,
# which git does not enter: it is dropped. Fails when git does, and on a
# tracked pyproject.toml whose path holds a newline. Accepted misses are
# tracked in #157.
# Duplicated in scripts/hooks/pre-push.sh, which only warns.
ignored_pytest() {
    local dir file path failed base tracked seen=$'\n' members=$'\n'
    local specs=(':(glob)**/conftest.py' ':(glob)**/pyvenv.cfg' ':(glob)**/conda-meta/history' ':(glob)**/test_*.py' ':(glob)**/*_test.py')
    pytest_ignored=""
    failed=""
    # seen and members hold one directory a line, each with a leading / (the top
    # level is /), so a match on $'\n'/dir/$'\n' is a whole directory.
    # A failing git prints x, which ends the read with a name and sets failed.
    while IFS= read -r -d '' path || { failed=$path; false; }; do
        [[ "$path" != *$'\n'* ]] || return 1 # a newline would forge a key above
        dir=${path%pyproject.toml}
        members="$members/$dir"$'\n'
        while [[ "$seen" != *$'\n'"/$dir"$'\n'* ]]; do
            seen="$seen/$dir"$'\n'
            for file in pytest.toml .pytest.toml pytest.ini .pytest.ini pyproject.toml tox.ini setup.cfg .coveragerc .coveragerc.toml; do
                specs+=(":(literal)$dir$file")
            done
            [[ -n "$dir" ]] || break
            dir=${dir%/}
            dir=${dir%"${dir##*/}"}
        done
    done < <(pathspec_git -c core.quotePath=false ls-files -z -- ':(glob)**/pyproject.toml' 2> /dev/null || printf x)
    [[ -z "$failed" ]] || return 1
    [[ "$members" == *$'\n/\n'* ]] || return 0
    while IFS= read -r -d '' path || { failed=$path; false; }; do
        [[ -n "$path" && "$path" != */ ]] || continue
        base=${path##*/}
        dir=${path%"$base"}
        case "$base" in
            conftest.py)
                # pytest loads the conftest.py of every directory above its
                # session directory, whatever norecursedirs says.
                [[ "$seen" == *$'\n'"/$dir"$'\n'* ]] || ! pytest_skips "$dir" conftest || continue
                ;;
            test_*.py | *_test.py)
                ! pytest_skips "$dir" module || continue
                ;;
            pyvenv.cfg | history)
                # The environment: pytest never checks the top level.
                [[ "$base" == pyvenv.cfg ]] || dir=${dir%conda-meta/}
                [[ -n "$dir" ]] || continue
                ! pytest_skips "$dir" marker || continue
                tracked=$(pathspec_git ls-files -- ":(literal)$dir" 2> /dev/null) || return 1
                [[ -n "$tracked" ]] || continue
                ;;
        esac
        pytest_ignored="${pytest_ignored:+$pytest_ignored$'\n'}$path"
    done < <(pathspec_git -c core.quotePath=false ls-files -z --others --ignored --exclude-standard -- "${specs[@]}" 2> /dev/null || printf x)
    [[ -z "$failed" ]]
}

# inert TEXT: TEXT with each ASCII control character (a line end too) replaced
# by ?, and each byte 0x80-0x9F with the UTF-8 character it is part of (outside
# valid UTF-8, non-ASCII bytes next to it may go too). devkitw filters the same
# bytes in git's message (it puts a space instead): an 8-bit terminal takes
# such a byte for a C1 control, and [:cntrl:] passes it in C and UTF-8 locales
# alike. tr and sed rather than a pattern, because bash 3.2's extglob misses
# matches past offset 0. Runs under LC_ALL=C, so the caller's locale changes
# nothing. Duplicated in scripts/hooks/pre-push.sh; scripts/hooks/pin-notice.sh
# and scripts/hooks/stale-base-notice.sh hold a variant that drops, and
# scripts/lib/inert.sh one that keeps line ends.
inert() {
    local cb=$'[\200-\277]' lb=$'[\300-\377]' c1=$'[\200-\237]'
    printf '%s' "$1" | LC_ALL=C tr '\000-\037\177' '?' |
        LC_ALL=C sed -e "s/$lb*$cb*$c1$cb*/?/g"
}

# printable NAMES: NAMES (a line each) on one line, comma-separated, with control
# characters replaced as inert does: file names reach the terminal.
# Duplicated in scripts/hooks/pre-push.sh.
printable() {
    local s=${1//$'\n'/, }
    inert "$s"
}

# strip_comments TEXT: TEXT without its XML comments (<!-- ... -->, which may
# span lines); an unterminated comment drops the rest. Duplicated in
# scripts/hooks/pre-push.sh. Pure parameter expansion, for bash 3.2.
strip_comments() {
    local s=$1 kept=""
    while [[ "$s" == *'<!--'* ]]; do
        kept="$kept${s%%'<!--'*}"
        s=${s#*'<!--'}
        if [[ "$s" == *'-->'* ]]; then s=${s#*'-->'}; else s=""; fi
    done
    printf '%s' "$kept$s"
}

# sets_properties FILE: FILE is a readable file that, comments aside, holds a
# <properties element. In a Maven settings.xml that occurs only in a profile.
sets_properties() {
    local content
    [[ -f "$1" && -r "$1" ]] || return 1
    content=$(<"$1") || return 1
    content=$(strip_comments "$content")
    [[ "$content" == *'<properties'* ]]
}

# trim TEXT: TEXT without leading and trailing whitespace: an explicit list,
# so the locale cannot widen it (the whitespace XML allows, which Java's trim
# removes).
# Duplicated in scripts/hooks/pre-push.sh.
trim() {
    local s=$1 ws=$' \t\n\v\f\r'
    s=${s#"${s%%[!"$ws"]*}"}
    printf '%s' "${s%"${s##*[!"$ws"]}"}"
}

# activates_project_profile FILE: FILE is a readable file that, comments aside,
# holds an <activeProfile> whose id is not the text of an <id> element in its
# <profiles> section: Maven activates a profile of that id from the project's
# POM, which can skip tests. One naming a profile of the file itself is covered
# by sets_properties. Every <id> in the section counts as defined, so a
# repository id inside a profile could hide a same-named activeProfile, which
# only a deliberate setup reaches. No <profiles> section: every activeProfile
# counts. Duplicated in scripts/hooks/pre-push.sh.
activates_project_profile() {
    local content rest id defined=""
    [[ -f "$1" && -r "$1" ]] || return 1
    content=$(<"$1") || return 1
    content=$(strip_comments "$content")
    if [[ "$content" == *'<profiles>'* ]]; then
        rest=${content#*'<profiles>'}
        rest=${rest%%'</profiles>'*}
        while [[ "$rest" == *'<id>'* ]]; do
            rest=${rest#*'<id>'}
            id=$(trim "${rest%%'</id>'*}")
            defined="$defined"$'\n'"$id"$'\n'
        done
    fi
    rest=$content
    while [[ "$rest" == *'<activeProfile>'* ]]; do
        rest=${rest#*'<activeProfile>'}
        id=$(trim "${rest%%'</activeProfile>'*}")
        [[ "$defined" == *$'\n'"$id"$'\n'* ]] || return 0
    done
    return 1
}

# identifier NAME: NAME is a shell identifier. Explicit character lists, so the
# locale cannot widen a range. Duplicated in scripts/hooks/pre-push.sh.
identifier() {
    [[ -n "$1" && "$1" != *[!ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_]* && "$1" != [0123456789]* ]]
}

# xml_texts TEXT TAG: the trimmed, non-empty text of each <TAG> element in TEXT,
# a line each. Duplicated in scripts/hooks/pre-push.sh.
xml_texts() {
    local rest=$1 t
    while [[ "$rest" == *"<$2>"* ]]; do
        rest=${rest#*"<$2>"}
        t=$(trim "${rest%%"</$2>"*}")
        [[ -z "$t" ]] || printf '%s\n' "$t"
    done
}

# normalize_tags TEXT: TEXT with the tags the POM scan reads written plainly:
# <TAG attr="1"> and <TAG > become <TAG> (<TAG/> when the span ends in a slash)
# and </TAG > becomes </TAG>, for the tags listed below only (<names> is not
# <name>). An attribute value holding > ends the tag early: an accepted miss
# (#150). Pure parameter expansion, for bash 3.2.
# Duplicated in scripts/hooks/pre-push.sh.
normalize_tags() {
    local rest=$1 out="" after tail tag
    while [[ "$rest" == *'<'* ]]; do
        out="$out${rest%%'<'*}<"
        rest=${rest#*'<'}
        after=${rest#/}
        for tag in activation name value exists missing file property profiles module modules parent relativePath; do
            [[ "$after" == "$tag"[[:space:]/]* ]] || continue
            tail=${after#"$tag"}
            if [[ "$rest" == /* ]]; then
                tail=${tail#"${tail%%[![:space:]]*}"}
                [[ "$tail" == '>'* ]] || break
                out="$out/$tag>"
            else
                [[ "$tail" == *'>'* ]] || break
                if [[ "${tail%%'>'*}" == */ ]]; then out="$out$tag/>"; else out="$out$tag>"; fi
            fi
            rest=${tail#*'>'}
            break
        done
    done
    printf '%s' "$out$rest"
}

# note_ambient LINE: adds LINE to pom_ambient unless it is there; text from a
# POM reaches the terminal through inert. An empty result can only mean inert
# failed (every note starts with text): the note is kept as ?, so the record is
# still refused rather than dropped by the dedupe.
# Duplicated in scripts/hooks/pre-push.sh.
note_ambient() {
    local line
    line=$(inert "$1")
    line=${line:-?}
    [[ $'\n'"$pom_ambient"$'\n' == *$'\n'"$line"$'\n'* ]] || pom_ambient="${pom_ambient:+$pom_ambient$'\n'}$line"
}

# read_pom POM: sets pom_content to the text of POM that the scan parses
# (comments stripped, tags normalized), and notes a processing instruction:
# strip_comments would read `<?x <!-- ?>` as an unterminated comment and drop
# the rest, so any <? but a leading XML declaration counts. Fails when POM
# cannot be read.
# Duplicated in scripts/hooks/pre-push.sh.
read_pom() {
    local raw lead
    raw=$(<"$1") || return 1
    lead=${raw#$'\xEF\xBB\xBF'}
    lead=${lead#"${lead%%[![:space:]]*}"}
    if [[ "$lead" == '<?xml'[[:space:]]* && "$lead" == *'?>'* ]]; then lead=${lead#*'?>'}; fi
    if [[ "$lead" == *'<?'* ]]; then note_ambient "$1: holds a processing instruction"; fi
    pom_content=$(strip_comments "$raw")
    pom_content=$(normalize_tags "$pom_content")
}

# ambient_file TOP PATH: 0 when PATH exists and either lies outside the top
# level TOP (the current directory, which is the git top level) or git tracks
# nothing at it (untracked or ignored; a directory holding a tracked file is
# tracked); 1 when it does not count (it does not exist, or is TOP's .git or
# lies below it, which every checkout has); 2 when git fails. The directory is
# resolved physically, so `..` is honoured; `*` and `?` are literal, as in
# Maven. 0 also when the directory cannot be entered: a path the scan cannot
# resolve counts.
# Duplicated in scripts/hooks/pre-push.sh.
ambient_file() {
    local full dir p=$2
    [[ -e "$p" ]] || return 1
    [[ "$p" == /* ]] || p=./$p
    if [[ -d "$p" ]]; then
        full=$(cd "$p" 2> /dev/null && pwd -P) || return 0
    else
        dir=${p%/*}
        full=$(cd "${dir:-/}" 2> /dev/null && pwd -P) || return 0
        full=${full%/}/${p##*/}
    fi
    if [[ "$full" != "$1"/* && "$full" != "$1" ]]; then return 0; fi
    full=${full#"$1"}
    full=${full#/}
    [[ -n "$full" ]] || full=.
    if [[ "$full" == .git || "$full" == .git/* ]]; then return 1; fi
    full=$(pathspec_git ls-files -- ":(literal)$full" 2> /dev/null) || return 2
    [[ -z "$full" ]]
}

# candidate_ambient TOP PATH: ambient_file, asked once per PATH in a scan (the
# answers are kept in pom_file_yes and pom_file_no, which ambient_profiles
# resets).
# Duplicated in scripts/hooks/pre-push.sh.
candidate_ambient() {
    local status=0
    if [[ "$pom_file_yes" == *$'\n'"$2"$'\n'* ]]; then return 0; fi
    if [[ "$pom_file_no" == *$'\n'"$2"$'\n'* ]]; then return 1; fi
    ambient_file "$1" "$2" || status=$?
    case "$status" in
        0) pom_file_yes="$pom_file_yes$2"$'\n' ;;
        1) pom_file_no="$pom_file_no$2"$'\n' ;;
    esac
    return "$status"
}

# resolve_pom TOP DIR TARGET: sets pom_resolved to the POM that TARGET (a file,
# or a directory holding a pom.xml; a \ in it is a /, as Maven reads it, and a
# trailing one is dropped) names from DIR, as a path relative to the top level
# TOP. 0 when it exists inside TOP; 1 when it does not exist; 2 when it lies
# outside TOP; 3 when its directory cannot be entered.
# Duplicated in scripts/hooks/pre-push.sh.
resolve_pom() {
    local file=./$2/${3//\\//} resolved
    while [[ "$file" == */ ]]; do file=${file%/}; done
    [[ -f "$file" ]] || file=$file/pom.xml
    [[ -f "$file" ]] || return 1
    resolved=$(cd "${file%/*}" 2> /dev/null && pwd -P) || return 3
    if [[ "$resolved" == "$1" ]]; then
        pom_resolved=${file##*/}
    elif [[ "$resolved" == "$1"/* ]]; then
        pom_resolved=${resolved#"$1"/}/${file##*/}
    else
        return 2
    fi
}

# reactor_poms TOP: sets pom_list to the POMs in scope, a path a line, relative
# to the top level TOP (the current directory), without duplicates: ./pom.xml,
# every <module> (also inside <profiles>) and every <parent> <relativePath>
# (default ../pom.xml; an empty one names no POM), followed transitively, each
# a file or a directory holding a pom.xml, that exist. It notes (note_ambient)
# a POM git does not track, a <module> holding ${, and a <module> that resolves
# outside the top level. A module that does not exist is skipped silently
# (Maven fails the build), as is a parent outside the top level (the default
# ../pom.xml of a repository's own parent). No ./pom.xml: no POMs. Fails when a
# POM cannot be read or git fails.
# Duplicated in scripts/hooks/pre-push.sh.
# shellcheck disable=SC2016 # the ${ is the start of a literal Maven expression
reactor_poms() {
    local queue="pom.xml" seen=$'\n' pom dir modules parent targets target kind status
    pom_list=""
    [[ -f pom.xml ]] || return 0
    while [[ -n "$queue" ]]; do
        pom=${queue%%$'\n'*}
        if [[ "$queue" == *$'\n'* ]]; then queue=${queue#*$'\n'}; else queue=""; fi
        [[ "$seen" != *$'\n'"$pom"$'\n'* ]] || continue
        seen="$seen$pom"$'\n'
        pom_list="${pom_list:+$pom_list$'\n'}$pom"
        dir=${pom%/*}
        [[ "$pom" == */* ]] || dir=.
        status=0
        ambient_file "$1" "$pom" || status=$?
        [[ "$status" != 2 ]] || return 1
        [[ "$status" != 0 ]] || note_ambient "$pom: git does not track this POM"
        read_pom "$pom" || return 1
        targets=""
        modules=$(xml_texts "$pom_content" module)
        [[ -z "$modules" ]] || targets="m${modules//$'\n'/$'\nm'}"$'\n'
        parent=""
        if [[ "$pom_content" == *'<parent>'* ]]; then
            parent=${pom_content#*'<parent>'}
            parent=${parent%%'</parent>'*}
            if [[ "$parent" == *'<relativePath>'* ]]; then
                parent=$(xml_texts "$parent" relativePath)
            elif [[ "$parent" == *'<relativePath/>'* ]]; then
                parent=""
            else
                parent=../pom.xml
            fi
        fi
        [[ -z "$parent" ]] || targets="$targets"p"${parent//$'\n'/$'\np'}"$'\n'
        while IFS= read -r target; do
            [[ -n "$target" ]] || continue
            kind=${target:0:1}
            target=${target:1}
            if [[ "$kind" == m && "$target" == *'${'* ]]; then
                note_ambient "$pom: module $target holds a property"
                continue
            fi
            status=0
            resolve_pom "$1" "$dir" "$target" || status=$?
            case "$status" in
                0) queue="${queue:+$queue$'\n'}$pom_resolved" ;;
                2) [[ "$kind" == p ]] || note_ambient "$pom: module $target resolves outside the project" ;;
                3) return 1 ;;
            esac
        done <<< "$targets"
    done
}

# maven_config_file: .mvn/maven.config is a regular file or a link to one
# (tracked or not) and holds an option that names the POM to build (-f, --file,
# --file=PATH, -fPATH; not -fae, -ff or -fn), so Maven builds another root POM
# than the walk's ./pom.xml. A file that cannot be read counts. Like Maven, it
# reads nothing else (-f follows links): a FIFO there would block the read, and
# a directory's read fails in some bash versions and not in others.
# Duplicated in scripts/hooks/pre-push.sh.
maven_config_file() {
    local content rest word
    [[ -f .mvn/maven.config ]] || return 1
    content=$(<.mvn/maven.config) || return 0
    rest=$content
    while [[ -n "${rest//[[:space:]]/}" ]]; do
        rest=${rest#"${rest%%[![:space:]]*}"}
        word=${rest%%[[:space:]]*}
        rest=${rest#"$word"}
        case "$word" in
            -fae | -ff | -fn) ;;
            -f* | --file | --file=*) return 0 ;;
        esac
    done
    return 1
}

# ambient_settings: notes (note_ambient) each settings file that
# .mvn/maven.config names for -s or -gs (or their long forms) that counts: it
# sets profile properties (sets_properties) or activates a profile it does not
# define (activates_project_profile), and is no project_file; and one that
# cannot be read or whose path holds a property other than ${user.home} or
# ${session.rootDirectory}. Read as Maven reads it: an argument a line, ending
# at LF or CR, empty lines and # lines skipped, nothing trimmed. An option
# joined to another (-B-s) is an accepted miss.
# Duplicated in scripts/hooks/pre-push.sh.
# shellcheck disable=SC2016 # the ${...} are literal Maven expressions
ambient_settings() {
    local content line opt path nl=$'\n' next=""
    [[ -f .mvn/maven.config ]] || return 0
    content=$(<.mvn/maven.config) || return 0 # maven_config_file notes it
    content=${content//$'\r'/$nl}
    while IFS= read -r line; do
        [[ -n "$line" && "$line" != '#'* ]] || continue
        if [[ -z "$next" ]]; then
            [[ "$line" == -* ]] || continue
            opt=${line#-}
            opt=${opt#-}
            case "$opt" in
                s | settings | gs | global-settings) next=1 && continue ;;
                s=* | settings=* | gs=* | global-settings=*) line=${opt#*=} ;;
                show-version | strict-checksums) continue ;;
                s*) line=${opt#s} ;;
                *) continue ;;
            esac
        fi
        next=""
        path=${line//'${user.home}'/"${HOME-}"}
        path=${path//'${session.rootDirectory}'/.}
        if [[ "$path" == *'${'* || ! -f "$path" || ! -r "$path" ]]; then
            note_ambient ".mvn/maven.config: settings file $line depends on a property or cannot be read"
            continue
        fi
        sets_properties "$path" || activates_project_profile "$path" || continue
        project_file "$path" || note_ambient ".mvn/maven.config: settings file $line sets profile properties or activates a profile it does not define, and is not a regular file of the project git tracks"
    done <<< "$content"
}

# collect_env KIND NAME POM: adds an environment check to pom_envchecks, a
# line each, for env_hits to run once ambient_profiles has returned.
# Duplicated in scripts/hooks/pre-push.sh.
collect_env() {
    pom_envchecks="${pom_envchecks:+$pom_envchecks$'\n'}$1 $2 $3"
}

# check_path TOP DIRS POM PATH: notes what the <exists> or <missing> PATH of POM
# depends on: a ${env.N} reference (collected, for env_hits), another ${...}
# property (model, -D or unknown), a form the scan does not resolve (a
# backslash, a .. component or a trailing slash, which Maven converts or
# normalises), or a file that exists without git tracking it. A relative path is
# tried in every directory of the newline-separated DIRS, as are ${basedir},
# ${project.basedir} and ${project.rootDirectory} (a superset of the projects
# Maven evaluates them for); an absolute one is tried once. An env reference
# leaves the other checks running on the rest of the path, and stays literal in
# the existence check, as Maven leaves an unset one. Fails when git does.
# Duplicated in scripts/hooks/pre-push.sh.
# shellcheck disable=SC2016 # the ${...} are literal Maven expressions
check_path() {
    local path=$4 rest bare name plain candidate dir status once=0 list=$2
    local rd='${project.rootDirectory}' uh='${user.home}' bd='${basedir}' pb='${project.basedir}'
    bare="" rest=$path
    while [[ "$rest" == *'${env.'* ]]; do
        bare=$bare${rest%%'${env.'*}
        rest=${rest#*'${env.'}
        name=${rest%%'}'*}
        if identifier "$name"; then collect_env set "$name" "$3"; else note_ambient "$3: env.$name is not a variable name the scan can check"; fi
        if [[ "$rest" == *'}'* ]]; then rest=${rest#*'}'}; else rest=""; fi
    done
    bare=${bare}${rest}
    plain=${bare//"$uh"/"${HOME-}"}
    plain=${plain//"$bd"/}
    plain=${plain//"$pb"/}
    plain=${plain//"$rd"/}
    if [[ "$plain" == *'${'* ]]; then
        note_ambient "$3: $path depends on a property"
        return 0
    fi
    if [[ "$plain" == *$'\\'* || "$plain" == .. || "$plain" == ../* || "$plain" == */.. || "$plain" == */../* || "$plain" == */ ]]; then
        note_ambient "$3: $path is a path the scan does not resolve"
        return 0
    fi
    path=${path//"$uh"/"${HOME-}"}
    if [[ "$path" != *"$bd"* && "$path" != *"$pb"* && "$path" != *"$rd"* && "$path" == /* ]]; then
        once=1 list=.
    fi
    while IFS= read -r dir; do
        [[ -n "$dir" ]] || continue
        if [[ "$once" == 1 ]]; then
            candidate=$path
        elif [[ "$path" == *"$bd"* || "$path" == *"$pb"* || "$path" == *"$rd"* ]]; then
            candidate=${path//"$bd"/"$1/$dir"}
            candidate=${candidate//"$pb"/"$1/$dir"}
            candidate=${candidate//"$rd"/"$1/$dir"}
        else
            candidate=$dir/$path
        fi
        status=0
        candidate_ambient "$1" "$candidate" || status=$?
        [[ "$status" != 2 ]] || return 1
        if [[ "$status" == 0 ]]; then
            note_ambient "$3: $4 exists and git does not track it"
            return 0
        fi
    done <<< "$list"
}

# check_activation TOP DIRS POM ACTIVATION: notes what the text of one
# <activation> of POM depends on: a <name> of env.N or !env.N (collected, for
# env_hits), a <name> or <value> holding ${ (Maven interpolates both), and its
# <exists> and <missing> paths (check_path; both are checked, though Maven
# ignores <missing> next to <exists>). A name that is no variable name counts
# at once. Fails when check_path does.
# Duplicated in scripts/hooks/pre-push.sh.
# shellcheck disable=SC2016 # the ${ is the start of a literal Maven expression
check_activation() {
    local text name tag
    while IFS= read -r text; do
        [[ -n "$text" ]] || continue
        if [[ "$text" == *'${'* ]]; then
            note_ambient "$3: $text in an activation depends on a property"
            continue
        fi
        name=${text#!}
        [[ "$name" == env.* ]] || continue
        name=${name#env.}
        if identifier "$name"; then collect_env nonempty "$name" "$3"; else note_ambient "$3: env.$name is not a variable name the scan can check"; fi
    done <<< "$(xml_texts "$4" name)"
    while IFS= read -r text; do
        [[ "$text" != *'${'* ]] || note_ambient "$3: $text in an activation depends on a property"
    done <<< "$(xml_texts "$4" value)"
    for tag in exists missing; do
        while IFS= read -r text; do
            [[ -z "$text" ]] || check_path "$1" "$2" "$3" "$text" || return 1
        done <<< "$(xml_texts "$4" "$tag")"
    done
}

# ambient_profiles: sets pom_ambient to a line for each way the project's POMs
# could differ from a fresh checkout of HEAD in a clean environment (what makes
# tests run or not is Maven's, and a profile can skip them): a POM git does not
# track (reactor_poms), a <module> holding ${ or resolving outside the top
# level, a processing instruction, a .mvn/maven.config naming the POM to build
# or a settings file that counts (ambient_settings), and in each <activation> a
# <name> or <value> holding ${, a <name> of env.N or !env.N, an <exists> or
# <missing> path that names ${env.N}, that depends on another ${...} property
# (model, -D or unknown), that is a form the scan does not resolve (a backslash,
# a .. component, a trailing slash), or that exists without git tracking it. A
# relative path, ${basedir} or ${project.rootDirectory} is tried in the
# directory of every in-scope POM, a superset of the projects Maven evaluates it
# for. Lines name the POM and the name or path as written, never a value. The
# environment checks are only collected here, in pom_envchecks: env_hits runs
# them (see there). Fails when reactor_poms or git does.
# Accepted misses, which only a deliberate setup reaches and which are tracked
# in #150: a POM or activation path through a symlink in either direction (a
# tracked link to an ignored file, an ignored link to a tracked directory or a
# path through one), XML entities and
# CDATA, an attribute value holding >, a POM reached only through a parent
# outside the top level, a variable whose value is only newlines, a non-UTF-8
# POM naming a non-ASCII path, and a path with an internal newline. Exported
# make variables (PROJECT_ROOT, DEVKIT, HOME ...) over-count a profile named
# after them.
# Duplicated in scripts/hooks/pre-push.sh.
ambient_profiles() {
    local top dirs pom dir activation
    pom_ambient="" pom_envchecks="" pom_file_yes=$'\n' pom_file_no=$'\n'
    if maven_config_file; then note_ambient ".mvn/maven.config names the POM to build"; fi
    top=$(pwd -P) || return 1
    ambient_settings
    reactor_poms "$top" || return 1
    [[ -n "$pom_list" ]] || return 0
    dirs=""
    while IFS= read -r pom; do
        dir=${pom%/*}
        [[ "$pom" == */* ]] || dir=.
        dirs="$dirs$dir"$'\n'
    done <<< "$pom_list"
    while IFS= read -r pom; do
        read_pom "$pom" || return 1
        activation=$pom_content
        while [[ "$activation" == *'<activation>'* ]]; do
            activation=${activation#*'<activation>'}
            check_activation "$top" "$dirs" "$pom" "${activation%%'</activation>'*}" || return 1
        done
    done <<< "$pom_list"
}

# env_hits: notes each environment check ambient_profiles collected: a `set`
# one counts when the variable is set, empty or not (Maven substitutes an empty
# ${env.N}), a `nonempty` one when it is set and not empty (the property
# activation treats an empty value as unset). printenv shows what Maven sees:
# the environment, not this script's own variables. It declares no locals, and
# nothing that does is on the stack (see pom_scan): a local shadows the
# exported variable of its name, while a script global of that name *is* that
# variable, so what printenv sees there is what make inherits.
# Duplicated in scripts/hooks/pre-push.sh.
env_hits() {
    while read -r pom_env_kind pom_env_name pom_env_pom; do
        [[ -n "$pom_env_kind" ]] || continue
        if [[ "$pom_env_kind" == set ]]; then
            printenv "$pom_env_name" > /dev/null || continue
        else
            [[ -n "$(printenv "$pom_env_name")" ]] || continue
        fi
        note_ambient "$pom_env_pom: the environment variable $pom_env_name is set"
    done <<< "$pom_envchecks"
}

# pom_scan: ambient_profiles, then env_hits once its locals are gone. Declares
# no locals either. Fails when ambient_profiles does.
# Duplicated in scripts/hooks/pre-push.sh.
pom_scan() {
    ambient_profiles && env_hits
}

reasons=""
why() { reasons="${reasons:+$reasons; }$1"; }

record="" marker="" head="" log_size=""
trap '[[ -z "$marker" ]] || rm -f "$marker"' EXIT
if git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
    record=$(git rev-parse --git-path devkit-verified-head)
    head_path=$(git rev-parse --git-path HEAD)
    log_path=$(git rev-parse --git-path logs/HEAD)
    rm -f "$record" 2> /dev/null # a run in progress or a failing run leaves none
    head=$(git rev-parse --verify --quiet HEAD)
    [[ -n "$head" ]] || why "HEAD has no commit"
    # The filters first: with one in force the record is refused anyway, and
    # the fresh-index status would push every filtered file through it.
    clean_filters && cf=ok || cf=$?
    case $cf in
        ok) [[ -z "$clean_filtered" ]] || why "git reads tracked files through a clean filter or the ident attribute (it can hide an edit): $(printable "$clean_filtered")" ;;
        2) why "a gitlink has no .gitmodules entry: $(printable "$unlisted") (git submodule cannot list its clean filters)" ;;
        *) why "the clean filters could not be listed" ;;
    esac
    [[ $cf != ok || -n "$clean_filtered" ]] || strictly_clean || why "the tree was not clean at the start"
    ignored_mvn || why "git could not list the ignored files under .mvn/"
    [[ -z "$mvn_ignored" ]] || why "git ignores .mvn/ files Maven reads: $(printable "$mvn_ignored") (they can skip tests)"
    linked_mvn
    [[ -z "$mvn_linked" ]] || why "Maven reads .mvn/ files through a link: $mvn_linked (its target can differ per machine and skip tests)"
    ignored_pytest || why "the files pytest reads could not be screened"
    [[ -z "$pytest_ignored" ]] || why "git ignores files pytest reads: $(printable "$pytest_ignored") (they can deselect tests or skew coverage)"
    pom_scan || why "could not scan the project's POMs"
    [[ -z "$pom_ambient" ]] || why "the project's POMs depend on ambient state: ${pom_ambient//$'\n'/, } (they can skip tests or switch a gate off)"
    # At the start only: make reads every makefile before a goal's recipe runs, so a later one is not in the verdict.
    # shellcheck disable=SC2016 # the backticks are literal
    ambient_makefiles || why 'the makefiles make reads could not be listed (`make gate-makefiles` has to print them)'
    [[ -z "$mk_ambient" ]] || why "make reads makefiles that are not regular files of the project git tracks: $(printable "$mk_ambient") (they can change what the gate runs)"
    [[ "$(git config --get extensions.refStorage)" != [Rr][Ee][Ff][Tt][Aa][Bb][Ll][Ee] ]] ||
        why "the reftable ref backend (a HEAD move could not be detected)"
    [[ -f "$log_path" ]] || why "no HEAD reflog (core.logAllRefUpdates), so a HEAD move could not be detected"
    # pre-push gates the top level's project, not a nested one's.
    [[ "$(cd "$(git rev-parse --show-toplevel)" && pwd -P)" == "$(pwd -P)" ]] ||
        why "the project is not the git top level, whose gate pre-push runs"
else
    why "this is not a git work tree"
fi
# These variables and files are listed again in scripts/hooks/pre-push.sh, which
# warns on the same ones; keep the two in step. tests/run.sh's launcher_inputs
# fails when the pinned bin/mvn reads a variable it does not account for.
[[ -z "${MAVEN_ARGS-}" ]] || why "MAVEN_ARGS is set (it can skip tests)"
# MAVEN_BASEDIR replaces the project directory .mvn/ and the parent's gate
# configurations are read from.
[[ -z "${MAVEN_BASEDIR-}" ]] || why "MAVEN_BASEDIR is set (it moves .mvn/ and the gate configurations, which can skip tests)"
# MAVEN_DEBUG_OPTS: any value counts. It is mvnDebug's debugger option and has
# no ordinary use under mvn.
[[ -z "${MAVEN_DEBUG_OPTS-}" ]] || why "MAVEN_DEBUG_OPTS is set (the launcher hands it to java, which can skip tests)"
# JDK_ALTERNATE_VM: any value counts. It names a directory java loads libjvm.so from.
[[ -z "${JDK_ALTERNATE_VM-}" ]] || why "JDK_ALTERNATE_VM is set (java loads another JVM from it, which can skip tests)"
# JVM options, which the launcher of devkit's Maven or its JVM reads. A word that
# starts with -D sets a system property, and @argfile, -XX:VMOptionsFile= and
# -Xoptionsfile= (OpenJ9) read options (a -D among them) from a file.
# -XX:Flags= reads options from a flags file. -javaagent:, -agentpath:,
# -agentlib: and -Xrun load code into Maven's JVM, like the user-level core
# extensions counted below. -XXaltjvm= and -J-XXaltjvm= load another libjvm.so.
# An option that ends java without running the main class (-version,
# -fullversion, --help, --dry-run, --list-modules, -Xshare:dump,
# -XX:AOTMode=create, -XX:+PrintFlagsInitial ...; the list was checked against
# JDK 25) runs no test, and -jar, -m and --module replace the main class (the
# Maven call refuses both itself). A word of the form -...:help or -...=help (-Xlog:help)
# also exits, unless it is already reported as an option above (-Dx=help). Java
# strips quotes inside its own variables (JDK_JAVA_OPTIONS, JAVA_TOOL_OPTIONS
# ...); in MAVEN_OPTS, which the launcher word-splits, a quote stays literal, so
# removing every quote first can only over-count. Words are matched whole, at
# the start of the value or after whitespace, so a negated -XX:-D... flag or
# -showversion does not count. Every variable gets the same test; a JVM that
# rejects an option fails loudly. The message names the option, never a value
# (a help word is named whole: its value is the literal help). A new option goes
# into file_re or exit_re. Duplicated in scripts/hooks/pre-push.sh, and in
# scripts/lib/mvn_checked.sh (its exit_re, its jvm_file_re, which is file_re
# without -D, and its jvm_help_re, help_re anchored to the whole word).
file_re='-D|@|-XX:VMOptionsFile=|-XX:Flags=|-Xoptionsfile=|-javaagent:|-agentpath:|-agentlib:|-Xrun|-XXaltjvm=|-J-XXaltjvm='
exit_re='-version|--version|-fullversion|--full-version|-Xinternalversion|-help|--help|-h|-[?]|-X|--help-extra|--dry-run|--list-modules|-d|--describe-module|--validate-modules|-jar|-m|--module|-Xshare:dump|-XX:AOTMode=create|-XX:[+]PrintFlagsInitial|-XX:[+]PrintSharedArchiveAndExit|-XX:[+]JVMCIPrintProperties|-XX:[+]ReplayCompiles'
jvm_re='(^|[[:space:]])(('"$file_re"')|('"$exit_re"')([[:space:]=]|$))'
help_re='(^|[[:space:]])(-[^[:space:]]*[:=]help)([[:space:]]|$)'
dq='"' sq="'"
# Prints the option $1 holds, or nothing. Call it in $( ): LC_ALL=C there keeps
# a stray byte from making regexec fail (no match), without changing the locale
# of the stages. BASH_REMATCH[3] is a file_re option, [4] an exit_re one.
jvm_option() {
    LC_ALL=C
    local t=${1//"$dq"/}
    t=${t//"$sq"/}
    if [[ $t =~ $jvm_re ]]; then
        t=${BASH_REMATCH[4]:-${BASH_REMATCH[3]}}
        echo "${t%[:=]}"
    elif [[ $t =~ $help_re ]]; then
        echo "${BASH_REMATCH[2]}"
    fi
}
# bash 3.2 reads a regex it cannot compile as no match, so the screen is checked
# on known positives first.
if [[ $(jvm_option '-"D"x') == -D && $(jvm_option "-Xmx1g -'version'") == -version &&
    $(jvm_option '-javaagent:/x') == -javaagent && $(jvm_option '-Xlog:help') == -Xlog:help &&
    -z $(jvm_option '-Xmx1g') ]]; then
    for var in MAVEN_OPTS JAVA_TOOL_OPTIONS JDK_JAVA_OPTIONS _JAVA_OPTIONS OPENJ9_JAVA_OPTIONS IBM_JAVA_OPTIONS; do
        opt=$(jvm_option "${!var-}")
        [[ -z $opt ]] || why "$var holds ${opt/#@/@argfile} (it can skip tests)"
    done
else
    why "the JVM options screen does not work in this bash"
fi
[[ -z "${PYTEST_ADDOPTS-}" ]] || why "PYTEST_ADDOPTS is set (it can deselect tests)"
[[ -z "${PYTEST_PLUGINS-}" ]] || why "PYTEST_PLUGINS is set (it can deselect tests)"
[[ -z "${COVERAGE_RCFILE-}" ]] || why "COVERAGE_RCFILE is set (it can skew coverage)"
[[ -z "${COVERAGE_FORCE_CONFIG-}" ]] || why "COVERAGE_FORCE_CONFIG is set (it can skew coverage)"
[[ -z "${PYTHONOPTIMIZE-}" ]] || why "PYTHONOPTIMIZE is set (it can strip asserts)"
# bash expands and sources BASH_ENV before every recipe and stage script.
[[ -z "${BASH_ENV-}" ]] || why "BASH_ENV is set (bash sources it in every recipe, where a function it defines can replace a command the tests run)"
# Maven's launcher sources these shell files unless MAVEN_SKIP_RC is non-empty
# (mvn_checked.sh sets it, a plain mvn in a project's own prerequisite does not),
# and a settings.xml profile's <properties> can set maven.test.failure.ignore
# like a -D.
if [[ -z "${MAVEN_SKIP_RC-}" ]]; then
    for rcfile in /usr/local/etc/mavenrc /etc/mavenrc "${HOME-}/.mavenrc"; do
        [[ ! -e "$rcfile" ]] || why "$rcfile exists, and a plain mvn runs it (it can skip tests)"
    done
fi
! sets_properties "${HOME-}/.m2/settings.xml" || why "${HOME-}/.m2/settings.xml sets profile properties (they can skip tests)"
! activates_project_profile "${HOME-}/.m2/settings.xml" || why "${HOME-}/.m2/settings.xml activates a profile it does not define (a project profile can skip tests)"
# Maven loads core extensions (code in its JVM, e.g. one that restores test
# results) from the user's file whatever it holds, and MAVEN_SKIP_RC does not
# stop it, but only a regular file is loaded (-f follows symlinks). Duplicated
# in scripts/hooks/pre-push.sh.
[[ ! -f "${HOME-}/.m2/extensions.xml" ]] || why "${HOME-}/.m2/extensions.xml exists, and Maven loads its core extensions (they can skip tests)"
# Beside the record (same filesystem and timestamp granularity): the files
# touched after it are what moved HEAD during the run.
[[ -n "$reasons" ]] || marker=$(mktemp "$record.XXXXXX") || why "no marker could be created"
# The reflog's size too, read here and at the end: a HEAD move a git command
# makes in this worktree appends to it, while find -newer misses a file
# written in the marker's own timestamp tick (a whole second under busybox
# find, a coarse clock tick on Linux before 6.13), so a move away and back
# within it leaves no newer file. A rewrite (git reflog expire or delete)
# that ends at the start size goes unseen, and a move written past git (to
# HEAD or a ref file directly) appends nothing.
[[ -n "$reasons" ]] || log_size=$(wc -c 2> /dev/null < "$log_path") || why "the HEAD reflog could not be read"

# Cleared, an outer `make -i/-k/-n/-o` cannot reach a stage, nor can makefiles
# MAKEFILES adds. A command-line VAR=value still reaches the stages' environment
# (profile variables are the exception: the inner make ignores an inherited one;
# docs/contract.md).
env -u MAKEFLAGS -u MFLAGS -u GNUMAKEFLAGS -u MAKELEVEL -u MAKEFILES make --no-print-directory lint-repo test
rc=$?

if [[ "$rc" -eq 0 && -z "$reasons" ]]; then
    clean_filters && cf=ok || cf=$?
    case $cf in
        ok) [[ -z "$clean_filtered" ]] || why "a clean filter or ident attribute that appeared during the run applies to tracked files (it can hide an edit): $(printable "$clean_filtered")" ;;
        2) why "a gitlink with no .gitmodules entry appeared during the run: $(printable "$unlisted") (git submodule cannot list its clean filters)" ;;
        *) why "the clean filters could not be listed" ;;
    esac
    [[ $cf != ok || -n "$clean_filtered" ]] || strictly_clean || why "the tree changed during the run"
    # Tree state, like strictly_clean, so checked at both ends. The environment
    # cannot change under the run and nothing it does writes the home-directory
    # files, so those checks above run at the start only.
    ignored_mvn || why "git could not list the ignored files under .mvn/"
    [[ -z "$mvn_ignored" ]] || why "git ignores .mvn/ files Maven reads that appeared during the run: $(printable "$mvn_ignored") (they can skip tests)"
    linked_mvn
    [[ -z "$mvn_linked" ]] || why "Maven reads .mvn/ files through a link that appeared during the run: $mvn_linked (its target can differ per machine and skip tests)"
    ignored_pytest || why "the files pytest reads could not be screened"
    [[ -z "$pytest_ignored" ]] || why "git ignores files pytest reads that appeared during the run: $(printable "$pytest_ignored") (they can deselect tests or skew coverage)"
    # The environment cannot change during the run, so a hit here is a file.
    pom_scan || why "could not scan the project's POMs"
    [[ -z "$pom_ambient" ]] || why "the project's POMs depend on ambient state that appeared during the run: ${pom_ambient//$'\n'/, } (they can skip tests or switch a gate off)"
    # find -newer, not -nt: bash 3.2 compares whole seconds. A failing find
    # counts as a move, as does a reflog whose size changed, that is no longer
    # a regular file (a FIFO would block wc) or that cannot be read. The size
    # catches A -> B -> A, which keeps the SHA; find catches it only after the
    # marker's timestamp tick.
    moved=$(find -H "$head_path" "$log_path" -newer "$marker" 2>&1) || moved=failed
    [[ -f "$log_path" ]] && end_size=$(wc -c 2> /dev/null < "$log_path") || end_size=failed
    [[ -z "$moved" && "$end_size" == "$log_size" &&
        "$(git rev-parse --verify --quiet HEAD)" == "$head" ]] || why "HEAD moved during the run"
fi

if [[ "$rc" -ne 0 ]]; then
    :
elif [[ -n "$reasons" ]]; then
    echo "NOTE: make gate passed but did not record HEAD: $reasons."
elif [[ ! -d "$record" ]] && { echo "$head" > "$marker" && mv -f "$marker" "$record"; } 2> /dev/null; then
    echo "make gate: recorded ${head:0:12} as verified; pre-push skips it while the tree stays clean."
else
    echo "WARNING: make gate passed but could not record HEAD in $record." >&2
fi
exit "$rc"
