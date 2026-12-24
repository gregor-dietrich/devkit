#!/usr/bin/env python3
"""Fail on a compiled class that NullAway does not check, being neither in an annotated package nor @NullMarked, and on
an annotated package that an exclusion of a package above it leaves unchecked.

Usage, in the project root, with JAVA_VERSION set:
  nullaway_packages.py [--only] JAVA MODULE...
  JAVA    the java command (a bare name found on PATH, or a path)
  MODULE  a module directory relative to the project root, "." for a single-module project
Runs UnmarkedClasses.java beside this script over the target/classes of the MODULEs and, without --only, of every
other module below the project root with a target/devkit/classpath file, and fails on every class it lists that is
in none of the packages of its module's target/devkit/nullaway-packages.txt, nor in a subpackage of one. That file,
which devkit's parent writes, holds the module's nullaway.annotated.packages as the compiler gets it on its first line
and error-prone.extra.args below. NullAway leaves out what the last UnannotatedSubPackages there names, with every
package below, so a package of the first line that lies below one of those and is not named there itself fails too.
Like the tool-named annotations check it needs no classpath file for a MODULE, so class_checks.sh runs it under ONLY
too, with --only.
Every failure is an ERROR line on stderr, one per module and package, and findings add how to fix them; exit 1 (2 on
wrong usage).
"""

import os
import sys
from pathlib import Path

# The sibling is found under -I, -P and PYTHONSAFEPATH too, which keep the script directory off sys.path.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import java_program
from java_program import Failure

PROGRAM = "UnmarkedClasses.java"
PROGRAM_NAME = "the unmarked classes program"
EXCLUDES = "-XepOpt:NullAway:UnannotatedSubPackages="
FIX = (
    "To fix an unchecked class: add its package to <nullaway.annotated.packages> of the module's pom (a value there "
    "replaces the inherited one, by default ${project.groupId}, so keep its entries), move the class to a package "
    "named there, or mark it @NullMarked; then run make clean once and fix what NullAway reports. To leave packages "
    f"out while adopting NullAway, name them there too and add {EXCLUDES}<package>[,<package>...] to "
    "<error-prone.extra.args>, which leaves out every package below each too: exclude none above a package that is "
    'to stay checked (.devkit/docs/contract.md, "NullAway\'s packages").'
)


def values_file(module: str) -> Path:
    """The file in which devkit's parent writes what NullAway gets for the module."""
    return Path(module) / "target" / "devkit" / "nullaway-packages.txt"


def values_of(module: str) -> tuple[str, list[str]]:
    """The module's nullaway.annotated.packages, and the packages error-prone.extra.args excludes."""
    file = values_file(module)
    try:
        # Bytes, not text: universal newlines would turn a carriage return inside the value into a newline.
        packages, _, args = file.read_bytes().decode("utf-8").partition("\n")
        excluded = [arg.removeprefix(EXCLUDES) for arg in args.split() if arg.startswith(EXCLUDES)]
        return packages, excluded[-1].split(",") if excluded else []
    except FileNotFoundError as exc:
        raise Failure(
            f"module {java_program.printable(module)} has classes but no target/devkit/nullaway-packages.txt; "
            "the Maven run before this check writes it through the execution pmd-ruleset of "
            "maven-resources-plugin. The module's pom inherits none of devkit's parents, redeclares this "
            "execution or sets another build directory, or Maven does not build the module (then take it "
            "out of MODULES)."
        ) from exc
    except (OSError, UnicodeDecodeError) as exc:
        raise Failure(f"cannot read {java_program.printable(str(file))}: {exc}") from exc


def error_line(module: str, package: str, classes: list[str], value: str) -> str:
    """The ERROR line of the unchecked classes of one package of a module."""
    module, package, first, value = map(java_program.printable, (module, package, classes[0], value))
    where = f"package {package}" if package else "the unnamed package"
    which, are = (
        (f"class {first}", "the class is")
        if len(classes) == 1
        else (f"{len(classes)} classes, such as {first}", "the classes are")
    )
    return (
        f"ERROR: module {module}: NullAway does not check {where} ({which}): "
        f"nullaway.annotated.packages is {value or 'empty'}, and {are} not @NullMarked"
    )


def below(name: str, packages: list[str]) -> str | None:
    """The first of the packages that the class or package lies below."""
    return next((package for package in packages if name.startswith(f"{package}.")), None)


def excluded_lines(module: str, value: str, excluded: list[str]) -> list[str]:
    """The ERROR lines of the module's annotated packages that lie below an excluded one and are not excluded
    themselves."""
    lines = []
    for package in value.split(","):
        if package not in excluded and (found := below(package, excluded)) is not None:
            where, package, above = map(java_program.printable, (module, package, found))
            lines.append(
                f"ERROR: module {where}: NullAway does not check package {package}, which "
                f"nullaway.annotated.packages names: UnannotatedSubPackages in error-prone.extra.args excludes "
                f"{above} and every package below it; stop excluding {above}, or take {package} off the list "
                "to accept that"
            )
    return lines


def find(java: str, modules: list[str]) -> list[str]:
    """The ERROR lines for the annotated packages that lie below an excluded one, and for the classes the program lists
    that are in no annotated package of their module."""
    given = {os.path.abspath(module): module for module in modules}
    values = {module: values_of(module) for module in modules if values_file(module).is_file()}
    unchecked: dict[tuple[str, str], list[str]] = {}
    for line in java_program.run(java, PROGRAM, modules, PROGRAM_NAME):
        path, _, name = line.partition("\t")
        if path not in given or not name or "\t" in name:
            raise Failure(f"{PROGRAM_NAME} printed a line that is not a finding: {line!r}")
        module = given[path]
        if module not in values:  # no file, or one that cannot be read: this raises
            values[module] = values_of(module)
        if below(name, values[module][0].split(",")) is None:
            unchecked.setdefault((module, name.rpartition(".")[0]), []).append(name)
    return [line for module in values for line in excluded_lines(module, *values[module])] + [
        error_line(module, package, names, values[module][0]) for (module, package), names in unchecked.items()
    ]


def main() -> None:
    java_program.run_check(
        "nullaway_packages.py",
        check="the NullAway packages check",
        what="NullAway's packages",
        not_this=("module-info", "package-info"),
        find=find,
        fix=FIX,
        verdict="every class is in one or @NullMarked",
    )


if __name__ == "__main__":
    main()
