#!/usr/bin/env python3
"""Name the test classes whose surefire or failsafe XML report (one path per stdin line) records a
failure or an error, or cannot be read, and the runs whose in-progress marker is among the paths, as
the plugins leave it when a test JVM crashed, hit its timeout or did not start: sorted, comma-separated,
on one line."""

import sys
import xml.etree.ElementTree as ET


def verdict(path: str) -> str:
    """'' for a passing report, else its class, marked when the report cannot be read; for a marker, the
    report directory of its run."""
    directory, _, file = path.removeprefix("./").rpartition("/")
    if file.endswith("-run-in-progress"):
        run = file.removeprefix(".").removesuffix("-run-in-progress")
        return f"{directory}/{run} (unfinished run: a test JVM died, hit its timeout or did not start)"
    name = file.removeprefix("TEST-").removesuffix(".xml")
    try:
        attrs = ET.parse(path).getroot().attrib
        return name if int(attrs.get("failures", 0)) + int(attrs.get("errors", 0)) > 0 else ""
    except (OSError, ET.ParseError, ValueError):
        return f"{name} (unreadable report)"


def main() -> None:
    print(", ".join(sorted({v for p in sys.stdin.read().splitlines() if (v := verdict(p))})))


if __name__ == "__main__":
    main()
