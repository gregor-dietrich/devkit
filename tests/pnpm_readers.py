#!/usr/bin/env python3
"""Compare the strict readers of scripts/java/check_frontend_deps.py with pnpm's own YAML parser.

Usage: pnpm_readers.py READER PARSER [--seed N] [--count N]
  READER  a check_frontend_deps.py: read_pnpm_lock and read_workspace_overrides are the readers
  PARSER  the directory of the installed @zkochan/js-yaml, the fork of js-yaml that pnpm bundles
  --seed  the random seed (default 1); --count the files of each of the two mutation sets (default 20000)

Small valid pnpm-lock.yaml and pnpm-workspace.yaml files (the bases) are mutated, one line at a time, and by
opening a construct on one line that closes or continues on later ones. Each file goes to the readers, from memory,
and to tests/pnpm_readers_truth.js, which mirrors what the pnpm that tests/pnpm-yaml/package.json names reads from
it with the parser. A finding is a file both accept in which pnpm
  - sees a setting or a lockfile field the reader must refuse (REFUSED), or a lockfile it does not use (a blank
    project document, a lockfileVersion other than 9, no importers:), or
  - sees a name with a version the reader did not record for that name, in any document of a lockfile (the first
    return value), or in its project's alone (the second), or
  - has an exact version, prerelease and build suffix included, or a value that is no range (it holds ":", "/", "@"
    or "$", or no digit), that read_workspace_overrides returned among the ranges.
So is a file pnpm accepts on which the reader raises something other than ValueError.
A name is left out of the second kind when a version recorded for it is no version at all (a URL, an alias, a tag):
check_min_pins fails on any version of a pinned name that is no stable x.y.z, and check_vaadin_versions on any that
is not the manifest's, which is a version. An entry's "version:" that YAML reads as a number or boolean counts only
when nothing at all was recorded for the name. The self reference "$name" of an override is pnpm's to resolve from
package.json, where the check reads it.

Not compared: a file the reader refuses or pnpm's parser rejects; a version the reader records and pnpm does not
see; a bare or empty importers:; snapshots: keys without a packages: entry; plain keys YAML resolves to another text
(~, Null, 0x10, 1.0), in either file; ${X:-name} expansion in the workspace file's top-level keys; git conflict
markers; bytes that are not UTF-8.

Exit 0 with one line (seed, and per kind the files generated, parsed by pnpm's parser and accepted by both) when
there is no finding. Exit 1 on a finding: the smallest files that show distinct ones, with what pnpm sees and a diff to
the base, and the command that reproduces it; also when a base is not accepted by both sides, or
fewer files of a kind were accepted by both than FLOOR says, since a reader that refuses nearly everything would
pass. Exit 2: the comparison could not run (bad usage, a reader or parser that does not load, node failing).

To run longer after changing a reader, pick another seed and a larger count, which takes about 10 s per 100000 files
(the parser: the newest js-yaml-* directory below ${XDG_CACHE_HOME:-~/.cache}/devkit/tools):
  parser=$(ls -dt "${XDG_CACHE_HOME:-$HOME/.cache}"/devkit/tools/js-yaml-* | head -1)/node_modules/@zkochan/js-yaml
  python3 tests/pnpm_readers.py scripts/java/check_frontend_deps.py "$parser" --seed 7 --count 200000
(tests/pnpm_readers_test.sh installs the parser, and runs the fixed seeds.)
"""

import argparse
import difflib
import importlib.util
import json
import random
import re
import subprocess
import sys
from pathlib import Path
from typing import Any, NoReturn

TRUTH = Path(__file__).with_name("pnpm_readers_truth.js")
NODE_TIMEOUT_SECONDS = 600
SHOWN = 4
# A version with a prerelease and build suffix, as pnpm would take one: what makes a name's recorded value a version.
EXACT = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+(?:[-+][0-9A-Za-z.+-]+)?")
# The fewest files of a kind that both sides must accept per 20000 of each set: less than half of what every seed
# from 1 to 10 accepted (1194 and 669 at least).
FLOOR = {"lockfile": 500, "workspace": 300}

LOCK = """lockfileVersion: '9.0'

settings:
  autoInstallPeers: true

overrides:
  a: 1.0.0

importers:

  .:
    dependencies:
      a:
        specifier: 1.0.0
        version: 1.0.0(p@1.0.0)
    devDependencies:
      '@s/b':
        specifier: ^2
        version: 2.0.0
    publishDirectory: dist

packages:

  '@s/b@2.0.0':
    resolution: {integrity: x}
    engines: {node: '>=4'}
    deprecated: |-
      some text
      more

  a@1.0.0:
    resolution: {integrity: y}
    peerDependencies:
      p: '*'

  u@https://h/x.tgz:
    resolution: {tarball: https://h/x.tgz}
    version: 5.0.0

snapshots:

  '@s/b@2.0.0':
    dependencies:
      a: 1.0.0
    transitivePeerDependencies:
      - p
    optional: true

  a@1.0.0(p@1.0.0): {}

  u@https://h/x.tgz: {}
"""
CONFIG_DOCUMENT = """---
lockfileVersion: '9.0'

importers:

  .:
    configDependencies:
      c:
        specifier: 1.0.0
        version: 1.0.0
    packageManagerDependencies:
      pnpm:
        specifier: 9.0.0
        version: 9.0.0

packages:

  c@1.0.0:
    resolution: {integrity: z}

  pnpm@9.0.0:
    resolution: {integrity: z}

snapshots:

  c@1.0.0: {}

  pnpm@9.0.0: {}

---
"""
WORKSPACE = """packages:
  - 'x/*'
overrides:
  a: 1.0.0
  '@s/b': $@s/b
  'q>a@>=1 <2': ^1.5.0
catalogs:
  d:
    a: 1.0.0
note: |
  text
patchedDependencies:
  a@1.0.0: p.patch
minimumReleaseAge: 0
"""
# What the readers must refuse, as pnpm then uses another lockfile, skips checks or installs something else: settings of
# the workspace file, and fields of an entry by lockfile section. Not read from the reader, whose own list a change
# may shorten.
REFUSED = {
    "settings": [
        "gitBranchLockfile", "mergeGitBranchLockfiles", "lockfileDir", "trustLockfile", "excludeLinksFromLockfile",
        "cacheDir", "storeDir", "configDependencies", "pnpmfile",
    ],
    "packages": ["id", "dependencies", "optionalDependencies"],
    "snapshots": ["id", "resolution"],
}  # fmt: skip
BASES = {"lock": LOCK, "lock+config": CONFIG_DOCUMENT + LOCK, "ws": WORKSPACE}
BASE_KIND = {"lock": "lockfile", "lock+config": "lockfile", "ws": "workspace"}

# Not "~": YAML reads that key as null, which pnpm turns into a package named "null" and the readers record as "~".
KEYS = [
    "a", "'a'", '"a"', "'@s/b'", "version", "'version'", '"version"', "dependencies", "'dependencies'", "<<", "'<<'",
    "overrides", "'overrides'", "trustLockfile", "pnpmfile", "packages", "importers", "snapshots", ".", "name", "id",
    "resolution", "engines", "deprecated", "a@1.0.0", "'@s/b@2.0.0'", "x@1", "optionalDependencies",
    "dependenciesMeta", "x y",
    "q>a", "' a'", "a ", "\u00a0a", "'\u2003a'", "\u3000a", "'a\u2028'", "\ufeffa", "'\u00a0@s/b'",
    "?", "- a", "-", "!!str a", "&k a", "null",
]  # fmt: skip
VALS = [
    "", "6.6.6", "'6.6.6'", '"6.6.6"', "evil@6.6.6", "{}", "{#}", "{", "}", "[", "]", "[]", "{a: 6.6.6}",
    "{a: {version: 6.6.6}}", "{'a': evil@6", "[a,#]", "{a: b}#", "'a'#", '"', "'", "'x", "x'", '"x', "|", "|-", ">-",
    "|2-", "|1", "|+2", ">2", "&k", "*k", "&k 6.6.6", "!!str 6.6.6", "!!str", "x #", "#", "# c", " # c", "6.6.6 # c",
    "6.6.6(", "6.6.6(x", "6.6.6(x)", "6.6.6)(", "6.6.6())(", "1.0.0(p@1.0.0)", "1.0.0(patch_hash=h)(p@1.0.0)",
    "1.0.0(patch_hash=h)", "a: b", "x:", "-", "- 6.6.6", "? a", ": 6.6.6", '"a\\\n  b"', "'a''b'", '{"a":6.6.6}',
    "{? a : 6.6.6}", "{a : 6.6.6}", "{a:6.6.6}", "[a: 6.6.6]", "{<<: {a: 6.6.6}}", "\t", "6.6.6\t", "%", "@x", "`x",
    "$a", "npm:e@6", "link:../x", "'catalog:'", "^6", "6.6.6-rc.1", "1.0.0-rc.1", "'1.0.0-rc.1'", "1.0.0+b",
    "1.0.0-rc.1+b.2", "2.0.0-0",
]  # fmt: skip
CHARS = list(" \t#'\"{}[]:,-?&*!|>%@`\\\n\r<.()") + [
    "\n ", "\n  ", ": ", " #", "\u2028", "\x85", "\u00a0", "\ufeff", "---\n", "...\n", "\n---\n",
]  # fmt: skip
# Spaces that JavaScript trims from a name and the readers do not, and versions with a prerelease or build suffix.
SPACES = ["\u00a0", "\u2003", "\u3000", "\u2028", "\x85", "\ufeff", "\u1680", "\u2009", "\u200a", "\t"]
EXACTS = ["1.0.0-rc.1", "'1.0.0-rc.1'", "1.0.0+b", "2.0.0-0", "1.0.0-rc.1+b.2", "6.6.6-x", '"1.0.0+b"']
# Versions with a peer suffix of the shapes pnpm cuts at, and of those it does not.
SUFFIXED = [
    "6.6.6())(",
    "6.6.6)(",
    "6.6.6((x)",
    "6.6.6(x))",
    "6.6.6(x)y",
    "6.6.6(x)(y)",
    "6.6.6(x(y))",
    "1.0.0(patch_hash=h)",
    "1.0.0(patch_hash=h)(p@1.0.0)",
    "1.0.0(p@1.0.0)(patch_hash=h)",
    "1.0.0(patch_hash=h)x(p@1.0.0)",
]
# A line a carriage return starts after a comment: a YAML parser reads it as a line, the readers as the comment.
AFTER_CR = ["a: 6.6.6", "b: 6.6.6", "version: 6.6.6", "dependencies:", "- a", "x: 1", "  specifier: 1.0.0"]
# A merge key below dependencies:, whose map pnpm reads as entries of their own.
MERGES = ["      <<: {b: {specifier: 1.0.0, version: 6.6.6}}", "      <<: {b: 6.6.6}", "      '<<': {b: 6.6.6}"]
# Flow collections whose comment hides the end from a YAML parser, as (opener, closer, the line that closes it).
HIDDEN = [
    ("{#}", "x: y}"), ("{a: b,#}", "x: y}"), ("{a: b,#", "x: y}"), ("{a:#}", "x: y}"), ("{#", "x}"),
    ("{'a':#}", "x: y}"),
    ("[#]", "x: y]"), ("[a,#]", "x: y]"), ("[#", "x]"), ("[a:#]", "x: y]"), ("[{a: b}#]", "x: y]"),
]  # fmt: skip
# Openers of a flow collection, quoted scalar or block scalar that a later line may close or continue, the lines
# that may close them, and fields of the entries they stand in.
OPENERS = [
    "{#}", "{#", "[#]", "[#", "{a: b,#}", "{a: b}#", "{'a'#}", "{'a':#}", "[[a]#]", "[{a: b}#]", '"', '"x', "'", "'x",
    "'x''", "|", "|-", ">", "|2", "|1-", ">-", "x", "{", "[", "{a", "{a:", "[a,", "{? a", "{a: 'b", '{a: "b', "{a #b}",
    "{a#b: c}", "[a\t#]", "{a: b} #", "|#", "|- #", "- |", "- - |", "- a: |", "- {#}", "&x {#}", "x\\", '"x\\',
]  # fmt: skip
CLOSERS = [
    "x: y}", "x: y]", "x: y", "x: 'y'", 'x: "y"', "x: '", 'x: "', "x: \"y'", "x: }", "x: ]", "x: {y: z}}",
    "x: [y]]", "x: 'y}'",
]  # fmt: skip
FIELDS = [
    "engines", "dependenciesMeta", "deprecated", "resolution", "x", "optional", "cpu", "transitivePeerDependencies",
    "peerDependencies", "specifier",
]  # fmt: skip
PAYLOADS = [
    "    version: 6.6.6", "        version: 6.6.6", "      a: 6.6.6", "  a: 6.6.6",
    "    dependencies:\n      a: 6.6.6", "trustLockfile: true", "    resolution: {z: z}",
    "overrides:\n  a: 6.6.6", None,
]  # fmt: skip


class Memory:
    """A path the readers read from memory: they only call read_bytes and format the path."""

    def __init__(self, text: str) -> None:
        self.data = text.encode("utf-8")

    def read_bytes(self) -> bytes:
        return self.data

    def __str__(self) -> str:
        return "<memory>"


def fail(message: str, status: int = 2) -> NoReturn:
    print(f"ERROR: {message}", file=sys.stderr)
    sys.exit(status)


def load_reader(path: Path) -> Any:
    """Load the reader module (at import it takes a path from sys.argv, which does no harm) without bytecode."""
    spec = importlib.util.spec_from_file_location("reader_under_test", path) if path.is_file() else None
    if spec is None or spec.loader is None:
        fail(f"{path} is not a file")
    module = importlib.util.module_from_spec(spec)
    dont_write = sys.dont_write_bytecode
    sys.dont_write_bytecode = True
    try:
        spec.loader.exec_module(module)
    except Exception as error:  # noqa: BLE001 - whatever the file does at import is the file's failure
        fail(f"{path} does not load: {error!r}")
    finally:
        sys.dont_write_bytecode = dont_write
    return module


def indent_of(line: str) -> int:
    return len(line) - len(line.lstrip(" "))


def random_line(rnd: random.Random) -> str:
    """A line of the shapes pnpm writes and some it does not: indent, list dash, key, separator, value."""
    indent = " " * rnd.choice([0, 0, 1, 2, 2, 3, 4, 4, 5, 6, 6, 7, 8, 8, 10])
    dash = rnd.choice(["", "", "", "- "])
    if rnd.random() < 0.8:
        return indent + dash + rnd.choice(KEYS) + rnd.choice([":", ": ", ": ", ": ", ":  ", " : "]) + rnd.choice(VALS)
    return indent + dash + rnd.choice(VALS + KEYS)


def mutate_lines(rnd: random.Random, text: str) -> str:
    """One to four edits of single lines (insert, replace, move, drop, indent, a value or key, one character)."""
    for _ in range(rnd.choice([1, 1, 2, 2, 3, 4])):
        lines = text.split("\n")
        kind, i = rnd.random(), rnd.randrange(len(lines))
        if rnd.random() < 0.1 and lines[i].strip() and lines[i][0] != "#":  # a comment ended by a carriage return
            shift = rnd.choice([0, 0, 0, 2, -2, 4])
            comment = rnd.choice([" # c", " #", "  # c"])
            lines[i] += comment + "\r" + " " * max(indent_of(lines[i]) + shift, 0) + rnd.choice(AFTER_CR)
        elif rnd.random() < 0.16 and re.search(r"\S: \S", lines[i]):  # a value with a suffix, a key with a space
            head, _, value = lines[i].partition(": ")
            key = head.strip(" ")
            space = rnd.choice(SPACES)
            if rnd.random() < 0.4:
                value = rnd.choice(EXACTS)
            elif key.startswith(("'", '"')):
                key = rnd.choice([key[0] + space + key[1:], key[:-1] + space + key[-1]])
            else:
                key = rnd.choice([space + key, key + space])
            lines[i] = " " * indent_of(head) + key + ": " + value
        elif rnd.random() < 0.05:  # a deeply indented line right below a section's key
            heads = [at for at, line in enumerate(lines) if line[:1] not in ("", " ", "#")]
            at = rnd.choice(heads) + rnd.choice([1, 1, 2]) if heads else 0
            deep = rnd.choice(["a: 6.6.6", "version: 6.6.6", "specifier: 1.0.0"])
            lines.insert(at, " " * rnd.choice([4, 6, 6, 8]) + deep)
        elif rnd.random() < 0.06:  # a version with a peer suffix
            at = rnd.choice([at for at, line in enumerate(lines) if re.search(r": \d", line)] or [i])
            lines[at] = lines[at].partition(": ")[0] + ": " + rnd.choice(SUFFIXED)
        elif rnd.random() < 0.03 and any(line.startswith("lockfileVersion") for line in lines):  # another or no version
            at = rnd.choice([at for at, line in enumerate(lines) if line.startswith("lockfileVersion")])
            lines[at] = rnd.choice(["", "lockfileVersion: '6.0'", "lockfileVersion: 10", "lockfileVersion: ''"])
        elif rnd.random() < 0.02 and lines[0].startswith("lockfileVersion"):  # a config document with no second one
            lines.insert(0, "---")
        elif rnd.random() < 0.03:  # a merge key as the first entry of a dependency field
            holders = [at for at, line in enumerate(lines) if re.fullmatch(r" {4}\w*[dD]ependencies:", line)]
            if holders:
                lines.insert(rnd.choice(holders) + 1, rnd.choice(MERGES))
        elif rnd.random() < 0.03:  # a setting at the top, or a field of an entry, that the reader must refuse
            entries = [at for at, line in enumerate(lines) if re.fullmatch(r" {2}\S.*@.*:", line)]
            if lines[0].startswith("packages:"):
                lines.insert(0, rnd.choice(REFUSED["settings"]) + ": " + rnd.choice(["true", "x", "", "{}"]))
            elif entries:
                field = rnd.choice(REFUSED["packages"] + REFUSED["snapshots"])
                value = ["\n      b: 6.6.6"] if field.endswith("ependencies") else [" x", " {tarball: x}"]
                lines.insert(rnd.choice(entries) + 1, f"    {field}:" + rnd.choice(value))
        elif kind < 0.35:
            lines.insert(i, random_line(rnd))
        elif kind < 0.5:
            lines[i] = random_line(rnd)
        elif kind < 0.6:  # a block indented or dedented
            end, shift = min(len(lines), i + rnd.randint(1, 12)), rnd.choice([-2, -1, 1, 2, 3, 4])
            for at in range(i, end):
                if lines[at]:
                    lines[at] = " " * shift + lines[at] if shift > 0 else lines[at][min(-shift, indent_of(lines[at])) :]
        elif kind < 0.64:  # a whole section moved
            heads = [at for at, line in enumerate(lines) if line[:1] not in ("", " ")]
            if heads:
                at, shift = rnd.choice(heads) + 1, rnd.choice([1, 2, 3, 4])
                while at < len(lines) and lines[at][:1] in ("", " "):
                    lines[at] = lines[at] and " " * shift + lines[at]
                    at += 1
        elif kind < 0.68:
            del lines[i : i + rnd.randint(1, 4)]
        elif kind < 0.74:  # lines copied elsewhere
            end = min(len(lines), i + rnd.randint(1, 10))
            at = rnd.randrange(len(lines))
            lines[at:at] = lines[i:end]
        elif kind < 0.86 and ":" in lines[i]:
            lines[i] = lines[i].split(":")[0] + ": " + rnd.choice(VALS)
        elif kind < 0.92 and lines[i]:
            lines[i] = lines[i][: indent_of(lines[i])] + rnd.choice(KEYS) + ":" + lines[i].partition(":")[2]
        else:  # one character inserted or replaced
            joined = "\n".join(lines)
            at = rnd.randrange(len(joined) + 1)
            joined = joined[:at] + rnd.choice(CHARS) + joined[at + rnd.choice([0, 0, 1]) :]
            lines = joined.split("\n")
        text = "\n".join(lines)
    return text


def mutate_construct(rnd: random.Random, text: str) -> str:
    """Open a construct on a line, close or continue it on later ones, and add a line pnpm may then read."""
    lines = text.split("\n")
    i = rnd.randrange(1, len(lines) - 2)
    while not lines[i].strip() or ":" not in lines[i]:
        i = rnd.randrange(1, len(lines) - 2)
    hidden = rnd.random() < 0.5
    opener, closer = rnd.choice(HIDDEN) if hidden else (rnd.choice(OPENERS), rnd.choice(CLOSERS))
    if rnd.random() < 0.5:
        lines[i] = lines[i].split(":")[0] + ": " + opener
    else:
        indent = indent_of(lines[i])
        lines.insert(i, " " * (indent + rnd.choice([0, 0, 0, 2, -2])) + rnd.choice(FIELDS) + ": " + opener)
    j = min(len(lines), i + 1 + rnd.choice([0, 0, 0, 1, 1, 2, 3, 5]))
    lines.insert(j, " " * rnd.choice([0, 0, 0, 0, 2, 4, 6, 8]) + closer)
    payload = rnd.choice(PAYLOADS)
    if payload:
        lines.insert(min(rnd.choice([j + 1, j + 2, j + 3, j + 5, i + 1]), len(lines)), payload)
    return "\n".join(lines)


def generate(rnd: random.Random, count: int) -> list[tuple[str, str]]:
    """Both mutation sets, count files each, as (base name, text)."""
    names = ["lock", "lock", "lock+config", "ws"]
    cases = []
    for _ in range(count):
        name = rnd.choice(names)
        cases.append((name, mutate_lines(rnd, BASES[name])))
    for _ in range(count):
        name = rnd.choice(names)
        text = mutate_construct(rnd, BASES[name])
        cases.append((name, text if rnd.random() < 0.8 else mutate_lines(rnd, text)))
    return cases


def ask_pnpm(parser: Path, cases: list[tuple[str, str]]) -> list[Any]:
    """What pnpm reads from each case: one run of node, all cases on stdin."""
    lines = [json.dumps(REFUSED)] + [json.dumps({"kind": BASE_KIND[name], "text": text}) for name, text in cases]
    try:
        run = subprocess.run(
            ["node", str(TRUTH), str(parser)], input="\n".join(lines) + "\n", capture_output=True, text=True,
            encoding="utf-8", timeout=NODE_TIMEOUT_SECONDS, check=False,
        )  # fmt: skip
    except (OSError, subprocess.TimeoutExpired) as error:
        fail(f"cannot run node {TRUTH}: {error}")
    if run.returncode != 0:
        fail(f"node {TRUTH} exited {run.returncode}:\n{run.stderr.strip()}")
    answers = run.stdout.split("\n")[:-1]  # not splitlines(): U+2028 occurs in the names
    if len(answers) != len(cases):
        fail(f"node {TRUTH} answered {len(answers)} times for {len(cases)} files:\n{run.stderr.strip()}")
    return [json.loads(answer) for answer in answers]


def unrecorded(name: str, version: Any, recorded: dict[str, set[str]], judged: dict[str, set[str]]) -> bool:
    """Whether pnpm's version of a name is one the reader should have recorded and did not."""
    seen = recorded.get(name, set())
    if not isinstance(version, str):
        return not seen
    return version not in seen and all(EXACT.fullmatch(value) for value in judged.get(name, set()))


def judge(reader: Any, name: str, text: str, answer: Any) -> tuple[bool, list[str]]:
    """Return (accepted by pnpm and the reader, what pnpm sees that it did not report); findings are signatures."""
    if answer is None:  # nothing to find, and the reader's verdict would not count
        return False, []
    kind = BASE_KIND[name]
    try:
        result = (reader.read_pnpm_lock if kind == "lockfile" else reader.read_workspace_overrides)(Memory(text))
    except ValueError:
        return False, []
    except Exception as error:  # noqa: BLE001 - a crash is the reader failing open or closed by accident
        return True, [f"the reader raised {error!r}"]
    findings = [f"pnpm sees the {where} {what!r}, which the reader must refuse" for where, what in answer["refused"]]
    if kind == "lockfile":  # (what the findings call it, recorded, judged, pnpm's facts)
        views = [
            ("a document", result[0], result[0], answer["project"] + answer["config"]),
            ("the project's document", result[1], result[1], answer["project"]),
        ]
    else:
        exact, ranges = result
        recorded = {n: exact.get(n, set()) | ranges.get(n, set()) for n in {*exact, *ranges}}
        views = [("the overrides", recorded, exact, [(n, v) for n, v in answer["project"] if v != f"${n}"])]
        findings += [
            f"the reader returns {v!r} of {n!r} among the ranges, which is no range"
            for n, values in sorted(ranges.items()) for v in sorted(values)
            if EXACT.fullmatch(v) or re.search(r"[:/@$]|^\D*$", v)
        ]  # fmt: skip
    for where, recorded, judged, facts in views:
        findings += [
            f"pnpm sees {n!r} at {v!r} in {where}, which the reader did not record there"
            for n, v in sorted(facts, key=repr) if unrecorded(n, v, recorded, judged)
        ]  # fmt: skip
    return True, findings


def unified(base: str, text: str) -> list[str]:
    diff = difflib.unified_diff(base.split("\n"), text.split("\n"), lineterm="", n=0)
    return [repr(line) for line in diff if line[:1] in "+-" and line[:3] not in ("+++", "---")]


def main(argv: list[str]) -> int:
    cli = argparse.ArgumentParser(prog="pnpm_readers.py", description="Compare the pnpm readers with pnpm's parser.")
    cli.add_argument("reader", type=Path)
    cli.add_argument("parser", type=Path)
    cli.add_argument("--seed", type=int, default=1)
    cli.add_argument("--count", type=int, default=20000)
    args = cli.parse_args(argv)
    if not (args.parser / "package.json").is_file():
        fail(f"{args.parser} is not the directory of an installed @zkochan/js-yaml")
    if args.count < 1:
        fail("--count must be positive")
    reader = load_reader(args.reader)
    cases = list(BASES.items()) + generate(random.Random(args.seed), args.count)
    answers = ask_pnpm(args.parser, cases)
    stats = {kind: {"generated": 0, "parsed": 0, "accepted": 0} for kind in FLOOR}
    found: dict[str, tuple[int, str, list[str], str]] = {}
    for index, ((name, text), answer) in enumerate(zip(cases, answers)):
        accepted, findings = judge(reader, name, text, answer)
        if index < len(BASES) and not accepted:
            fail(f"the base {name} is not accepted by both sides", 1)
        if index >= len(BASES):
            kind = BASE_KIND[name]
            stats[kind]["generated"] += 1
            stats[kind]["parsed"] += answer is not None
            stats[kind]["accepted"] += accepted
        for finding in findings:
            if finding not in found or len(text) < found[finding][0]:
                found[finding] = (len(text), name, findings, text)
    reproduce = f"python3 tests/pnpm_readers.py {args.reader} {args.parser} --seed {args.seed} --count {args.count}"
    if found:
        print(f"{len(found)} findings; to reproduce: {reproduce}")
        shown: set[int] = set()
        for finding, (size, name, findings, text) in sorted(found.items(), key=lambda item: item[1][0]):
            if id(text) in shown or len(shown) >= SHOWN:
                continue
            shown.add(id(text))
            print(f"\n{finding}\n  (file of {size} characters; all findings: {findings})")
            print("  diff to the base " + name + ":\n    " + "\n    ".join(unified(BASES[name], text)))
        return 1
    scale = args.count / 20000
    for kind, floor in FLOOR.items():
        if stats[kind]["accepted"] < floor * scale:
            accepted = stats[kind]["accepted"]
            fail(f"only {accepted} {kind} files were accepted by both sides, fewer than {floor * scale:.0f}", 1)
    counts = "; ".join(
        f"{kind} {n['generated']} generated, {n['parsed']} parsed, {n['accepted']} accepted"
        for kind, n in stats.items()
    )
    print(f"pnpm readers agree with pnpm's parser: seed {args.seed}, {counts}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
