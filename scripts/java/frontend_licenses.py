#!/usr/bin/env python3
"""Judge the licenses of a frontend's npm packages against [frontend.licenses] of devkit.toml.

Usage, in the project root:
  frontend_licenses.py allowlist                  validate [frontend.licenses] and print the allowed licenses, devkit's
                                                  list plus allowed, comma separated, as osv-scanner's --licenses takes
                                                  them
  frontend_licenses.py judge LOCKFILE RC REPORT   judge osv-scanner's JSON REPORT (exit status RC) of LOCKFILE, which
                                                  is only named in the messages
  frontend_licenses.py scan COMMAND...            run COMMAND, the scan, and exit with its status; 2 when it cannot be
                                                  run or does not finish within TIMEOUT
  frontend_licenses.py no-lockfile DIR            say that DIR, which has no lockfile, is not checked; with accepted
                                                  entries, which are then all stale, fail (1)

A package fails when the report flags it, or gives it no license, UNKNOWN or non-standard, unless a
[[frontend.licenses.accepted]] entry names the package and that license; an entry that matches no such package fails
too. Exit status of judge: 0 passes, 1 the project has to act, 2 not judged.
"""

import re
import subprocess
import sys
from pathlib import Path
from typing import Any

# The siblings are found under -I, -P and PYTHONSAFEPATH too, which keep the script directory off sys.path.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import java_config
from audit import CONTRACT, Unjudged, packages_of
from java_program import Failure, printable

DEFAULT = (
    "0BSD",
    "Apache-2.0",
    "BlueOak-1.0.0",
    "BSD-2-Clause",
    "BSD-3-Clause",
    "CC-BY-4.0",
    "CC0-1.0",
    "ISC",
    "MIT",
    "MIT-0",
    "MPL-2.0",
    "Zlib",
)
TIMEOUT = 300  # upper bound for one scan
# What the report says where there is no SPDX license, and what a message adds to explain it.
NOT_SPDX = {"UNKNOWN": "api.deps.dev has none for this version", "non-standard": "no SPDX id"}
ID_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9.-]*")
TABLE = "[frontend.licenses]"
KEYS = ("allowed", "accepted")
ACCEPTED = "[[frontend.licenses.accepted]]"
ACCEPTED_IN = f"{ACCEPTED} in devkit.toml"
ACCEPTED_KEYS = ("package", "license", "reason")
ACCEPTED_EXAMPLE = (
    '[[frontend.licenses.accepted]]\npackage = "@example/forms"\nlicense = "UNKNOWN"\nreason = "why it may be used"\n'
)


def config() -> tuple[list[str], dict[tuple[str, str], str]]:
    """The allowed licenses, and the reason of each accepted (package, license)."""
    # check_frontend_deps.py lists [frontend]'s keys too.
    table = java_config.table("frontend", "licenses", ("min-pins", "licenses"))
    if stray := sorted(table.keys() - set(KEYS)):
        raise Failure(
            f"{TABLE} in devkit.toml sets unknown key(s) {', '.join(map(printable, stray))};"
            f" it reads only {' and '.join(KEYS)}."
        )
    allowed = table.get("allowed", [])
    if not isinstance(allowed, list):
        raise Failure(f"{TABLE} allowed in devkit.toml must be an array of SPDX ids.")
    for number, name in enumerate(allowed):
        if (
            not isinstance(name, str)
            or not ID_RE.fullmatch(name)
            or name.casefold() in {word.casefold() for word in NOT_SPDX}
        ):
            raise Failure(f"{TABLE} allowed in devkit.toml holds {name!r}, which is no SPDX license id.")
        if name in allowed[:number]:
            raise Failure(f"{TABLE} allowed in devkit.toml lists {name} twice; remove one.")
    accepted: dict[tuple[str, str], str] = {}
    for number, entry in java_config.records(table, "accepted", ACCEPTED_IN, ACCEPTED_KEYS, ACCEPTED_EXAMPLE):
        for key in ACCEPTED_KEYS:
            if not isinstance(entry[key], str) or not entry[key].strip():
                raise Failure(f"{ACCEPTED_IN} entry {number}: {key} must be a non-blank string, not {entry[key]!r}.")
        package, license_, reason = (entry[key] for key in ACCEPTED_KEYS)
        if (package, license_) in accepted:
            raise Failure(f"{ACCEPTED_IN} accepts {printable(package)} under {printable(license_)} twice; remove one.")
        accepted[(package, license_)] = reason.strip()
    return list(dict.fromkeys([*DEFAULT, *allowed])), accepted


def strings(entry: dict[str, Any], key: str) -> list[str]:
    value = entry.get(key, [])
    if not isinstance(value, list) or not all(isinstance(item, str) for item in value):
        raise Unjudged(f"osv-scanner's report holds a malformed {key}; its format changed under devkit.")
    return value


def judge(lockfile: str, rc: str, report: str) -> None:
    allowed, accepted = config()
    if rc not in {"0", "1"}:
        meanings = {"128": "a lockfile with no package"}
        if len(allowed) > len(DEFAULT):
            meanings["127"] = f"also an id in {TABLE} allowed that SPDX does not know"
        meaning = f", {rc} {meanings[rc]}" if rc in meanings else ""
        raise Unjudged(
            f"osv-scanner failed (exit {printable(rc)}; 0 and 1 are its results{meaning}); see its output above."
        )
    packages: set[tuple[str, str]] = set()
    offenders: set[tuple[str, str, str]] = set()
    flagged = False
    for name, version, entry in packages_of(report):
        packages.add((name, version))
        licenses = strings(entry, "licenses")
        licenses = licenses if licenses and all(item.strip() for item in licenses) else ["UNKNOWN"]
        violations = strings(entry, "license_violations")
        flagged = flagged or bool(violations)
        if violations or NOT_SPDX.keys() & set(licenses):
            offenders.add((name, version, ", ".join(sorted(licenses))))
    if not packages:
        raise Unjudged("osv-scanner's report lists no package.")
    if (rc == "1") != flagged:
        raise Unjudged(
            f"osv-scanner exited {rc}, but its report holds {'no violation' if rc == '1' else 'violations'};"
            " see its output above."
        )

    failed = sorted(o for o in offenders if (o[0], o[2]) not in accepted)
    stale = sorted(accepted.keys() - {(name, license_) for name, _, license_ in offenders})
    lines = [
        f"ERROR: {printable(name)} {printable(version)}: license {printable(license_)}"
        f"{f' ({NOT_SPDX[license_]})' if license_ in NOT_SPDX else ''}, not allowed in devkit.toml"
        for name, version, license_ in failed
    ]
    lines += [
        f"ERROR: stale {ACCEPTED} entry, no package outside the allowed licenses matches: {printable(package)}"
        f" under {printable(license_)}"
        for package, license_ in stale
    ]
    if lines:
        remedies = []
        if failed:
            remedies.append(
                f"replace the package, or accept it with a {ACCEPTED} entry in devkit.toml (package, license and a "
                f"reason); an SPDX license can be allowed for every package in {TABLE} allowed; rerun later for a "
                "version just published"
            )
        if stale:
            remedies.append("remove the stale entries from devkit.toml")
        print("\n".join(lines), file=sys.stderr)
        print(f"To fix: {'; '.join(remedies)} ({CONTRACT}).", file=sys.stderr)
        sys.exit(1)
    if offenders:
        print("Accepted frontend licenses (devkit.toml):")
        for name, version, license_ in sorted(offenders):
            reason = accepted[(name, license_)]
            print(f"  {printable(name)} {printable(version)}: license {printable(license_)}: {printable(reason)}")
    beyond = f" beyond the {len(offenders)} accepted" if offenders else ""
    print(
        f"Frontend licenses: {len(packages)} package{'' if len(packages) == 1 else 's'} of {printable(lockfile)},"
        f" none outside the allowed licenses{beyond}."
    )


def scan(command: list[str]) -> None:
    try:
        rc = subprocess.run(command, timeout=TIMEOUT).returncode
        sys.exit(rc if rc >= 0 else 128 - rc)  # killed by a signal: the status a shell gives
    except subprocess.TimeoutExpired:
        print(f"ERROR: osv-scanner did not finish within {TIMEOUT} seconds; it was killed.", file=sys.stderr)
    except OSError as exc:
        print(f"ERROR: cannot run osv-scanner: {exc}", file=sys.stderr)
    sys.exit(2)


def no_lockfile(directory: str) -> None:
    where = f"{printable(directory)} has no pnpm-lock.yaml or package-lock.json"
    if count := len(config()[1]):
        raise Failure(
            f"{ACCEPTED_IN} accepts {count} package license{'' if count == 1 else 's'}, but {where}."
            " To fix: commit the lockfile, or remove the entries."
        )
    print(f"Frontend licenses: {where}, so the licenses of its npm packages are not checked.")


def main() -> None:
    try:
        match sys.argv[1:]:
            case ["allowlist"]:
                print(",".join(config()[0]))
            case ["judge", lockfile, rc, report]:
                judge(lockfile, rc, report)
            case ["scan", *command] if command:
                scan(command)
            case ["no-lockfile", directory]:
                no_lockfile(directory)
            case _:
                commands = "allowlist|judge LOCKFILE RC REPORT|scan COMMAND...|no-lockfile DIR"
                print(f"usage: frontend_licenses.py {{{commands}}}", file=sys.stderr)
                sys.exit(2)
    except Unjudged as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        print("The frontend license check was not made.", file=sys.stderr)
        sys.exit(2)
    except Failure as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
