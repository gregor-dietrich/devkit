#!/usr/bin/env python3
"""Check that vaadin.node.version is the pinned Vaadin's FrontendTools.DEFAULT_NODE_VERSION.

Usage: vaadin_node_version.py POM CHECKSUMS REPOSITORY
  POM        the Vaadin parent POM: its vaadin.version and vaadin.node.version properties
  CHECKSUMS  the trusted checksums file (java/checksums/checksums.sha256): it must list
             vaadin-bom for vaadin.version, and exactly one flow-build-tools shaded jar
  REPOSITORY a local Maven repository root, holding that jar

The checksums listing is the union of the fixtures' closures (java-quarkus' ui, through its Quarkus
deployment route: vaadin-quarkus-deployment -> flow-plugin-base -> flow-build-tools:shaded) and the
production plugin's closure that scripts/maven_checksums.sh resolves (vaadin-maven-plugin:help), so
exactly one flow-build-tools line means both routes agree. The check verifies the file's SHA-256
against the listing, reads DEFAULT_NODE_VERSION from its FrontendTools class with javap, and fails
unless that is vaadin.node.version. A missing property, listing, jar or constant fails it; it never
passes without comparing the two values. It runs javap on a private copy of the bytes it verified.

Other checks of tests/ import from this module.
"""

import hashlib
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import NoReturn

NS = "{http://maven.apache.org/POM/4.0.0}"
CLASS = "com.vaadin.flow.server.frontend.FrontendTools"
JAR = re.compile(r"com/vaadin/flow-build-tools/([^/\s]+)/flow-build-tools-\1-shaded\.jar")
JAVAP_TIMEOUT_SECONDS = 120
SHOWN = 20


def fail(message: str) -> NoReturn:
    print(f"ERROR: {message}", file=sys.stderr)
    sys.exit(1)


def prop(pom: Path, name: str) -> str:
    value = ET.parse(pom).getroot().findtext(f"{NS}properties/{NS}{name}") or ""
    return value.strip() or fail(f"{pom} sets no {name} property")


def plugin(pom: Path, artifact_id: str) -> ET.Element:
    """The one plugin ARTIFACT_ID declared in POM's build/plugins; any other count fails naming it."""
    found = [
        p
        for p in ET.parse(pom).getroot().iterfind(f"{NS}build/{NS}plugins/{NS}plugin")
        if p.findtext(f"{NS}artifactId") == artifact_id
    ]
    return (
        found[0] if len(found) == 1 else fail(f"{len(found)} {artifact_id} declarations in {pom} where one is expected")
    )


def lines(heading: str, mark: str, items: list[str]) -> list[str]:
    """The first SHOWN of ITEMS prefixed with MARK, then a count of the rest, under HEADING."""
    shown = [f"  {mark} {item}" for item in items[:SHOWN]]
    rest = len(items) - SHOWN
    return [heading, *shown, *([f"  ... and {rest} more"] if rest > 0 else [])] if items else []


def listed(checksums: Path) -> dict[str, str]:
    """The path to hash of each line of the checksums file; any non-empty line that is not "hash  path" fails."""
    paths: dict[str, str] = {}
    for number, line in enumerate(checksums.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip():
            continue
        parts = line.split("  ", 1)
        if len(parts) != 2 or not parts[0].strip() or not parts[1].strip():
            fail(f"{checksums} line {number} is not '<hash>  <path>'")
        paths[parts[1].strip()] = parts[0].strip()
    return paths


def verified(paths: dict[str, str], rel: str, repo: Path, checksums: Path) -> bytes:
    """The bytes of REPO/REL, which the listing PATHS (read from CHECKSUMS) must hold at the SHA-256 they have."""
    rel in paths or fail(f"{checksums} does not list {rel}; run make maven-checksums")
    file = repo / rel
    file.is_file() or fail(f"{file} is missing from the local repository; build a java project so Maven resolves it")
    data = file.read_bytes()
    actual = hashlib.sha256(data).hexdigest()
    actual == paths[rel] or fail(f"{file} has SHA-256 {actual}, but {checksums} lists {paths[rel]}")
    return data


def javap_constants(data: bytes, name: str, cls: str, label: str) -> str:
    """javap's -constants listing of CLS in the jar whose verified bytes are DATA, run on a private copy named NAME.

    Its failures name the jar as LABEL (its path)."""
    with tempfile.TemporaryDirectory() as scratch:
        copy = Path(scratch, name)
        copy.write_bytes(data)
        try:
            result = subprocess.run(
                ["javap", "-constants", "-p", "-cp", str(copy), cls],
                capture_output=True,
                text=True,
                check=False,
                timeout=JAVAP_TIMEOUT_SECONDS,
            )
        except (OSError, subprocess.TimeoutExpired) as error:
            fail(f"javap could not read {label}: {error}")
    result.returncode == 0 or fail(f"javap found no {cls} in {label}: {result.stderr.strip()}")
    return result.stdout


def frontend_tools(vaadin: str, checksums: Path, repo: Path) -> tuple[str, Path, str]:
    """The flow-build-tools version, jar path and javap listing of FrontendTools for the pinned VAADIN.

    CHECKSUMS must cover VAADIN and list exactly one flow-build-tools shaded jar, which REPO must hold at its hash."""
    paths = listed(checksums)
    bom = f"com/vaadin/vaadin-bom/{vaadin}/vaadin-bom-{vaadin}.pom"
    if bom not in paths:
        fail(f"{checksums} does not cover the pinned Vaadin {vaadin} (no {bom}); run make maven-checksums")
    jars = sorted(path for path in paths if JAR.fullmatch(path))
    if len(jars) != 1:
        fail(
            f"{checksums} must list exactly one flow-build-tools shaded jar, found: {', '.join(jars) or 'none'}; "
            "two lines mean the Quarkus build and the production plugin resolve different flow-build-tools"
        )
    jar = repo / jars[0]
    data = verified(paths, jars[0], repo, checksums)
    return JAR.fullmatch(jars[0])[1], jar, javap_constants(data, jar.name, CLASS, str(jar))


def constant(listing: str, name: str, jar: Path) -> str:
    """The string constant NAME that javap's LISTING of FrontendTools (read from JAR) holds."""
    found = re.search(rf'{name} = "([^"]+)"', listing)
    return found[1] if found else fail(f"javap found no {name} in {CLASS} of {jar}")


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    pom, checksums, repo = Path(argv[0]), Path(argv[1]), Path(argv[2])
    vaadin, node = prop(pom, "vaadin.version"), prop(pom, "vaadin.node.version")
    flow, jar, listing = frontend_tools(vaadin, checksums, repo)
    default = constant(listing, "DEFAULT_NODE_VERSION", jar)
    if default != node:
        fail(f"vaadin.node.version is {node}, but flow-build-tools {flow} (Vaadin {vaadin}) defaults to {default}")
    print(f"vaadin.node.version {node} is the default of flow-build-tools {flow} (Vaadin {vaadin})")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
