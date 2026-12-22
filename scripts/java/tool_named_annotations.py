#!/usr/bin/env python3
"""Fail on a compiled class that carries an annotation a gate tool honours because of its name.

Usage, in the project root, with JAVA_VERSION set:
  tool_named_annotations.py [--only] JAVA MODULE...
  JAVA    the java command (a bare name found on PATH, or a path)
  MODULE  a module directory relative to the project root, "." for a single-module project
Runs ToolNamedAnnotations.java beside this script over the target/classes of the MODULEs and, without --only, of
every other module below the project root with a target/devkit/classpath file (the run before this one built it),
and fails on every annotation it lists: a *SuppressWarnings, which SpotBugs honours as its own suppression, a
*SuppressFBWarnings whose value is not an array, which silences every SpotBugs finding on its code, and the
container javac writes for a repeated annotation when SpotBugs, NullAway or JaCoCo honours the container's name.
Checkstyle checks these names where the source writes them; it sees neither the type behind an inherited member's
simple name, nor a container, nor a SuppressFBWarnings of another type, and the class files hold all three. It does
not need target/devkit/classpath, so class_checks.sh runs it under ONLY too, with --only. A module with sources but no
compiled class is named as not checked; the modules with a class are named when the check passes.
There is no accept list.
Every failure is an ERROR line on stderr, and findings add how to fix them; exit 1 (2 on wrong usage).
"""

import sys
from pathlib import Path

# The sibling is found under -I, -P and PYTHONSAFEPATH too, which keep the script directory off sys.path.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import java_program
from java_program import Failure

PROGRAM = "ToolNamedAnnotations.java"
CHECK = "the tool-named annotations check"
PROGRAM_NAME = "the tool-named annotations program"
EFFECTS = {
    "SpotBugs": "SpotBugs honours an annotation of that name as its own suppression",
    "NullAway": "NullAway honours an annotation of that name",
    "JaCoCo": "JaCoCo leaves that code out of the coverage check",
}
FIX = ("To fix: remove the annotation, or use a repeated one only once; suppress a single SpotBugs finding with "
       "SpotBugs' own @SuppressFBWarnings and its bug type (.devkit/docs/contract.md, \"Tool-named annotations\").")


def error_line(line: str) -> str:
    """The ERROR line of one finding line of the program; Failure for a line that is not a finding."""
    fields = line.split("\t")
    if len(fields) != 4 or fields[0] not in EFFECTS or not fields[1] or not fields[2]:
        raise Failure(f"{PROGRAM_NAME} printed a line that is not a finding: {line!r}")
    tool, place, annotation, repeated = map(java_program.printable, fields)
    what = (f"{annotation}, the container javac writes for the repeated @{repeated}" if repeated
            else f"{annotation}, whose value is not an array, so that it names no bug type"
            if annotation.endswith("SuppressFBWarnings") else annotation)
    return f"ERROR: {place} carries {what}: {EFFECTS[tool]}"


def find(java: str, modules: list[str]) -> list[str]:
    """The ERROR line of each annotation the program lists for the modules."""
    return [error_line(line) for line in java_program.run(java, PROGRAM, modules, PROGRAM_NAME)]


def main() -> None:
    args = sys.argv[1:]
    only = args[:1] == ["--only"]
    if not args[only:][1:]:
        print("usage: tool_named_annotations.py [--only] JAVA MODULE...", file=sys.stderr)
        sys.exit(2)
    java, given = args[only], args[only + 1:]
    try:
        java_program.check_version(CHECK)
        java = java_program.java_command(java)
        modules = given if only else java_program.all_modules(given)
        compiled = java_program.compiled_modules(modules, "tool-named annotations", ("module-info",))
        errors = find(java, modules)
    except Failure as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        sys.exit(1)
    if errors:
        print("\n".join(errors), file=sys.stderr)
        print(FIX, file=sys.stderr)
        sys.exit(1)
    print(f"Tool-named annotations: none. Modules read: {', '.join(compiled)}."
          if compiled else "Tool-named annotations: no module has a compiled class, so nothing was checked.")


if __name__ == "__main__":
    main()
