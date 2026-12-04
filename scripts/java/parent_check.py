#!/usr/bin/env python3
"""Check that the project inherits one of devkit's parent POMs as docs/contract.md requires.

scripts/lib/get_maven.sh runs this before every Maven build: Maven reads the parent only
through the .devkit link, and anything that makes it look a de.vptr.devkit parent up in a
remote repository instead must fail here first. Every failure is one ERROR line on stderr;
exit 14. The root pom must inherit one of devkit's parent POMs; every other project pom that
inherits one gets the same relativePath, version and groupId rules. What else it refuses
is listed in docs/contract.md ("Parent POM").
"""

import functools
import os
import re
import sys
import tomllib
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import NamedTuple, NoReturn

REPO_ROOT: Path = Path(os.environ.get("PROJECT_ROOT", ".")).resolve()
DEVKIT: Path = Path(os.environ.get("DEVKIT", Path(__file__).resolve().parents[2]))
# devkit's parent POMs, each inheriting the one before it; paths inside the devkit checkout.
# Each release runs its own copy of this script, so the table only names that release's own files:
# a missing one is a defective release.
PARENTS = ("java/parent/pom.xml", "java/quarkus/pom.xml", "java/vaadin/pom.xml")
DEVKIT_GROUP = "de.vptr.devkit"
# Properties of the base parent that its derived parents own: a consumer sets neither.
HOOKS = {"devkit.spotbugs.filters", "devkit.pmd.ruleset"}
UPGRADE_HINT = 'see "Upgrading from v0.1.x" in .devkit/README.md'
# Maven merges these lists with the parent's by position unless the consumer appends; what a
# merge drops is the message's tail.
APPEND_LISTS = {
    "maven-compiler-plugin": (
        ("compilerArgs", "annotationProcessorPaths"),
        "drops the inherited -Werror, Error Prone or NullAway.",
    ),
    "spotbugs-maven-plugin": (("plugins",), "its plugin replaces find-sec-bugs."),
}
# The system property that hands find-sec-bugs the JBoss Logging sinks; the parent's value D for it
# must stay in a project's, joined to its own with ':' (find-sec-bugs splits it on File.pathSeparator).
SINKS_KEY = "findsecbugs.injection.customconfigfile.CrlfLogInjectionDetector"
# The parent's property for the packages NullAway checks: a prefix that names none of the sources checks none of them.
NULLAWAY_PACKAGES = "nullaway.annotated.packages"
# The parent's property for the field annotations NullAway excludes: it shares Error Prone's argument with the packages.
NULLAWAY_EXCLUDED = "nullaway.excluded.field.annotations"
# A package prefix: anything else (".", "/etc") names no directory below the sources, never an absolute path.
PACKAGE_PREFIX = re.compile(r"[\w$]+(?:\.[\w$]+)*")
# Sources that hold no class NullAway checks.
IGNORED_JAVA = ("module-info.java", "package-info.java")
# A package-info.java or module-info.java annotation that makes NullAway check code outside the annotated packages.
NULL_MARKED = re.compile(r"@(?:org\.jspecify\.annotations\.)?NullMarked\b")
# A Java block or line comment.
COMMENTS = re.compile(r"/\*.*?\*/|//[^\n]*", re.DOTALL)
# A version Maven compares as a literal: no property, range or list.
PLAIN_VERSION = re.compile(r"[^$\[\](),]+")
# The whitespace XML allows and Java's trim removes; Maven keeps any other (a U+00A0 stays in a <relativePath>).
XML_SPACE = " \t\n\r"
# The elements holding a pom's modules and properties: its own and its profiles', not those of a plugin's configuration.
MODULES = ("{*}modules/{*}module", "{*}profiles/{*}profile/{*}modules/{*}module")
PROPERTIES = ("{*}properties/*", "{*}profiles/{*}profile/{*}properties/*")
EXIT_FAILED = 14


class Failure(Exception):
    """A check that failed; its message is the ERROR line."""


def text(element: ET.Element, path: str) -> str | None:
    """The trimmed text at a '/'-separated child path, in any or no XML namespace."""
    found = element.findtext("/".join(f"{{*}}{tag}" for tag in path.split("/")))
    return (found or "").strip(XML_SPACE) or None


def coordinates(pom: ET.Element) -> tuple[str | None, str | None, str | None]:
    """The pom's groupId, artifactId and version, the first and the last taken from its <parent> when absent."""
    return (
        text(pom, "groupId") or text(pom, "parent/groupId"),
        text(pom, "artifactId"),
        text(pom, "version") or text(pom, "parent/version"),
    )


def elements(pom: ET.Element, paths: tuple[str, ...]) -> list[ET.Element]:
    """The elements at any of the paths, in the paths' order."""
    return [found for path in paths for found in pom.iterfind(path)]


def local_name(element: ET.Element) -> str:
    return element.tag.rsplit("}", 1)[-1]


def shown(path: Path) -> str:
    return str(path.relative_to(REPO_ROOT)) if path.is_relative_to(REPO_ROOT) else str(path)


def resolved(path: Path) -> Path:
    """path.resolve(), a Failure where the file system cannot (a symlink loop raises RuntimeError before 3.13)."""
    try:
        return path.resolve()
    except (OSError, RuntimeError) as exc:
        raise Failure(f"cannot resolve {shown(path)}: {exc}") from exc


@functools.cache
def load(path: Path) -> ET.Element:
    try:
        return ET.parse(path).getroot()
    except (OSError, ET.ParseError) as exc:
        raise Failure(f"cannot read {shown(path)}: {exc}") from exc


def pom_file(directory: Path, written: str) -> Path | None:
    """The pom a <module> or <relativePath> text names from the pom's directory, or None.

    Maven turns a backslash into a slash and appends the text to the directory, even an absolute one; a directory
    means its pom.xml. The file must exist physically (the OS follows symlinks), but Maven continues from the lexically
    normalised path, which is what this returns. A text holding ${ names no file: Maven does not expand a
    <relativePath>, and project_poms refuses such a <module> first.
    """
    if "${" in written:
        return None
    joined = directory / written.replace("\\", "/").lstrip("/")
    try:
        file = joined if joined.is_file() else joined / "pom.xml"
        return Path(os.path.normpath(file)) if file.is_file() else None
    except OSError as exc:
        raise Failure(f"cannot read {shown(joined)}: {exc}") from exc


def parent_pom(path: Path, pom: ET.Element) -> Path | None:
    """The in-project pom the pom's <parent><relativePath> reaches, if it has the parent's coordinates and version.

    Returns the lexical location Maven continues from. None for devkit's own parents (checked elsewhere), an empty
    relativePath, a path that leads nowhere or out of the project, a pom with other coordinates, and a version that
    differs from the one asked for (a literal against a literal: a property or a range may still match).
    """
    parent = pom.find("{*}parent")
    if parent is None or text(parent, "groupId") == DEVKIT_GROUP:
        return None
    element = parent.find("{*}relativePath")
    relative = "../pom.xml" if element is None else (element.text or "").strip(XML_SPACE)
    file = pom_file(path.parent, relative) if relative else None
    if file is None or not resolved(file).is_relative_to(REPO_ROOT):
        return None
    wanted = (text(parent, "groupId"), text(parent, "artifactId"))
    group, artifact, version = coordinates(load(file))
    versions = (text(parent, "version"), version)
    literals = all(v is not None and PLAIN_VERSION.fullmatch(v) for v in versions)
    differs = literals and versions[0] != versions[1]
    return file if None not in wanted and (group, artifact) == wanted and not differs else None


def project_poms(root_pom: Path) -> list[tuple[Path, ET.Element]]:
    """The poms the checks cover, as (location, element): each lexical location a pom is reached at, root first.

    A <module> (profiles included) makes a reactor member, whose <modules> are followed in turn. A
    <parent><relativePath> (default ../pom.xml) reaches a pom with the parent's groupId and artifactId (and its version,
    where both are literals), never one of devkit's parents: it is listed and its own parent followed, but its
    <modules> are not, as Maven does not build them. The walk itself refuses three things: a <module> holding ${, which
    Maven expands and parent_check does not; one pom file named twice as a module, through a symlink; and one parent, as
    a child's <parent> writes its groupId, artifactId and version, at two paths, which Maven reads locally by the first
    only.

    scripts/gate.sh's reactor_poms walks these edges and the <modules> of every pom it reaches, for the push gate's POM
    scope, without the coordinate filter, from physical paths (so a lexical path through a link may reach a pom it does
    not) and reading `\\` as written.
    """
    poms: list[tuple[Path, ET.Element]] = []
    listed: set[Path] = set()
    members: dict[Path, Path] = {}
    parents: dict[tuple[str | None, ...], tuple[Path, Path]] = {}
    pending, queued = [(root_pom, True)], {(root_pom, True)}
    while pending:
        location, member = pending.pop(0)
        element = load(location)
        if location not in listed:
            listed.add(location)
            poms.append((location, element))
        targets = []
        if member:
            key = resolved(location)
            if (first := members.setdefault(key, location)) != location:
                raise Failure(
                    f"{shown(location)} and {shown(first)} are one pom file, {shown(key)}, reached through a "
                    "symlink: when both are built, Maven fails on it, possibly after looking a devkit parent up "
                    "remotely; list the module once, by its real path, and drop the listing through the link."
                )
            written = [(m.text or "").strip(XML_SPACE) for m in elements(element, MODULES)]
            if unexpanded := next((w for w in written if "${" in w), None):
                raise Failure(
                    f"{shown(location)} lists the module {unexpanded}, which Maven expands from the pom's properties "
                    "but parent_check does not, so no pom below it would be checked; name the module's directory "
                    "literally."
                )
            targets += [(pom_file(location.parent, w), True) for w in written]
        if (up := parent_pom(location, element)) is not None:
            asked = tuple(text(element, f"parent/{tag}") for tag in ("groupId", "artifactId", "version"))
            first_up, first_child = parents.setdefault(asked, (up, location))
            if first_up != up:
                gav = ":".join(part or "?" for part in asked)
                alias = f" (the pom file {shown(real)})" if (real := resolved(location)) != location else ""
                raise Failure(
                    f"{shown(location)}{alias} reaches the parent {gav} at {shown(up)}, and {shown(first_child)} at "
                    f"{shown(first_up)}: when both are built, Maven reads it locally by the first of these paths only "
                    f"and looks it up in a repository for the other; point every <relativePath> asking for {gav} at "
                    "one file, by its real path."
                )
            targets.append((up, False))
        for target, member in targets:
            if target is not None and (target, member) not in queued:
                queued.add((target, member))
                pending.append((target, member))
    return poms


def holds_class(name: str) -> bool:
    """Whether a file name is a source that holds a class NullAway checks."""
    return name.endswith(".java") and name not in IGNORED_JAVA


def has_java(directory: Path) -> bool:
    # os.walk follows no symlinked subdirectory: sources reachable only through one are not seen, an accepted gap,
    # as following links could walk without bound.
    return any(holds_class(name) for _, _, names in os.walk(directory) for name in names)


def null_marked(sources: Path) -> bool:
    """Whether NullAway checks code under sources whatever the annotated packages are, through @NullMarked.

    That is a package-info.java declaring it beside a class of its package (it covers that package's classes only), or
    sources/module-info.java declaring it. Comments are removed first; a class-level @NullMarked is not looked for.
    A pom with such code is exempt as a whole: the rule's premise is that NullAway checks some of its code, which it
    then does.
    """
    files = []
    try:
        for directory, _, names in os.walk(sources):
            file = Path(directory) / "package-info.java"
            if "package-info.java" in names and file.is_file() and any(holds_class(n) for n in names):
                files.append(file)
        if (module_info := sources / "module-info.java").is_file():
            files.append(module_info)
        for file in files:
            if NULL_MARKED.search(COMMENTS.sub("", file.read_text(encoding="utf-8", errors="replace"))):
                return True
    except OSError as exc:
        raise Failure(f"cannot read {shown(sources)}: {exc}") from exc
    return False


def property_of(pom: ET.Element, name: str) -> str | None:
    """The trimmed text of the pom's own last <properties><name>, as Maven reads it; '' if empty, None if absent."""
    found = pom.findall(f"{{*}}properties/{{*}}{name}")
    return None if not found else (found[-1].text or "").strip(XML_SPACE)


def pinned_version() -> str:
    """The [devkit] version devkit.toml pins, e.g. "v0.2.0"."""
    path = REPO_ROOT / "devkit.toml"
    try:
        with path.open("rb") as handle:
            version = tomllib.load(handle).get("devkit", {}).get("version")
    except (OSError, ValueError) as exc:  # TOMLDecodeError subclasses ValueError
        raise Failure(f"cannot read {shown(path)}: {exc}") from exc
    if not isinstance(version, str) or not version:
        raise Failure(f"{shown(path)} has no [devkit] version.")
    return version


class Parent(NamedTuple):
    """One of devkit's parent POMs: its path in the checkout, its root element and groupId:artifactId."""

    path: str
    pom: ET.Element
    coordinate: str


def shipped_parents() -> list[Parent]:
    """The parents this devkit checkout ships, in inheritance order, coordinates read from their files."""
    shipped = []
    for entry in PARENTS:
        file = DEVKIT / entry
        if not file.is_file():
            raise Failure(f"devkit's {entry} is missing: a defective devkit release; pin another one.")
        pom = load(file)
        # A derived parent takes its version from its <parent> and needs its own groupId for the coordinate
        # below: an own <version> that differs from the pin makes Maven skip the local file and look the
        # parent up remotely. Checked here, before any coordinate is matched, so the defect is named.
        if shipped and (text(pom, "version") is not None or text(pom, "groupId") is None):
            defect = "declares no <groupId> of its own" if text(pom, "groupId") is None else "declares a <version> of its own"
            raise Failure(f"devkit {pinned_version()}'s {entry} {defect}: a defective devkit release; pin another one.")
        shipped.append(Parent(entry, pom, f"{text(pom, 'groupId')}:{text(pom, 'artifactId')}"))
    return shipped


def check_lists(path: Path, pom: ET.Element, sinks: str, advice: bool = True) -> None:
    """The append and sinks rules for one pom: what a merge with devkit's parent would drop.

    Each message is what is wrong, then, where there is one, the consumer's way out; advice=False leaves the way out off, for
    a parent devkit ships, where the only fix is another release.
    """

    def fail(wrong: str, way_out: str = "") -> NoReturn:
        raise Failure(wrong + way_out if advice else wrong.rstrip("."))

    for plugin in pom.iterfind(".//{*}plugin"):
        artifact = text(plugin, "artifactId")
        names, dropped = APPEND_LISTS.get(artifact, ((), ""))
        for name in names:
            for element in plugin.iterfind(f".//{{*}}{name}"):
                if element.get("combine.self") == "override":
                    fail(
                        f'{shown(path)} sets {artifact} <{name}> with combine.self="override"; '
                        "it drops the parent's list whatever combine.children says",
                        '; drop the override and use combine.children="append".',
                    )
                if element.get("combine.children") != "append":
                    fail(
                        f'{shown(path)} sets {artifact} <{name}> without combine.children="append"; '
                        f"Maven merges it with the parent's by position and {dropped}"
                    )
        if artifact != "spotbugs-maven-plugin":
            continue
        for element in plugin.iterfind(".//{*}configuration"):
            if element.get("combine.self") == "override":
                fail(
                    f'{shown(path)} sets spotbugs-maven-plugin <configuration> with combine.self="override"; '
                    "it drops the parent's whole configuration (find-sec-bugs, its JBoss Logging sinks, the "
                    "baseline)",
                    ", so drop the override.",
                )
        for element in plugin.iterfind(".//{*}systemPropertyVariables"):
            entry = element.find(f"{{*}}{SINKS_KEY}")
            if entry is None and element.get("combine.self") == "override":
                fail(
                    f'{shown(path)} sets spotbugs-maven-plugin <systemPropertyVariables> with combine.self="override" '
                    f"and without <{SINKS_KEY}>, which drops find-sec-bugs' JBoss Logging sinks",
                    f"; drop the override, or keep {sinks} in the ':'-joined value of <{SINKS_KEY}>.",
                )
            if entry is not None and sinks not in (entry.text or "").strip(XML_SPACE).split(":"):
                fail(
                    f"{shown(path)} sets spotbugs-maven-plugin <{SINKS_KEY}> without the parent's {sinks}; "
                    "it replaces the parent's value and drops find-sec-bugs' JBoss Logging sinks",
                    ", so keep that entry in the ':'-joined value.",
                )
        for element in plugin.iterfind(".//{*}jvmArgs"):
            if any(token.startswith(f"-D{SINKS_KEY}=") for token in (element.text or "").split()):
                fail(
                    f"{shown(path)} sets -D{SINKS_KEY} in spotbugs-maven-plugin <jvmArgs>, which the parent's "
                    "<systemPropertyVariables> entry defeats",
                    "; move a sink file into the "
                    f"value of <systemPropertyVariables><{SINKS_KEY}>, joined to the parent's with ':'.",
                )


def inherits(pom: ET.Element, shipped: list[Parent]) -> tuple[ET.Element, Parent] | None:
    """The pom's <parent> and the devkit parent it names, if it names one."""
    parent = pom.find("{*}parent")
    found = None if parent is None else f"{text(parent, 'groupId')}:{text(parent, 'artifactId')}"
    return None if parent is None else next(((parent, e) for e in shipped if e.coordinate == found), None)


def check_nullaway(poms: list[tuple[Path, ET.Element]], shipped: list[Parent]) -> None:
    """NullAway checks the annotated packages and @NullMarked code: each pom with main sources must have some in an
    annotated package, or @NullMarked code.

    Applies to each pom under a devkit parent. Whatever its sources, whitespace in nullaway.annotated.packages or
    nullaway.excluded.field.annotations is refused (Error Prone splits its argument on it), and so is a release
    defining no annotated packages.
    """
    for path, pom in poms:
        chain, seen, step = [], set(), (path, pom)
        while step is not None and (real := resolved(step[0])) not in seen:
            seen.add(real)
            chain.append(step[1])
            step = (up, load(up)) if (up := parent_pom(*step)) is not None else None
        if (reached := next((found[1] for p in chain if (found := inherits(p, shipped)) is not None), None)) is None:
            continue
        above = list(reversed(shipped[: shipped.index(reached) + 1]))
        group = coordinates(pom)[0]
        for name in (NULLAWAY_PACKAGES, NULLAWAY_EXCLUDED):
            value = next((v for p in chain if (v := property_of(p, name)) is not None), None)
            if value is None:
                value = next((v for e in above if (v := property_of(e.pom, name)) is not None), None)
            if value is None:
                if name == NULLAWAY_PACKAGES:
                    raise Failure(
                        f"devkit {pinned_version()}'s parents define no <{name}>: a defective devkit release; "
                        "pin another one."
                    )
                continue
            value = value.replace("${project.groupId}", group or "${project.groupId}")
            if any(c.isspace() for c in value):
                raise Failure(
                    f"{shown(path)}: <{name}> is {value!r}, which holds whitespace: Error Prone splits its argument "
                    "on spaces and reads the rest as its own flags, and an entry holding any other blank names "
                    "nothing; list its entries separated by commas only."
                )
            if name == NULLAWAY_PACKAGES:
                packages = value
        sources = path.parent / "src" / "main" / "java"
        if "${" in packages or not has_java(sources):
            continue
        named = any(
            PACKAGE_PREFIX.fullmatch(p) and has_java(sources.joinpath(*p.split("."))) for p in packages.split(",")
        )
        if not named and not null_marked(sources):
            raise Failure(
                f"{shown(path)}: NullAway's annotated packages ({NULLAWAY_PACKAGES}) are {packages or 'empty'}, but no "
                f"source under {shown(sources)} lies in them, so NullAway checks none of its code; set "
                f"<{NULLAWAY_PACKAGES}> to the package prefix of the code."
            )


def check() -> str:
    """Raise Failure on the first broken rule; return the pass line."""
    # SpotBugs splits its plugin list, and find-sec-bugs its sink files, on the path separator, so in
    # such a path find-sec-bugs would silently not load, while SpotBugs' own detectors still run.
    if os.pathsep in str(REPO_ROOT):
        raise Failure(
            f"the project path {REPO_ROOT} contains '{os.pathsep}', on which SpotBugs splits its plugin "
            "list: find-sec-bugs would silently not load; move the checkout to a path without it."
        )
    # maven-resources-plugin writes ${project.build.directory} unescaped into the PMD ruleset copy's XML.
    if bad := next((c for c in '&<"' if c in str(REPO_ROOT)), None):
        raise Failure(
            f"the project path {REPO_ROOT} contains '{bad}', which the Vaadin parent's filtered PMD ruleset "
            "would carry unescaped into its XML (refused for every project, so a module that adopts the "
            "Vaadin parent later does not break); move the checkout to a path without it."
        )
    # The Java build reads a backslash in it as a path separator: Maven compiles nothing and the gates pass (#253).
    if "\\" in str(REPO_ROOT):
        raise Failure(
            f"the project path {REPO_ROOT} contains '\\', which the Java build reads as a path separator: "
            "it would compile nothing and run no test, and still pass; move the checkout to a path without it."
        )
    shipped = shipped_parents()
    base = shipped[0]
    poms = project_poms(REPO_ROOT / "pom.xml")

    def check_parent(path: Path, pom: ET.Element, parent: ET.Element, entry: Parent) -> str:
        """The rules for a pom that inherits one of devkit's parents; return the pin."""
        target = REPO_ROOT / ".devkit" / entry.path
        required = os.path.relpath(target, path.parent)
        # Maven continues from the lexical path, but the file system follows a link: from a directory where the two part
        # ways, no relativePath reaches the parent.
        if resolved(path.parent / required) != resolved(target):
            raise Failure(
                f"{shown(path)} lies in or below a symlinked directory: from there {required}, the path to "
                f"{entry.coordinate}, leads elsewhere once the link is followed, so Maven cannot resolve it; reach the "
                "pom only by its real path (list it, or point the <relativePath> at it, by that path), or make its "
                "directory a real one."
            )
        relative_path = text(parent, "relativePath")
        if relative_path != required:
            raise Failure(
                f"{shown(path)}'s <parent><relativePath> must be {required}, not {relative_path or 'empty or absent'}; "
                f"any other path makes Maven look {entry.coordinate} up in remote repositories."
            )
        pin = pinned_version()
        expected = pin.removeprefix("v")
        found = text(parent, "version")
        if found != expected:
            raise Failure(
                f"{shown(path)} inherits {entry.coordinate} {found}, but devkit.toml pins {pin}; "
                f"set <parent><version>{expected}</version>."
            )
        if text(pom, "groupId") is None:
            code = "the project's" if path.parent == REPO_ROOT else "its"
            raise Failure(
                f"{shown(path)} has no <groupId> of its own: it would inherit devkit's, for its artifacts and for "
                f"NullAway's annotated packages, which would then check none of {code} code."
            )
        return pin

    def check_release(pin: str) -> None:
        """Each shipped parent carries the pinned version and inherits the one before it."""
        expected = pin.removeprefix("v")
        if text(base.pom, "version") != expected:
            raise Failure(
                f"devkit {pin}'s parent POM declares version {text(base.pom, 'version')}: the pinned tag does "
                "not match its parent POM, which makes it a defective devkit release; pin another one."
            )
        for above, entry in zip(shipped, shipped[1:]):
            parent = entry.pom.find("{*}parent")
            wanted = os.path.relpath(DEVKIT / above.path, (DEVKIT / entry.path).parent)
            if parent is None or (
                f"{text(parent, 'groupId')}:{text(parent, 'artifactId')}",
                text(parent, "version"),
                text(parent, "relativePath"),
            ) != (above.coordinate, expected, wanted):
                raise Failure(
                    f"devkit {pin}'s {entry.path} does not inherit {above.coordinate} {expected} through "
                    f"{wanted}: a defective devkit release; pin another one."
                )

    for path, pom in poms:
        parent = pom.find("{*}parent")
        if parent is not None and text(parent, "groupId") == DEVKIT_GROUP and inherits(pom, shipped) is None:
            raise Failure(
                f"{shown(path)}'s <parent> names {DEVKIT_GROUP}:{text(parent, 'artifactId')}, which is none of "
                "devkit's parents; Maven would look it up remotely."
            )
    if (root_inherited := inherits(poms[0][1], shipped)) is None:
        names = [shipped[0].coordinate] + [e.coordinate.split(":")[1] for e in shipped[1:]]
        listed = f"{', '.join(names[:-1])} or {names[-1]}"
        raise Failure(
            f"pom.xml does not inherit a devkit parent ({listed}), which devkit requires since v0.2.0; {UPGRADE_HINT}."
        )
    root_parent = root_inherited[0]
    check_release(pinned_version())
    pin = check_parent(*poms[0], *root_inherited)
    deepest = shipped.index(root_inherited[1])
    for path, pom in poms[1:]:
        if (found := inherits(pom, shipped)) is not None:
            check_parent(path, pom, *found)
            deepest = max(deepest, shipped.index(found[1]))

    # The chains of the parents the project inherits are prefixes of the table: the union is the longest.
    owned = {
        local_name(p)
        for entry in shipped[: deepest + 1]
        for p in entry.pom.iterfind("{*}properties/*")
        if local_name(p).endswith(".version")
    }
    sinks = None
    for plugin in base.pom.iterfind(".//{*}plugin"):
        if text(plugin, "artifactId") == "spotbugs-maven-plugin":
            sinks = sinks or text(plugin, f"configuration/systemPropertyVariables/{SINKS_KEY}")
    if sinks is None:
        raise Failure(f"the parent POM has no spotbugs-maven-plugin <{SINKS_KEY}>: a defective devkit release.")
    for path, pom in poms:
        for prop in elements(pom, PROPERTIES):
            if local_name(prop) in owned:
                raise Failure(
                    f"partial migration: remove <{local_name(prop)}> from {shown(path)}; the parent owns it."
                )
            if local_name(prop) in HOOKS:
                raise Failure(
                    f"<{local_name(prop)}> in {shown(path)} is a hook of devkit's derived parents, "
                    "not an override point; remove it."
                )
        check_lists(path, pom, sinks)
    for entry in shipped[1:]:
        try:
            check_lists(DEVKIT / entry.path, entry.pom, sinks, advice=False)
        except Failure as exc:
            raise Failure(f"{exc}; devkit's own {entry.path}: a defective devkit release; pin another one.") from exc
    check_nullaway(poms, shipped)
    return f"devkit parent version check passed. ({text(root_parent, 'version')} == {pin})"


def main() -> None:
    try:
        print(check())
    except Failure as exc:
        print("ERROR: " + "".join(c if c.isprintable() else repr(c)[1:-1] for c in str(exc)), file=sys.stderr)
        sys.exit(EXIT_FAILED)


if __name__ == "__main__":
    main()
