"""The tables of a project's devkit.toml that the checks of this directory read, and their arrays of entries."""

import tomllib
from collections.abc import Iterator
from pathlib import Path
from typing import Any

from java_program import Failure, printable

KEYS = ("audit", "unused-methods")


def java_table(key: str) -> dict[str, Any]:
    """The [java.KEY] table: see table."""
    return table("java", key, KEYS)


def table(top: str, key: str, keys: tuple[str, ...]) -> dict[str, Any]:
    """The [TOP.KEY] table of devkit.toml in the working directory; empty when it is absent. A Failure when
    devkit.toml cannot be read, [TOP] or [TOP.KEY] is not a table, or [TOP] sets a key that is not one of keys."""
    try:
        with Path("devkit.toml").open("rb") as handle:
            outer: Any = tomllib.load(handle).get(top)
    except FileNotFoundError as exc:
        raise Failure("no devkit.toml in the project root.") from exc
    except (OSError, ValueError) as exc:  # TOMLDecodeError subclasses ValueError
        raise Failure(f"cannot read devkit.toml: {exc}") from exc
    if outer is None:
        return {}
    if not isinstance(outer, dict):
        raise Failure(f"[{top}] in devkit.toml must be a table.")
    if stray := sorted(outer.keys() - set(keys)):
        raise Failure(
            f"[{top}] in devkit.toml sets unknown key(s) {', '.join(map(printable, stray))};"
            f" it reads only {' and '.join(keys)}."
        )
    inner = outer.get(key)
    if inner is None:
        return {}
    if not isinstance(inner, dict):
        raise Failure(f"[{top}.{key}] in devkit.toml must be a table.")
    return inner


def records(
    parent: dict[str, Any], key: str, name: str, fields: tuple[str, ...], example: str
) -> Iterator[tuple[int, dict[str, Any]]]:
    """The entries of parent's array of tables KEY, numbered from 1; none when it is absent. NAME names the array in
    messages, fields are the keys each entry must set, and may set no other, and example shows one. A Failure for
    what breaks these; an entry is checked only when it is reached, so the caller's own checks of the values report
    an earlier entry first."""
    entries = parent.get(key, [])
    listed = f"{', '.join(fields[:-1])} and {fields[-1]}"
    if not isinstance(entries, list) or not all(isinstance(entry, dict) for entry in entries):
        raise Failure(f"{name} must be an array of tables, each with {listed}, e.g.\n{example}")
    for number, entry in enumerate(entries, 1):
        if stray := sorted(entry.keys() - set(fields)):
            raise Failure(
                f"{name} entry {number} sets unknown key(s) {', '.join(map(printable, stray))}; it reads only {listed}."
            )
        if missing := sorted(set(fields) - entry.keys()):
            raise Failure(f"{name} entry {number} sets no {', '.join(missing)}; it needs {listed}.")
        yield number, entry
