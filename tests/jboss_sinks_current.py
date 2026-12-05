#!/usr/bin/env python3
"""Check that findsecbugs-crlf-jboss-logging.txt is what scripts/java/jboss_logging_sinks.py generates.

Usage: jboss_sinks_current.py CHECKSUMS REPOSITORY SINKFILE
  CHECKSUMS  the trusted checksums file (java/checksums/checksums.sha256): it must list exactly one
             jboss-logging jar and exactly one quarkus-core jar
  REPOSITORY a local Maven repository root, holding those jars
  SINKFILE   the sink file (java/config/findsecbugs-crlf-jboss-logging.txt)

The listing is the union of the fixtures' closures and the plugin closures scripts/maven_checksums.sh
resolves, and tests/run.sh's checksums_cover refuses a quarkus.platform.version whose BOM it does not
list, so a Quarkus bump re-records it and moves the quarkus-core line and the jboss-logging line that
platform manages. The check verifies both jars' SHA-256 against the listing, runs the generator over
private copies of the bytes it verified and fails unless SINKFILE holds, line for line, what it prints,
naming the lines each side lacks and the command that regenerates the file. A missing SINKFILE,
listing, jar or hash mismatch, a count other than one, a failing javap and a log method the generator
cannot classify all fail it; it never passes without comparing the two.

tests/run.sh's java part runs it; tests/jboss_sinks_current_test.sh tests the failures that need no javap.
"""

import re
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))  # -I drops the script's directory
sys.path.insert(0, str(HERE.parent / "scripts" / "java"))
from jboss_logging_sinks import generate
from vaadin_node_version import fail, listed, verified

# OWNERS in the generator is a set; this list keeps the order of the command java/parent/pom.xml documents.
CLASSES = ["org.jboss.logging.Logger", "org.jboss.logging.BasicLogger", "io.quarkus.logging.Log"]
JARS = {
    "jboss-logging": re.compile(r"org/jboss/logging/jboss-logging/([^/\s]+)/jboss-logging-\1\.jar"),
    "quarkus-core": re.compile(r"io/quarkus/quarkus-core/([^/\s]+)/quarkus-core-\1\.jar"),
}
SHOWN = 20


def jar(paths: dict[str, str], checksums: Path, artifact: str) -> tuple[str, str]:
    """The one listed jar of ARTIFACT as (version, path); any other count fails naming what was found."""
    found = sorted(path for path in paths if JARS[artifact].fullmatch(path))
    if len(found) != 1:
        fail(f"{checksums} must list exactly one {artifact} jar, found: {', '.join(found) or 'none'}; two "
             "mean two of the closures it records resolve different versions, so the check cannot tell which "
             "one Quarkus logs through")
    return JARS[artifact].fullmatch(found[0])[1], found[0]


def lines(heading: str, mark: str, items: list[str]) -> list[str]:
    """The first SHOWN of ITEMS prefixed with MARK, then a count of the rest, under HEADING."""
    shown = [f"  {mark} {item}" for item in items[:SHOWN]]
    rest = len(items) - SHOWN
    return [heading, *shown, *([f"  ... and {rest} more"] if rest > 0 else [])] if items else []


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    checksums, repo, sinks = Path(argv[0]), Path(argv[1]), Path(argv[2])
    sinks.is_file() or fail(f"{sinks} is missing")
    paths = listed(checksums)
    (logging_v, logging_rel), (core_v, core_rel) = (jar(paths, checksums, name) for name in JARS)
    jars = f"{repo / logging_rel} and {repo / core_rel}"
    with tempfile.TemporaryDirectory() as scratch:
        copies = []
        for rel in (logging_rel, core_rel):
            copy = Path(scratch, rel.rsplit("/", 1)[1])
            copy.write_bytes(verified(paths, rel, repo, checksums))
            copies.append(str(copy))
        try:
            generated = generate(":".join(copies), CLASSES)
        except subprocess.CalledProcessError as error:
            fail(f"javap failed on {jars}: {(error.stderr or '').strip() or error}")
        except (subprocess.TimeoutExpired, OSError) as error:
            fail(f"javap failed on {jars}: {error}")
        except ValueError as error:
            fail(f"jboss_logging_sinks.py cannot classify a log method of {jars} ({error}); "
                 "classify the parameter in its sink_slots before regenerating the file")
    current = sinks.read_text(encoding="utf-8").splitlines()
    if current != generated:
        extra = sorted(set(generated) - set(current))
        missing = sorted(set(current) - set(generated))
        detail = [*lines("only the generated set has:", "+", extra), *lines("only the file has:", "-", missing)]
        fail("\n".join([
            f"{sinks} is not what jboss-logging {logging_v} and quarkus-core {core_v} generate",
            *(detail or ["its lines are the generated ones in another order or with duplicates"]),
            "regenerate it with: python3 -I scripts/java/jboss_logging_sinks.py "
            f"{repo / logging_rel}:{repo / core_rel} {' '.join(CLASSES)} > java/config/findsecbugs-crlf-jboss-logging.txt",
        ]))
    print(f"{sinks} is what jboss-logging {logging_v} and quarkus-core {core_v} generate")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
