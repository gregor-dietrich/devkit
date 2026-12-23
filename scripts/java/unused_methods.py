#!/usr/bin/env python3
"""Hold a project's unused production methods to the ones its devkit.toml accepts.

Usage, in the project root, with JAVA_VERSION set:
  unused_methods.py JAVA MODULE...
  unused_methods.py --prepare MODULE...
  JAVA    the java command (a bare name found on PATH, or a path)
  MODULE  a module directory relative to the project root, "." for a single-module project
Reads devkit.toml's [[java.unused-methods.accepted]] entries (method, reason), runs
UnusedMethods.java beside this script over the target/devkit/classpath files of the MODULEs and of
every other module below the project root, passing it the accepted methods on stdin. It fails on every
method it lists as unused (which leaves out the accepted ones and what only they reach), on every stale
entry (its method is not unused) and on every unneeded one (another accepted method reaches it). A
module with sources but no compiled class is named as not checked; the modules with a class are named
when the check passes.
--prepare checks the entries and JAVA_VERSION as that run does, then deletes those class path files: a
goal Maven skips (a project's own execution unused-methods with <skip>) leaves the file of an earlier
run in place, and the check must fail on a skipped goal instead of reading an old class path.
Every failure is an ERROR line on stderr, and listed methods and entries add how to fix them; exit 1
(2 on wrong usage).
"""

import re
import sys
from pathlib import Path

# The sibling is found under -I, -P and PYTHONSAFEPATH too, which keep the script directory off sys.path.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import java_config
import java_program
from java_program import Failure

FINDER = "UnusedMethods.java"
CHECK = "the unused methods check"
FINDER_NAME = "the unused methods finder"
# One type is a name with array brackets; a method is Class#name(types), erased, without spaces.
TYPE = r"[^\s#(),\[\]]+(?:\[\])*"
METHOD = re.compile(rf"[^\s#(),\[\]]+#[^\s#(),\[\]]+\((?:{TYPE}(?:,{TYPE})*)?\)")
# A line of the finder: an unused method, or an accepted one it marks.
LINE = re.compile(rf"(?:(stale|unneeded) )?({METHOD.pattern})")
FORM = "pkg.Class$Nested#method(java.lang.String,int[]): erased types, separated by commas without spaces"
ENTRY = "[[java.unused-methods.accepted]]"


def accepted_methods() -> set[str]:
    """The methods devkit.toml accepts; none when it has no [java.unused-methods] accepted entries."""
    table = java_config.java_table("unused-methods")
    if stray := sorted(table.keys() - {"accepted"}):
        raise Failure(
            f"[java.unused-methods] in devkit.toml sets unknown key(s) {', '.join(map(java_program.printable, stray))};"
            " it reads only accepted."
        )
    entries = table.get("accepted", [])
    if not isinstance(entries, list) or not all(isinstance(entry, dict) for entry in entries):
        raise Failure(f"{ENTRY} in devkit.toml must be an array of tables, each with a method and a reason.")
    accepted: set[str] = set()
    for number, entry in enumerate(entries, 1):
        if stray := sorted(entry.keys() - {"method", "reason"}):
            raise Failure(
                f"{ENTRY} entry {number} sets unknown key(s) {', '.join(map(java_program.printable, stray))};"
                " it reads only method and reason."
            )
        method, reason = entry.get("method"), entry.get("reason")
        if not isinstance(method, str) or not METHOD.fullmatch(method):
            raise Failure(f"{ENTRY} entry {number} needs a method in the form {FORM}, not {method!r}.")
        if not isinstance(reason, str) or not reason.strip():
            raise Failure(f"{ENTRY} entry {number} ({method}) needs a reason saying why the method stays unused.")
        if method in accepted:
            raise Failure(f"{ENTRY} accepts {method} twice; remove one entry.")
        accepted.add(method)
    return accepted


def prepare(modules: list[str]) -> None:
    """Delete the class path files of the modules and of every listed one."""
    accepted_methods()
    java_program.check_version(CHECK)
    for module in java_program.all_modules(modules):
        try:
            java_program.classpath_file(module).unlink(missing_ok=True)
        except OSError as exc:
            raise Failure(f"cannot delete {java_program.classpath_file(module)}: {exc.strerror}") from exc


def check_inputs(java: str, modules: list[str]) -> str:
    """The absolute java command, once JAVA_VERSION and the modules' class path files pass."""
    java_program.check_version(CHECK)
    for module in modules:
        if not java_program.classpath_file(module).is_file():
            raise Failure(
                f"module {module} has no target/devkit/classpath; the Maven run before this check writes it "
                "through the execution unused-methods of maven-dependency-plugin. Maven does not build the module, "
                "or its pom inherits no devkit parent, redeclares this execution or sets another build directory."
            )
    return java_program.java_command(java)


def find_unused(java: str, modules: list[str], accepted: set[str]) -> tuple[list[str], list[str], list[str]]:
    """The unused methods, the stale entries and the unneeded ones the finder lists for the modules, each sorted."""
    stdin = "".join(f"{method}\n" for method in sorted(accepted))
    found: dict[str, list[str]] = {"": [], "stale": [], "unneeded": []}
    for line in java_program.run(java, FINDER, modules, FINDER_NAME, stdin):
        if not (match := LINE.fullmatch(line)):  # a blank line is one
            raise Failure(f"{FINDER_NAME} printed a line that is not a method: {line!r}")
        found[match[1] or ""].append(match[2])
    return sorted(found[""]), sorted(found["stale"]), sorted(found["unneeded"])


def main() -> None:
    args = sys.argv[1:]
    if not args[1:]:
        print("usage: unused_methods.py JAVA MODULE... | unused_methods.py --prepare MODULE...", file=sys.stderr)
        sys.exit(2)
    try:
        if args[0] == "--prepare":
            prepare(args[1:])
            return
        accepted = accepted_methods()
        java = check_inputs(args[0], args[1:])
        modules = java_program.all_modules(args[1:])
        compiled = java_program.compiled_modules(modules, "unused methods", ("package-info", "module-info"))
        new, stale, unneeded = find_unused(java, modules, accepted)
    except Failure as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        sys.exit(1)
    if new or stale or unneeded:
        remedies = (
            [
                f"delete each method with the tests that only call it, or accept it with a {ENTRY} entry "
                "(method, reason) in devkit.toml; a method only listed methods call is listed too "
                "and needs no entry once its caller has one "
                '(.devkit/docs/contract.md, "Unused methods")'
            ]
            if new
            else []
        )
        remedies += ["remove the stale and unneeded entries from devkit.toml"] if stale or unneeded else []
        print(
            "\n".join(
                [f"ERROR: no production code reaches {java_program.printable(method)}" for method in new]
                + [f"ERROR: stale {ENTRY} entry, not an unused method: {method}" for method in stale]
                + [
                    f"ERROR: unneeded {ENTRY} entry, another accepted method reaches it: "
                    f"{java_program.printable(method)}"
                    for method in unneeded
                ]
            ),
            file=sys.stderr,
        )
        print(f"To fix: {'; '.join(remedies)}.", file=sys.stderr)
        sys.exit(1)
    print(
        f"Unused methods: none beyond the {len(accepted)} accepted in devkit.toml. Modules read: {', '.join(compiled)}."
        if compiled
        else "Unused methods: no module has a compiled class, so nothing was checked."
    )


if __name__ == "__main__":
    main()
