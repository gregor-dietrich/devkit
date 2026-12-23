#!/usr/bin/env python3
"""Judge a Maven project's make audit setup against the [[java.audit.skipped]] entries of its devkit.toml.

Usage, in the project root:
  audit.py check-config           validate devkit.toml's [[java.audit.skipped]] entries
  audit.py check-poms EFFECTIVE   validate the entries, then judge EFFECTIVE, the effective POM of the build
                                  (maven-help-plugin:effective-pom): a <project>, or the <projects> of a reactor
  audit.py check-db ZIP           fail (exit 2) unless ZIP is a zip archive with at least one entry
  audit.py excluded               the artifactIds of the [[java.audit.skipped]] entries, comma separated
  audit.py judge EFFECTIVE SBOM RC REPORT PROJECT_SUPPRESSIONS OUT
                                  judge osv-scanner's JSON REPORT (exit status RC) of the CycloneDX SBOM of the build
                                  against the [[java.audit.accepted]] entries, and write OUT, the dependency-check
                                  suppression file: PROJECT_SUPPRESSIONS (a file that may not exist, or "") plus one
                                  rule per accepted finding (see judge_osv)
dependency-check-maven (org.owasp) leaves dependencies unaudited when a setting or a module says so, and the run
still passes. check-poms fails on each of these, reading the effective POM, which holds inherited and profile
values too (read with parent_check.load: tags as written, no namespace processing, a DOCTYPE refused):
  - two projects of one groupId:artifactId (devkit's entries name modules by it), and a project that is not matched to
    exactly one pom of the build, as parent_check.project_poms finds them from the project root: the groupId and
    artifactId written in the pom (a groupId it inherits: in the parent's pom, any text where that is not read in the
    project), where each ${...} stands for any text and the rest is literal. A project's directory
    is its pom's, never a value the build can set (build/scriptSourceDirectory is free); two projects may not match one
    pom
  - the root, the one project that is ./pom.xml itself (a second pom file in its directory is a module like another;
    none or several fail): in the plugin's configuration (its build/plugins entry, else its
    build/pluginManagement one, at the plugin level and in the execution default-cli, every occurrence counting): an
    element named after one of the eight settings make audit forces on the command line, which that configuration
    can override, or skip, that is not empty or the default, in any case, without attributes or child elements (an
    attribute such as default-value sets a value too); project, reactorProjects or session; and the property
    dependency-check.skip
  - a module that skips as AggregateMojo.isConfiguredToSkip reads it (property dependency-check.skip, or <skip> in
    the plugin-level configuration of its build/plugins entry), unless an entry accepts it
  - a module that does not skip but is left out, as AggregateMojo.getDescendants collects the modules that do not
    skip (see collected); no entry accepts it
  - an entry whose module does not skip, is the root or is no module of the build (stale)
Every failure is an ERROR line on stderr and exit 1 (a usage error exits 2); a failed judgement ends with one To fix
line. An unreadable or unexpected file fails. A passing run lists each accepted module with its reason.
judge exits 1 for what the project has to act on (a finding at or above the threshold that no entry accepts, a stale or
doubled entry, a module sharing an artifactId with an accepted skipped one) and 2 for what cannot be judged (a scanner
exit status or report that contradicts the SBOM, an unreadable file, a component that cannot be matched); 2 wins.
"""

import json
import math
import os
import re
import struct
import sys
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path
from typing import NamedTuple
from urllib.parse import unquote
from xml.parsers import expat
from xml.sax.saxutils import escape

# The sibling is found under -I, -P and PYTHONSAFEPATH too, which keep the script directory off sys.path.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import java_config
import parent_check
from java_program import Failure, printable

TABLE = "[java.audit] in devkit.toml"
ENTRY = "[[java.audit.skipped]]"
SKIPPED = f"{ENTRY} in devkit.toml"
KEYS = ("skipped", "accepted")
ENTRY_KEYS = {"module", "reason"}
ACCEPTED = "[[java.audit.accepted]]"
ACCEPTED_IN = f"{ACCEPTED} in devkit.toml"
ACCEPTED_KEYS = {"package", "id", "reason"}
ID_RE = re.compile(r"[A-Za-z][A-Za-z0-9]*-[A-Za-z0-9.-]+")  # GHSA-..., CVE-...; as scripts/python/audit.py reads it
ACCEPTED_EXAMPLE = (
    '[[java.audit.accepted]]\npackage = "com.example:lib"\nid = "GHSA-xxxx-xxxx-xxxx"\n'
    'reason = "why it does not apply"\n'
)
CVE_RE = re.compile(r"CVE-[0-9]{4}-[0-9]+", re.IGNORECASE)
NUMBER_RE = re.compile(
    r"[+-]?([0-9]+\.?[0-9]*|\.[0-9]+)([eE][+-]?[0-9]+)?[fFdD]?"
)  # what Java's Float.parseFloat reads, less NaN, Infinity and hex
RULE_ID_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*")
MODULE_RE = re.compile(r"[A-Za-z0-9_.-]+:[A-Za-z0-9_.-]+")
EXAMPLE = '[[java.audit.skipped]]\nmodule = "com.example:test-fixtures"\nreason = "why it is not audited"'
CONTRACT = '.devkit/docs/contract.md, "make audit"'
# read-only parameters of the plugin a pom can still set, whereupon it audits what they name
READ_ONLY = {"project", "reactorProjects", "session"}
PLUGIN = ("org.owasp", "dependency-check-maven")
PROPERTY = "dependency-check.skip"
MAVEN_PURL = "pkg:maven/"
SUPPRESSION_NS = "https://jeremylong.github.io/DependencyCheck/dependency-suppression.{}.{}.xsd"
SUPPRESSION_NS_RE = re.compile(
    r"https://jeremylong\.github\.io/DependencyCheck/dependency-suppression\.([0-9]+)\.([0-9]+)\.xsd"
)
TAG_RE = re.compile(rb"""<(?:[^>"']|"[^"]*"|'[^']*')*>""")  # a start tag, whose attribute values may hold a >


class Setting(NamedTuple):
    name: str  # the plugin parameter
    prop: str  # its user property, which make audit sets on the command line
    default: str  # "" for no value; compared trimmed and case-insensitively
    effect: str


SETTINGS = (
    Setting(
        "failOnError",
        "failOnError",
        "true",
        "lets the audit pass when dependency-check fails, a failed NVD update included",
    ),
    Setting("skipRuntimeScope", "skipRuntimeScope", "false", "leaves the runtime-scope dependencies unaudited"),
    Setting("skipProvidedScope", "skipProvidedScope", "false", "leaves the provided-scope dependencies unaudited"),
    Setting("skipSystemScope", "skipSystemScope", "false", "leaves the system-scope dependencies unaudited"),
    Setting(
        "skipArtifactType", "skipArtifactType", "", "leaves every dependency of the listed artifact types unaudited"
    ),
    Setting(
        "jarAnalyzerEnabled",
        "jarAnalyzerEnabled",
        "true",
        "turns off the analyzer that identifies jar files, so dependencies go unaudited",
    ),
    Setting("scanDependencies", "odc.dependencies.scan", "true", "leaves the dependencies unaudited"),
    Setting("excludes", "odc.excludes", "", "leaves the dependencies matching the patterns unaudited"),
)


class Internal(NamedTuple):
    key: str  # a system property dependency-check reads past its parameters, which make audit sets on the command line
    value: str  # what dependencycheck.properties in dependency-check-core holds for it
    fallback: str = ""  # the key whose value applies where the file has none for this one


INTERNAL = (
    Internal("analyzer.jar.enabled", "true"),
    Internal("analyzer.nvdcve.enabled", "true"),
    Internal("analyzer.cpe.enabled", "true"),
    Internal("cve.cpe.startswith.filter", "cpe:2.3:a:"),
    Internal("ecosystem.skip.cpeanalyzer", "npm"),
    Internal("odc.ecosystem.maxquerylimit.default", "100"),
    Internal("odc.ecosystem.maxquerylimit.java", "100", "odc.ecosystem.maxquerylimit.default"),
)


class Unjudged(Failure):
    """A check that cannot be made, which must never read as no finding: exit 2, where a Failure is exit 1."""


class Module(NamedTuple):
    name: str  # groupId:artifactId
    identity: str  # groupId:artifactId:version, by which the plugin compares projects
    parent: str  # the same for the <parent>, "" for none
    skips: bool
    modules: list[str]  # the <modules> entries
    directory: str  # the directory of its pom ('' until placed), as the plugin gets it from getBasedir()
    element: ET.Element


def entries() -> dict[str, str]:
    """The accepted modules devkit.toml lists, with their reasons."""
    table = java_config.java_table("audit")
    if stray := sorted(table.keys() - set(KEYS)):
        raise Failure(
            f"{TABLE} sets unknown key(s) {', '.join(map(printable, stray))}; it reads only {' and '.join(KEYS)}."
        )
    skipped = table.get("skipped", [])
    if not isinstance(skipped, list) or not all(isinstance(entry, dict) for entry in skipped):
        raise Failure(f"{SKIPPED} must be an array of tables, each with a module and a reason, e.g.\n{EXAMPLE}")
    found: dict[str, str] = {}
    for number, entry in enumerate(skipped, 1):
        if stray := sorted(entry.keys() - ENTRY_KEYS):
            raise Failure(
                f"{SKIPPED} entry {number} sets unknown key(s) {', '.join(map(printable, stray))};"
                " it reads only module and reason."
            )
        if missing := sorted(ENTRY_KEYS - entry.keys()):
            raise Failure(f"{SKIPPED} entry {number} sets no {', '.join(missing)}; it needs module and reason.")
        module, reason = entry["module"], entry["reason"]
        if not isinstance(module, str) or not MODULE_RE.fullmatch(module):
            raise Failure(f"{SKIPPED} entry {number}: module must be groupId:artifactId, not {module!r}.")
        if not isinstance(reason, str) or not reason.strip():
            raise Failure(f"{SKIPPED} entry {number} ({module}) needs a reason saying why the module is not audited.")
        if module in found:
            raise Failure(f"{SKIPPED} accepts {module} twice; remove one entry.")
        found[module] = reason.strip()
    return found


class Accepted(NamedTuple):
    package: str  # groupId:artifactId, compared exactly
    id: str
    reason: str


def accepted_entries() -> list[Accepted]:
    """The accepted advisories devkit.toml lists, under the rules of scripts/python/audit.py's entries. Not shared with
    it: that file reads another table, raises another Failure and compares a package by its PEP 503 name, here
    exactly."""
    accepted = java_config.java_table("audit").get("accepted", [])
    if not isinstance(accepted, list) or not all(isinstance(entry, dict) for entry in accepted):
        raise Failure(
            f"{ACCEPTED_IN} must be an array of tables, each with package, id and reason, e.g.\n{ACCEPTED_EXAMPLE}"
        )
    found: dict[tuple[str, str], int] = {}
    result: list[Accepted] = []
    for number, entry in enumerate(accepted, 1):
        if stray := sorted(entry.keys() - ACCEPTED_KEYS):
            raise Failure(
                f"{ACCEPTED_IN} entry {number} sets unknown key(s) {', '.join(map(printable, stray))};"
                " it reads only package, id and reason."
            )
        if missing := sorted(ACCEPTED_KEYS - entry.keys()):
            raise Failure(
                f"{ACCEPTED_IN} entry {number} sets no {', '.join(missing)}; it needs package, id and reason."
            )
        package, advisory, reason = (entry[key] for key in ("package", "id", "reason"))
        if not isinstance(package, str) or not MODULE_RE.fullmatch(package):
            raise Failure(f"{ACCEPTED_IN} entry {number}: package must be groupId:artifactId, not {package!r}.")
        if not isinstance(advisory, str) or not ID_RE.fullmatch(advisory):
            raise Failure(
                f"{ACCEPTED_IN} entry {number} ({package}): id must be an advisory id such as GHSA-xxxx-xxxx-xxxx or "
                f"CVE-2026-1, not {advisory!r}."
            )
        if not isinstance(reason, str) or not reason.strip():
            raise Failure(
                f"{ACCEPTED_IN} entry {number} ({advisory} on {package}) needs a reason saying why"
                " the advisory is accepted."
            )
        key = (package, advisory.casefold())
        if key in found:
            raise Failure(
                f"{ACCEPTED_IN} accepts {advisory} on {package} twice (entries {found[key]} and {number}); remove one."
            )
        found[key] = number
        result.append(Accepted(package, advisory, reason.strip()))
    return result


def element_text(element: ET.Element) -> str:
    """The element's text without the whitespace XML allows (parent_check.XML_SPACE); any other blank, a U+00A0,
    stays."""
    return (element.text or "").strip(parent_check.XML_SPACE)


def text(element: ET.Element | None) -> str:
    return "" if element is None else element_text(element)


def is_true(value: str) -> bool:
    return value.casefold() == "true"


def deviates(element: ET.Element, default: str) -> bool:
    """Whether a setting's element may set something other than its default. Its value is not read: an attribute
    (default-value, combine.self) or a child element can set it too, so only an element with none of them and with an
    empty text or the default, in any case, passes."""
    return len(element) > 0 or bool(element.attrib) or element_text(element).casefold() not in {"", default}


def shown(element: ET.Element) -> str:
    """The element as the messages name it: its text, and that it has attributes or child elements when it does."""
    return f"'{printable(element_text(element))}'" + (
        " (it has attributes or child elements)" if len(element) or element.attrib else ""
    )


def coordinates(element: ET.Element | None) -> str:
    """groupId:artifactId of a project or parent element; a Failure when either is missing."""
    group, artifact = (text(element.find(name)) if element is not None else "" for name in ("groupId", "artifactId"))
    if not group or not artifact:
        raise Failure(
            "the effective POM holds a project or parent without a groupId or artifactId;"
            " its format changed under devkit."
        )
    return f"{group}:{artifact}"


def identity(element: ET.Element) -> str:
    """groupId:artifactId:version of a project or parent element, without a version where it has none."""
    version = element.find("version")
    return coordinates(element) + (f":{text(version)}" if version is not None else "")


def plugin_entries(project: ET.Element, managed: bool) -> list[ET.Element]:
    """The dependency-check-maven entries of the project's build/plugins (build/pluginManagement/plugins when
    managed)."""
    return [
        plugin
        for plugin in project.findall("build/pluginManagement/plugins/plugin" if managed else "build/plugins/plugin")
        if (text(plugin.find("groupId")), text(plugin.find("artifactId"))) == PLUGIN
    ]


def root_configuration(project: ET.Element) -> list[ET.Element]:
    """Every parameter element of the plugin's configuration for the root: its build/plugins entries, else its
    build/pluginManagement ones, at the plugin level and in the execution default-cli. None is dropped for another of
    the same name: how the plugin's configuration merges them is not read, so any occurrence counts."""
    plugins = plugin_entries(project, False) or plugin_entries(project, True)
    configurations = [plugin.find("configuration") for plugin in plugins]
    configurations += [
        execution.find("configuration")
        for plugin in plugins
        for execution in plugin.findall("executions/execution")
        if text(execution.find("id")) == "default-cli"
    ]
    return [element for configuration in configurations if configuration is not None for element in configuration]


def skipping(project: ET.Element) -> bool:
    """Whether AggregateMojo.isConfiguredToSkip may skip the project: its property, or <skip> in the plugin-level
    configuration of its build/plugins entry."""
    return is_true(text(project.find("properties/" + PROPERTY))) or any(
        deviates(element, "false")
        for plugin in plugin_entries(project, False)
        for element in plugin.findall("configuration/skip")
    )


def modules_of(root: ET.Element) -> list[Module]:
    """The projects of the effective POM in order; a Failure when the file is none."""
    projects = [root] if root.tag == "project" else list(root) if root.tag == "projects" else None
    if not projects or any(project.tag != "project" for project in projects):
        raise Failure("the effective POM is not a project or a list of projects; its format changed under devkit.")
    result: list[Module] = []
    for project in projects:
        name = coordinates(project)
        if any(name == seen.name for seen in result):
            raise Failure(
                f"the effective POM holds two projects named {printable(name)}: devkit's entries name modules by "
                "groupId:artifactId; give one another artifactId."
            )
        parent = project.find("parent")
        result.append(
            Module(
                name,
                identity(project),
                identity(parent) if parent is not None else "",
                skipping(project),
                [text(entry) for entry in project.findall("modules/module")],
                "",
                project,
            )
        )
    return result


def parse(path: str) -> ET.Element:
    try:
        return parent_check.load(Path(path))
    except parent_check.Failure as exc:
        raise Failure(
            f"devkit cannot read the effective POM Maven wrote ({printable(str(exc))}); see Maven's output above."
        ) from exc


def stands_for(written: str, name: str) -> bool:
    """Whether a groupId or artifactId as written can be the name: each ${...} stands for any text, the rest is
    literal."""
    return re.fullmatch("(?s:.*)".join(map(re.escape, re.split(r"\$\{[^}]*\}", written))), name) is not None


def group_of(location: Path, element: ET.Element) -> str:
    """The pom's groupId as written, an absent one its parent's, as that pom writes it: the <parent> names the
    coordinates a repository serves the parent under, and the parent's own pom can hold another groupId, which is the
    one Maven inherits. ${}, which stands for any text, where the parent is not read in the project."""
    if (own := parent_check.raw(element, "groupId")) is not None:
        return own
    parent = parent_check.parent_pom(location, element)
    return group_of(parent, parent_check.load(parent)) if parent else "${}"


def holds(location: Path, element: ET.Element, project: Module) -> bool:
    """Whether the pom, by its names as written, can be the project of the effective POM: never false for the project's
    own."""
    group, artifact = project.name.split(":", 1)
    return stands_for(parent_check.raw(element, "artifactId") or "", artifact) and stands_for(
        group_of(location, element), group
    )


def place(projects: list[Module]) -> tuple[Module, list[Module]]:
    """The projects with their directories, and the root. A project's directory is its pom's, from the poms
    parent_check.project_poms finds from the project root (parent_check.REPO_ROOT, which audit.sh sets as the working
    directory), at the lexical location Maven reaches it at: a value in the effective POM can be set by the build, so
    none is read. Each project must match exactly one pom, and no pom two projects: as a project's own pom is among the
    poms and always matches it (holds), a single match is that pom. The root is the project matched to ./pom.xml itself;
    a second pom file in its directory is a module like another."""
    try:
        poms, _ = parent_check.project_poms(parent_check.REPO_ROOT / "pom.xml")
    except parent_check.Failure as exc:
        raise Failure(
            f"devkit cannot read the poms of the build to match the effective POM to them ({printable(str(exc))})."
        ) from exc
    fix = (
        "write the groupId and artifactId literally in each pom itself, give the poms different ones, and reach a pom "
        "by one path only "
        "(the poms of profiles that are not active count too)"
    )
    placed: list[Module] = []
    owner: dict[Path, str] = {}
    for project in projects:
        found = [location for location, element in poms if holds(location, element, project)]
        if not found:
            raise Failure(
                f"module {printable(project.name)} matches no pom of the project by its groupId and artifactId, so "
                "make audit cannot tell which directory it is."
            )
        if len(found) > 1:
            raise Failure(
                f"module {printable(project.name)} matches several poms of the project by the names written in them: "
                f"{', '.join(printable(parent_check.shown(f)) for f in found)}; {fix}."
            )
        if (other := owner.setdefault(found[0], project.name)) != project.name:
            raise Failure(
                f"modules {printable(other)} and {printable(project.name)} both match "
                f"{printable(parent_check.shown(found[0]))}; {fix}."
            )
        placed.append(project._replace(directory=str(found[0].parent)))
    root = next((p for p in placed if p.name == owner.get(poms[0][0])), None)
    if root is None:
        raise Failure(
            "no project of the effective POM is ./pom.xml (its names written there),"
            " so it does not describe this build as its root."
        )
    return root, placed


def lists(lister: Module, member: Module) -> bool:
    """Whether AggregateMojo compares an entry of lister's <modules> equal to member's directory: the canonical path of
    the entry below the lister's directory, as a string, against the member's basedir. A symbolic link, or a path to a
    pom file, differs."""
    return any(os.path.realpath(f"{lister.directory}/{entry}") == member.directory for entry in lister.modules)


def root_failures(root: Module) -> list[str]:
    """The ERROR lines for the root's settings and skips."""
    elements = root_configuration(root.element)
    name = printable(root.name)
    at = "in the configuration of dependency-check-maven"
    lines = [
        f"ERROR: the root module {name} sets {setting.name} to {shown(element)} {at}, which {setting.effect}; "
        f"make audit sets the property {setting.prop}, and this element can override it: remove it"
        for setting in SETTINGS
        for element in elements
        if element.tag == setting.name and deviates(element, setting.default)
    ]
    lines += [
        f"ERROR: the root module {name} sets skip to {shown(element)} {at}, which leaves the whole build unaudited;"
        " remove it"
        for element in elements
        if element.tag == "skip" and deviates(element, "false")
    ]
    lines += [
        f"ERROR: the root module {name} sets {element.tag} {at}, a parameter the plugin reads from the build, "
        "so it would audit what this names instead; remove it"
        for element in elements
        if element.tag in READ_ONLY
    ]
    if is_true(text(root.element.find("properties/" + PROPERTY))):
        lines.append(
            f"ERROR: the root module {name} sets the property {PROPERTY}, which makes the goal itself skip the "
            "whole build; remove it"
        )
    return lines


def collected(root: Module, projects: list[Module]) -> set[str]:
    """The modules AggregateMojo.getDescendants collects, mirrored: the modules that do not skip and the root lists by
    directory; then passes in the order of the effective POM, which is the reactor's, each adding a module that does not
    skip when its parent is the root or collected (its version counts: a repository can hold another one), or a
    collected module lists it, as the pass goes along; another pass only while the
    previous one added something to a set that was not empty when it began. (The plugin also matches a module's <name>
    against an entry of <modules>: left out, as it can only add modules, so refusing more.)"""
    found = {p.identity for p in projects if p.name != root.name and not p.skips and lists(root, p)}
    while True:
        size = len(found)
        for p in projects:
            if (
                p.name != root.name
                and not p.skips
                and (
                    p.parent == root.identity
                    or p.parent in found
                    or any(lists(d, p) for d in projects if d.identity in found)
                )
            ):
                found.add(p.identity)
        if size == 0 or size == len(found):
            return found


def judge(path: str) -> None:
    accepted = entries()
    root, projects = place(modules_of(parse(path)))
    root_lines = root_failures(root)
    remedies = ["remove the settings and skips of the root named above (no entry accepts them)"] if root_lines else []
    modules = [m for m in projects if m.name != root.name]
    skipped = {m.name for m in modules if m.skips}
    present = {m.name for m in projects}
    audited = collected(root, projects)
    left = {
        m.name: (
            f"its parent {printable(m.parent)} is neither the root nor an audited module"
            if m.parent
            else "it has no parent"
        )
        + ", and no audited module lists its directory in <modules>"
        for m in modules
        if not m.skips and m.identity not in audited
    }
    unaccepted = sorted(skipped - accepted.keys())
    lines = root_lines + [
        f"ERROR: module {printable(name)} skips dependency-check (dependency-check.skip or <skip>), so "
        f"make audit leaves it out, and no {ENTRY} entry in devkit.toml accepts it"
        for name in unaccepted
    ]
    lines += [
        f"ERROR: module {printable(name)} does not skip dependency-check, but make audit leaves it out: {why};"
        " no entry accepts it"
        for name, why in sorted(left.items())
    ]
    stale = [name for name in accepted if name not in skipped]
    for name in stale:
        why = (
            "is the root module, which make audit never accepts skipped"
            if name == root.name
            else "does not skip dependency-check"
            if name in present
            else "names no module of the build"
        )
        lines.append(f"ERROR: stale {ENTRY} entry, module {name} {why}")
    if unaccepted:
        remedies.append(
            f"audit the module, or accept its skip with a {ENTRY} entry (module, reason) in devkit.toml ({CONTRACT})"
        )
    if left:
        remedies.append(
            "move the skip into the modules that need it, or list the modules left out by their directory "
            "in <modules> of the root or of an audited module (no entry accepts a module left out)"
        )
    if stale:
        remedies.append("remove the stale entries from devkit.toml")
    if lines:
        print("\n".join(lines), file=sys.stderr)
        print(f"To fix: {'; '.join(remedies)}.", file=sys.stderr)
        sys.exit(1)
    if accepted:
        print("Modules make audit leaves out (devkit.toml):")
        print("\n".join(f"  {name}: {printable(reason)}" for name, reason in accepted.items()))
    print(f"Audit setup: no setting or module leaves dependencies unaudited beyond the {len(accepted)} accepted.")


class Component(NamedTuple):
    package: str  # groupId:artifactId
    version: str
    purl: str  # without qualifiers: what dependency-check's packageUrl rule compares


class Finding(NamedTuple):
    package: str
    version: str
    ids: tuple[str, ...]
    aliases: tuple[str, ...]
    score: float | None  # the group's max_severity; None when osv-scanner gave none

    def names(self) -> set[str]:
        return {name.casefold() for name in (*self.ids, *self.aliases)}

    def text(self) -> str:
        shown = ", ".join(map(printable, self.ids))
        others = [printable(a) for a in self.aliases if a not in self.ids]
        return (
            f"{printable(self.package)} {printable(self.version)}: {shown} ("
            f"{'aliases ' + ', '.join(others) + '; ' if others else ''}"
            f"{'no score' if self.score is None else f'score {self.score:g}'})"
        )


def f32(value: float) -> float:
    """value as a Java float: the plugin's threshold and dependency-check's scores are floats, so the comparison is
    one."""
    try:
        return struct.unpack("f", struct.pack("f", value))[0]
    except OverflowError:
        return math.copysign(math.inf, value)


def number(value: str) -> float | None:
    return f32(float(value.rstrip("fFdD"))) if NUMBER_RE.fullmatch(value) else None


def threshold(root: Module) -> float:
    """dependency-check's failBuildOnCVSS for the root, as the effective POM gives it: a make audit run is the plugin's
    goal called from the command line, so the execution default-cli's value beats the plugin-level one. Where the
    project sets none, or an empty one, audit.sh's -DfailBuildOnCVSS=0 applies."""
    plugins = plugin_entries(root.element, False) or plugin_entries(root.element, True)
    elements = [
        element
        for plugin in plugins
        for execution in plugin.findall("executions/execution")
        if text(execution.find("id")) == "default-cli"
        for element in execution.findall("configuration/failBuildOnCVSS")
    ]
    elements = elements or [
        element for plugin in plugins for element in plugin.findall("configuration/failBuildOnCVSS")
    ]
    values = {element_text(element) for element in elements}
    if len(values) > 1 or any(len(element) or element.attrib for element in elements):
        raise Unjudged(
            "the effective POM of the root sets failBuildOnCVSS in more than one way (several values,"
            " an attribute or a child element), "
            "so devkit cannot tell which one dependency-check applies."
        )
    value = next(iter(values), "")
    if not value:
        return 0.0
    if (parsed := number(value)) is None:
        raise Unjudged(
            f"the effective POM of the root sets failBuildOnCVSS to '{printable(value)}', which is no number."
        )
    return parsed


def fails(score: float | None, limit: float) -> bool:
    """Whether a finding fails the audit: a score at or above the threshold, as dependency-check compares it, and no
    score always, unless the threshold is above 10, which the contract says fails on none."""
    return limit <= 10 and (score is None or score >= limit)


def read_json(path: str, what: str) -> object:
    try:
        return json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:  # JSONDecodeError and UnicodeDecodeError both subclass ValueError
        raise Unjudged(f"devkit cannot read {what} ({printable(str(exc))}); see the output above.") from exc


def component_of(item: object) -> Component:
    if not isinstance(item, dict):
        raise Unjudged("the SBOM holds a component that is no object; its format changed under devkit.")
    purl, version = item.get("purl"), item.get("version")
    label = printable(str(item.get("name")))
    if not isinstance(purl, str) or not purl.startswith(MAVEN_PURL):
        raise Unjudged(f"the SBOM holds the component {label} without a Maven purl, which osv-scanner would not match.")
    path = purl_path(purl)
    coordinates, _, purl_version = path.rpartition("@")
    parts = [unquote(part) for part in coordinates.split("/")]
    if (
        len(parts) != 2
        or not all(parts)
        or not isinstance(version, str)
        or not version
        or unquote(purl_version) != version
        or not re.fullmatch(r"[!-~]+", path)
    ):
        raise Unjudged(
            f"the SBOM holds the component {label} without a version, a version its purl does not give,"
            " or a purl of more than printable ASCII, which osv-scanner would not match."
        )
    return Component(":".join(parts), version, MAVEN_PURL + path)


def walk(items: object) -> list[Component]:
    if not isinstance(items, list):
        raise Unjudged("the SBOM holds a components entry that is no list; its format changed under devkit.")
    found: list[Component] = []
    for item in items:
        found.append(component_of(item))
        found += walk(item.get("components", []))  # type: ignore[union-attr]  # component_of checked item
    return found


def purl_path(purl: str) -> str:
    """A Maven purl without its prefix, qualifiers and subpath: groupId/artifactId@version, percent-encoded."""
    return purl.removeprefix(MAVEN_PURL).split("?")[0].split("#")[0]


def named(ref: object) -> str:
    """groupId:artifactId of a purl the SBOM refers to, as component_of reads it; '' for anything else."""
    path = purl_path(ref).rpartition("@")[0] if isinstance(ref, str) and ref.startswith(MAVEN_PURL) else ""
    return ":".join(unquote(part) for part in path.split("/"))


def sbom_of(path: str) -> tuple[list[Component], set[str], dict[str, set[str]]]:
    """The SBOM's components, the groupId:artifactId of the project it describes (metadata.component: the root, which
    the aggregate lists there and not among the components; the other modules are components with no scope) and, per
    groupId:artifactId, those of what it depends on."""
    sbom = read_json(path, "the SBOM Maven wrote")
    if not isinstance(sbom, dict) or sbom.get("bomFormat") != "CycloneDX":
        raise Unjudged("the SBOM is no CycloneDX document; its format changed under devkit.")
    metadata = sbom.get("metadata")
    root = metadata.get("component") if isinstance(metadata, dict) else None
    edges = sbom.get("dependencies", [])
    if not isinstance(edges, list) or not all(
        isinstance(e, dict) and isinstance(e.get("dependsOn", []), list) for e in edges
    ):
        raise Unjudged("the SBOM holds a malformed list of dependencies; its format changed under devkit.")
    graph: dict[str, set[str]] = {}
    for edge in edges:
        graph.setdefault(named(edge.get("ref")), set()).update(map(named, edge.get("dependsOn", [])))
    return walk(sbom.get("components", [])), ({component_of(root).package} if root is not None else set()), graph


def unresolved(project: Module, graph: dict[str, set[str]]) -> bool:
    """Whether the SBOM holds fewer dependencies of the module than it declares: when Maven cannot resolve them (a
    repository out of reach), cyclonedx-maven-plugin only warns, which -q hides, and writes the SBOM without them.
    Counted, not compared by name, as a relocated dependency has another one; so a relocated one declared beside its new
    coordinates counts once in the SBOM and fails too, which the message names. A scope that is not Maven's is never in
    the SBOM."""
    declared = {
        coordinates(d)
        for d in project.element.findall("dependencies/dependency")
        if (text(scope) if (scope := d.find("scope")) is not None else "compile")
        in {"compile", "provided", "runtime", "system"}
    }
    return len(graph.get(project.name, set())) < len(declared)


def report_of(path: str) -> tuple[list[Finding], set[tuple[str, str]]]:
    """osv-scanner's findings and the (package, version) pairs it lists (--all-packages lists the packages without one
    too)."""
    report = read_json(path, "osv-scanner's report")
    results = report.get("results") if isinstance(report, dict) else None
    if not isinstance(results, list) or not all(
        isinstance(r, dict) and isinstance(r.get("packages", []), list) for r in results
    ):
        raise Unjudged("osv-scanner's report has no list of results; its format changed under devkit.")
    found: dict[tuple[str, str, frozenset[str]], Finding] = {}
    listed: set[tuple[str, str]] = set()

    def strings(value: object) -> tuple[str, ...]:
        if not isinstance(value, list) or not all(isinstance(item, str) for item in value):
            raise Unjudged("osv-scanner's report holds a malformed advisory; its format changed under devkit.")
        return tuple(value)

    for result in results:
        for entry in result.get("packages", []):
            package = entry.get("package") if isinstance(entry, dict) else None
            if (
                not isinstance(package, dict)
                or not isinstance(package.get("name"), str)
                or not isinstance(package.get("version"), str)
            ):
                raise Unjudged(
                    "osv-scanner's report lists a package without a name or version; its format changed under devkit."
                )
            name, version = package["name"], package["version"]
            listed.add((name, version))
            grouped: set[str] = set()
            for group in entry.get("groups", []):
                ids, aliases = strings(group.get("ids")), strings(group.get("aliases"))
                severity = group.get("max_severity")
                score = number(severity) if isinstance(severity, str) and severity else None
                if not isinstance(severity, str) or (severity and score is None):
                    raise Unjudged(
                        f"osv-scanner's report gives {printable(name)} {printable(version)} a max_severity that is no "
                        "number; its format changed under devkit."
                    )
                grouped |= {*ids, *aliases}
                found[(name, version, frozenset(ids))] = Finding(name, version, ids, aliases, score)
            for vuln in entry.get("vulnerabilities", []):
                if not isinstance(vuln, dict) or not isinstance(vuln.get("id"), str):
                    raise Unjudged("osv-scanner's report holds a malformed advisory; its format changed under devkit.")
                if vuln["id"] not in grouped:  # in no group: it has no score, so it fails
                    found[(name, version, frozenset([vuln["id"]]))] = Finding(
                        name, version, (vuln["id"],), strings(vuln.get("aliases", [])), None
                    )
    return sorted(found.values()), listed


def locate(data: bytes) -> tuple[str, str | None, int, int, int]:
    """The root of a suppression file: its tag name, its namespace (None for none), where its start tag begins and ends,
    and where its end tag begins."""
    if data[:2] in {b"\xff\xfe", b"\xfe\xff"} or b"\x00" in data[:4]:
        raise Unjudged(
            "the project's suppression file is not in an ASCII-compatible encoding, which devkit cannot add rules to."
        )
    seen: dict[str, object] = {}
    depth = 0

    def start(name: str, attrs: dict[str, str]) -> None:
        nonlocal depth
        if depth == 0:
            seen.update(name=name, attrs=attrs, start=parser.CurrentByteIndex)
        depth += 1

    def end(_: str) -> None:
        nonlocal depth
        depth -= 1
        if depth == 0:
            seen["end"] = parser.CurrentByteIndex

    def doctype(*_: object) -> None:
        raise Unjudged("the project's suppression file declares a DOCTYPE, which dependency-check refuses.")

    parser = expat.ParserCreate()
    parser.StartElementHandler, parser.EndElementHandler, parser.StartDoctypeDeclHandler = start, end, doctype
    try:
        parser.Parse(data, True)
    except (expat.ExpatError, LookupError, ValueError) as exc:  # the last two: an encoding expat cannot decode
        raise Unjudged(f"the project's suppression file is no XML ({printable(str(exc))}).") from exc
    name: str = seen["name"]  # type: ignore[assignment]
    prefix, _, local = name.rpartition(":")
    attrs: dict[str, str] = seen["attrs"]  # type: ignore[assignment]
    if local != "suppressions":
        raise Unjudged(f"the project's suppression file has the root element {printable(name)}, not suppressions.")
    begin: int = seen["start"]  # type: ignore[assignment]
    tag = TAG_RE.match(data, begin)
    if tag is None:
        raise Unjudged("the project's suppression file's root element cannot be read.")
    return name, attrs.get(f"xmlns:{prefix}" if prefix else "xmlns"), begin, tag.end(), seen["end"]  # type: ignore[return-value]


def rule(mark: str, purl: str, element: str, value: str) -> str:
    """One rule. base: dependency-check does not report it as unused, as it would each rule for an id only OSV knows."""
    return (
        f'\n  <{mark}suppress base="true"><{mark}packageUrl>{escape(purl)}</{mark}packageUrl>'
        f"<{mark}{element}>{escape(value)}</{mark}{element}></{mark}suppress>"
    )


def suppressions(project: bytes | None, rules: list[tuple[str, str, str]]) -> bytes:
    """The dependency-check suppression file: the project's own, as written, plus one rule per (packageUrl, element,
    value) in its namespace when that is 1.3 or later, else in 1.3 (the older namespaces' rules are valid in it, and
    packageUrl needs it). Without a project file, or with a prefix-less one with no namespace, the namespace is 1.3. The
    project's file is copied unchanged when there is no rule."""
    current = SUPPRESSION_NS.format(1, 3)
    if project is None:
        body = "".join(rule("", *entry) for entry in rules)
        return (
            f'<?xml version="1.0" encoding="UTF-8"?>\n<suppressions xmlns="{current}">{body}\n</suppressions>\n'.encode(
                "ascii"
            )
        )
    name, namespace, begin, tag_end, close = locate(project)
    if not rules:
        return project
    prefix = name.rpartition(":")[0]
    tag = project[begin:tag_end]
    if namespace is None and prefix:
        raise Unjudged(f"the project's suppression file uses the prefix {printable(prefix)} without declaring it.")
    if namespace is None:
        tag = tag.replace(name.encode(), f'{name} xmlns="{current}"'.encode(), 1)
    elif (found := SUPPRESSION_NS_RE.fullmatch(namespace)) is None:
        raise Unjudged(
            f"the project's suppression file is in the namespace {printable(namespace)},"
            " which dependency-check does not read."
        )
    elif (int(found[1]), int(found[2])) < (1, 3):
        tag = tag.replace(namespace.encode(), current.encode())
    mark = f"{prefix}:" if prefix else ""
    body = "".join(rule(mark, *entry) for entry in rules).encode("ascii")
    if tag.endswith(b"/>"):  # <suppressions .../>: it has no end tag to insert before
        return project[:begin] + tag[:-2].rstrip() + b">" + body + f"\n</{name}>".encode() + project[tag_end:]
    at = len(project[:close].rstrip(b" \t\r\n"))
    return project[:begin] + tag + project[tag_end:at] + body + project[at:]


def judge_osv(effective: str, sbom_path: str, rc: str, report_path: str, project_file: str, out: str) -> None:
    """Judge osv-scanner's run: see the module docstring. OUT is written whatever the outcome (a copy of the project's
    file, else an empty one, until the judgement reaches the rules), as the next dependency-check run reads it."""
    try:
        project = Path(project_file).read_bytes() if project_file and Path(project_file).exists() else None
        Path(out).write_bytes(suppressions(None, []) if project is None else project)
    except OSError as exc:
        raise Unjudged(
            "devkit cannot read the project's suppression file or write the one dependency-check reads"
            f" ({printable(str(exc))})."
        ) from exc
    try:
        entries_, skipped, config_error = accepted_entries(), set(entries()), None
    except Failure as exc:
        entries_, skipped, config_error = [], set(), exc
    if rc not in {"0", "1", "128"}:
        raise Unjudged(
            f"osv-scanner failed (exit {printable(rc)}; 0 and 1 are its results, 128 an SBOM with no package);"
            " see its output above."
        )
    try:
        root, projects = place(modules_of(parse(effective)))
    except Failure as exc:
        raise Unjudged(
            f"the build's effective POM cannot be read for the OSV judgement ({printable(str(exc))})."
        ) from exc
    limit = threshold(root)
    components, described, graph = sbom_of(sbom_path)
    names = {project_.name for project_ in projects}
    left = {name.split(":")[1] for name in skipped}  # the plugin's excludeArtifactId matches the artifactId alone
    shared = [m.name for m in projects if m.name not in skipped and m.name.split(":")[1] in left]
    missing = sorted(names - skipped - {*shared} - described - {c.package for c in components})
    if missing:
        raise Unjudged(
            f"the SBOM lacks the module{'' if len(missing) == 1 else 's'} {', '.join(map(printable, missing))}"
            " of the build, so what it depends on was not checked."
        )
    if lost_deps := sorted(
        m.name for m in projects if m.name not in skipped and m.name not in shared and unresolved(m, graph)
    ):
        raise Unjudged(
            f"the SBOM holds fewer dependencies than {', '.join(map(printable, lost_deps))}"
            f" declare{'s' if len(lost_deps) == 1 else ''}, "
            "and either Maven could not resolve some, most likely because a repository was out of reach, "
            "so OSV would not check them all: rerun make audit; or two declared dependencies resolve to one artifact, "
            "as a relocated one beside its new coordinates does: remove the redundant declaration."
        )
    purls = {(c.package, c.version): c.purl for c in components}
    third_party = {key for key in purls if key[0] not in names}
    findings: list[Finding] = []
    if rc == "128":
        if components:
            raise Unjudged(
                "osv-scanner found no package (exit 128),"
                f" but the SBOM holds {len(components)} component{'' if len(components) == 1 else 's'}."
            )
    else:
        findings, listed = report_of(report_path)
        if lost := sorted(third_party - listed):
            raise Unjudged(
                f"osv-scanner's report leaves out {len(lost)} package{'' if len(lost) == 1 else 's'} of the SBOM: "
                + ", ".join(f"{printable(a)} {printable(b)}" for a, b in lost[:10])
                + (", ..." if len(lost) > 10 else "")
                + "."
            )
        if unknown := sorted({(f.package, f.version) for f in findings} - purls.keys()):
            raise Unjudged(
                f"osv-scanner's report holds findings on {printable(unknown[0][0])} {printable(unknown[0][1])},"
                " which the SBOM does not list."
            )
        if (rc == "1") != bool(findings):
            raise Unjudged(
                f"osv-scanner exited {rc}, but its report holds {'no finding' if rc == '1' else 'findings'};"
                " see its output above."
            )
    if config_error is not None:
        raise config_error

    rows = [
        (finding, [e for e in entries_ if e.package == finding.package and e.id.casefold() in finding.names()])
        for finding in findings
    ]
    matched = {(e.package, e.id.casefold()) for _, accepters in rows for e in accepters}
    unaccepted = [f for f, accepters in rows if not accepters and fails(f.score, limit)]
    ambiguous = [(f, accepters) for f, accepters in rows if len(accepters) > 1]
    stale = [e for e in entries_ if (e.package, e.id.casefold()) not in matched]
    accepted = [(f, accepters[0]) for f, accepters in rows if len(accepters) == 1]
    rules = sorted(
        {
            (
                purls[(f.package, f.version)],
                "cve" if CVE_RE.fullmatch(i) else "vulnerabilityName",
                i.upper() if CVE_RE.fullmatch(i) else i,
            )
            for f, _ in accepted
            for i in (*f.ids, *f.aliases)
            if RULE_ID_RE.fullmatch(i)
        }
    )
    try:
        Path(out).write_bytes(suppressions(project, rules))
    except OSError as exc:
        raise Unjudged(
            f"devkit cannot write the suppression file dependency-check reads ({printable(str(exc))})."
        ) from exc

    lines = [
        f"ERROR: {f.text()}: OSV finding "
        f"{'without a score' if f.score is None else f'at or above failBuildOnCVSS {limit:g}'}, not accepted "
        "in devkit.toml"
        for f in unaccepted
    ]
    lines += [
        f"ERROR: {f.text()} is accepted by {len(a)} entries ({', '.join(e.id for e in a)}); keep one"
        for f, a in ambiguous
    ]
    lines += [
        f"ERROR: stale {ACCEPTED} entry, no OSV finding of the build matches:"
        f" {printable(e.id)} on {printable(e.package)}"
        for e in stale
    ]
    lines += [
        f"ERROR: module {printable(name)} shares its artifactId with a module {ENTRY} accepts,"
        " and the plugin that writes the SBOM leaves out every "
        "module of that artifactId, so its dependencies go unchecked"
        for name in shared
    ]
    if lines:
        remedies = []
        if unaccepted:
            remedies.append(
                f"upgrade the package, or accept the advisory with an {ACCEPTED} entry in devkit.toml"
                " (package, id and a reason)"
            )
        if ambiguous:
            remedies.append(f"keep one {ACCEPTED} entry per finding")
        if stale:
            remedies.append("remove the stale entries from devkit.toml")
        if shared:
            remedies.append("give the module an artifactId no accepted skipped module has")
        print("\n".join(lines), file=sys.stderr)
        print(f"To fix: {'; '.join(remedies)}.", file=sys.stderr)
        sys.exit(1)
    if accepted:
        print("Accepted OSV advisories (devkit.toml):")
        print("\n".join(f"  {f.text()}: {printable(e.reason)}" for f, e in accepted))
    below = sum(1 for f, accepters in rows if not accepters) - len(unaccepted)
    print(
        f"OSV: {len(third_party)} package{'' if len(third_party) == 1 else 's'} matched, no finding at or above "
        f"failBuildOnCVSS {limit:g} beyond the "
        f"{len(accepted)} accepted ({below} below it)."
    )


def check_db(path: str) -> None:
    try:
        with zipfile.ZipFile(path) as archive:
            empty = not archive.namelist()
    except (OSError, zipfile.BadZipFile) as exc:
        raise Unjudged(f"the OSV database is no zip archive ({printable(str(exc))}).") from exc
    if empty:
        raise Unjudged("the OSV database is an empty zip archive.")


def main() -> None:
    try:
        match sys.argv[1:]:
            case ["check-config"]:
                accepted_entries()
                count = len(entries())
                print(f"[java.audit]: {count} skipped module{'' if count == 1 else 's'} accepted.")
            case ["check-poms", effective]:
                judge(effective)
            case ["check-db", archive]:
                check_db(archive)
            case ["excluded"]:
                print(",".join(sorted({name.split(":")[1] for name in entries()})))
            case ["judge", effective, sbom, rc, report, project, out]:
                judge_osv(effective, sbom, rc, report, project, out)
            case _:
                print(
                    "usage: audit.py {check-config|check-poms EFFECTIVE_POM|check-db ZIP|excluded|"
                    "judge EFFECTIVE_POM SBOM RC REPORT PROJECT_SUPPRESSIONS OUT}",
                    file=sys.stderr,
                )
                sys.exit(2)
    except Unjudged as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        print("The OSV check was not made.", file=sys.stderr)
        sys.exit(2)
    except Failure as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
