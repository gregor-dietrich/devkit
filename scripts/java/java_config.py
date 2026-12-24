"""The [java] table of a project's devkit.toml, which the checks of this directory read a table each of."""

import tomllib
from pathlib import Path
from typing import Any

from java_program import Failure, printable

KEYS = ("audit", "unused-methods")


def java_table(key: str) -> dict[str, Any]:
    """The [java.KEY] table of devkit.toml in the working directory; empty when it is absent. A Failure when
    devkit.toml cannot be read, [java] or [java.KEY] is not a table, or [java] sets a key no check reads."""
    try:
        with Path("devkit.toml").open("rb") as handle:
            java: Any = tomllib.load(handle).get("java")
    except FileNotFoundError as exc:
        raise Failure("no devkit.toml in the project root.") from exc
    except (OSError, ValueError) as exc:  # TOMLDecodeError subclasses ValueError
        raise Failure(f"cannot read devkit.toml: {exc}") from exc
    if java is None:
        return {}
    if not isinstance(java, dict):
        raise Failure("[java] in devkit.toml must be a table.")
    if stray := sorted(java.keys() - set(KEYS)):
        raise Failure(
            f"[java] in devkit.toml sets unknown key(s) {', '.join(map(printable, stray))};"
            f" it reads only {' and '.join(KEYS)}."
        )
    table = java.get(key)
    if table is None:
        return {}
    if not isinstance(table, dict):
        raise Failure(f"[java.{key}] in devkit.toml must be a table.")
    return table
