#!/usr/bin/env bash
# Tests for native_gaps of scripts/lib/tree.sh: the gaps it names and their format, the tripwire's
# words and its lookalikes, and the refusal of a file with no native, over synthetic checksums
# files. No Maven, no network. Prints PASS/FAIL per case.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=SCRIPTDIR/../scripts/lib/tree.sh
. "$root/scripts/lib/tree.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
hash=$(printf '%064d' 0)

family=()
for p in linux-x86_64 linux-aarch64 osx-x86_64 osx-aarch64; do
  family+=("io/example/native-$p/1.0/native-$p-1.0.jar" "io/example/native-$p/1.0/native-$p-1.0.pom")
done
family+=(io/example/lib/1.0/lib-1.0.jar)

run() { # run PATH...: native_gaps over a checksums file of PATH...; sets rc, out, err
  local path
  for path in "$@"; do echo "$hash  $path"; done >"$work/sums"
  rc=0
  out=$(native_gaps "$work/sums" 2>"$work/err") || rc=$?
  err=$(<"$work/err")
}
without() { # without PATH: family minus PATH
  local path
  for path in "${family[@]}"; do [[ $path == "$1" ]] || echo "$path"; done
}
fails=0
t() { # t NAME COMMAND...: report whether COMMAND succeeds
  local name=$1
  shift
  if "$@"; then
    echo "PASS $name"
  else
    echo "FAIL $name (rc=$rc, stdout: $out, stderr: $err)"
    fails=$((fails + 1))
  fi
}
gaps_are() { # gaps_are WANT PATH...: status 0 and exactly WANT on stdout
  local want=$1
  shift
  run "$@"
  [[ $rc == 0 && $out == "$want" ]]
}
refuses() { # refuses TEXT PATH...: status 1, stderr containing TEXT
  local text=$1
  shift
  run "$@"
  [[ $rc == 1 && $err == *"$text"* ]]
}
stray() { # stray PATH: family plus PATH is refused, naming PATH and the way out
  run "${family[@]}" "$1"
  [[ $rc == 1 && -z $out && $err == *"$1"* && $err == *"teach native_gaps"* ]]
}

t "1 a complete family has no gap" gaps_are '' "${family[@]}"
mapfile -t no_jar < <(without io/example/native-osx-aarch64/1.0/native-osx-aarch64-1.0.jar)
t "2 a family without one platform's jar names that native" gaps_are 'io.example:native-osx-aarch64:1.0' "${no_jar[@]}"
mapfile -t no_pom < <(without io/example/native-linux-x86_64/1.0/native-linux-x86_64-1.0.pom)
t "3 a family without one platform's pom names that native" gaps_are 'io.example:native-linux-x86_64:1.0' "${no_pom[@]}"
t "4 a second, partial family names its three missing natives, sorted" gaps_are \
  $'org.other:foo-native-linux-x86_64:2.1\norg.other:foo-native-osx-aarch64:2.1\norg.other:foo-native-osx-x86_64:2.1' \
  "${family[@]}" org/other/foo-native-linux-aarch64/2.1/foo-native-linux-aarch64-2.1.jar \
  org/other/foo-native-linux-aarch64/2.1/foo-native-linux-aarch64-2.1.pom
t "5 a file with no native is refused" refuses 'lists no per-platform native' io/example/lib/1.0/lib-1.0.jar
t "6 an empty file is refused" refuses 'lists no per-platform native'

for path in \
  io/example/native-linux-x86_64/1.0/native-linux-x86_64-1.0-linux-x86_64.jar \
  org/openjfx/javafx-base/21/javafx-base-21-mac.jar \
  org/openjfx/javafx-base/21/javafx-base-21-win.jar \
  org/bytedeco/javacpp/1.5/javacpp-1.5-macosx-arm64.jar \
  org/eclipse/platform/org.eclipse.swt.cocoa.macosx.aarch64/3.1/org.eclipse.swt.cocoa.macosx.aarch64-3.1.jar \
  io/example/native-linux-s390x/1.0/native-linux-s390x-1.0.jar \
  io/example/native-Linux-x86_64/1.0/native-Linux-x86_64-1.0.jar \
  io/example/native-freebsd-x86_64/1.0/native-freebsd-x86_64-1.0.jar \
  io/example/lib/1.0/lib-1.0-x86_64.jar \
  io/example/lib/1.0/lib-1.0-darwin.jar \
  io/example/lib/1.0/lib-1.0-macos11.jar \
  io/example/lib/1.0/lib-1.0-win10.jar \
  org/bytedeco/javacpp/1.5/javacpp-1.5-android-arm.jar \
  io/example/lib/1.0/lib-1.0-x86.jar; do
  t "7 $path is refused, naming it and the way out" stray "$path"
done
for path in \
  io/netty/netty-transport-native-unix-common/4.2/netty-transport-native-unix-common-4.2.jar \
  org/eclipse/linuxtools/1.0/linuxtools-1.0.jar \
  com/google/guava/guava/33.4.0-android/guava-33.4.0-android.jar \
  org/example/machine/1.0/machine-1.0.jar \
  org/example/winstone/1.0/winstone-1.0.jar \
  org/example/swarm/1.0/swarm-1.0.jar \
  org/example/bios2/1.0/bios2-1.0.jar; do
  t "8 $path is not taken for a platform path" gaps_are '' "${family[@]}" "$path"
done

[[ $fails == 0 ]]
