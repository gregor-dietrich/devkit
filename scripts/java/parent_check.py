#!/usr/bin/env python3
"""Check that the project inherits one of devkit's parent POMs as docs/contract.md requires.

scripts/lib/get_maven.sh runs this before every Maven build: Maven reads the parent only
through the .devkit link, and anything that makes it look a de.vptr.devkit parent up in a
remote repository instead must fail here first. Every failure is one ERROR line on stderr;
exit 14. The root pom must inherit one of devkit's parent POMs; every other project pom that
inherits one gets the same relativePath, version and groupId rules. A pom is read as Maven reads
it: a namespace prefix is part of the tag's name, a DOCTYPE is refused (Maven applies none of its
entities or attribute defaults), and so is a <module> or <relativePath> climbing above /.
project_poms walks every <parent> edge Maven reads locally, and every one whose range it cannot
compare, those that leave the project and those that come back into it included, and gives each pom
walked the parent-read rules: its <parent> goes into one map of the paths a parent is asked at, a
"cannot tell" range is checked for both of Maven's outcomes, and a <parent> that asks for a pom that
the project holds, and that Maven does not read there (so it looks it up in a repository, whose copy
parent_check cannot read), is refused (check_parent_reads). Only the project's own poms get the
content rules; a pom on a chain that passed through one outside the project may not inherit a devkit
parent. What else it refuses is listed in docs/contract.md ("Parent POM").
"""

import contextlib
import functools
import html.entities
import itertools
import os
import re
import stat
import sys
import tomllib
import xml.etree.ElementTree as ET
import xml.parsers.expat
from collections.abc import Iterator
from pathlib import Path
from typing import NamedTuple, NoReturn

REPO_ROOT: Path = Path(os.environ.get("PROJECT_ROOT", ".")).resolve()
DEVKIT: Path = Path(os.environ.get("DEVKIT", Path(__file__).resolve().parents[2]))
# devkit's parent POMs, each inheriting the one before it; paths inside the devkit checkout.
# Each release runs its own copy of this script, so the table only names that release's own files:
# a missing one is a defective release.
PARENTS = ("java/parent/pom.xml", "java/quarkus/pom.xml", "java/vaadin/pom.xml")
QUARKUS, VAADIN = 1, 2  # their places in PARENTS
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
# The parent's property for the packages NullAway checks, which a release must define.
NULLAWAY_PACKAGES = "nullaway.annotated.packages"
# The parent's property for the field annotations NullAway excludes: it shares Error Prone's argument with the packages.
NULLAWAY_EXCLUDED = "nullaway.excluded.field.annotations"
# What is wrong with whitespace in a NullAway value, after the message's subject.
WHITESPACE = (
    "which holds whitespace: Error Prone splits its argument on spaces and reads the rest as its own flags, and an "
    "entry holding any other blank names nothing; list its entries separated by commas only."
)
# A version of dotted integers, and one interval of a version range: its brackets, bounds and the comma between them.
DOTTED = re.compile(r"\d+(?:\.\d+)*")
# ASCII only: \s must not match what Java's trim keeps (a U+00A0 stays in a bound, which dotted() cannot read).
INTERVAL = re.compile(r"([\[(])\s*([^,\[\]()\s]*)\s*(?:(,)\s*([^,\[\]()\s]*)\s*)?([\])])", re.ASCII)
# The whitespace XML allows and Java's trim removes; Maven keeps any other (a U+00A0 stays in a <relativePath>).
XML_SPACE = " \t\n\r"
# The elements holding a pom's modules and properties: its own and its profiles', not those of a plugin's configuration.
MODULES = ("modules/module", "profiles/profile/modules/module")
PROPERTIES = ("properties/*", "profiles/profile/properties/*")
PLUGIN_LISTS = tuple(
    f"{p}build/{q}plugins/plugin" for p in ("", "profiles/profile/") for q in ("", "pluginManagement/")
)


class PluginRule(NamedTuple):
    """What a project pom may not set of one plugin. plugin: its (groupId, artifactId); why: the message's reason,
    {kind} standing for the element found; refused: each kind of element refused, with the paths below the <plugin>
    where it is found; inheritors: the rule holds only for a pom that inherits a devkit parent, directly or through
    project poms."""

    plugin: tuple[str, str]
    why: str
    refused: tuple[tuple[str, tuple[str, ...]], ...]
    inheritors: bool = False


VERSION = ("version", ("version",))
CONFIGURATION = ("configuration", ("configuration", "executions/execution/configuration"))
# A bare declaration of each stays allowed.
PLUGIN_RULES = (
    PluginRule(
        ("org.apache.maven.plugins", "maven-help-plugin"),
        "make audit reads the effective POM this plugin writes, and a project's <{kind}> for it would change what it "
        "writes",
        (CONFIGURATION, ("dependencies", ("dependencies",))),
    ),
    PluginRule(
        ("org.cyclonedx", "cyclonedx-maven-plugin"),
        "make audit reads the SBOM this plugin writes, and a project's <{kind}> for it would change what it writes",
        (VERSION, CONFIGURATION, ("dependencies", ("dependencies",))),
    ),
    PluginRule(
        ("org.codehaus.mojo", "flatten-maven-plugin"),
        "devkit's parent configures the pom this plugin publishes, and a project's <{kind}> would change that",
        (VERSION, CONFIGURATION, ("executions", ("executions",))),
        inheritors=True,
    ),
)
# The platforms' plugins, whose version devkit's Quarkus and Vaadin parents set: the parent's place in PARENTS, its
# name, the coordinate it pins, and a groupId the same plugin is also written with, whose version it does not set.
PLATFORM_PLUGINS = (
    (QUARKUS, "Quarkus", ("io.quarkus.platform", "quarkus-maven-plugin"), "io.quarkus"),
    (VAADIN, "Vaadin", ("com.vaadin", "vaadin-maven-plugin"), None),
)
# The platform's other two properties, which no devkit parent defines, each with the literal that replaces it.
PLATFORM_NAMES = {"quarkus.platform.group-id": "io.quarkus.platform", "quarkus.platform.artifact-id": "quarkus-bom"}
# The <dependency> elements that may import a BOM: the pom's own and its profiles'.
MANAGED = tuple(f"{p}dependencyManagement/dependencies/dependency" for p in ("", "profiles/profile/"))
# The platform's own BOM, which devkit's Quarkus parent imports, under the groupIds an import of it is refused at.
QUARKUS_BOMS = (("io.quarkus.platform", "quarkus-bom"), ("io.quarkus", "quarkus-bom"))
# The HTML entities Maven's reader (plexus-utils' MXParser) resolves besides the five XML predefines, which expat has:
# declared to expat as a foreign DTD, each as the character reference it stands for.
HTML_ENTITIES = "".join(
    f'<!ENTITY {name} "&#{code};">'
    for name, code in html.entities.name2codepoint.items()
    if name not in ("amp", "lt", "gt", "quot")
).encode()
# expat's code for an entity used in a standalone="yes" pom, whose declarations live in the foreign DTD.
EXPAT_ENTITY_IN_PE = xml.parsers.expat.errors.codes[xml.parsers.expat.errors.XML_ERROR_ENTITY_DECLARED_IN_PE]
EXIT_FAILED = 14


class Failure(Exception):
    """A check that failed; its message is the ERROR line: what is wrong, then the way out for a pom the consumer owns,
    which a pom on a chain outside the project replaces (chain_failures)."""

    def __init__(self, wrong: str, fix: str = "") -> None:
        super().__init__(wrong + fix)
        self.wrong = wrong


class Origin(NamedTuple):
    """Where a chain began: the project pom whose <parent> first left the project, the groupId:artifactId:version that
    <parent> asks for, and the first pom outside the project its <relativePath> reaches."""

    project: Path
    gav: str
    first: Path


class Skipped(NamedTuple):
    """Why Maven does not read a pom as the parent asked for; unclear: parent_check cannot tell whether it does;
    mismatch: the groupId or artifactId differs as written, which no version of the pom's can clear."""

    reason: str
    unclear: bool = False
    mismatch: bool = False


class Read(NamedTuple):
    """One non-devkit <parent> of a pom walked, what its <relativePath> reaches and whether that lies in the project."""

    location: Path
    origin: Origin | None
    asked: tuple[str | None, ...]
    gav: str
    relative: str
    file: Path | None
    reached: ET.Element | None
    skipped: Skipped | None
    in_project: bool


@contextlib.contextmanager
def chain_failures(origin: Origin, pom: Path) -> Iterator[None]:
    """Give a Failure raised while reading pom, on the chain that origin began, what a consumer needs: whose
    <relativePath> leads there and the one way out, which is the origin project pom's: the pom itself may not be
    theirs."""
    try:
        yield
    except Failure as exc:
        later = "" if pom == origin.first else f", and a <relativePath> on the chain reaches {shown(pom)}"
        raise Failure(
            f"{shown(origin.project)}'s <relativePath> for its parent {origin.gav} reaches {shown(origin.first)}, "
            f"outside the project{later}: {exc.wrong}; fix that pom, or point {shown(origin.project)}'s <relativePath> "
            "at a pom in the project."
        ) from exc


def guard(origin: Origin | None, pom: Path) -> contextlib.AbstractContextManager[None]:
    """chain_failures for a pom on a chain, nothing for a project pom, whose failures name the way out themselves."""
    return contextlib.nullcontext() if origin is None else chain_failures(origin, pom)


def described(location: Path, origin: Origin | None, real: Path | None = None) -> str:
    """The pom's path, with the pom file it is (real) and the project pom whose <relativePath> starts its chain for a
    pom on a chain."""
    notes = ([] if real is None else [f"the pom file {shown(real)}"]) + (
        [] if origin is None else [f"on the chain from {shown(origin.project)}'s <relativePath>"]
    )
    return f"{shown(location)} ({', '.join(notes)})" if notes else shown(location)


def text(element: ET.Element, path: str) -> str | None:
    """raw()'s text, None for an empty element too."""
    return raw(element, path) or None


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
    """The pom's root element, its tags as written: expat without namespace processing, so a prefix stays part of the
    name as in Maven (`x:relativePath` is no `<relativePath>`) and `xmlns` is a plain attribute. A DOCTYPE is refused:
    Maven applies none of its entities or attribute defaults, ElementTree does. The HTML entities Maven's reader
    resolves are declared to expat (HTML_ENTITIES) and an undefined one is refused; a `standalone="yes"` pom that uses
    one is refused too, an over-refusal. Known difference: expat drops an undefined entity in an attribute value without
    a call, where Maven fails to parse the pom, so it runs nothing and looks nothing up."""

    def refuse(*_: object) -> NoReturn:
        raise Failure(
            f"{shown(path)} declares a DOCTYPE, whose entities and attribute defaults Maven does not apply",
            "; remove it.",
        )

    def undefined(name: str, _: bool) -> NoReturn:
        raise Failure(f"cannot read {shown(path)}: the entity &{name}; is undefined")

    def declare(context: str | None, _base: str | None, _system_id: str | None, _public_id: str | None) -> int:
        parser.ExternalEntityParserCreate(context).Parse(HTML_ENTITIES, True)
        return 1

    builder = ET.TreeBuilder()
    parser = xml.parsers.expat.ParserCreate()
    parser.buffer_text = True
    parser.StartElementHandler = builder.start
    parser.EndElementHandler = builder.end
    parser.CharacterDataHandler = builder.data
    parser.StartDoctypeDeclHandler = refuse
    parser.UseForeignDTD(True)
    parser.SetParamEntityParsing(xml.parsers.expat.XML_PARAM_ENTITY_PARSING_ALWAYS)
    parser.ExternalEntityRefHandler = declare
    parser.SkippedEntityHandler = undefined
    try:
        parser.Parse(path.read_bytes(), True)
        return builder.close()
    # LookupError: an unknown encoding=; ValueError: one expat cannot decode (multi-byte, such as Shift_JIS)
    except (OSError, xml.parsers.expat.ExpatError, LookupError, ValueError) as exc:
        # expat reports the entity of a standalone="yes" pom as declared in a parameter entity
        if isinstance(exc, xml.parsers.expat.ExpatError) and exc.code == EXPAT_ENTITY_IN_PE:
            raise Failure(
                f'cannot read {shown(path)}: it declares standalone="yes" and uses an entity, which parent_check '
                "cannot resolve there (Maven does)",
                '; drop standalone="yes" or write the character itself.',
            ) from exc
        raise Failure(f"cannot read {shown(path)}: {exc}") from exc


def is_file(name: str) -> bool:
    """Whether the text names a regular file as the OS reads it, a '.' segment after a file included (ENOTDIR); any
    other OSError is the caller's."""
    try:
        return stat.S_ISREG(os.stat(name).st_mode)
    except (FileNotFoundError, NotADirectoryError):
        return False


def pom_file(directory: Path, written: str) -> Path | None:
    """The pom a <module> or <relativePath> text names from the pom's directory, or None.

    Maven turns a backslash into a slash and appends the text to the directory, even an absolute one; a directory
    means its pom.xml. The file must exist physically (the OS follows symlinks), tested on the joined text as Java's
    File does, a trailing / dropped and a . kept (pathlib would drop it: p/pom.xml/. reaches no pom), as
    scripts/gate.sh's resolve_pom; Maven continues from the lexically normalised path, which is what this returns. A
    text holding ${ is read literally: Maven does not expand a <relativePath>, and project_poms refuses such a
    <module> first. A text whose .. segments climb above / is a Failure: Maven resolves a <relativePath> there as the
    file system does, but keeps the extra .. in a <module>'s path, so the pom is met at a second path, and either
    depends on the checkout's depth. So is a text the file system encoding cannot encode.
    """
    text_path = written.replace("\\", "/").lstrip("/")
    depth = len(directory.parts) - 1
    for segment in text_path.split("/"):
        depth += -1 if segment == ".." else segment not in ("", ".")
        if depth < 0:
            raise Failure(
                f"the path {written} from {shown(directory)} climbs above /, which depends on the checkout's depth",
                "; remove the extra '..' segments.",
            )
    joined = f"{directory}/{text_path}".rstrip("/")
    try:
        file = joined if is_file(joined) else f"{joined}/pom.xml"
        return Path(os.path.normpath(file)) if is_file(file) else None
    except (OSError, ValueError) as exc:  # ValueError: a name the file system encoding cannot encode
        raise Failure(f"cannot read {shown(Path(joined))}: {exc}") from exc


def raw(element: ET.Element, path: str) -> str | None:
    """The trimmed text at a '/'-separated child path, its tags as written (a prefixed tag is another tag); '' for a
    present but empty element, None for an absent one."""
    found = element.find(path)
    return None if found is None else (found.text or "").strip(XML_SPACE)


def dotted(version: str) -> tuple[int, ...] | None:
    """A version of dotted integers as a tuple with its trailing zeros dropped (1.0 is 1), else None."""
    if not DOTTED.fullmatch(version):
        return None
    try:
        numbers = [int(part) for part in version.split(".")]
    except ValueError:  # past Python's limit on digits in an int
        return None
    while numbers and numbers[-1] == 0:
        numbers.pop()
    return tuple(numbers)


def in_range(spec: str, version: str) -> bool | None:
    """Whether the version range spec, one interval ([1,2), (,2], [1,)) or [v], contains the version; None where
    parent_check cannot tell: several intervals, or a bound or the version that is no dotted integers."""
    if (found := INTERVAL.fullmatch(spec)) is None:
        return None
    opening, low, comma, high, closing = found.groups()
    wanted, lower, upper = dotted(version), dotted(low), dotted(high or "")
    if wanted is None or (low and lower is None) or (high and upper is None):
        return None
    if not comma:
        return None if opening + closing != "[]" or lower is None else lower == wanted
    return (lower is None or wanted > lower or (opening == "[" and wanted == lower)) and (
        upper is None or wanted < upper or (closing == "]" and wanted == upper)
    )


def relative_path(parent: ET.Element) -> str:
    """The text of a <parent>'s <relativePath>, ../pom.xml when it has none."""
    element = parent.find("relativePath")
    return "../pom.xml" if element is None else (element.text or "").strip(XML_SPACE)


def inside(file: Path) -> bool:
    """Whether the pom file, as the file system resolves it, lies in the project."""
    return resolved(file).is_relative_to(REPO_ROOT)


def parent_file(path: Path, pom: ET.Element) -> Path | None:
    """The pom file the pom's <parent><relativePath> reaches, in the project or not, whatever it holds.

    Returns the lexical location Maven continues from. None for devkit's own parents (checked elsewhere), an empty
    relativePath and a path that leads nowhere.
    """
    parent = pom.find("parent")
    if parent is None or text(parent, "groupId") == DEVKIT_GROUP:
        return None
    relative = relative_path(parent)
    return pom_file(path.parent, relative) if relative else None


def held(pom: ET.Element, tag: str) -> str | None:
    """The pom's own groupId or version as written, an empty one included, else its <parent>'s."""
    return found if (found := raw(pom, tag)) is not None else raw(pom, f"parent/{tag}")


def own_names(pom: ET.Element) -> tuple[str | None, str | None]:
    """The groupId (held) and artifactId a pom is compared by, as written."""
    return held(pom, "groupId"), raw(pom, "artifactId")


def skipped_because(parent: ET.Element, candidate: ET.Element) -> Skipped | None:
    """Why Maven does not read the candidate pom as what the <parent> asks for, None when it does.

    Maven compares the asked groupId, artifactId and version with the candidate's own, as written: an empty <groupId/>
    or <version/> counts as written, and only an absent one is the candidate's <parent>'s. The version must be equal as
    text (so ${revision} asked of a candidate holding ${revision} is read locally), or a range that contains the
    candidate's. Where parent_check cannot compare a range, the Skipped is unclear: whether Maven reads the pom there is
    unknown, so both outcomes are checked (project_poms follows it and enters it in the map of paths a parent is asked
    at; check_parent_reads refuses it where a project pom holds the coordinates or the pom itself lies in the project).
    """

    def shown_as(value: str | None) -> str:
        return "absent" if value is None else value or "empty"

    asked = {tag: raw(parent, tag) for tag in ("groupId", "artifactId", "version")}
    group, artifact = own_names(candidate)
    own = {"groupId": group, "artifactId": artifact, "version": held(candidate, "version")}
    names = (asked["groupId"], asked["artifactId"])
    if None in names or names != (group, artifact):
        return Skipped(
            f"Maven does not read it there (it is {shown_as(own['groupId'])}:{shown_as(own['artifactId'])}, "
            f"not the asked {shown_as(asked['groupId'])}:{shown_as(asked['artifactId'])})",
            mismatch=True,
        )
    wanted, version = asked["version"], own["version"]
    if wanted is None or version is None or wanted == version:  # Maven compares no version that either side lacks
        return None
    if wanted.startswith(("[", "(")):
        contained = in_range(wanted, version)
        if contained is None:
            return Skipped(
                f"parent_check cannot tell whether Maven reads it there (it compares no range like {wanted} with "
                f"the version {shown_as(version)})",
                unclear=True,
            )
        if contained:
            return None
        return Skipped(f"Maven does not read it there (its version {version} is outside {wanted})")
    return Skipped(
        f"Maven does not read it there (its version is {shown_as(version)}, not the asked {shown_as(wanted)})"
    )


def parent_pom(path: Path, pom: ET.Element) -> Path | None:
    """The pom in the project that Maven reads as the pom's parent, or None: parent_file's, when it lies in the project
    and skipped_because finds no reason for Maven to look the parent up in a repository instead. What Maven skips is
    not followed (check_parent_reads refuses it where it matters). An unclear Skipped counts as not read here, unlike in
    project_poms: that is safe because check() runs check_parent_reads, which refuses every in-project unclear read,
    before the callers of reached_parent."""
    file = parent_file(path, pom)
    parent = pom.find("parent")
    if file is None or parent is None or not inside(file):
        return None
    return file if skipped_because(parent, load(file)) is None else None


def project_poms(root_pom: Path) -> tuple[list[tuple[Path, ET.Element]], list[Read]]:
    """The project's poms, as (location, element), each lexical location a pom is reached at, root first; and the
    non-devkit <parent> of every pom walked (Read), for check_parent_reads.

    A project pom is the root, a <module> (profiles included) of one, whose <modules> are followed in turn, and a pom
    that a project pom's <parent><relativePath> (default ../pom.xml) reaches and Maven reads as the parent (the same
    groupId and artifactId, and the same version as text or within the asked range, never one of devkit's parents; one
    reached with a range skipped_because cannot compare counts as read here, and check_parent_reads refuses it where a
    project pom holds the coordinates), as long as no pom outside the project lies between: its own parent is followed,
    its <modules> are not, as Maven does not build them. A pom Maven skips is not followed (one whose range
    parent_check cannot compare is); check_parent_reads refuses it where it matters.

    A chain pom is any pom, in the project or not, that Maven reads as a parent, or reaches with a range parent_check
    cannot compare, along a chain that has passed through one outside the project (its Origin). It is walked, and
    returned in no list of poms, so the content rules skip it, but it gets the parent-read rules like every pom walked:
    its <parent> goes into the map below, and it may not inherit a devkit parent, which parent_check cannot tell from
    the project's copy.

    The walk refuses a <module> holding ${, which Maven expands and parent_check does not; one pom file named twice as
    a module, through a symlink; and one parent, as a child's <parent> writes its groupId, artifactId and version, at
    two paths (in the project or not), which Maven reads locally by the first only, if at all. pom_file and load
    refuse what they cannot read as Maven does, with a way out the origin project pom owns where the pom is a chain
    pom.

    scripts/gate.sh's reactor_poms walks these edges and the <modules> of every pom it reaches, for the push gate's POM
    scope, without the coordinate filter, from physical paths (so a lexical path through a link may reach a pom it does
    not).
    """
    poms: list[tuple[Path, ET.Element]] = []
    reads: list[Read] = []
    listed: set[Path] = set()
    members: dict[Path, Path] = {}
    parents: dict[tuple[str | None, ...], tuple[Path, Path, Origin | None, bool]] = {}
    pending: list[tuple[Path, bool, Origin | None]] = [(root_pom, True, None)]
    queued = {(root_pom, True, False)}
    while pending:
        location, member, origin = pending.pop(0)
        element = load(location)
        if origin is None and location not in listed:
            listed.add(location)
            poms.append((location, element))
        targets: list[tuple[Path | None, bool, Origin | None]] = []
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
            targets += [(pom_file(location.parent, w), True, None) for w in written]
        if (parent := element.find("parent")) is not None and text(parent, "groupId") == DEVKIT_GROUP:
            if origin is not None:
                raise inherits_devkit(origin, location)
        elif parent is not None:
            asked = tuple(text(parent, tag) for tag in ("groupId", "artifactId", "version"))
            gav = ":".join(part or "?" for part in asked)
            relative = relative_path(parent)
            with guard(origin, location):
                file = parent_file(location, element)
                in_project = file is not None and inside(file)
            # the first pom outside the project that a project pom's <relativePath> reaches begins a chain
            chain = Origin(location, gav, file) if origin is None and file is not None and not in_project else origin
            reached = None
            if file is not None:
                with guard(chain, file):
                    reached = load(file)
            skipped = skipped_because(parent, reached) if reached is not None else None
            if None not in asked[:2]:
                reads.append(Read(location, origin, asked, gav, relative, file, reached, skipped, in_project))
            if file is not None and (skipped is None or skipped.unclear):
                unclear = skipped is not None
                first_up, first_child, first_origin, first_unclear = parents.setdefault(
                    asked, (file, location, origin, unclear)
                )
                if first_up != file:
                    only = "of these paths only, if at all," if unclear or first_unclear else "of these paths only"
                    real = resolved(location)
                    raise Failure(
                        f"{described(location, origin, real if real != location else None)} reaches the parent {gav} "
                        f"at {shown(file)}, and {described(first_child, first_origin)} at {shown(first_up)}: when both "
                        "are built, Maven "
                        f"reads it locally by the first {only} and looks it up in a repository for the "
                        f"other; point every <relativePath> asking for {gav} at one file, by its real path."
                    )
                targets.append((file, False, chain))
        for target, target_member, target_chain in targets:
            if target is not None and (entry := (target, target_member, target_chain is not None)) not in queued:
                queued.add(entry)
                pending.append((target, target_member, target_chain))
    return poms, reads


def inherits_devkit(origin: Origin, pom: Path) -> Failure:
    """The refusal of a chain pom whose <parent> names devkit's: Maven, if it reads the pom at all, reads devkit's
    parent from the copy beside it, which parent_check cannot tell from the project's, and a chain that comes back
    into the project is refused too, even where the pom it comes back to reads devkit's parent from the project's own
    .devkit: an over-refusal."""
    inheritor = "which" if pom == origin.first else f"and {shown(pom)}, which a <relativePath> on the chain reaches,"
    return Failure(
        f"{shown(origin.project)}'s <relativePath> for its parent {origin.gav} reaches {shown(origin.first)}, "
        "outside the project, "
        f"{inheritor} inherits a devkit parent: parent_check reads no pom outside the project for the rules on a "
        "project pom's content and cannot tell which devkit copy Maven reads through one, so it refuses every such "
        "chain, one that comes back into the project included; inherit devkit's parent through the project's own "
        ".devkit/java/parent/pom.xml, with no pom outside the project in between."
    )


def holds(pom: ET.Element, group: str | None, artifact: str | None) -> bool:
    """Whether the pom is the one that the groupId and artifactId name: its own artifactId, and its groupId as
    coordinates() reads it, or an empty <groupId/>, which Maven reads as another group and so skips the pom.

    A groupId or artifactId written with ${ is compared by Maven as text, so the pom is skipped, and it may stand for
    anything: it holds when the other coordinate matches (literally; a groupId that is empty or holds ${ as well
    counts as matching).
    """
    own_group, own_artifact = coordinates(pom)[0] or "", text(pom, "artifactId") or ""
    group_matches = own_group == group or "${" in own_group or raw(pom, "groupId") == ""
    return (own_artifact == artifact or "${" in own_artifact) and group_matches


def stands_for(wanted: tuple[str, str], found: tuple[str, str]) -> bool:
    """Whether the found (groupId, artifactId) is the wanted one; one written with ${ may stand for it, and counts."""
    return all(expected == got or "${" in got for expected, got in zip(wanted, found, strict=True))


def is_plugin(plugin: ET.Element, wanted: tuple[str, str]) -> bool:
    """Whether the <plugin> is the wanted (groupId, artifactId) as Maven reads it: its groupId, org.apache.maven.plugins
    when absent, and its artifactId, trimmed; stands_for says what a coordinate written with ${ counts as."""
    group = raw(plugin, "groupId")
    group = "org.apache.maven.plugins" if group is None else group
    return stands_for(wanted, (group, raw(plugin, "artifactId") or ""))


def if_another(kind: str, *coordinate: str | None) -> str:
    """What a refusal adds, inside its closing parenthesis, for a coordinate written with ${: stands_for counts it as
    the refused one, and it may be another plugin or BOM (kind)."""
    return (
        f"; if it is another {kind}, write its coordinates literally"
        if any("${" in (c or "") for c in coordinate)
        else ""
    )


def check_plugins(path: Path, pom: ET.Element, inheritor: bool) -> None:
    """Refuse what PLUGIN_RULES name in the project pom, its profiles and pluginManagement included. inheritor: whether
    this pom inherits a devkit parent."""
    for rule in PLUGIN_RULES:
        if rule.inheritors and not inheritor:
            continue
        for kind, tags in rule.refused:
            for plugin in elements(pom, PLUGIN_LISTS):
                if is_plugin(plugin, rule.plugin) and any(plugin.find(tag) is not None for tag in tags):
                    raise Failure(
                        f"{shown(path)} sets the <{kind}> of {':'.join(rule.plugin)}: "
                        f"{rule.why.format(kind=kind)}; remove the <{kind}> (a bare declaration stays allowed"
                        f"{if_another('plugin', raw(plugin, 'groupId'), raw(plugin, 'artifactId'))})."
                    )


def check_platform_plugins(path: Path, pom: ET.Element, deepest: int, reached: int | None) -> None:
    """Refuse a declaration of a platform's plugin, in profiles and pluginManagement too, that no devkit parent would
    pin, once a project pom inherits the platform's parent or one below it (deepest). reached: the place in PARENTS of
    the devkit parent this pom inherits, or None. A pom that inherits the platform's may only declare the pinned
    coordinate without a <version>; a pom on a devkit parent above it may not declare the plugin; a pom on no devkit
    parent may declare it without a <version>, since its own parent may manage one, which parent_check cannot read."""
    for level, name, pinned, alias in PLATFORM_PLUGINS:
        if deepest < level:
            continue
        for plugin in elements(pom, PLUGIN_LISTS):
            aliased = alias is not None and raw(plugin, "groupId") == alias and is_plugin(plugin, (alias, pinned[1]))
            if not (aliased or is_plugin(plugin, pinned)):
                continue
            versioned = plugin.find("version") is not None
            written = f"{raw(plugin, 'groupId')}:{raw(plugin, 'artifactId')}"
            moves = f"devkit's {name} parent sets {pinned[1]}'s version, which moves with a devkit release"
            tail = if_another("plugin", written)
            if reached is None or reached < level:
                if reached is not None or versioned:
                    raise Failure(
                        f"{shown(path)} declares {written}: {moves}, and this pom does not inherit that parent; "
                        f"remove the declaration (a module that needs the plugin inherits the {name} parent{tail})."
                    )
            elif aliased:
                raise Failure(
                    f"{shown(path)} declares {written}, whose version devkit's {name} parent does not set: "
                    f"it sets that of {':'.join(pinned)}, which moves with a devkit release; write {pinned[0]} as the "
                    f"<groupId>, without a <version>{tail}."
                )
            elif versioned:
                raise Failure(
                    f"{shown(path)} sets the <version> of {written}: {moves}; remove the <version> (a bare declaration "
                    f"stays allowed{tail})."
                )


def check_imports(path: Path, pom: ET.Element, deepest: int) -> None:
    """Refuse a BOM import of the project pom that keeps a platform version apart from the devkit release: once a
    project pom inherits the Quarkus parent, quarkus-bom at any version and another io.quarkus.platform BOM at any but
    ${quarkus.platform.version}; once one inherits the Vaadin parent, any com.vaadin BOM. The two rules on a groupId
    alone take it as written: a project's own ${project.groupId} BOM is none of theirs."""
    for dependency in elements(pom, MANAGED):
        if raw(dependency, "scope") != "import":
            continue
        group, artifact, version = (raw(dependency, tag) or "" for tag in ("groupId", "artifactId", "version"))
        if deepest >= QUARKUS and any(stands_for(bom, (group, artifact)) for bom in QUARKUS_BOMS):
            raise Failure(
                f"{shown(path)} imports {group}:{artifact}: devkit's Quarkus parent imports quarkus-bom at "
                "quarkus.platform.version, which moves with a devkit release; remove the import (a module that needs "
                f"the BOM inherits the Quarkus parent{if_another('BOM', group, artifact)})."
            )
        if deepest >= QUARKUS and group == "io.quarkus.platform" and version != "${quarkus.platform.version}":
            raise Failure(
                f"{shown(path)} imports io.quarkus.platform:{artifact} at {version or 'no version'}: a Quarkus "
                "platform BOM must move with devkit's Quarkus parent; set its <version> to ${quarkus.platform.version} "
                "(a module that needs the BOM inherits the Quarkus parent)."
            )
        if deepest >= VAADIN and group == "com.vaadin":
            raise Failure(
                f"{shown(path)} imports com.vaadin:{artifact}: devkit's Vaadin parent imports Vaadin's BOMs at "
                "vaadin.version, which moves with a devkit release; remove the import (a module that needs the BOM "
                "inherits the Vaadin parent)."
            )


def check_parent_reads(poms: list[tuple[Path, ET.Element]], reads: list[Read]) -> None:
    """Refuse a pom walked, project or chain, whose non-devkit <parent> Maven may look up in a repository.

    A <parent> whose <relativePath> reaches a pom with the asked groupId and artifactId, at a version that
    skipped_because cannot compare with the asked range, is checked for both of Maven's outcomes: the pom is followed
    as if Maven reads it there (project_poms), and it is refused like a pom Maven skips where a project pom holds the
    coordinates (the pom itself, if it lies in the project), since Maven may then look a copy up in a repository.

    Otherwise the pom asks for a groupId and artifactId that a project pom holds, or that the <parent>'s path reaches
    (in the project), and Maven skips that pom (skipped_because, or a path that reaches another pom, nothing or an empty
    <relativePath>): it looks the parent up in a repository, and that copy, which parent_check cannot read, can inherit
    a devkit parent and look it up remotely. A path leading out of the project reaches a pom whose coordinates are
    compared all the same, and one Maven does not read there is refused like a path reaching another pom. A parent
    whose groupId and artifactId no project pom holds passes: a foreign parent.
    """
    for read in reads:
        location, origin, asked, gav, relative, file, reached, skipped, in_project = read
        if file is not None and skipped is None:
            continue
        target, outside = (file, None) if file is not None and in_project else (None, file)
        unclear = skipped is not None and skipped.unclear
        holders = ([(target, reached)] if target is not None and reached is not None else []) + [
            (p, e) for p, e in poms if p != location
        ]
        candidate, holder = next(((p, e) for p, e in holders if holds(e, *asked[:2])), (None, None))
        if candidate is None or holder is None:
            continue
        if candidate == file and skipped is not None:  # the pom the <relativePath> reaches holds the coordinates
            reason = skipped.reason
        elif target is not None:
            reason = (
                f"Maven does not read it there (its <relativePath> reaches {shown(target)}, with other coordinates)"
            )
        elif outside is not None and skipped is not None:
            reason = f"{skipped.reason}; its <relativePath> reaches {shown(outside)}, outside the project"
        else:
            where = f"'{relative}' reaches no pom" if relative else "is empty"
            reason = f"Maven does not read it there (its <relativePath> {where})"
        if candidate != file or skipped is None or reached is None:  # the last two only narrow the types
            point = f"point the <relativePath> at {shown(candidate)}"
            if own_names(holder) != asked[:2]:  # Maven skips that pom too, whatever version it is asked for
                way_out = f"{point} and write its groupId and artifactId literally."
            elif raw(holder, "version") == "":
                way_out = f"{point}, give it a version and ask for it as a literal."
            else:
                way_out = f"{point} and ask for the version it declares as a literal."
        elif skipped.mismatch:  # Maven compares no version until the groupId and artifactId match
            way_out = f"write the groupId and artifactId of {shown(candidate)} literally."
        elif raw(reached, "version") == "":
            way_out = f"give {shown(candidate)} a version and ask for it as a literal."
        else:
            way_out = "ask for the version it declares as a literal."
        if origin is not None:  # the consumer may not own the chain pom: its project pom has a way out too
            project = shown(origin.project)
            way_out = f"{way_out.removesuffix('.')}; or point {project}'s <relativePath> at a pom in the project."
        looked_up = "if Maven skips it, a copy" if unclear else "a copy"
        raise Failure(
            f"{described(location, origin)} asks for the parent {gav}, which {shown(candidate)} holds in the project, "
            f"but {reason}: {looked_up} Maven looks up in a repository can look a devkit parent up remotely; {way_out}"
        )


def property_of(pom: ET.Element, name: str) -> str | None:
    """The trimmed text of the pom's own last <properties><name>, as Maven reads it; '' if empty, None if absent."""
    found = pom.findall(f"properties/{name}")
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
            defect = (
                "declares no <groupId> of its own"
                if text(pom, "groupId") is None
                else "declares a <version> of its own"
            )
            raise Failure(f"devkit {pinned_version()}'s {entry} {defect}: a defective devkit release; pin another one.")
        shipped.append(Parent(entry, pom, f"{text(pom, 'groupId') or '?'}:{text(pom, 'artifactId') or '?'}"))
    return shipped


def check_lists(path: Path, pom: ET.Element, sinks: str, keys: list[str], advice: bool = True) -> None:
    """The append and sinks rules for one pom: what a merge with devkit's parent would drop, a nested
    <excludedEnvironmentVariables>, which Maven ignores beside the parent's text, and a SpotBugs <jvmArgs> -D of a
    system property the parent sets (keys), which the parent's entry defeats.

    Every entry of a repeated sinks property must keep the parent's value: Maven uses the last, and the check does not
    rely on which one wins.

    Each message is what is wrong, then, where there is one, the consumer's way out; advice=False leaves the way out
    off, for a parent devkit ships, where the only fix is another release.
    """

    def fail(wrong: str, way_out: str = "") -> NoReturn:
        raise Failure(wrong + way_out if advice else wrong.rstrip("."))

    for plugin in pom.iterfind(".//plugin"):
        artifact = text(plugin, "artifactId")
        names, dropped = APPEND_LISTS.get(artifact or "", ((), ""))
        for name in names:
            for element in plugin.iterfind(f".//{name}"):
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
        if artifact in ("maven-surefire-plugin", "maven-failsafe-plugin"):
            for element in plugin.iterfind(".//excludedEnvironmentVariables"):
                if len(element) and element.get("combine.self") != "override":
                    fail(
                        f"{shown(path)} sets {artifact} <excludedEnvironmentVariables> as nested elements, which Maven "
                        "ignores beside devkit's list",
                        "; write it as one comma-separated string that also names the parent's variables.",
                    )
        if artifact != "spotbugs-maven-plugin":
            continue
        for element in plugin.iterfind(".//configuration"):
            if element.get("combine.self") == "override":
                fail(
                    f'{shown(path)} sets spotbugs-maven-plugin <configuration> with combine.self="override"; '
                    "it drops the parent's whole configuration (find-sec-bugs, its JBoss Logging sinks, the "
                    "baseline)",
                    ", so drop the override.",
                )
        for element in plugin.iterfind(".//systemPropertyVariables"):
            entries = element.findall(SINKS_KEY)
            if not entries and element.get("combine.self") == "override":
                fail(
                    f'{shown(path)} sets spotbugs-maven-plugin <systemPropertyVariables> with combine.self="override" '
                    f"and without <{SINKS_KEY}>, which drops find-sec-bugs' JBoss Logging sinks",
                    "; drop the override.",
                )
            for entry in entries:
                if sinks not in (entry.text or "").strip(XML_SPACE).split(":"):
                    fail(
                        f"{shown(path)} sets spotbugs-maven-plugin <{SINKS_KEY}> without the parent's {sinks}; "
                        "it replaces the parent's value and drops find-sec-bugs' JBoss Logging sinks",
                        ", so keep that entry in the ':'-joined value.",
                    )
        for element in plugin.iterfind(".//jvmArgs"):
            for key in keys:
                if any(token.startswith(f"-D{key}=") for token in (element.text or "").split()):
                    fail(
                        f"{shown(path)} sets -D{key} in spotbugs-maven-plugin <jvmArgs>, which the parent's "
                        "<systemPropertyVariables> entry defeats",
                        "; move a sink file into the "
                        f"value of <systemPropertyVariables><{SINKS_KEY}>, joined to the parent's with ':'."
                        if key == SINKS_KEY
                        else "; set it in <systemPropertyVariables> instead.",
                    )


def inherits(pom: ET.Element, shipped: list[Parent]) -> tuple[ET.Element, Parent] | None:
    """The pom's <parent> and the devkit parent it names, if it names one."""
    parent = pom.find("parent")
    found = None if parent is None else f"{text(parent, 'groupId')}:{text(parent, 'artifactId')}"
    return None if parent is None else next(((parent, e) for e in shipped if e.coordinate == found), None)


def reached_parent(path: Path, pom: ET.Element, shipped: list[Parent]) -> Parent | None:
    """The devkit parent the pom inherits, directly or through project poms: the one the nearest of them to name one
    names, or None."""
    seen, step = set(), (path, pom)
    while step is not None and (real := resolved(step[0])) not in seen:
        seen.add(real)
        if (found := inherits(step[1], shipped)) is not None:
            return found[1]
        step = (up, load(up)) if (up := parent_pom(*step)) is not None else None
    return None


def check_nullaway(poms: list[tuple[Path, ET.Element]], base: Parent, reached: dict[Path, Parent | None]) -> None:
    """Refuse a release whose base parent defines no nullaway.annotated.packages, and whitespace in that property or
    nullaway.excluded.field.annotations (Error Prone splits its argument on it).

    The whitespace rule applies to each pom that inherits a devkit parent (reached), to its own <properties> and its
    profiles'; a project pom it inherits through is one of the poms. Which classes lie in the annotated packages is not
    judged here: nullaway_packages.py does that, over the compiled classes.
    """
    if property_of(base.pom, NULLAWAY_PACKAGES) is None:
        raise Failure(
            f"devkit {pinned_version()}'s parents define no <{NULLAWAY_PACKAGES}>: a defective devkit release; "
            "pin another one."
        )
    for path, pom in poms:
        if reached[path] is None:
            continue
        for name in (NULLAWAY_PACKAGES, NULLAWAY_EXCLUDED):
            for profile in pom.iterfind("profiles/profile"):
                held = property_of(profile, name) or ""
                if any(c.isspace() for c in held):
                    raise Failure(
                        f"{shown(path)}: <{name}> is {held!r} in the profile {text(profile, 'id') or '?'}, {WHITESPACE}"
                    )
            value = property_of(pom, name) or ""
            if any(c.isspace() for c in value):
                raise Failure(f"{shown(path)}: <{name}> is {value!r}, {WHITESPACE}")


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
    # license-maven-plugin reads artifactFiltersUrl as a file:// URI built from the project directory,
    # where '#', '?' or '%' would truncate or misparse the URI.
    if bad := next((c for c in "#?%" if c in str(REPO_ROOT)), None):
        raise Failure(
            f"the project path {REPO_ROOT} contains '{bad}', which license-maven-plugin's file:// "
            "artifactFiltersUrl URI would misparse or truncate; move the checkout to a path without it."
        )
    shipped = shipped_parents()
    base = shipped[0]
    poms, reads = project_poms(REPO_ROOT / "pom.xml")
    check_parent_reads(poms, reads)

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
        written = text(parent, "relativePath")
        if written != required:
            raise Failure(
                f"{shown(path)}'s <parent><relativePath> must be {required}, not {written or 'empty or absent'}; "
                f"any other path makes Maven look {entry.coordinate} up in remote repositories."
            )
        pin = pinned_version()
        expected = pin.removeprefix("v")
        found = text(parent, "version")
        if found != expected:
            raise Failure(
                f"{shown(path)} inherits {entry.coordinate} {found or 'with no <version>'}, "
                f"but devkit.toml pins {pin}; set <parent><version>{expected}</version>."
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
        if (found := text(base.pom, "version")) != expected:
            raise Failure(
                f"devkit {pin}'s parent POM declares {f'version {found}' if found else 'no <version>'}: the pinned "
                "tag does not match its parent POM, which makes it a defective devkit release; pin another one."
            )
        for above, entry in itertools.pairwise(shipped):
            parent = entry.pom.find("parent")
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
        parent = pom.find("parent")
        if parent is not None and text(parent, "groupId") == DEVKIT_GROUP and inherits(pom, shipped) is None:
            raise Failure(
                f"{shown(path)}'s <parent> names {DEVKIT_GROUP}:{text(parent, 'artifactId') or '?'}, which is none of "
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
        p.tag
        for entry in shipped[: deepest + 1]
        for p in entry.pom.iterfind("properties/*")
        if p.tag.endswith(".version")
    }
    sinks, keys = None, []
    for plugin in base.pom.iterfind(".//plugin"):
        if text(plugin, "artifactId") == "spotbugs-maven-plugin":
            sinks = sinks or text(plugin, f"configuration/systemPropertyVariables/{SINKS_KEY}")
            keys += [entry.tag for entry in plugin.iterfind("configuration/systemPropertyVariables/*")]
    if sinks is None:
        raise Failure(f"the parent POM has no spotbugs-maven-plugin <{SINKS_KEY}>: a defective devkit release.")
    reached = {path: reached_parent(path, pom, shipped) for path, pom in poms}
    for path, pom in poms:
        for prop in elements(pom, PROPERTIES):
            if deepest >= QUARKUS and (literal := PLATFORM_NAMES.get(prop.tag)):
                raise Failure(
                    f"{shown(path)} defines <{prop.tag}>: devkit's Quarkus parent names the platform literally; write "
                    f"{literal} where a pom refers to it, then remove the property."
                )
            if prop.tag in owned:
                raise Failure(f"partial migration: remove <{prop.tag}> from {shown(path)}; the parent owns it.")
            if prop.tag in HOOKS:
                raise Failure(
                    f"<{prop.tag}> in {shown(path)} is a hook of devkit's derived parents, "
                    "not an override point; remove it."
                )
        parent = reached[path]
        check_plugins(path, pom, parent is not None)
        check_platform_plugins(path, pom, deepest, None if parent is None else shipped.index(parent))
        check_imports(path, pom, deepest)
        check_lists(path, pom, sinks, keys)
    for entry in shipped[1:]:
        try:
            check_lists(DEVKIT / entry.path, entry.pom, sinks, keys, advice=False)
        except Failure as exc:
            raise Failure(f"{exc}; devkit's own {entry.path}: a defective devkit release; pin another one.") from exc
    check_nullaway(poms, base, reached)
    return f"devkit parent version check passed. ({text(root_parent, 'version')} == {pin})"


def main() -> None:
    try:
        print(check())
    except Failure as exc:
        print("ERROR: " + "".join(c if c.isprintable() else repr(c)[1:-1] for c in str(exc)), file=sys.stderr)
        sys.exit(EXIT_FAILED)


if __name__ == "__main__":
    main()
