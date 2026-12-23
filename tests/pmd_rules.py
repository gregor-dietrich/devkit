#!/usr/bin/env python3
"""Check that pmd_rules.txt is the rules java/config/pmd-ruleset.xml leaves on in the parent's PMD.

Usage: pmd_rules.py [--write] RULESET CHECKSUMS REPOSITORY POM LIST
  RULESET    the PMD ruleset (java/config/pmd-ruleset.xml)
  CHECKSUMS  the trusted checksums file (java/checksums/checksums.sha256): it must list the pmd-java jar at pmd.version
  REPOSITORY a local Maven repository root, holding that jar
  POM        the parent POM (java/parent/pom.xml): its pmd.version property
  LIST       the committed list (tests/pmd_rules.txt)
  --write    write the computed names to LIST instead of comparing

A reference to a whole category gives every rule of it that PMD does not deprecate, less the reference's excludes,
so a pmd.version bump changes which rules run without a line in the ruleset. LIST holds one <category>/<RuleName>
per line, sorted and without duplicates: the rules of the category references, plus each rule referenced on its own.

The check verifies the jar's SHA-256 against the listing, reads the category files from the verified bytes and fails
unless every rule RULESET excludes or configures is one its category holds and does not deprecate (PMD itself runs a
renamed rule whose exclude kept the old name, its warning says so for some of them only, and make lint does not show
it) and LIST holds exactly the computed names, naming those that left, those that joined and the command that
regenerates the file. A RULESET it cannot interpret (an element other than description and rule, a rule of another
shape, a category the jar lacks or no category reference), a missing property, listing, jar or LIST and a hash
mismatch all fail it; it never passes without comparing the two.

It compares names only: a rule that keeps its name but reports less (a changed default, a narrowed implementation)
is out of its reach.

tests/run.sh's java part runs it; tests/pmd_rules_test.sh tests its failures with a synthetic jar.
"""

import io
import re
import sys
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # -I drops the script's directory
from vaadin_node_version import fail, lines, listed, prop, verified

NS = "{http://pmd.sourceforge.net/ruleset/2.0.0}"
# a reference to a category of the Java rules, or to one rule of one
REF = re.compile(r"category/java/([a-z]+)\.xml(?:/(\w+))?")
REGENERATE = (
    "python3 -I tests/pmd_rules.py --write java/config/pmd-ruleset.xml java/checksums/checksums.sha256 "
    "~/.m2/repository java/parent/pom.xml tests/pmd_rules.txt"
)


def references(ruleset: Path) -> list[tuple[str, str | None, list[str]]]:
    """RULESET's rule elements as (category, the one rule or None for the whole category, excluded names).

    Any element or attribute that could change which rules run in a way this does not read fails."""
    found = []
    for element in ET.parse(ruleset).getroot():
        if element.tag == f"{NS}description":
            continue
        ref = REF.fullmatch(element.get("ref", ""))
        # a category reference holds excludes and nothing else, a rule reference its properties and nothing else
        child = f"{NS}properties" if ref and ref[2] else f"{NS}exclude"
        if element.tag != f"{NS}rule" or not ref or element.keys() != ["ref"] or any(c.tag != child for c in element):
            fail(f"{ruleset} holds an element this check cannot interpret: {element.tag} {element.attrib}")
        found.append((ref[1], ref[2], [] if ref[2] else [c.get("name") for c in element]))
    any(rule is None for _, rule, _ in found) or fail(f"{ruleset} references no whole category")
    return found


def live(data: bytes, category: str, label: str) -> set[str | None]:
    """The rules CATEGORY holds and does not deprecate in the pmd-java jar bytes DATA, which LABEL names."""
    entry = f"category/java/{category}.xml"
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            root = ET.fromstring(archive.read(entry))
    except (KeyError, zipfile.BadZipFile, ET.ParseError) as error:
        fail(f"{label} holds no readable {entry}: {error!r}")
    return {rule.get("name") for rule in root.iterfind(f"{NS}rule") if rule.get("deprecated") != "true"}


def active(ruleset: Path, checksums: Path, repo: Path, version: str) -> list[str]:
    """The sorted <category>/<RuleName> of the rules RULESET leaves on in PMD VERSION."""
    rel = f"net/sourceforge/pmd/pmd-java/{version}/pmd-java-{version}.jar"
    data = verified(listed(checksums), rel, repo, checksums)
    refs = references(ruleset)
    held = {category: live(data, category, str(repo / rel)) for category, _, _ in refs}
    named = {(category, name) for category, rule, excluded in refs for name in excluded}
    named |= {(category, rule) for category, rule, _ in refs if rule}
    stale = sorted(f"category/java/{category}.xml/{name}" for category, name in named if name not in held[category])
    stale and fail(f"{ruleset} names rules PMD {version} lacks or deprecates: {stale}")
    return sorted(
        {
            f"{category}/{name}"
            for category, rule, excluded in refs
            for name in ([rule] if rule else held[category].difference(excluded))
        }
    )


def main(argv: list[str]) -> int:
    write = argv[:1] == ["--write"]
    args = argv[1:] if write else argv
    if len(args) != 5:
        print(__doc__, file=sys.stderr)
        return 2
    ruleset, checksums, repo, pom, committed = map(Path, args)
    write or committed.is_file() or fail(f"{committed} is missing")
    version = prop(pom, "pmd.version")
    computed = active(ruleset, checksums, repo, version)
    text = "".join(f"{name}\n" for name in computed)
    if write:
        committed.write_text(text, encoding="utf-8")
        print(f"wrote {len(computed)} rules to {committed}")
        return 0
    current = committed.read_bytes().decode("utf-8")
    if current != text:
        names = set(current.splitlines())
        detail = [
            *lines("left (only the list has):", "-", sorted(names - set(computed))),
            *lines("joined (the list lacks):", "+", sorted(set(computed) - names)),
        ]
        fail(
            "\n".join(
                [
                    f"{committed} is not the rules {ruleset} leaves on in PMD {version}",
                    *(
                        detail
                        or ["its names are the computed ones in another order, with duplicates or with other line ends"]
                    ),
                    "give each rule that left its replacement or accept the loss on purpose and exclude a new one "
                    "Checkstyle already enforces",
                    f"then regenerate it with: {REGENERATE}",
                    "and list its diff in the upgrade note",
                ]
            )
        )
    print(f"{committed} is the rules {ruleset} leaves on in PMD {version} ({len(computed)} rules)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
