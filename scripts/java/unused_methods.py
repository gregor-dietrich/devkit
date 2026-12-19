#!/usr/bin/env python3
"""Hold a project's unused production methods to the ones its devkit.toml accepts.

Usage, in the project root, with JAVA_VERSION set:
  unused_methods.py JAVA MODULE...
  unused_methods.py --prepare MODULE...
  JAVA    the java command (a bare name found on PATH, or a path)
  MODULE  a module directory relative to the project root, "." for a single-module project
Reads devkit.toml's [[java.unused-methods.accepted]] entries (method, reason), runs
UnusedMethods.java beside this script over the target/devkit/classpath files of the MODULEs and of
every other module below the project root, and fails on every method it lists that no entry accepts,
and on every entry that accepts a method it does not list. A module with sources but no compiled
class is named as not checked; the modules with a class are named when the check passes.
--prepare checks the entries and JAVA_VERSION as that run does, then deletes those class path files: a
goal Maven skips (a project's own execution unused-methods with <skip>) leaves the file of an earlier
run in place, and the check must fail on a skipped goal instead of reading an old class path.
Every failure is an ERROR line on stderr, and listed methods and stale entries add how to fix them; exit 1
(2 on wrong usage).
"""

import os
import re
import shutil
import signal
import subprocess
import sys
import tomllib
from pathlib import Path
from typing import Any


class Failure(Exception):
    """A check that failed; its message is the ERROR line."""


HERE: Path = Path(__file__).resolve().parent
FINDER: Path = HERE / "UnusedMethods.java"
# Upper bound for one run of the finder.
TIMEOUT = 300
MIN_JAVA = 24
# One type is a name with array brackets; a method is Class#name(types), erased, without spaces.
TYPE = r"[^\s#(),\[\]]+(?:\[\])*"
METHOD = re.compile(rf"[^\s#(),\[\]]+#[^\s#(),\[\]]+\((?:{TYPE}(?:,{TYPE})*)?\)")
FORM = "pkg.Class$Nested#method(java.lang.String,int[]): erased types, separated by commas without spaces"
ENTRY = "[[java.unused-methods.accepted]]"
# The variables the finder's JVM must not read: a class path, an alternate VM, and the five JVM option variables
# (jvm_option_vars of scripts/lib/forced_args.sh; tests/unused_methods_test.sh derives the list from there).
DROPPED_ENV = {
    "CLASSPATH", "JDK_ALTERNATE_VM",
    "JAVA_TOOL_OPTIONS", "JDK_JAVA_OPTIONS", "_JAVA_OPTIONS", "OPENJ9_JAVA_OPTIONS", "IBM_JAVA_OPTIONS",
}


def accepted_methods() -> set[str]:
    """The methods devkit.toml accepts; none when it has no [java.unused-methods] accepted entries."""
    try:
        with Path("devkit.toml").open("rb") as handle:
            java: Any = tomllib.load(handle).get("java")
    except FileNotFoundError as exc:
        raise Failure("no devkit.toml in the project root.") from exc
    except (OSError, ValueError) as exc:  # TOMLDecodeError subclasses ValueError
        raise Failure(f"cannot read devkit.toml: {exc}") from exc
    if java is None:
        return set()
    if not isinstance(java, dict):
        raise Failure("[java] in devkit.toml must be a table.")
    if stray := sorted(java.keys() - {"unused-methods"}):
        raise Failure(f"[java] in devkit.toml sets unknown key(s) {', '.join(stray)}; it reads only unused-methods.")
    table = java.get("unused-methods")
    if table is None:
        return set()
    if not isinstance(table, dict):
        raise Failure("[java.unused-methods] in devkit.toml must be a table.")
    if stray := sorted(table.keys() - {"accepted"}):
        raise Failure(f"[java.unused-methods] in devkit.toml sets unknown key(s) {', '.join(stray)}; it reads only accepted.")
    entries = table.get("accepted", [])
    if not isinstance(entries, list) or not all(isinstance(entry, dict) for entry in entries):
        raise Failure(f"{ENTRY} in devkit.toml must be an array of tables, each with a method and a reason.")
    accepted: set[str] = set()
    for number, entry in enumerate(entries, 1):
        if stray := sorted(entry.keys() - {"method", "reason"}):
            raise Failure(f"{ENTRY} entry {number} sets unknown key(s) {', '.join(stray)}; it reads only method and reason.")
        method, reason = entry.get("method"), entry.get("reason")
        if not isinstance(method, str) or not METHOD.fullmatch(method):
            raise Failure(f"{ENTRY} entry {number} needs a method in the form {FORM}, not {method!r}.")
        if not isinstance(reason, str) or not reason.strip():
            raise Failure(f"{ENTRY} entry {number} ({method}) needs a reason saying why the method stays unused.")
        if method in accepted:
            raise Failure(f"{ENTRY} accepts {method} twice; remove one entry.")
        accepted.add(method)
    return accepted


def check_version() -> None:
    """Fail unless JAVA_VERSION is a major version the finder supports."""
    version = os.environ.get("JAVA_VERSION", "")
    # The parent's enforcer holds Maven's JVM to exactly JAVA_VERSION, which says nothing of JAVA: a mavenrc that
    # sets JAVA_HOME makes it another java, and an older one fails in the finder. So java is not asked.
    if not re.fullmatch(r"[0-9]+", version):
        raise Failure(f"JAVA_VERSION must be a JDK major version such as 25, got {version!r}.")
    if int(version) < MIN_JAVA:
        raise Failure(
            f"the unused methods check needs JAVA_VERSION {MIN_JAVA} or later, not {version}: "
            "it reads class files with java.lang.classfile, which JDK 24 added."
        )


def classpath_file(module: str) -> Path:
    return Path(module) / "target" / "devkit" / "classpath"


def unreadable(exc: OSError) -> None:
    raise Failure(f"cannot read the directory {exc.filename}: {exc.strerror}")


def listed_modules() -> list[str]:
    """The modules below the project root with a target/devkit/classpath file, sorted, "." for the root.

    The walk skips node_modules, .git, a target directory (its classpath file is looked at directly), and a
    directory that holds a .git entry of its own: a nested checkout or git worktree, whose files are another
    project's. It follows no symbolic link, and passes over a directory it cannot read (a database volume, say):
    Maven, run by the same user, could not read a module there either.
    """
    found = []
    for directory, subdirs, _ in os.walk("."):
        if "target" in subdirs and classpath_file(directory).is_file():
            found.append(os.path.relpath(directory))
        subdirs[:] = [name for name in subdirs if name not in {"node_modules", ".git", "target"}
                      and not os.path.lexists(os.path.join(directory, name, ".git"))]
    return sorted(found)


def all_modules(given: list[str]) -> list[str]:
    """The given modules in their order, then the other listed ones; each directory once, by real path."""
    modules, seen = [], set()
    for module in [*given, *listed_modules()]:
        if (real := os.path.realpath(module)) not in seen:
            seen.add(real)
            modules.append(module)
    return modules


def prepare(modules: list[str]) -> None:
    """Delete the class path files of the modules and of every listed one."""
    accepted_methods()
    check_version()
    for module in all_modules(modules):
        try:
            classpath_file(module).unlink(missing_ok=True)
        except OSError as exc:
            raise Failure(f"cannot delete {classpath_file(module)}: {exc.strerror}") from exc


def has_file(directory: str, suffix: str, not_this: tuple[str, str]) -> bool:
    """Whether a file with the suffix, other than the two named, lies under the directory."""
    return os.path.isdir(directory) and any(
        name.endswith(suffix) and name not in not_this for _, _, names in os.walk(directory, onerror=unreadable) for name in names
    )


def check_inputs(java: str, modules: list[str]) -> str:
    """The absolute java command, once JAVA_VERSION and the modules' class path files pass."""
    check_version()
    for module in modules:
        if not classpath_file(module).is_file():
            raise Failure(
                f"module {module} has no target/devkit/classpath; the Maven run before this check writes it "
                "through the execution unused-methods of maven-dependency-plugin. Maven does not build the module, "
                "or its pom redeclares this execution or sets another build directory."
            )
    # The finder runs elsewhere, so a path relative to this directory must be made absolute here.
    if (found := shutil.which(java)) is None:
        raise Failure(f"cannot find the java command {java!r}.")
    return os.path.abspath(found)


def find_unused(java: str, modules: list[str]) -> set[str]:
    """The methods the finder lists for the modules, run in a process group of its own that a timeout kills whole."""
    command = [java, str(FINDER), *(os.path.abspath(module) for module in modules)]
    env = {name: value for name, value in os.environ.items() if name not in DROPPED_ENV}
    try:
        # cwd is devkit's scripts/java, never the project's: the launcher's default class path is the working directory.
        process = subprocess.Popen(
            command, cwd=HERE, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            start_new_session=True,
        )
    except OSError as exc:
        raise Failure(f"cannot run {java}: {exc}") from exc
    try:
        out, err = process.communicate(timeout=TIMEOUT)
    except subprocess.TimeoutExpired as exc:
        raise Failure(f"the unused methods finder did not finish within {TIMEOUT} seconds; it was killed.") from exc
    finally:
        if process.returncode is None:  # timed out, or interrupted
            os.killpg(process.pid, signal.SIGKILL)
            process.communicate()
    if process.returncode != 0:
        said = err.decode("utf-8", "replace").strip().replace("\n", "\n    ") or "nothing"
        raise Failure(f"the unused methods finder failed (exit {process.returncode}). It reported:\n    {said}")
    try:
        text = out.decode("utf-8")
    except UnicodeDecodeError as exc:
        raise Failure(f"the unused methods finder printed output that is not UTF-8: {exc}") from exc
    lines = text.removesuffix("\n").split("\n") if text else []
    if (bad := next((line for line in lines if not METHOD.fullmatch(line)), None)) is not None:  # a blank line is one
        raise Failure(f"the unused methods finder printed a line that is not a method: {bad!r}")
    return set(lines)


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
        modules = all_modules(args[1:])
        compiled = []
        for module in modules:
            if has_file(f"{module}/target/classes", ".class", ("package-info.class", "module-info.class")):
                compiled.append(module)
            elif has_file(f"{module}/src/main/java", ".java", ("package-info.java", "module-info.java")):
                print(f"Not checked: module {module} has sources but no compiled class (<skipMain>?).", flush=True)
        found = find_unused(java, modules)
    except Failure as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        sys.exit(1)
    new, stale = sorted(found - accepted), sorted(accepted - found)
    if new or stale:
        remedies = [f"delete each method with the tests that only call it, or accept it with a {ENTRY} entry (method, reason) "
                    'in devkit.toml; a method only listed methods call is listed too (.devkit/docs/contract.md, "Unused methods")'] if new else []
        remedies += ["remove the stale entries from devkit.toml"] if stale else []
        print("\n".join([f"ERROR: no production code calls {method}" for method in new]
                        + [f"ERROR: stale {ENTRY} entry, not an unused method: {method}" for method in stale]), file=sys.stderr)
        print(f"To fix: {'; '.join(remedies)}.", file=sys.stderr)
        sys.exit(1)
    print(f"Unused methods: none beyond the {len(accepted)} accepted in devkit.toml. Modules read: {', '.join(compiled)}."
          if compiled else "Unused methods: no module has a compiled class, so nothing was checked.")


if __name__ == "__main__":
    main()
