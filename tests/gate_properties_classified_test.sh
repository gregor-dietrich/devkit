#!/usr/bin/env bash
# Tests for tests/gate_properties_classified.py: per case, a synthetic snapshot, table, run.sh and contract
# (one passing baseline), then a minimal edit per failure condition. Needs neither Maven nor the network.
# Prints PASS/FAIL per case.
# shellcheck disable=SC2016 # the backticks are contract text, not command substitutions
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
check=$root/tests/gate_properties_classified.py
work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT
tab=$(printf '\t')
fails=0 t=$work/table s=$work/snap r=$work/run.sh c=$work/contract.md

# reset: the passing baseline. Rows: a pin (case), a force (case), an inert while the pin, a closed (measured),
# an accepted and a tuning (both in the Parent POM section, one under a ### subsection), and an empty default.
reset() {
  printf '%s\n' \
    $'plug-a\ta.pin\tpinP\t' \
    $'plug-a\ta.force\tforceP\tx' \
    $'plug-a\ta.inert\tinertP\t' \
    $'plug-a\ta.closed\tclosedP\t1' \
    $'plug-a\ta.accepted\tacceptedP\t' \
    $'plug-a\ta.tuning\ttuningP\t' >"$s"
  printf '%s\n' \
    '# header comment' \
    '' \
    $'plug-a\ta.pin\tpinP\t\tpin\tcase pin holds' \
    $'plug-a\ta.force\tforceP\tx\tforce\tcase force holds' \
    $'plug-a\ta.inert\tinertP\t\tinert\twhile a.pin' \
    $'plug-a\ta.closed\tclosedP\t1\tclosed\tmeasured record 1' \
    $'plug-a\ta.accepted\tacceptedP\t\taccepted\tread tuned elsewhere' \
    $'plug-a\ta.tuning\ttuningP\t\ttuning\tread tuned' >"$t"
  printf '%s\n' \
    'check "the pin holds under make" run' \
    'MAVEN_ARGS=-Da.pin=true check "force holds as well" run' \
    'x="-Da.force=" y="-Da.pin="' >"$r"
  printf '%s\n' \
    '# Contract' '## Other' 'text' '## Parent POM' 'intro `a.accepted`' \
    '### Sub' 'tuned `a.tuning`' '## Next' >"$c"
}
# expect LABEL WANT-STATUS WANT-TEXT [ARG...]: run the check on the case's files (or ARG...)
expect() {
  local out rc=0 label=$1 want=$2 text=$3
  shift 3
  (($#)) || set -- "$s" "$t" "$r" "$c"
  out=$(python3 -I -B "$check" "$@" 2>&1) || rc=$?
  if [[ $rc == "$want" && $out == *"$text"* && $out != *Traceback* ]]; then
    echo "PASS $label"
  else
    echo "FAIL $label (exit $rc): $out"
    fails=$((fails + 1))
  fi
}
# edit FILE FROM TO: replace the text FROM by TO in FILE, which must hold it
edit() {
  [[ $(<"$1") == *"$2"* ]] || { echo "FAIL edit: $2 not in $1"; fails=$((fails + 1)); }
  python3 -I -c 'import sys; p=sys.argv[1]; d=open(p).read(); open(p,"w").write(d.replace(sys.argv[2], sys.argv[3]))' "$1" "$2" "$3"
}

reset
expect "the baseline passes" 0 "classifies the 6 rows"

reset
sed '/a.closed/d' "$t" >"$t.new" && mv -- "$t.new" "$t"
expect "a snapshot row the table lacks fails naming it" 1 "- plug-a | a.closed | closedP | 1"
reset
printf 'plug-a\textra\tp\t\tinert\tread r\n' >>"$t"
expect "an extra table row fails naming it" 1 "+ plug-a | extra | p |"
reset
edit "$t" $'a.pin\tpinP' $'a.pin\tpinQ'
expect "a changed column fails naming the table line" 1 "table line 3"
reset
sed '3{h;d;};4{G;}' "$t" >"$t.new" && mv -- "$t.new" "$t"
expect "reordered rows fail as a difference" 1 "differ from"

reset
edit "$t" $'inert\twhile a.pin' $'inert'
expect "a line with five fields fails naming the line" 1 "table line 5: 5 fields, not six"
reset
edit "$t" $'closed\tmeasured' $'closed\tmeasured\textra\tmeasured'
expect "a line with seven fields fails" 1 "not six"
reset
edit "$t" $'tuning\tread tuned' $'weird\tread tuned'
expect "an unknown class fails naming it" 1 "unknown class 'weird'"
reset
edit "$t" $'tuning\tread tuned' $'tuning\tguess tuned'
expect "an unknown basis fails" 1 "unknown or empty basis 'guess tuned'"
reset
edit "$t" $'tuning\tread tuned' $'tuning\tread'
expect "a basis word without text fails" 1 "unknown or empty basis 'read'"
reset
edit "$t" $'tuning\tread tuned' $'tuning\t'
expect "an empty basis fails" 1 "unknown or empty basis ''"

reset
edit "$t" $'pin\tcase pin holds' $'pin\tread because'
expect "a pin with a read basis fails" 1 "class pin takes a basis of case, not read"
reset
edit "$t" $'force\tcase force holds' $'force\tmeasured r'
expect "a force with a measured basis fails" 1 "class force takes a basis of case, not measured"
reset
edit "$t" 'case pin holds' 'case no such label'
expect "a pin whose case matches no label fails" 1 "case 'no such label' is no substring"
reset
edit "$r" '-Da.pin=' '-Da.pinx'
expect "a pin without -D<property>= in run.sh fails" 1 "-Da.pin= occurs nowhere"
reset
printf '%s\n' 'check "a substring of the label" run' >"$r"
edit "$t" 'case pin holds' 'case substring of'
expect "a case that is a substring of a label is matched, the -D is still required" 1 "-Da.pin= occurs nowhere"
reset
printf '%s\n' 'check "the pin holds under make" run' 'check "the pin holds under make, again" run' \
  'check "force holds as well" run' 'x="-Da.force=" y="-Da.pin="' >"$r"
expect "a case matching two distinct labels fails" 1 "case 'pin holds' matches 2 check labels"
reset
printf '%s\n' 'check "the pin holds under make" run' 'check "the pin holds under make" run' \
  'check "force holds as well" run' 'x="-Da.force=" y="-Da.pin="' >"$r"
expect "a case matching one label written twice passes" 0 "classifies"
reset
edit "$r" 'MAVEN_ARGS=-Da.pin=true ' ''
edit "$r" ' y="-Da.pin="' ''
printf '%s\n' '  # -Da.pin= in a comment' >>"$r"
expect "a -D<property>= only in a whole-line comment fails" 1 "-Da.pin= occurs nowhere"
reset
edit "$r" 'x="-Da.force=" y' 'y'
printf '%s\n' '  # x="-Da.force="' >>"$r"
expect "a force whose -D<property>= is only in a whole-line comment fails" 1 "-Da.force= occurs nowhere"
reset
edit "$r" 'check "the pin holds under make"' '# check "the pin holds under make"'
expect "a pin whose only matching label is commented out fails" 1 "case 'pin holds' is no substring"
reset
printf '%s\n' 'check "the pin holds under make" run' 'check "the pin holds under make, again" run' \
  'check "force holds as well" run' 'x="-Da.force=" y="-Da.pin="' >"$r"
edit "$t" $'closed\tmeasured record 1' $'closed\tcase pin holds'
expect "a closed whose case matches two distinct labels fails" 1 "table line 6 (plug-a | a.closed | closedP | 1): case 'pin holds' matches 2 check labels"
reset
printf '%s\n' 'echo --check "pin holds" -Da.pin= -Da.force=' >"$r"
expect "a --check argument is no check label" 1 "case 'pin holds' is no substring"

reset
edit "$t" $'closed\tmeasured record 1' $'closed\tread r'
expect "a closed with a read basis fails" 1 "class closed takes a basis of case or measured, not read"
reset
edit "$t" $'closed\tmeasured record 1' $'closed\tcase pin holds'
expect "a closed with a matching case passes" 0 "classifies"
reset
edit "$t" $'closed\tmeasured record 1' $'closed\tcase nothing here'
expect "a closed with an unmatched case fails" 1 "case 'nothing here' is no substring"

reset
edit "$t" $'inert\twhile a.pin' $'inert\tmeasured record 2'
expect "an inert with a measured basis fails" 1 "class inert takes a basis of read or while, not measured"
reset
edit "$t" $'inert\twhile a.pin' $'inert\tcase pin holds'
expect "an inert with a case basis fails" 1 "class inert takes a basis of read or while, not case"

reset
edit "$t" 'while a.pin' 'while a.nope'
expect "a while naming no row fails" 1 "while a.nope: no plug-a row for a.nope is a pin or force"
reset
edit "$t" 'while a.pin' 'while a.closed'
expect "a while naming a closed row fails" 1 "while a.closed: no plug-a row"
reset
edit "$t" $'a.pin\tpinP\t\tpin\tcase pin holds' $'a.pin\tpinP\t\tinert\tread now inert'
expect "a while chain whose pin is reclassified inert fails" 1 "while a.pin: no plug-a row"
reset
edit "$t" $'plug-a\ta.inert' $'plug-b\ta.inert'
sed "s/^plug-a${tab}a.inert/plug-b${tab}a.inert/" "$s" >"$s.new" && mv -- "$s.new" "$s"
expect "a while naming a pin of another plugin fails" 1 "while a.pin: no plug-b row"
reset
edit "$t" 'while a.pin' 'while a.force'
expect "a while naming a force passes" 0 "classifies"

reset
edit "$c" 'intro `a.accepted`' 'intro a.accepted'
expect "an accepted property without backticks fails" 1 "a.accepted does not occur in backticks"
reset
edit "$c" 'tuned `a.tuning`' 'tuned `a.other`'
expect "a tuning property missing from the section fails" 1 "a.tuning does not occur in backticks"
reset
edit "$c" 'intro `a.accepted`' 'intro'
printf '%s\n' '`a.accepted`' >>"$c"
expect "a mention after the next ## heading does not count" 1 "a.accepted does not occur in backticks"
reset
edit "$c" '### Sub' '## Sub'
expect "a mention under a ## heading in place of a ### subsection does not count" 1 "a.tuning does not occur in backticks"
reset
expect "a mention under a ### subsection counts" 0 "classifies"

reset
rm -- "$s"
expect "a missing snapshot fails naming it" 1 "cannot read $s"
reset
rm -- "$t"
expect "a missing table fails naming it" 1 "cannot read $t"
reset
rm -- "$r"
expect "a missing run.sh fails naming it" 1 "cannot read $r"
reset
rm -- "$c"
expect "a missing contract fails naming it" 1 "cannot read $c"

reset
expect "wrong arity exits 2" 2 "Usage:" "$s" "$t" "$r"

[[ $fails == 0 ]]
