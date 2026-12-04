# shellcheck shell=bash
# Sourced by tests/devkitw_test.sh, tests/release_snippet_test.sh and
# tests/run.sh, so a wrapper they run trusts a key made for the test. The
# key-rotation release loosens its one-line guards (README, "Releasing").

# swap_signers SRC DEST KEY.pub: copy SRC to DEST with the key type and blob of
# its signers= line replaced by KEY.pub's, and fail unless that is the one line
# that differs.
swap_signers() {
  local line type blob changed
  read -r type blob _ <"$3"
  while IFS= read -r line; do
    if [[ $line == signers=* ]]; then
      printf '%s\n' "${line% * *} $type $blob'" # the last two fields
    else
      printf '%s\n' "$line"
    fi
  done <"$1" >"$2"
  # Unified, the one format busybox diff has: two header lines, then -/+ lines.
  changed=$(diff -U0 "$1" "$2" | tail -n +3 | grep -c '^[-+]' || :)
  [[ $changed == 2 && $(grep -c '^signers=' "$1") == 1 &&
    $(grep -c "^signers='.*'\$" "$1") == 1 ]] || { # one line, one key
    echo "swap_signers: $2 must differ from $1 in only its signers= line" >&2
    return 1
  }
}
