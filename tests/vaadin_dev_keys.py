#!/usr/bin/env python3
"""Check the Vaadin parent's quarkus-maven-plugin systemProperties keys that dev mode reads at run time.

Usage: vaadin_dev_keys.py POM CHECKSUMS REPOSITORY [KEY...]
  POM        the Vaadin parent POM: the <systemProperties> of its quarkus-maven-plugin configuration
  CHECKSUMS  the trusted checksums file (java/checksums/checksums.sha256): it must list exactly one
             com/vaadin/flow-server jar
  REPOSITORY a local Maven repository root, holding that jar
  KEY        a further system property key (tests/run.sh passes the -Dvaadin.* flags of its dev start, such as
             the usage-statistics opt-out), checked as the POM's own non-build keys are

Every key must start with vaadin. (Vaadin reads its init parameters from system properties under that prefix).
The vaadin.build.* keys are skipped: Quarkus' configuration fails a dev start on a vaadin.build.* system property
that maps to no member of Vaadin's build configuration (SRCFG00050), so tests/run.sh's dev-mode check of ui proves
them by starting it. Each other key must be vaadin. plus the value of a String constant of
com.vaadin.flow.server.InitParameters, read with javap from the flow-server jar the checksums list, a typo that
Vaadin would ignore silently otherwise. That catches a mistyped key, not a correct key of another parameter.

The check verifies the jar's SHA-256 against the listing and runs javap on a private copy of the bytes it verified.
A POM without the plugin or its systemProperties, a foreign key, zero or two flow-server jars, a missing or altered
jar and no String constant parsed all fail it, as does a POM whose keys are all vaadin.build.* or a KEY not under
vaadin.; it never passes without comparing a key to a constant.
"""

import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # -I drops the script's directory
from vaadin_node_version import NS, fail, javap_constants, listed, plugin, verified

CLASS = "com.vaadin.flow.server.InitParameters"
STRING = re.compile(r'public static final java\.lang\.String \w+ = "([^"]*)";')
JAR = re.compile(r"com/vaadin/flow-server/([^/\s]+)/flow-server-\1\.jar")
BUILD = "vaadin.build."


def keys(pom: Path) -> list[str]:
    """The tags of the systemProperties of POM's quarkus-maven-plugin configuration."""
    found = [child.tag.removeprefix(NS)
             for child in plugin(pom, "quarkus-maven-plugin").iterfind(f"{NS}configuration/{NS}systemProperties/*")]
    return found or fail(f"{pom} sets no systemProperties on quarkus-maven-plugin")


def main(argv: list[str]) -> int:
    if len(argv) < 3:
        print(__doc__, file=sys.stderr)
        return 2
    pom, checksums, repo, extra = Path(argv[0]), Path(argv[1]), Path(argv[2]), argv[3:]
    names = keys(pom)
    for name in names:
        name.startswith("vaadin.") or fail(f"{pom} sets the system property {name}, which is not under vaadin.")
    runtime = [name for name in names if not name.startswith(BUILD)]
    runtime or fail(f"{pom} sets no key outside {BUILD}*, so there is nothing to compare")
    skipped = len(names) - len(runtime)
    for name in extra:
        name.startswith("vaadin.") or fail(f"the key {name} is not under vaadin.")
    runtime += extra
    paths = listed(checksums)
    jars = sorted(path for path in paths if JAR.fullmatch(path))
    if len(jars) != 1:
        fail(f"{checksums} must list exactly one flow-server jar, found: {', '.join(jars) or 'none'}")
    flow = JAR.fullmatch(jars[0])[1]
    data = verified(paths, jars[0], repo, checksums)
    jar = repo / jars[0]
    listing = javap_constants(data, jar.name, CLASS, str(jar))
    constants = {"vaadin." + value for value in STRING.findall(listing)}
    constants or fail(f"javap found no String constant in {CLASS} of {jar}")
    for name in runtime:
        name in constants or fail(f"{name} is not vaadin. plus a flow-server {flow} InitParameters constant")
    print(f"{', '.join(runtime)} checked against flow-server {flow}'s InitParameters "
          f"({skipped} {BUILD}* keys skipped)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
