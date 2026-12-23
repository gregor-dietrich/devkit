#!/usr/bin/env python3
"""Check that tests/pnpm-yaml/package.json records the pnpm the pinned Vaadin runs.

Usage: vaadin_pnpm_version.py POM CHECKSUMS REPOSITORY PACKAGE
  POM, CHECKSUMS, REPOSITORY  as for tests/vaadin_node_version.py
  PACKAGE                     tests/pnpm-yaml/package.json: its devkit.vaadinPnpm names the pnpm whose bundled
                              @zkochan/js-yaml fork the directory pins

Vaadin runs the pnpm that FrontendTools.DEFAULT_PNPM_VERSION names, read from the verified flow-build-tools jar as
tests/vaadin_node_version.py reads DEFAULT_NODE_VERSION. The check fails unless that is devkit.vaadinPnpm, so that a
Vaadin bump moving the pnpm is noticed. A missing or unreadable PACKAGE, a missing devkit.vaadinPnpm, jar or constant
fails it; it never passes without comparing the two values. It does not look into that pnpm: which parser version
it bundles, and whether tests/pnpm_readers_truth.js still describes it, is checked by hand (README, "Gating devkit
itself").
"""

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # -I drops the script's directory
from vaadin_node_version import constant, fail, frontend_tools, prop


def recorded(package: Path) -> str:
    """The devkit.vaadinPnpm string of PACKAGE; anything else fails naming it."""
    try:
        data = json.loads(package.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        fail(f"cannot read {package} as JSON: {error}")
    devkit = data.get("devkit") if isinstance(data, dict) else None
    value = devkit.get("vaadinPnpm") if isinstance(devkit, dict) else None
    return value if isinstance(value, str) and value else fail(f"{package} has no devkit.vaadinPnpm string")


def main(argv: list[str]) -> int:
    if len(argv) != 4:
        print(__doc__, file=sys.stderr)
        return 2
    pom, checksums, repo, package = (Path(arg) for arg in argv)
    pnpm = recorded(package)
    vaadin = prop(pom, "vaadin.version")
    flow, jar, listing = frontend_tools(vaadin, checksums, repo)
    default = constant(listing, "DEFAULT_PNPM_VERSION", jar)
    if default != pnpm:
        fail(
            f"devkit.vaadinPnpm in {package} is {pnpm}, but flow-build-tools {flow} (Vaadin {vaadin}) "
            f"defaults to pnpm {default}; check the parser pin and the model of pnpm against {default} as the "
            f'README\'s "Gating devkit itself" describes, then set devkit.vaadinPnpm to {default}'
        )
    print(f"devkit.vaadinPnpm {pnpm} is the default pnpm of flow-build-tools {flow} (Vaadin {vaadin})")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
