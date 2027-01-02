#!/usr/bin/env python3
"""Report pom.xml version properties whose artifacts have a newer release in the repositories
DEVKIT_MAVEN_MIRROR lists, else devkit's default list.

A version property is the unit of work: it is what you edit to bump, and one property can
pin several artifacts (${vaadin.version} covers three). The artifacts behind each property
are resolved from the pom so the repository can be queried by real groupId:artifactId.

Multi-module projects are scanned as the root pom plus every <modules> pom, those of modules
and of profiles included; module poms inherit the root pom's properties, and dependencies between
the project's own modules are skipped (they are not published). Poms are read as
parent_check.load() reads them.

A version is its dot-separated numbers, trailing zeros ignored, plus a qualifier: its words make
it a release (RELEASE_QUALIFIERS), a pre-release (PRE_RELEASE), never an upgrade target, or a
flavour (any other word). A pin is offered releases of its own flavour or of none.
"""

import http.client
import os
import re
import signal
import sys
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
import xml.parsers.expat
from pathlib import Path
from typing import NamedTuple

# The sibling is found under -I too, which keeps the script directory off sys.path.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import parent_check

# The consuming project's root pom.
POM_PATH: Path = parent_check.REPO_ROOT / "pom.xml"

# Elements that declare a Maven coordinate: plain dependencies (incl. dependencyManagement),
# build plugins (incl. the ones inside profiles), annotationProcessorPaths entries and
# build extensions.
COORDINATE_TAGS = ("dependency", "plugin", "path", "extension")

# <plugin> may omit <groupId>; Maven then assumes its own plugin group.
DEFAULT_PLUGIN_GROUP = "org.apache.maven.plugins"

# The list DEVKIT_MAVEN_MIRROR defaults to (docs/contract.md, Parent POM). The shell side holds
# the same list on one line; tests/version_check_test.sh checks the two are equal.
DEFAULT_MIRRORS = (
    "https://maven.vptr.de/central",
    "https://maven-central.storage-download.googleapis.com/maven2",
    "https://repo.maven.apache.org/maven2",
)
# The rule every Java target holds each entry of DEVKIT_MAVEN_MIRROR to (docs/contract.md,
# Parent POM):
# https://HOST[/PATH], no @ anywhere, no query, fragment, whitespace or control character.
MIRROR_URL = re.compile(r"https://[^/@?#\s\x00-\x1f\x7f]+(/[^?#\s\x00-\x1f\x7f]*)?")
REQUEST_TIMEOUT = 15  # per socket operation
# Seconds of wall clock for one whole metadata lookup (connect, TLS, headers, redirects, body), a
# trickling server included; a DNS lookup that ignores signals is bounded only by the resolver.
LOOKUP_DEADLINE = 60
MAX_METADATA_BYTES = 1024 * 1024  # 1 MiB: maven-metadata.xml is kilobytes (the largest on Central is about 65 KB)

# A version from the metadata that is printed (a <versions> entry, a <release>/<latest> marker, notes
# included) must look like one: no space, comma or colon to forge another artifact's entry with, no
# control character, at most 100 characters.
MARKER = re.compile(r"[0-9A-Za-z][0-9A-Za-z.+_-]{0,99}")

# The versions this report can order: dot-separated ASCII numbers, then at most one qualifier that
# starts with a letter.
VERSION = re.compile(r"([0-9]+(?:\.[0-9]+)*)(?:[.-]([A-Za-z][0-9A-Za-z]*(?:[.-][0-9A-Za-z]+)*))?")
# [ab] counts only before a digit (b01), as in Maven; what follows in rc-1, beta.4 or rc.1-1a2b3c4 stays with its word.
PRE_RELEASE = re.compile(
    r"(?:alpha|beta|[ab](?=[0-9])|rc|cr|m|milestone|pre?|preview|ea|snapshot)[0-9]*(?:[.-][0-9].*)?"
)
RELEASE_QUALIFIERS = ("final", "ga", "release")

PLACEHOLDER = re.compile(r"\$\{([^}]+)\}")

# Guard against a property cycle (${a} -> ${b} -> ${a}) while resolving placeholders.
MAX_RESOLVE_DEPTH = 10


class Coordinate(NamedTuple):
    """A Maven groupId:artifactId."""

    group: str
    artifact: str

    def __str__(self) -> str:
        return f"{self.group}:{self.artifact}"


class Version(NamedTuple):
    """A parsed version."""

    numbers: tuple[int, ...]  # without trailing zeros
    flavour: str  # lower case, "" for none
    pre_release: bool


class Pin(NamedTuple):
    """One edit site in the pom: a version property and every artifact it pins."""

    name: str  # property name, or "group:artifact" when a version is hardcoded
    version: str
    coordinates: list[Coordinate]


class PomScan(NamedTuple):
    """Everything the pom parse yields."""

    pins: list[Pin]
    artifact_count: int
    notes: list[str]  # what the reader should know about declarations skipped or at odds
    unmapped_properties: list[str]  # *.version properties no artifact resolves to


def get_properties(root: ET.Element) -> dict[str, str]:
    """The pom's properties: the project's own over its profiles', the last of a duplicated one, as in Maven."""
    entries = parent_check.elements(root, parent_check.PROPERTIES[::-1])
    return {entry.tag: (entry.text or "").strip(parent_check.XML_SPACE) for entry in entries}


def resolve(value: str, properties: dict[str, str], depth: int = 0) -> str | None:
    """Expand ${...} placeholders from the pom properties; None if any cannot be resolved."""
    if "${" not in value:
        return value
    if depth >= MAX_RESOLVE_DEPTH:
        return None
    resolved = value
    for name in PLACEHOLDER.findall(value):
        replacement = properties.get(name)
        if replacement is None:
            return None
        expanded = resolve(replacement, properties, depth + 1)
        if expanded is None:
            return None
        resolved = resolved.replace(f"${{{name}}}", expanded)
    return resolved


def project_coordinate(root: ET.Element) -> Coordinate | None:
    """The pom's own groupId:artifactId, with the groupId inherited from <parent> if absent."""
    group, artifact, _ = parent_check.coordinates(root)
    return Coordinate(group, artifact) if group and artifact else None


def read_poms(root_pom: Path) -> list[ET.Element]:
    """The root pom followed by the pom of every module, of a module or a profile too.
    Raises parent_check.Failure where one cannot be read."""
    poms = [(root_pom, parent_check.load(root_pom))]
    seen = {root_pom.resolve()}  # a module cycle, through a symlink too, ends here
    for location, root in poms:  # grows while walked
        for module in parent_check.elements(root, parent_check.MODULES):
            path = parent_check.pom_file(location.parent, (module.text or "").strip(parent_check.XML_SPACE))
            if path is not None and (real := parent_check.resolved(path)) not in seen:
                seen.add(real)
                poms.append((path, parent_check.load(path)))
    return [root for _, root in poms]


def get_version_pins(roots: list[ET.Element]) -> PomScan:
    """Group every version-pinned artifact in the poms under the property that pins it.

    Artifacts without a version of their own are managed by an imported BOM and cannot be
    bumped here; those and any unresolvable declaration are summarised in the notes instead.
    """
    # Module poms inherit the root pom's properties; a module's own definition wins.
    base_properties = get_properties(roots[0])
    # The reactor's own modules are not published; dependencies between them are skipped
    # rather than looked up.
    reactor = {c for c in (project_coordinate(root) for root in roots) if c is not None}

    pins: dict[str, Pin] = {}
    notes: list[str] = []
    all_properties: dict[str, str] = dict(base_properties)
    artifacts = 0
    managed = 0
    internal = 0

    for root in roots:
        properties = {**base_properties, **get_properties(root)}
        all_properties.update(properties)

        for element in root.iter():
            tag = element.tag
            if tag not in COORDINATE_TAGS:
                continue

            raw_artifact = parent_check.text(element, "artifactId")
            if raw_artifact is None:
                continue  # e.g. spotless' <eclipse> block, which is not a coordinate

            raw_version = parent_check.text(element, "version")
            if raw_version is None:
                managed += 1  # version comes from an imported BOM or the parent; nothing to bump here
                continue

            raw_group = parent_check.text(element, "groupId")
            if raw_group is None:
                if tag != "plugin":
                    continue
                raw_group = DEFAULT_PLUGIN_GROUP

            group = resolve(raw_group, properties)
            artifact = resolve(raw_artifact, properties)
            if group is None or artifact is None:
                notes.append(f"{raw_group}:{raw_artifact}:{raw_version}: unresolved property, skipped")
                continue

            coordinate = Coordinate(group, artifact)
            if coordinate in reactor:
                internal += 1
                continue

            version = resolve(raw_version, properties)
            if version is None:
                notes.append(f"{raw_group}:{raw_artifact}:{raw_version}: unresolved property, skipped")
                continue

            match = PLACEHOLDER.fullmatch(raw_version)
            # A hardcoded version has no property to bump, so the coordinate itself is the edit site.
            name = match.group(1) if match else str(coordinate)

            pin = pins.setdefault(name, Pin(name, version, []))
            # A module's own value of the property, or a second hardcoded version, changes what a bump means.
            if version != pin.version:
                notes.append(f"{name} resolves to both {pin.version} and {version}, checking {pin.version}")
            # The same property legitimately pins several artifacts.
            if coordinate not in pin.coordinates:
                pin.coordinates.append(coordinate)
                artifacts += 1

    if managed:
        notes.append(f"{managed} artifact(s) without an explicit version (managed by a BOM or the parent), skipped")
    if internal:
        notes.append(f"{internal} dependency declaration(s) on the project's own modules, skipped")

    unmapped = sorted(name for name in all_properties if name.endswith(".version") and name not in pins)
    return PomScan(sorted(pins.values()), artifacts, notes, unmapped)


def parse_version(version: str) -> Version | None:
    """The parsed version, or None where MARKER or VERSION does not match."""
    match = VERSION.fullmatch(version) if MARKER.fullmatch(version) else None
    numbers = parent_check.dotted(match[1]) if match else None
    if match is None or numbers is None:
        return None
    words = re.split(r"[.-](?=[a-z])", match[2].lower()) if match[2] else []
    flavour = (word for word in words if word not in RELEASE_QUALIFIERS and not PRE_RELEASE.fullmatch(word))
    return Version(numbers, "-".join(flavour), any(PRE_RELEASE.fullmatch(word) for word in words))


def offered(version: str, flavour: str) -> Version | None:
    """The parsed version if a pin of flavour can be bumped to it: a release of that flavour or of none."""
    parsed = parse_version(version)
    return None if parsed is None or parsed.pre_release or parsed.flavour not in ("", flavour) else parsed


def repositories() -> list[str]:
    """The base URLs to query, in order: DEVKIT_MAVEN_MIRROR's entries, validated as every Java
    target does, else the default list."""
    mirror = os.environ.get("DEVKIT_MAVEN_MIRROR", "")
    # Never printed: the checks keep a secret out of the URLs that the header prints.
    if "@" in mirror:
        sys.exit(
            "ERROR: DEVKIT_MAVEN_MIRROR names a user or password (user@ or user:password@), "
            "which devkit would print; use a mirror that needs none"
        )
    # Exactly the shell's separators: str.split() would also cut at U+00A0 or U+001C, which \s
    # then refuses.
    entries = re.findall(r"[^ \t\n]+", mirror) or list(DEFAULT_MIRRORS)
    if not all(MIRROR_URL.fullmatch(entry) for entry in entries):
        sys.exit(
            "ERROR: each entry of DEVKIT_MAVEN_MIRROR must be an https:// base URL with a host and no "
            "query, fragment, whitespace or control character"
        )
    return list(dict.fromkeys(entry.removesuffix("/") for entry in entries))


class HttpsOnlyRedirects(urllib.request.HTTPRedirectHandler):
    """Follow a redirect only to https, as the pinned-Maven download does."""

    def redirect_request(self, req, fp, code, msg, headers, newurl) -> urllib.request.Request | None:
        if urllib.parse.urlsplit(newurl).scheme != "https":
            return None  # urllib then raises the 3xx as an HTTPError
        if fp is not None:
            fp.close()  # the base class then reads b"", not the redirect's whole (unbounded) body
        new = super().redirect_request(req, fp, code, msg, headers, newurl)
        if new is not None:
            # ProxyHandler re-adds it for a proxied host; a host in no_proxy must not get it.
            new.headers.pop("Proxy-authorization", None)
        return new


def refuse_doctype(content: bytes) -> None:
    """Raise ET.ParseError on a DOCTYPE (ElementTree expands internal entities), ExpatError on a malformed body."""

    def refuse(*_):
        raise ET.ParseError("DOCTYPE declared")

    parser = xml.parsers.expat.ParserCreate()
    parser.StartDoctypeDeclHandler = refuse
    parser.Parse(content, True)


class LookupTimeout(Exception):
    """The lookup's wall-clock deadline passed; not an OSError, which socket.create_connection would swallow."""


def lookup_timed_out(signum: int, frame: object) -> None:
    """SIGALRM handler: abandon the lookup in progress."""
    raise LookupTimeout(f"lookup timed out after {LOOKUP_DEADLINE}s")


signal.signal(signal.SIGALRM, lookup_timed_out)
OPENER = urllib.request.build_opener(HttpsOnlyRedirects)


def get_latest_version(bases: list[str], group: str, artifact: str, flavour: str = "") -> str | None:
    """Return the newest release of an artifact that a pin of flavour can be bumped to, from the first of
    bases that answers, or None. Between equal numbers the flavour's own release wins.

    An answer of 5xx or 429 moves on to the next repository; any other status, an oversized or
    malformed body is final. A repository that gives no answer or times out is removed from bases,
    in place, so the caller's later lookups skip it.

    Central's <latest>/<release> markers routinely point at pre-releases (maven-compiler-plugin
    advertises 4.0.0-beta-4, quarkus-bom 3.38.0.CR1), which would report false upgrades, so the
    releases among <versions> decide. The markers are only a fallback for artifacts that
    publish no release this pin can be bumped to.
    """
    path = urllib.parse.quote(group.replace(".", "/") + "/" + artifact)  # an odd character is the mirror's 404
    for base in list(bases):
        url = f"{base}/{path}/maven-metadata.xml"
        try:
            signal.setitimer(signal.ITIMER_REAL, LOOKUP_DEADLINE)
            try:
                body = bytearray()
                with OPENER.open(url, timeout=REQUEST_TIMEOUT) as response:
                    while chunk := response.read1(65536):  # chunks, so the size cap is checked as they arrive
                        body += chunk
                        if len(body) > MAX_METADATA_BYTES:
                            print(
                                f"Error: {group}:{artifact} — metadata over {MAX_METADATA_BYTES} bytes, given up",
                                file=sys.stderr,
                            )
                            return None
            finally:
                signal.setitimer(signal.ITIMER_REAL, 0)
            content = bytes(body)
        except urllib.error.HTTPError as exc:
            print(f"Error: status {exc.code} for {group}:{artifact} from {base}", file=sys.stderr)
            if exc.code == 429 or 500 <= exc.code <= 599:
                continue
            return None
        except (urllib.error.URLError, OSError, http.client.HTTPException, ValueError, LookupTimeout) as exc:
            print(
                f"Error: {group}:{artifact} — {str(exc)!r} from {base}, which the rest of this run skips",
                file=sys.stderr,
            )
            bases.remove(base)
            continue
        break
    else:
        return None

    try:
        refuse_doctype(content)
        versioning = ET.fromstring(content).find("versioning")
    # LookupError, ValueError: an unknown or multi-byte encoding declaration
    except (ET.ParseError, xml.parsers.expat.ExpatError, LookupError, ValueError) as exc:
        print(f"Error: {group}:{artifact} — malformed metadata ({str(exc)!r})", file=sys.stderr)
        return None
    if versioning is None:
        print(f"Error: {group}:{artifact} — metadata without <versioning>", file=sys.stderr)
        return None

    releases: dict[str, Version] = {}
    for candidate in versioning.iterfind("versions/version"):
        version = (candidate.text or "").strip()
        if (parsed := offered(version, flavour)) is not None:
            releases[version] = parsed
    if releases:
        return max(releases, key=lambda v: (releases[v].numbers, releases[v].flavour == flavour))

    for marker in ("release", "latest"):
        element = versioning.find(marker)
        latest = element.text.strip() if element is not None and element.text else ""
        if MARKER.fullmatch(latest):
            return latest

    print(f"Error: {group}:{artifact} — no version found in metadata", file=sys.stderr)
    return None


def get_bump_target(pin: Pin, bases: list[str]) -> tuple[str | None, str, list[str]]:
    """Find the version to report for a pin, its status against the pin (compare()), and any notes.

    One property bumped to a version that not all of its artifacts have released would break
    the build, so the lowest of their latest releases by numbers wins (they usually agree; between
    equal numbers the pin's own flavour, and a note says what differs), and a pin with an artifact
    that could not be checked gets no target at all. A latest that is no release the pin can be
    bumped to (a <release>/<latest> marker) orders against nothing: once the latests differ and one
    of them is such a marker, the pin is not compared, whatever its own version.
    """
    pinned = parse_version(pin.version)
    flavour = pinned.flavour if pinned else ""
    latest_per_artifact: dict[Coordinate, str] = {}
    for coordinate in pin.coordinates:
        latest = get_latest_version(bases, coordinate.group, coordinate.artifact, flavour)
        if latest is None:
            return None, "unchecked", [f"could not check {coordinate}"]
        latest_per_artifact[coordinate] = latest

    candidates = list(latest_per_artifact.values())
    if len(set(candidates)) == 1:
        return candidates[0], compare(pin.version, candidates[0]), []
    releases: dict[str, Version] = {}
    for version in candidates:
        if (parsed := offered(version, flavour)) is None:
            listed = ", ".join(sorted(f"{coordinate} at {v}" for coordinate, v in latest_per_artifact.items()))
            return version, "unordered", [f"{pin.name} not compared, a latest release cannot be ordered: {listed}"]
        releases[version] = parsed
    target = min(candidates, key=lambda v: (releases[v].numbers, releases[v].flavour != flavour))
    others = ", ".join(sorted(f"{coordinate} at {v}" for coordinate, v in latest_per_artifact.items() if v != target))
    note = f"{pin.name} held at {target}, the lowest of its artifacts' latest releases; others: {others}"
    return target, compare(pin.version, target), [note]


def compare(current: str, latest: str) -> str:
    """Classify a pinned version against the latest release (newest offered, else a <release>/<latest> marker's)."""
    if current == latest:
        return "current"
    pinned = parse_version(current)
    new = offered(latest, pinned.flavour) if pinned else None
    if pinned is None or new is None:
        return "unordered"
    # a pre-release orders below the release of its own numbers
    if new.numbers > pinned.numbers or (pinned.pre_release and new.numbers == pinned.numbers):
        return "outdated"
    if pinned.pre_release:
        return "prerelease"  # of a release newer than the latest one
    return "ahead" if new.numbers < pinned.numbers else "current"


def describe(pin: Pin) -> str:
    """Render a pin's artifacts, dropping the groupId when it is shared by all of them."""
    if len(pin.coordinates) == 1:
        return str(pin.coordinates[0])
    groups = {coordinate.group for coordinate in pin.coordinates}
    if len(groups) == 1:
        return f"{groups.pop()}:({', '.join(c.artifact for c in pin.coordinates)})"
    return ", ".join(str(coordinate) for coordinate in pin.coordinates)


def main() -> None:
    if not POM_PATH.is_file():
        print(f"ERROR: {POM_PATH} not found.", file=sys.stderr)
        sys.exit(1)
    bases = repositories()

    try:
        roots = read_poms(POM_PATH)
    except parent_check.Failure as exc:
        sys.exit(f"ERROR: {exc}")
    scan = get_version_pins(roots)
    print(
        f"Checking {len(scan.pins)} version properties "
        f"({scan.artifact_count} artifacts) against {', then '.join(bases)}...\n"
    )

    results: list[tuple[Pin, str, str]] = []  # pin, latest, status
    unchecked: list[Pin] = []
    notes = scan.notes

    for pin in scan.pins:
        target, status, pin_notes = get_bump_target(pin, bases)
        notes.extend(pin_notes)
        if target is None:
            unchecked.append(pin)
            continue
        results.append((pin, target, status))

    outdated = [entry for entry in results if entry[2] == "outdated"]
    if outdated:
        width = max(len(pin.name) for pin, _, _ in outdated)
        print(f"Outdated ({len(outdated)}):")
        for pin, target, _ in outdated:
            arrow = f"{pin.version} -> {target}"
            print(f"  {pin.name:<{width}}  {arrow:<22}  {describe(pin)}")
        print()

    print(f"Up to date: {sum(1 for entry in results if entry[2] == 'current')}")
    for pin, target, status in results:
        if status == "ahead":
            print(f"  {pin.name} pinned at {pin.version}, newer than the latest release {target}")
        elif status == "unordered":
            print(f"  {pin.name} pinned at {pin.version}, cannot be ordered against {target}, not compared")
        elif status == "prerelease":
            print(f"  {pin.name} pinned at pre-release {pin.version} (latest stable {target})")

    if unchecked:
        print(f"\nCould not check ({len(unchecked)}):")
        for pin in unchecked:
            print(f"  {pin.name} ({pin.version})")

    if notes or scan.unmapped_properties:
        print("\nNotes:")
        for note in dict.fromkeys(notes):  # one line for what several modules declare alike
            print(f"  {note}")
        for name in scan.unmapped_properties:
            print(f"  property {name} pins no Maven artifact, not checked")


if __name__ == "__main__":
    main()
