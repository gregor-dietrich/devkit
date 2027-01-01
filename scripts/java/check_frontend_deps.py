#!/usr/bin/env python3
"""Verify committed frontend deps against the project's minimums and Vaadin's own version manifests.

Meant to run under make (lint, test, install), which sets MVN_CMD: the check asks that Maven for
the local repository, the frontend module's vaadin.version and its vaadin.pnpm.enable, and resolves
the dev bundle with it. vaadin.pnpm.enable decides which files it reads beside package.json: at true
(pnpm) pnpm-lock.yaml and pnpm-workspace.yaml's overrides, at false or undefined (npm)
package-lock.json. The other manager's lockfile fails.

The standard library has no YAML parser, so two strict readers take the shapes pnpm writes. They
read the dependency versions of pnpm-lock.yaml and the overrides of pnpm-workspace.yaml, and refuse
what makes pnpm install something else than what they read: another document layout, a lockfile
field that changes a version, a setting that moves or skips the lockfile. The content of their other
sections is not interpreted, but every line of both files must close its quotes and brackets, as a
YAML parser would otherwise continue a scalar across lines they have already skipped.

It reads two jars from that repository, vaadin-core-internal and the dev bundle, and trusts neither
by path: each must have the SHA-256 java/checksums/checksums.sha256 of the devkit tree this file
sits in lists for it, and is parsed from the bytes that were hashed. A jar the file does not list
(a vaadin.version other than the one devkit's Vaadin parent pins) fails.
"""

import hashlib
import io
import json
import os
import re
import subprocess
import sys
import tomllib
import zipfile
import zlib
from collections.abc import Callable
from pathlib import Path
from typing import Any, NamedTuple, NoReturn, cast

# Repo root is the consuming project: $PROJECT_ROOT, which devkit's make includes
# export to every recipe, else the current working directory.
REPO_ROOT: Path = Path(os.environ.get("PROJECT_ROOT", ".")).resolve()

# Directory holding package.json, package-lock.json or pnpm-lock.yaml and pnpm-workspace.yaml, and the
# pom whose effective vaadin.version and vaadin.pnpm.enable Maven reports. Single-module projects leave
# this at the repo root; multi-module ones pass the Vaadin module (e.g. "gui") as the first argument.
# Keeping the path a parameter is what lets one copy of this file serve both layouts.
FRONTEND_DIR: Path = REPO_ROOT / (sys.argv[1] if len(sys.argv) > 1 else ".")
FRONTEND_POM: Path = FRONTEND_DIR / "pom.xml"

# A concrete dotted version (e.g. "25.2.0"); excludes npm "$ref" overrides and "$var".
SEMVER = re.compile(r"^[0-9]+\.[0-9]+\.[0-9]+")

# Minimums accept stable releases only: a prerelease such as "3.4.16-rc.1" sorts below its release
# and may lack the fix, but parse_version() would rank it at or above the minimum. A validator:
# .fullmatch, as a $ anchor also matches before a trailing newline.
STABLE = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+")

# The pnpm-lock.yaml and pnpm-workspace.yaml readers' grammar.
LOCK_VERSION_LINE = "lockfileVersion: '9.0'"
# A top-level key of either file, plain and of the shape pnpm writes; parse_line reads the rest.
TOP_KEY = re.compile(r"([A-Za-z][A-Za-z0-9]*):(?: |$)")
COLUMN_0 = "expected a blank line, a comment, --- or a top-level key"
# The lines parse_line reads: a quoted scalar closed on its line, a plain scalar's first character, the
# end of a plain key or scalar (a colon followed by a space or the end, or " #"), a block scalar header
# and a comment after a value.
SINGLE_QUOTED = r"'(?:[^']|'')*'"
DOUBLE_QUOTED = r'"(?:[^"\\]|\\.)*"'
QUOTED = re.compile(f"{SINGLE_QUOTED}|{DOUBLE_QUOTED}")
INDICATORS = "-?:,[]{}#&*!|>'\"%@`"
PLAIN_END = re.compile(r" #|:(?: |$)")
BLOCK_HEADER = re.compile(r"[|>][1-9]?[+-]?")
COMMENT = re.compile(r" +#.*")
# Fields pnpm writes at four spaces below an entry or importer, by section (packages: also "version" on
# an entry whose key's version holds a colon: a URL, git or file one), and those that hold dependencies.
LOCK_FIELDS: dict[str, frozenset[str]] = {
    "packages": frozenset(
        [
            "resolution",
            "engines",
            "cpu",
            "os",
            "libc",
            "hasBin",
            "deprecated",
            "peerDependencies",
            "peerDependenciesMeta",
            "bundledDependencies",
        ]
    ),
    "snapshots": frozenset(["dependencies", "optionalDependencies", "transitivePeerDependencies", "optional"]),
    "importers": frozenset(
        [
            "dependencies",
            "devDependencies",
            "optionalDependencies",
            "dependenciesMeta",
            "publishDirectory",
            "linkDirectory",
            "configDependencies",
            "packageManagerDependencies",
        ]
    ),
}
DEPENDENCY_FIELDS = frozenset(
    ["dependencies", "devDependencies", "optionalDependencies", "configDependencies", "packageManagerDependencies"]
)
# Settings of pnpm-workspace.yaml that make pnpm use another lockfile or skip its checks.
REFUSED_SETTINGS = frozenset(
    [
        "gitBranchLockfile",
        "mergeGitBranchLockfiles",
        "lockfileDir",
        "trustLockfile",
        "excludeLinksFromLockfile",
        "cacheDir",
        "storeDir",
        "configDependencies",
        "pnpmfile",
    ]
)
# pnpm's separator between a selector's parent and child: a ">" not preceded by a space, "|" or "@".
OVERRIDE_SEPARATOR = re.compile(r"(?<=[^ |@])>")
OVERRIDE_ENTRY = "expected an overrides entry 'key': value at one indentation"
# A semver range, as pnpm audit --fix writes one: a digit, or comparators, "v" and spaces before the first,
# but no exact version, prereleases included.
RANGE = re.compile(r"(?![0-9]+\.[0-9]+\.[0-9]+(?:[-+][0-9A-Za-z.+-]+)?$)[\^~<>=v ]*[0-9][^:/@]*")

# Location of the core versions manifest inside vaadin-core-internal, newest layout first:
# Vaadin 25.3 moved it from the jar root into META-INF/VAADIN/versions/.
CORE_MANIFEST_MEMBERS: tuple[str, ...] = (
    "META-INF/VAADIN/versions/vaadin-core-versions.json",
    "vaadin-core-versions.json",
)

# The bundle jar whose package-lock.json carries the versions vaadin-core-versions.json omits.
# Vaadin's dev mode resolves it, but no gate's build does, so the check resolves it itself. The
# prod bundle, which a build does resolve, carries no package-lock.json (Vaadin 25.0-25.3: only
# config/stats.json).
BUNDLE_ARTIFACT = "vaadin-dev-bundle"

# The trusted listing, derived from this file's own location, never an argument or the environment:
# no caller can point the trust root elsewhere (scripts/lib/mvn_checked.sh does the same from
# BASH_SOURCE).
CHECKSUMS: Path = Path(__file__).resolve().parents[2] / "java" / "checksums" / "checksums.sha256"

# Pinned rather than "help:evaluate": the bare prefix resolves the plugin's latest release from
# repository metadata, which floats and is re-fetched daily.
HELP_EVALUATE = "org.apache.maven.plugins:maven-help-plugin:3.6.0:evaluate"
# Pinned for the same reason, at java/parent/pom.xml's dependency-plugin.version (tests/run.sh holds them
# equal). make lint and make test run its build-classpath goal at this version too: a bump regenerates
# tests/gate_properties.txt and classifies the rows that change (docs/contract.md, Parent POM).
DEPENDENCY_GET = "org.apache.maven.plugins:maven-dependency-plugin:3.11.0:get"

# Upper bound for one Maven call; resolving the dev bundle downloads it on first use.
MAVEN_TIMEOUT = 600

# A listing line of the core jar, whose version directory is the vaadin.version the listing carries.
CORE_JAR_LINE = re.compile(r"com/vaadin/vaadin-core-internal/([^/]+)/vaadin-core-internal-\1\.jar")

# Remedy printed when a @vaadin/* component has drifted off its manifest version.
REGEN_HINT = (
    "Regenerate the committed frontend files at the pinned Vaadin version "
    '(.devkit/docs/contract.md, "Vaadin parent", has the command), '
    "or pin a devkit release whose Vaadin parent carries the version they were generated from."
)


def load_min_pins(toml_path: Path) -> dict[str, str]:
    """Read the project's npm minimums, "<npm-package>" = "<min>", from [frontend.min-pins].

    The project names the security-sensitive packages that Vaadin's frontend generator can
    silently re-pin below a safe minimum on rebuild. Fails closed: a missing file or table is
    an error; an empty table declares none.
    """
    table = f"[frontend.min-pins] in {toml_path}"
    remedy = (
        "List the project's npm minimums there (an empty table declares none); "
        "when upgrading from v0.1.x, see .devkit/docs/upgrade/from-v0.1.x.md."
    )
    if not toml_path.is_file():
        raise ValueError(f"Missing {table}: no such file. {remedy}")
    try:
        with toml_path.open("rb") as handle:
            frontend = tomllib.load(handle).get("frontend")
    except ValueError as exc:  # TOMLDecodeError and UnicodeDecodeError both subclass it
        raise ValueError(f"{toml_path} is not valid TOML: {exc}") from exc
    if not isinstance(frontend, dict) or "min-pins" not in frontend:
        raise ValueError(f"Missing {table}. {remedy}")
    frontend_map = cast(dict[str, Any], frontend)
    stray = sorted(frontend_map.keys() - {"min-pins", "licenses"})  # licenses: frontend_licenses.py reads it
    if stray:
        raise ValueError(
            f"Unknown key(s) under [frontend] in {toml_path}: {', '.join(stray)}; "
            "only [frontend.min-pins] and [frontend.licenses] are read."
        )
    pins = frontend_map["min-pins"]
    if not isinstance(pins, dict):
        raise ValueError(f"{table} must be a table.")
    pins_map = cast(dict[str, Any], pins)
    for pkg, minimum in pins_map.items():
        # An unquoted dotted name (chart.js = "1.2.3") parses as a TOML dotted key: a nested table.
        if isinstance(minimum, dict):
            raise ValueError(f'{pkg}.* in {table} is a table: quote package names that contain ".", "@" or "/".')
        if not isinstance(minimum, str) or not STABLE.fullmatch(minimum):
            raise ValueError(f"{pkg} = {json.dumps(minimum, default=str)} in {table} is not a stable x.y.z version.")
    return cast(dict[str, str], pins_map)


def maven_cmd() -> str:
    """Return the Maven command make's scripts export as MVN_CMD (get_maven.sh)."""
    mvn = os.environ.get("MVN_CMD")
    if not mvn:
        raise LookupError("MVN_CMD is not set: run this check through make (make lint, make test or make install).")
    return mvn


def maven_evaluate(expression: str, *args: str) -> str:
    """Ask Maven, run from REPO_ROOT without recursing into modules, for an expression's effective value.

    -B keeps ANSI colour out of the answer and of the error lines -q still prints.
    """
    command = [maven_cmd(), "-B", "-q", "-N", HELP_EVALUATE, f"-Dexpression={expression}", "-DforceStdout", *args]
    result = subprocess.run(command, cwd=REPO_ROOT, capture_output=True, text=True, timeout=MAVEN_TIMEOUT, check=False)
    if result.returncode != 0:
        output = (result.stdout + result.stderr).strip()
        raise ValueError(f"Maven failed to evaluate {expression} (exit {result.returncode}):\n{output}")
    return result.stdout.strip()


def read_vaadin_version() -> str:
    """Return the frontend module's effective vaadin.version as Maven reports it."""
    version = maven_evaluate("vaadin.version", "-f", str(FRONTEND_POM))
    if not STABLE.fullmatch(version):
        raise ValueError(f'Maven reports vaadin.version as "{version}" for {FRONTEND_POM}, not an x.y.z version.')
    return version


def read_pnpm_enabled() -> bool:
    """Return whether the frontend module's effective vaadin.pnpm.enable is true, as Maven reports it.

    Maven prints "null object or invalid expression" for a property no pom defines: Vaadin's own
    default, npm.
    """
    value = maven_evaluate("vaadin.pnpm.enable", "-f", str(FRONTEND_POM))
    if value not in ("true", "false", "null object or invalid expression"):
        raise ValueError(f'Maven reports vaadin.pnpm.enable as "{value}" for {FRONTEND_POM}, not true or false.')
    return value == "true"


def maven_local_repo() -> Path:
    """Return Maven's effective local repository (settings, -Dmaven.repo.local, .mvn/maven.config)."""
    repo = maven_evaluate("settings.localRepository")
    path = REPO_ROOT / repo
    if not repo or not path.is_dir():
        raise ValueError(f'Maven reports the local repository as "{repo}", which is not a directory.')
    return path


def load_json(path: Path) -> Any:
    """Read a JSON file, naming it when it does not parse."""
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except ValueError as exc:  # JSONDecodeError and UnicodeDecodeError both subclass it
        raise ValueError(f"{path} is not valid JSON: {exc}") from exc


def read_lines(path: Path) -> list[str]:
    """Read a YAML file as UTF-8 text, split on "\\n" and "\\r\\n" only.

    str.splitlines() also splits at U+2028, U+0085 and others, where a YAML parser would not. A lone
    "\\r" fails: it ends a line for a YAML parser, but not where pnpm looks for "---".
    """
    try:
        text = path.read_bytes().decode("utf-8").replace("\r\n", "\n")
    except UnicodeDecodeError as exc:
        raise ValueError(f"{path} is not valid UTF-8: {exc}") from exc
    if "\r" in text:
        raise ValueError(f"{path} holds a carriage return without a newline after it.")
    return text.split("\n")


def yaml_error(path: Path, number: int, line: str, expected: str) -> ValueError:
    """Name the file, line number and line the strict readers cannot place, and what they expect."""
    return ValueError(f"{path}:{number}: {expected}: {line!r}")


class LineError(ValueError):
    """A line the strict readers cannot place; the message says what they expect."""


class YamlLine(NamedTuple):
    """One line as parse_line reads it: key and value as written (quotes included), no comment."""

    indent: int
    dashes: int  # the "- " prefixes
    key: str | None
    value: str
    block: int | None  # the column a block scalar's text must be deeper than, when the value opens one


def quoted_end(text: str, start: int = 0) -> int:
    """Return where the quoted scalar at text[start:] ends."""
    match = QUOTED.match(text, start)
    if not match:
        raise LineError("expected every quote closed on its line")
    return match.end()


def flow_end(text: str) -> int:
    """Return where the flow collection at the start of text ends.

    A quote may open only where it cannot be part of a plain scalar for one reader and not the other:
    directly after "{", "[", "," or ": ". A "#" may stand only inside a word, where it opens no comment.
    """
    closers: list[str] = []
    opener = True
    i = 0
    while i < len(text):
        char = text[i]
        if char in "'\"":
            if not opener:
                raise LineError("expected a quote in a flow collection only after { [ , or a colon")
            i, opener = quoted_end(text, i), False
            continue
        if char == "#" and text[i - 1] in " ,:[]{}'\"":
            raise LineError("expected no comment inside a flow collection")
        if char in "[{":
            closers.append("]" if char == "[" else "}")
            opener = True
        elif char in "]}":
            if not closers or closers.pop() != char:
                break
            opener = False
            if not closers:
                return i + 1
        elif char == "," or text.startswith(": ", i):
            opener = True
        elif char != " ":
            opener = False
        i += 1
    raise LineError("expected every flow collection closed on its line")


def check_plain(text: str) -> None:
    """Fail unless text may be a plain scalar: no YAML indicator first ("-" and a non-space is none)."""
    if not text or (text[0] in INDICATORS and not (text[0] == "-" and text[1:2] not in ("", " "))):
        raise LineError("expected a plain scalar that opens with no YAML indicator (anchor, tag, alias, ? key)")


def parse_line(line: str) -> YamlLine:
    """Read a line of either file: spaces, "- " prefixes, a key, a value and a comment, all closed on the line.

    A value is a quoted scalar, a flow collection, a block scalar header or a plain scalar. It fails
    on anything else: those are the shapes in which a YAML parser could continue a quote or a bracket
    across lines this check skips, or read what it does not.
    """
    if "\t" in line:
        raise LineError("expected no tab outside a block scalar")
    indent = column = dash = len(line) - len(line.lstrip(" "))
    dashes = 0
    while line.startswith("- ", column):
        dash, dashes, column = column, dashes + 1, column + 1
        while line.startswith(" ", column):
            column += 1
    rest = line[column:].rstrip(" ")
    if not rest:
        raise LineError("expected a key or a value")
    key: str | None = None
    if rest[0] in "'\"":
        end = quoted_end(rest)
        if rest.startswith(":", end) and rest[end + 1 : end + 2] in ("", " "):
            key, rest = rest[:end], rest[end + 1 :]
    elif rest[0] not in "[{|>":
        match = PLAIN_END.search(rest)
        if match and match.group().startswith(":"):
            key, rest = rest[: match.start()].rstrip(" "), rest[match.end() :]
            check_plain(key)
    rest = rest.lstrip(" ")
    if key is not None and (not rest or rest[0] == "#"):
        return YamlLine(indent, dashes, key, "", None)
    block: int | None = None
    if rest[0] in "'\"":
        end = quoted_end(rest)
    elif rest[0] in "[{":
        end = flow_end(rest)
    elif header := BLOCK_HEADER.match(rest):
        if key is None and not dashes:
            raise LineError("expected a block scalar below a key or a list item")
        end, block = header.end(), column if key is not None else dash
    else:
        text = rest.partition(" #")[0].rstrip(" ")
        check_plain(text)
        if re.search(r":(?: |$)", text):
            raise LineError("expected no ': ' or trailing ':' in a plain scalar")
        end = len(text)
    if rest[end:] and not COMMENT.fullmatch(rest[end:]):
        raise LineError("expected nothing but a comment after the value")
    return YamlLine(indent, dashes, key, rest[:end], block)


def inside_block(line: str, column: int) -> bool:
    """Return whether the line is text of a block scalar whose header's key is at column."""
    return not line.strip(" ") or len(line) - len(line.lstrip(" ")) > column


def unquote(text: str) -> str:
    """Return the text of a scalar that starts and ends with one kind of quote; any other text as it is.

    A quote or backslash inside would need decoding, which this check does not do: it fails.
    """
    if len(text) > 1 and text[0] == text[-1] and text[0] in "'\"":
        if text[0] in text[1:-1] or "\\" in text:
            raise LineError("expected a quoted scalar without a quote or backslash inside")
        return text[1:-1]
    return text


def strip_peers(version: str) -> str:
    """Return version without its peer suffix, which is complete, balanced "(...)" groups ending it.

    Anything else, a suffix with a (patch_hash=...) group included, stays part of the version, so that
    it fails as a version other than the expected one.
    """
    base, paren, suffix = version.partition("(")
    suffix = paren + suffix
    depth = 0
    for char in suffix:
        depth += (char == "(") - (char == ")")
        if depth < 0 or (depth == 0 and char not in "()"):
            return version
    return version if depth or not paren or "(patch_hash=" in suffix else base


PACKAGE_ENTRY = "expected a package entry 'name@version': at two spaces"
PACKAGE_FIELD = (
    "expected a field pnpm writes below a packages: entry, at four spaces ('version' only on a URL, git or "
    "file entry), then lines that close their quotes and brackets"
)


class LockDocument:
    """What read_pnpm_lock has seen of one document: versions found, and where in a section it is."""

    def __init__(self) -> None:
        self.found: dict[str, set[str]] = {}
        self.versions = 0  # lockfileVersion lines
        self.seen: set[str] = set()  # packages:, importers: and snapshots: keys
        self.section: str | None = None
        self.closed = False  # the section is written {}
        self.prev = 0  # indentation of the section's last line
        self.entry = self.empty = self.colon = self.fields = self.holds = False
        self.name = ""  # the dependency a line of an importer or snapshot is in

    def record(self, name: str, version: str) -> None:
        """Add a version of a package."""
        self.found.setdefault(name, set()).add(strip_peers(version))


def read_section_line(doc: LockDocument, parsed: YamlLine) -> None:
    """Take a line below a packages:, snapshots: or importers: key into doc; fail where pnpm would not write it."""
    section, indent, key = cast(str, doc.section), parsed.indent, parsed.key
    if key and key[0] == '"':  # pnpm writes single quotes
        raise LineError("")
    if section != "packages" and (indent % 2 or indent > (8 if section == "importers" else 6) or indent > doc.prev + 2):
        raise LineError("")
    if indent == 2:
        if parsed.dashes or not key or parsed.value not in ("", "{}"):
            raise LineError("")
        name = unquote(key)
        doc.entry, doc.empty, doc.fields, doc.holds, doc.colon = True, parsed.value == "{}", False, False, False
        if section == "packages":
            at = name.find("@", 1)
            if at < 0 or at == len(name) - 1:
                raise LineError("")
            doc.colon = ":" in name[at + 1 :]
            doc.record(name[:at], name[at + 1 :])
    elif indent == 4:
        allowed = LOCK_FIELDS[section] | ({"version"} if doc.colon else set())
        if not doc.entry or doc.empty or parsed.dashes or key not in allowed:
            raise LineError("")
        doc.fields, doc.holds = True, key in DEPENDENCY_FIELDS
        if doc.holds and parsed.value:
            raise LineError("")
    else:
        if indent < 4 or not doc.fields:
            raise LineError("")
        if doc.holds and indent == 6:
            doc.name = unquote(key or "")
            if parsed.dashes or doc.name in ("", "<<") or parsed.value[:1] in ("[", "{"):
                raise LineError("")
            if parsed.value:
                doc.record(doc.name, unquote(parsed.value))
        elif doc.holds and indent == 8:
            if key not in ("specifier", "version") or parsed.dashes or not parsed.value:
                raise LineError("")
            if key == "version":
                doc.record(doc.name, unquote(parsed.value))
    doc.prev = indent


class LockReader:
    """Takes the lines of a pnpm-lock.yaml one by one, as one document or a config document and the project's."""

    def __init__(self) -> None:
        self.docs: list[LockDocument] = []
        self.leading = False  # the first line is ---: pnpm reads a config document, then the project's
        self.block: int | None = None

    def feed(self, number: int, line: str) -> None:
        """Take one line; fail with LineError when it is not one the reader accepts."""
        if self.block is not None:
            if inside_block(line, self.block):
                return
            self.block = None
        if line == "---":
            if not (number == 1 or (self.leading and len(self.docs) == 1)):
                raise LineError("expected --- only as the first line, then once more after the config document")
            self.leading = self.leading or number == 1
            self.docs.append(LockDocument())
        elif line.strip(" ") and not line.startswith("#"):
            if not self.docs:
                self.docs.append(LockDocument())
            doc = self.docs[-1]
            if not line.startswith(" "):
                self.top(doc, line)
            elif doc.section is None:
                raise LineError("expected a top-level key before an indented line")
            elif doc.section == "lockfileVersion":
                raise LineError("expected nothing below lockfileVersion")
            elif doc.section not in LOCK_FIELDS:
                self.block = parse_line(line).block
            elif doc.closed:
                raise LineError(f"expected nothing below {doc.section}: {{}}")
            else:
                self.section_line(doc, line)

    def top(self, doc: LockDocument, line: str) -> None:
        """Take a column-0 line."""
        match = TOP_KEY.match(line)
        if not match:
            raise LineError(COLUMN_0)
        key = match.group(1)
        doc.section, doc.closed, doc.entry, doc.fields, doc.prev = key, False, False, False, 0
        if key == "lockfileVersion":
            if line != LOCK_VERSION_LINE:
                raise LineError(f"expected {LOCK_VERSION_LINE}")
            doc.versions += 1
            return
        one = f"expected one {key}: with nothing or {{}} after the colon"
        parsed = parse_line(line)
        self.block = parsed.block
        if key in LOCK_FIELDS:
            if key in doc.seen or parsed.value not in ("", "{}"):
                raise LineError(one)
            doc.seen.add(key)
            doc.closed = parsed.value == "{}"

    def section_line(self, doc: LockDocument, line: str) -> None:
        """Take an indented line of packages:, snapshots: or importers:."""
        section, indent = cast(str, doc.section), len(line) - len(line.lstrip(" "))
        if section != "packages":
            expected = f"expected a line of {section}: as pnpm writes it"
        else:
            expected = PACKAGE_ENTRY if indent <= 2 or not doc.entry else PACKAGE_FIELD
        try:
            parsed = parse_line(line)
            read_section_line(doc, parsed)
        except LineError:
            raise LineError(expected) from None
        self.block = parsed.block


def read_pnpm_lock(path: Path) -> tuple[dict[str, set[str]], dict[str, set[str]]]:
    """Return package name -> versions of pnpm-lock.yaml, in all its documents and in the project's alone.

    What a dependency in importers: or snapshots: resolves to, its peer suffix left out, is a version of
    that dependency too: another package's for an alias ("is-odd@3.0.1") or a link, which pnpm installs
    under the dependency's name while packages: lists the other one only.

    pnpm reads a file whose first line is --- as a config document and the project's, and any other
    file as one document. A strict reader for the fields pnpm writes: each document has exactly one
    lockfileVersion 9.0, the project's an importers: section; below packages:, snapshots: and importers:
    only pnpm's own fields at their own indentation (a "version:", "id:" or "name:" in an entry would
    change what pnpm installs). The content of other sections is not interpreted, but every line must
    close its quotes and brackets.
    """
    reader = LockReader()
    for number, line in enumerate(read_lines(path), 1):
        try:
            reader.feed(number, line)
        except LineError as exc:
            raise yaml_error(path, number, line, str(exc)) from None
    docs = reader.docs
    if reader.leading and len(docs) < 2:
        raise ValueError(f"{path}: the first line --- has no second document, so pnpm reads the lockfile as empty.")
    for index, doc in enumerate(docs, 1):
        if doc.versions != 1:
            raise ValueError(
                f"{path}: document {index} holds {doc.versions} lockfileVersion lines, "
                f"expected one: {LOCK_VERSION_LINE}"
            )
    if not docs or "importers" not in docs[-1].seen:
        raise ValueError(f"{path} has no importers: section in its project document (expected {LOCK_VERSION_LINE}).")
    found: dict[str, set[str]] = {}
    for doc in docs:
        for name, versions in doc.found.items():
            found.setdefault(name, set()).update(versions)
    return found, docs[-1].found


def override_package(key: str) -> str:
    """Return the package an overrides key targets, as pnpm parses a selector: parent>child@range."""
    target = OVERRIDE_SEPARATOR.split(key, maxsplit=1)[-1].strip(" ")
    at = target.find("@", 1)
    return target if at < 0 else target[:at]


def read_workspace_overrides(path: Path) -> tuple[dict[str, set[str]], dict[str, set[str]]]:
    """Return package name -> versions of pnpm-workspace.yaml's overrides:, and package name -> ranges.

    A strict reader: it refuses the settings that make pnpm use another lockfile or skip its checks,
    and reads overrides: at most once, with nothing or {} after it, as "key: value" lines at one
    indentation (the exact self reference "$name" left out). A value that is a semver range is returned
    apart, the lockfile holding what it resolves to. Other sections are not interpreted, but every line
    must close its quotes and brackets.
    """
    exact: dict[str, set[str]] = {}
    ranges: dict[str, set[str]] = {}
    started = seen = flow = False  # a --- or key; an overrides: key; overrides: {}
    section: str | None = None
    indent: int | None = None
    block: int | None = None
    for number, line in enumerate(read_lines(path), 1):
        try:
            if block is not None:
                if inside_block(line, block):
                    continue
                block = None
            if not line.strip(" ") or line.lstrip(" ").startswith("#"):
                continue
            if line == "---":
                if started:
                    raise LineError("expected --- only before the first key")
                started = True
            elif not line.startswith(" "):
                item = line.startswith("- ") and section not in (None, "overrides")
                match = TOP_KEY.match(line)
                if not item and not match:
                    raise LineError("expected a blank line, a comment, a list item, --- or a top-level key")
                key = match.group(1) if match and not item else None
                if key in REFUSED_SETTINGS:
                    raise LineError(f"expected no {key}: pnpm then uses another lockfile or skips checks; remove it")
                one = "expected one overrides: with nothing or {} after the colon"
                parsed = parse_line(line)
                block = parsed.block
                if key is not None:
                    started, section = True, key
                if key == "overrides":
                    if parsed.value not in ("", "{}") or seen:
                        raise LineError(one)
                    seen, flow, indent = True, parsed.value == "{}", None
            elif section is None:
                raise LineError("expected a top-level key before an indented line")
            elif section != "overrides":
                block = parse_line(line).block
            else:
                try:
                    parsed = parse_line(line)
                    name, value = unquote(parsed.key or ""), unquote(parsed.value)
                except LineError:
                    raise LineError(OVERRIDE_ENTRY) from None
                if (
                    flow
                    or parsed.dashes
                    or not parsed.key
                    or not parsed.value
                    or parsed.block is not None
                    or parsed.value[0] in "[{"
                    or indent not in (None, parsed.indent)
                    or name == "<<"
                    or not name.isascii()  # pnpm trims more than spaces
                ):
                    raise LineError(OVERRIDE_ENTRY)
                indent, package = parsed.indent, override_package(name)
                if value != "$" + package:
                    (ranges if RANGE.fullmatch(value) else exact).setdefault(package, set()).add(value)
        except LineError as exc:
            raise yaml_error(path, number, line, str(exc)) from None
    return exact, ranges


def collect_manifest_versions(obj: Any, out: dict[str, str]) -> None:
    """Recursively record npmName -> jsVersion pairs from a Vaadin versions manifest."""
    if isinstance(obj, dict):
        mapping = cast(dict[str, Any], obj)
        npm = mapping.get("npmName")
        js = mapping.get("jsVersion")
        if isinstance(npm, str) and isinstance(js, str):
            out.setdefault(npm, js)
        for value in mapping.values():
            collect_manifest_versions(value, out)
    elif isinstance(obj, list):
        for value in cast(list[Any], obj):
            collect_manifest_versions(value, out)


def read_listing() -> dict[str, str]:
    """Return the trusted listing as repository path -> SHA-256, without its blank or half lines."""
    listed: dict[str, str] = {}
    for line in CHECKSUMS.read_text(encoding="utf-8").splitlines():
        digest, _, path = line.partition("  ")
        if digest.strip() and path.strip():
            listed[path.strip()] = digest.strip()
    if not listed:
        raise ValueError(f"{CHECKSUMS} lists no jar.")
    return listed


def require_listed(repo: Path, listed: dict[str, str], jars: list[Path]) -> None:
    """Fail naming the first of these jars the listing has no line for, and the version it does carry."""
    for jar_path in jars:
        rel = jar_path.relative_to(repo).as_posix()
        if rel not in listed:
            carried = ", ".join(sorted({m.group(1) for m in map(CORE_JAR_LINE.fullmatch, listed) if m}))
            raise ValueError(
                f"{rel} is not listed in {CHECKSUMS}, which carries "
                + (f"vaadin.version {carried}" if carried else "no Vaadin")
                + ": use the vaadin.version devkit's Vaadin parent pins."
            )


def read_verified_jar(repo: Path, listed: dict[str, str], jar_path: Path) -> bytes:
    """Return the jar's bytes once they have the SHA-256 the trusted listing holds for it.

    The caller parses these bytes, never the path again, so what was hashed is what is read.
    """
    want = listed[jar_path.relative_to(repo).as_posix()]
    try:
        data = jar_path.read_bytes()
    except MemoryError as exc:  # a planted file too big to read
        raise ValueError(f"{jar_path} is too large to read.") from exc
    if hashlib.sha256(data).hexdigest() != want:
        raise ValueError(
            f"The bytes of {jar_path} do not have the SHA-256 {want} that {CHECKSUMS} lists. "
            "Delete it from the local repository and run 'make install' to resolve it again; "
            "a repeat points at a tampered mirror or proxy."
        )
    return data


def load_bundle_versions(repo: Path, listed: dict[str, str], jar_path: Path, out: dict[str, str]) -> None:
    """Fill in @vaadin/* versions from a Vaadin bundle jar's package-lock.json (gaps only)."""
    with zipfile.ZipFile(io.BytesIO(read_verified_jar(repo, listed, jar_path))) as jar:
        members = [n for n in jar.namelist() if n.endswith("/package-lock.json") and "node_modules" not in n]
        if not members:
            raise LookupError(f"No package-lock.json found in {jar_path}.")
        lock = json.loads(jar.read(members[0]))
    packages = lock.get("packages") if isinstance(lock, dict) else None
    seen = 0
    if isinstance(packages, dict):
        for key, raw_entry in cast(dict[str, Any], packages).items():
            name = key.split("node_modules/")[-1]
            if name.startswith("@vaadin/") and isinstance(raw_entry, dict):
                version = cast(dict[str, Any], raw_entry).get("version")
                if isinstance(version, str):
                    out.setdefault(name, version)
                    seen += 1
    # A lock without one @vaadin/ entry means the bundle's format changed under the check.
    if not seen:
        raise LookupError(f"The package-lock.json in {jar_path} lists no @vaadin/ package.")


def vaadin_jar(repo: Path, artifact: str, version: str) -> Path:
    """Return where the local repository keeps com.vaadin:<artifact>:<version>."""
    return repo / "com" / "vaadin" / artifact / version / f"{artifact}-{version}.jar"


def load_expected_versions(repo: Path, version: str) -> dict[str, str]:
    """Build the authoritative npmName -> version map from resolved Vaadin jars."""
    core_jar = vaadin_jar(repo, "vaadin-core-internal", version)
    listed = read_listing()
    require_listed(repo, listed, [core_jar, vaadin_jar(repo, BUNDLE_ARTIFACT, version)])
    if not core_jar.is_file():
        raise FileNotFoundError(
            f"Vaadin manifest jar not found: {core_jar}\n"
            "Run 'make install' first so the Vaadin jars are resolved locally."
        )
    expected: dict[str, str] = {}
    with zipfile.ZipFile(io.BytesIO(read_verified_jar(repo, listed, core_jar))) as jar:
        names = set(jar.namelist())
        member = next((m for m in CORE_MANIFEST_MEMBERS if m in names), None)
        if member is None:
            raise LookupError(f"None of {list(CORE_MANIFEST_MEMBERS)} found in {core_jar}.")
        collect_manifest_versions(json.loads(jar.read(member)), expected)

    # A few @vaadin/* packages (e.g. common-frontend, vaadin-themable-mixin) are shipped
    # by Vaadin but omitted from vaadin-core-versions.json. Vaadin's dev bundle jar
    # carries their resolved versions; use it to fill the gaps (core manifest still wins).
    load_bundle_versions(repo, listed, find_bundle_jar(repo, version), expected)
    return expected


def find_bundle_jar(repo: Path, version: str) -> Path:
    """Return the Vaadin dev bundle jar, resolving it through Maven (MVN_CMD) if it is missing."""
    jar = vaadin_jar(repo, BUNDLE_ARTIFACT, version)
    if jar.is_file():
        return jar
    resolve = ["-N", DEPENDENCY_GET, f"-Dartifact=com.vaadin:{BUNDLE_ARTIFACT}:{version}", "-Dtransitive=false"]
    print(f"Resolving {BUNDLE_ARTIFACT} {version}...", flush=True)
    subprocess.run([maven_cmd(), "-q", *resolve], cwd=REPO_ROOT, timeout=MAVEN_TIMEOUT, check=False)
    if not jar.is_file():
        raise FileNotFoundError(
            f"Vaadin bundle jar not found: {jar}\n"
            "It carries the @vaadin/* versions the core manifest omits. Resolve it with 'make install'."
        )
    return jar


def collect_pkg_json(obj: Any, wanted: Callable[[str], bool], out: dict[str, set[str]]) -> dict[str, set[str]]:
    """Recursively collect the concrete version declarations of the wanted packages from package.json."""
    if isinstance(obj, dict):
        for key, value in cast(dict[str, Any], obj).items():
            if isinstance(value, str) and wanted(key) and SEMVER.match(value):
                out.setdefault(key, set()).add(value)
            else:
                collect_pkg_json(value, wanted, out)
    elif isinstance(obj, list):
        for value in cast(list[Any], obj):
            collect_pkg_json(value, wanted, out)
    return out


def collect_lock_versions(lock: dict[str, Any]) -> dict[str, set[str]]:
    """Collect resolved versions of every package from package-lock.json."""
    out: dict[str, set[str]] = {}
    packages = lock.get("packages", {})
    if isinstance(packages, dict):
        for key, raw_entry in cast(dict[str, Any], packages).items():
            if isinstance(raw_entry, dict):
                version = cast(dict[str, Any], raw_entry).get("version")
                if isinstance(version, str):
                    out.setdefault(key.split("node_modules/")[-1], set()).add(version)
    return out


def parse_version(value: str) -> tuple[int, ...]:
    """Parse a dotted version string into a tuple of integers for ordered comparison."""
    parts: list[int] = []
    for chunk in value.split("."):
        digits = re.match(r"[0-9]+", chunk)
        parts.append(int(digits.group(0)) if digits else 0)
    return tuple(parts)


def check_min_pins(
    min_pins: dict[str, str],
    files: dict[str, dict[str, set[str]]],
    lock: str | None,
    project_locked: dict[str, set[str]],
) -> list[str]:
    """Check that the project's pinned packages meet their minimum version in every file.

    files maps each file that holds versions (package.json, pnpm-workspace.yaml's overrides, and the
    lockfile named lock) to its package -> versions; a pin one of the others declares is declared. The
    lockfile must hold the pin, in project_locked: the versions of the document that is the project's.
    """
    errors: list[str] = []
    declaring = " and ".join(name for name in files if name != lock)
    for pkg, minimum in min_pins.items():
        if not any(found.get(pkg) for name, found in files.items() if name != lock):
            errors.append(f"{pkg} missing version in {declaring} (require >= {minimum}).")
        if lock is not None and not project_locked.get(pkg):
            errors.append(f"{pkg} missing version in {lock} (require >= {minimum}).")
        for label, found in files.items():
            for version in sorted(found.get(pkg, set())):
                if not STABLE.fullmatch(version) or parse_version(version) < parse_version(minimum):
                    errors.append(f"{pkg} is {version} in {label} (require stable >= {minimum}).")
    return errors


def check_vaadin_versions(label: str, found: dict[str, set[str]], expected: dict[str, str]) -> tuple[list[str], bool]:
    """Check that every @vaadin/* version matches Vaadin's manifest; returns (errors, drift).

    Drift is a wrong version, which the regeneration remedy helps with; not an alias, a link or a patch.
    """
    errors: list[str] = []
    drift = False
    for pkg in sorted(name for name in found if name.startswith("@vaadin/")):
        for version in sorted(found[pkg]):
            if pkg not in expected:
                errors.append(f"{pkg} ({version}) in {label} has no entry in the Vaadin version manifest.")
            elif version != expected[pkg]:
                errors.append(f"{pkg} is {version} in {label}, expected {expected[pkg]} per the Vaadin manifest.")
                drift = drift or bool(SEMVER.match(version) and "(" not in version)
    return errors, drift


def fail(errors: list[str], drift: bool = False) -> NoReturn:
    """Print each error (and the regeneration remedy on drift), then exit 1."""
    for error in errors:
        print(f"ERROR: {error}", file=sys.stderr)
    if drift:
        print(f"       {REGEN_HINT}", file=sys.stderr)
    print("Frontend dependency check FAILED.", file=sys.stderr)
    sys.exit(1)


def workspace_above() -> Path | None:
    """Return the nearest pnpm-workspace.yaml above FRONTEND_DIR, up to the repo root, which pnpm uses instead."""
    for directory in FRONTEND_DIR.parents:
        if not directory.is_relative_to(REPO_ROOT):
            break
        if (directory / "pnpm-workspace.yaml").is_file():
            return directory / "pnpm-workspace.yaml"
    return None


def main() -> None:
    pkg_json_path = FRONTEND_DIR / "package.json"
    npm_lock_path = FRONTEND_DIR / "package-lock.json"
    pnpm_lock_path = FRONTEND_DIR / "pnpm-lock.yaml"
    workspace_path = FRONTEND_DIR / "pnpm-workspace.yaml"
    contract = '.devkit/docs/contract.md, "Vaadin parent"'

    print("Checking pinned frontend dependencies...", flush=True)
    try:
        min_pins = load_min_pins(REPO_ROOT / "devkit.toml")
    except (ValueError, OSError) as exc:
        fail([str(exc)])

    # Which package manager Vaadin's build runs decides which lockfile it keeps and which it deletes.
    try:
        pnpm = read_pnpm_enabled()
    except (OSError, ValueError, LookupError, subprocess.SubprocessError) as exc:
        fail([str(exc)])
    if pnpm and npm_lock_path.is_file():
        fail(
            [
                f"package-lock.json exists, but vaadin.pnpm.enable is true for {FRONTEND_POM}: the frontend build "
                f"uses pnpm and deletes it. Move the project to pnpm-lock.yaml ({contract}), "
                "or set vaadin.pnpm.enable to false in that pom to stay on npm."
            ]
        )
    if not pnpm and pnpm_lock_path.is_file():
        fail(
            [
                f"pnpm-lock.yaml exists, but vaadin.pnpm.enable is not true for {FRONTEND_POM}: the check takes the "
                "frontend for an npm one, and a build that uses npm deletes the file. If the build uses pnpm, set "
                f"the property to true in that pom ({contract}); otherwise remove the file."
            ]
        )

    def guarded(name: str) -> bool:
        return name in min_pins or name.startswith("@vaadin/")

    errors: list[str] = []
    files: dict[str, dict[str, set[str]]] = {}  # file name -> package -> versions
    lock: str | None = None
    project_locked: dict[str, set[str]] = {}
    try:
        pkg_json = load_json(pkg_json_path)
        if not isinstance(pkg_json, dict):
            raise ValueError(f"{pkg_json_path} is not a JSON object.")
        files["package.json"] = collect_pkg_json(pkg_json, guarded, {})
        if pnpm:
            fields = {"packageManager": pkg_json, "devEngines.packageManager": pkg_json.get("devEngines")}
            present = [
                name for name, holder in fields.items() if isinstance(holder, dict) and "packageManager" in holder
            ]
            if present:
                raise ValueError(
                    f"{pkg_json_path} sets {' and '.join(present)}, which can make pnpm run another version than the "
                    "one Vaadin runs, without a message; remove it."
                )
            above = None if workspace_path.is_file() else workspace_above()
            if above is not None:
                raise ValueError(
                    f"{above} exists, but {FRONTEND_DIR} has no pnpm-workspace.yaml: pnpm then uses that directory's "
                    "pnpm-lock.yaml and settings, which this check does not read. Add a pnpm-workspace.yaml "
                    "to the frontend directory, or remove that one."
                )
            ranges: dict[str, set[str]] = {}
            if workspace_path.is_file():
                files["pnpm-workspace.yaml"], ranges = read_workspace_overrides(workspace_path)
            if pnpm_lock_path.is_file():
                lock = "pnpm-lock.yaml"
                files[lock], project_locked = read_pnpm_lock(pnpm_lock_path)
            else:
                errors.extend(
                    f"{pkg} is overridden to the range {value} in pnpm-workspace.yaml: a range needs a committed "
                    "pnpm-lock.yaml, which holds the version that is installed, or an exact version."
                    for pkg in sorted(filter(guarded, ranges))
                    for value in sorted(ranges[pkg])
                )
        elif npm_lock_path.is_file():
            pkg_lock = load_json(npm_lock_path)
            if not isinstance(pkg_lock, dict):
                raise ValueError(f"{npm_lock_path} is not a JSON object.")
            lock = "package-lock.json"
            files[lock] = project_locked = collect_lock_versions(cast(dict[str, Any], pkg_lock))
    except (OSError, ValueError) as exc:
        fail([str(exc)])

    # Check 1: the project's security-sensitive minimum version pins.
    errors.extend(check_min_pins(min_pins, files, lock, project_locked))

    # Check 2: @vaadin/* components must match Vaadin's own version manifest.
    try:
        version = read_vaadin_version()
        print(f"Verifying @vaadin/* components against Vaadin {version} manifest...", flush=True)
        expected = load_expected_versions(maven_local_repo(), version)
    except (
        OSError,
        ValueError,
        LookupError,
        EOFError,
        RuntimeError,  # NotImplementedError among them: a jar member compressed in an unsupported way
        zipfile.BadZipFile,
        zlib.error,
        subprocess.SubprocessError,
    ) as exc:
        fail([*errors, str(exc)])

    drift = False
    for label, found in files.items():
        file_errors, file_drift = check_vaadin_versions(label, found, expected)
        errors.extend(file_errors)
        drift = drift or file_drift

    if errors:
        fail(errors, drift)

    print("Frontend dependency check passed.")


if __name__ == "__main__":
    main()
