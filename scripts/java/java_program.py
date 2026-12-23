"""What the checks that run a Java program of this directory over a project's modules share: the JDK floor, the
module walk, the java command, the isolated run and the command line of those that judge the classes. Failure and
printable are shared with the checks that run no Java program (audit.py, java_config.py)."""

import os
import re
import shutil
import signal
import subprocess
import sys
from collections.abc import Callable
from pathlib import Path


class Failure(Exception):
    """A check that failed; its message is the ERROR line."""


HERE: Path = Path(__file__).resolve().parent
# Upper bound for one run of a program.
TIMEOUT = 300
MIN_JAVA = 24
# The variables the program's JVM must not read: a class path, an alternate VM, and the five JVM option variables
# (jvm_option_vars of scripts/lib/forced_args.sh; tests/unused_methods_test.sh derives the list from there).
DROPPED_ENV = {
    "CLASSPATH",
    "JDK_ALTERNATE_VM",
    "JAVA_TOOL_OPTIONS",
    "JDK_JAVA_OPTIONS",
    "_JAVA_OPTIONS",
    "OPENJ9_JAVA_OPTIONS",
    "IBM_JAVA_OPTIONS",
}


def check_version(check: str) -> None:
    """Fail unless JAVA_VERSION is a major version the programs support; check names the check in the message."""
    version = os.environ.get("JAVA_VERSION", "")
    # The parent's enforcer holds Maven's JVM to exactly JAVA_VERSION, which says nothing of JAVA: a mavenrc that
    # sets JAVA_HOME makes it another java, and an older one fails in the program. So java is not asked.
    if not re.fullmatch(r"[0-9]+", version):
        raise Failure(f"JAVA_VERSION must be a JDK major version such as 25, got {version!r}.")
    if int(version) < MIN_JAVA:
        raise Failure(
            f"{check} needs JAVA_VERSION {MIN_JAVA} or later, not {version}: "
            "it reads class files with java.lang.classfile, which JDK 24 added."
        )


def printable(text: str) -> str:
    """The text with every non-printable character written as its escape."""
    return "".join(c if c.isprintable() else repr(c)[1:-1] for c in text)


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
        subdirs[:] = [
            name
            for name in subdirs
            if name not in {"node_modules", ".git", "target"}
            and not os.path.lexists(os.path.join(directory, name, ".git"))
        ]
    return sorted(found)


def all_modules(given: list[str]) -> list[str]:
    """The given modules in their order, then the other listed ones; each directory once, by real path."""
    modules, seen = [], set()
    for module in [*given, *listed_modules()]:
        if (real := os.path.realpath(module)) not in seen:
            seen.add(real)
            modules.append(module)
    return modules


def has_file(directory: str, suffix: str, not_this: tuple[str, ...]) -> bool:
    """Whether a file with the suffix, other than those named, lies under the directory."""
    return os.path.isdir(directory) and any(
        name.endswith(suffix) and name not in not_this
        for _, _, names in os.walk(directory, onerror=unreadable)
        for name in names
    )


def compiled_modules(modules: list[str], what: str, not_this: tuple[str, ...]) -> list[str]:
    """The modules with a compiled class; one with sources but none is named as not checked for what. not_this
    holds the stems of the files that do not count (module-info, say)."""
    compiled = []
    for module in modules:
        if has_file(f"{module}/target/classes", ".class", tuple(f"{stem}.class" for stem in not_this)):
            compiled.append(module)
        elif has_file(f"{module}/src/main/java", ".java", tuple(f"{stem}.java" for stem in not_this)):
            print(
                f"Not checked for {what}: module {module} has sources but no compiled class "
                "(<skipMain>, or an output directory other than target/classes?).",
                flush=True,
            )
    return compiled


def java_command(java: str) -> str:
    """The absolute java command: the programs run elsewhere, so a path relative to the project root must be made
    absolute here."""
    if (found := shutil.which(java)) is None:
        raise Failure(f"cannot find the java command {java!r}.")
    return os.path.abspath(found)


def run(java: str, program: str, modules: list[str], name: str, stdin: str | None = None) -> list[str]:
    """The lines the program of this directory prints for the modules, run in a process group of its own that a
    timeout kills whole; name is the program as the messages call it, stdin what it reads, as UTF-8."""
    command = [java, str(HERE / program), *(os.path.abspath(module) for module in modules)]
    env = {key: value for key, value in os.environ.items() if key not in DROPPED_ENV}
    try:
        # cwd is devkit's scripts/java, never the project's: the launcher's default class path is the working directory.
        process = subprocess.Popen(
            command,
            cwd=HERE,
            env=env,
            stdin=subprocess.DEVNULL if stdin is None else subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            start_new_session=True,
        )
    except OSError as exc:
        raise Failure(f"cannot run {java}: {exc}") from exc
    try:
        out, err = process.communicate(None if stdin is None else stdin.encode("utf-8"), timeout=TIMEOUT)
    except subprocess.TimeoutExpired as exc:
        raise Failure(f"{name} did not finish within {TIMEOUT} seconds; it was killed.") from exc
    finally:
        if process.returncode is None:  # timed out, or interrupted
            os.killpg(process.pid, signal.SIGKILL)
            process.communicate()
    if process.returncode != 0:
        said = (
            "\n    ".join(printable(line) for line in err.decode("utf-8", "replace").expandtabs().strip().split("\n"))
            or "nothing"
        )
        raise Failure(f"{name} failed (exit {process.returncode}). It reported:\n    {said}")
    try:
        text = out.decode("utf-8")
    except UnicodeDecodeError as exc:
        raise Failure(f"{name} printed output that is not UTF-8: {exc}") from exc
    return text.removesuffix("\n").split("\n") if text else []


def run_check(
    script: str,
    *,
    check: str,
    what: str,
    not_this: tuple[str, ...],
    find: Callable[[str, list[str]], list[str]],
    fix: str,
    verdict: str,
) -> None:
    """The command line "script [--only] JAVA MODULE..." of a check over the modules' classes: without --only the
    other listed modules are read too. find gives the ERROR lines, which fix follows; what, capitalised, and verdict
    make up the line of a pass; check names the check to the JDK floor, what and not_this are those of
    compiled_modules."""
    args = sys.argv[1:]
    only = args[:1] == ["--only"]
    if not args[only:][1:]:
        print(f"usage: {script} [--only] JAVA MODULE...", file=sys.stderr)
        sys.exit(2)
    java, given = args[only], args[only + 1 :]
    try:
        check_version(check)
        java = java_command(java)
        modules = given if only else all_modules(given)
        compiled = compiled_modules(modules, what, not_this)
        errors = find(java, modules)
    except Failure as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        sys.exit(1)
    if errors:
        print("\n".join(errors), file=sys.stderr)
        print(fix, file=sys.stderr)
        sys.exit(1)
    label = what[0].upper() + what[1:]
    print(
        f"{label}: {verdict}. Modules read: {', '.join(compiled)}."
        if compiled
        else f"{label}: no module has a compiled class, so nothing was checked."
    )
