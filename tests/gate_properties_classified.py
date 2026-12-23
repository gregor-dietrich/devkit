#!/usr/bin/env python3
"""Check that every row of gate_properties.txt is classified, with a basis that names where the class is held.

Usage: gate_properties_classified.py SNAPSHOT TABLE RUN_SH CONTRACT
  SNAPSHOT  the gate properties snapshot (tests/gate_properties.txt)
  TABLE     the classification table (tests/gate_properties_classified.txt)
  RUN_SH    tests/run.sh, whose check labels the `case` bases name
  CONTRACT  docs/contract.md, whose Parent POM section the accepted and tuning classes are written in

TABLE has one line per SNAPSHOT row, in the same order, tab separated, with exactly six fields: the row verbatim
(plugin artifactId, property, parameter, default, which may be empty), then the class and the basis. Blank lines and
lines starting with # are ignored. The classes are pin, force, tuning, accepted, closed and inert. The basis is one
of `case TEXT`, `measured RECORD`, `read REASON` or `while PROPERTY`, each with non-empty text.

It fails, printing every problem on its own line with the table line number and the row, when:
  1. the table's rows differ from SNAPSHOT's lines, line for line;
  2. a line has not six fields, has an unknown class, or has an unknown or empty basis;
  3. a pin or force has a basis other than `case`, a `case` text that is a substring of no check label in RUN_SH
     (the first double-quoted string after `check ` on a line outside a whole-line comment) or of more than one
     distinct label, or a property for which `-D<property>=` occurs on no line of RUN_SH outside a whole-line comment
     (a line whose first non-blank character is #);
  4. a closed has a basis other than `measured` or `case`, or a `case` text that matches no label or more than one;
  5. an inert has a basis other than `read` or `while`;
  6. a `while P` basis has no row of the same plugin whose property is P and whose class is pin or force;
  7. an accepted or tuning property does not occur in backticks in CONTRACT's Parent POM section (from the line
     `## Parent POM` to the next line starting with `## `, `### ` subsections included).
A missing or unreadable file fails.

It does not read the POM or scripts/lib/forced_args.sh: that a pin or force holds is asserted by the run.sh cases
its `case` basis names, not here. It checks that the claim is made and that a case with that name exists.

tests/gate_properties_classified_test.sh tests its failures with synthetic files.
"""

import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))  # -I drops the script's directory
from vaadin_node_version import fail, lines  # noqa: E402 (needs the sys.path line above)

CLASSES = {"pin", "force", "tuning", "accepted", "closed", "inert"}
BASES = {"case", "measured", "read", "while"}
ALLOWED = {"pin": {"case"}, "force": {"case"}, "closed": {"measured", "case"}, "inert": {"read", "while"}}
LABEL = re.compile(r'(?<![-\w])check "((?:[^"\\]|\\.)*)"')


def read(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as error:
        fail(f"cannot read {path}: {error}")


def labels(run_text: str) -> list[str]:
    """The check labels of RUN_TEXT (RUN_SH without its whole-line comments): the first double-quoted string
    after `check ` on each line."""
    return [match[1] for line in run_text.splitlines() if (match := LABEL.search(line))]


def parent_pom(contract: str) -> str:
    """The Parent POM section of CONTRACT, its ### subsections included."""
    section: list[str] = []
    inside = False
    for line in contract.splitlines():
        if line.startswith("## "):
            inside = line == "## Parent POM"
        elif inside:
            section.append(line)
    return "\n".join(section)


def main(argv: list[str]) -> int:
    if len(argv) != 4:
        print(__doc__, file=sys.stderr)
        return 2
    snapshot, table, run_sh, contract = (Path(arg) for arg in argv)
    snap = read(snapshot).splitlines()
    entries = [
        (number, line)
        for number, line in enumerate(read(table).splitlines(), 1)
        if line.strip() and not line.startswith("#")
    ]
    run_text = "\n".join(line for line in read(run_sh).splitlines() if not line.lstrip().startswith("#"))
    texts, section = labels(run_text), parent_pom(read(contract))
    distinct = sorted(set(texts))
    problems: list[str] = []
    rows = ["\t".join(line.split("\t")[:4]) for _, line in entries]
    if rows != snap:
        shown = [
            [row.replace("\t", " | ") for row in side]
            for side in ([r for r in snap if r not in rows], [r for r in rows if r not in snap])
        ]
        first = next((i for i, (a, b) in enumerate(zip(rows, snap, strict=False)) if a != b), min(len(rows), len(snap)))
        where = f"table line {entries[first][0]}" if first < len(entries) else "the end of the table"
        problems += [
            f"the table's rows differ from {snapshot} line for line: first difference at row {first + 1} ({where})",
            *lines("rows the table lacks:", "-", shown[0]),
            *lines("rows the snapshot lacks:", "+", shown[1]),
        ]
    parsed = []
    for number, line in entries:
        fields = line.split("\t")
        if len(fields) != 6:
            problems.append(f"table line {number}: {len(fields)} fields, not six: {line.replace(chr(9), ' | ')}")
            continue
        parsed.append((number, fields))
    pinned = {(f[0], f[1]) for _, f in parsed if f[4] in ("pin", "force")}
    for number, fields in parsed:
        plugin, prop, _, _, cls, basis = fields
        row = " | ".join(fields[:4])
        word, _, text = basis.partition(" ")
        text = text.strip()

        def bad(message: str, number: int = number, row: str = row) -> None:
            problems.append(f"table line {number} ({row}): {message}")

        if cls not in CLASSES:
            bad(f"unknown class {cls!r}")
            continue
        if word not in BASES or not text:
            bad(f"unknown or empty basis {basis!r}: it is case, measured, read or while, then text")
            continue
        if cls in ALLOWED and word not in ALLOWED[cls]:
            bad(f"class {cls} takes a basis of {' or '.join(sorted(ALLOWED[cls]))}, not {word}")
        if word == "case" and cls in ("pin", "force", "closed"):
            matched = [label for label in distinct if text in label]
            if not matched:
                bad(f"case {text!r} is no substring of a check label in {run_sh}")
            elif len(matched) > 1:
                bad(f"case {text!r} matches {len(matched)} check labels in {run_sh}, not one")
        if cls in ("pin", "force") and f"-D{prop}=" not in run_text:
            bad(f"-D{prop}= occurs nowhere in {run_sh} outside a whole-line comment")
        if word == "while" and (plugin, text) not in pinned:
            bad(f"while {text}: no {plugin} row for {text} is a pin or force")
        if cls in ("accepted", "tuning") and f"`{prop}`" not in section:
            bad(f"{prop} does not occur in backticks in the Parent POM section of {contract}")
    for problem in problems:
        print(f"ERROR: {problem}", file=sys.stderr)
    if problems:
        return 1
    print(f"{table} classifies the {len(snap)} rows of {snapshot}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
