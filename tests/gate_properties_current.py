#!/usr/bin/env python3
"""Check that gate_properties.txt is the user properties the gate plugins' goals read, as their descriptors list them.

Usage: gate_properties_current.py [--write] CHECKSUMS REPOSITORY SNAPSHOT
       gate_properties_current.py --audit CHECKSUMS REPOSITORY
  CHECKSUMS  the trusted checksums file (java/checksums/checksums.sha256): it must list exactly one jar of each
             plugin in PLUGINS
  REPOSITORY a local Maven repository root, holding those jars
  SNAPSHOT   the snapshot (tests/gate_properties.txt)
  --write    write the computed rows to SNAPSHOT instead of comparing

A user property (-Dname=value in MAVEN_ARGS, .mvn/maven.config or a pom's properties) reaches a mojo parameter
only where the plugin descriptor (META-INF/maven/plugin.xml) binds the parameter to ${name}. The snapshot holds one
row per such binding of the goals in PLUGINS: the plugin's artifactId, the property name, the parameter's name and
its default, tab separated, sorted and without duplicates. A plugin bump that adds a property, renames its parameter or
moves a default fails the check until the snapshot is regenerated, and the failure asks that each changed row be
classified: a pin in java/parent/pom.xml, a forced -D in scripts/lib/forced_args.sh (a name without a default takes
both, or an exception in pins_forced of tests/run.sh), or another class docs/contract.md, Parent POM, gives, and get
its line, with that class, in tests/gate_properties_classified.txt (the shell part fails without it). Parameters the
descriptor marks not editable and the bindings whose root (the text before the first dot) names one of Maven's own
objects (project, session, settings, ...) are not user properties and are left out. dependency-check-maven is not in
the snapshot: the contract accepts its properties wholesale, except the ones make audit forces and judges.
cyclonedx-maven-plugin is in it, as make audit reads its SBOM: the rows scripts/java/audit.sh forces are classified
force. A property a plugin's code reads by itself, as Spotless does ratchetFrom, has no row.

--audit holds those to the descriptor of dependency-check-maven's aggregate goal instead: each of the eight settings of
scripts/java/audit.py's SETTINGS, and skip, must be a parameter of that name bound to ${property} with the default
audit.py assumes (the descriptor gives none for a Boolean the plugin treats as true when unset), and the read-only
parameters it refuses to see configured must exist. A plugin bump that renames or re-defaults one fails it, naming the
parameter, until audit.py and scripts/java/audit.sh follow. It also holds each key of audit.py's INTERNAL, which
dependency-check reads as a system property past its parameters and audit.sh forces, to the value of
dependencycheck.properties in the listed dependency-check-core jar (the key's fallback key's, where the file has none):
a bump that changes one fails it, naming the key. The plugin's own mojo.properties is merged over the core file, so one
that names a key of INTERNAL fails too.

The check verifies each jar's SHA-256 against the listing, reads the descriptor from the verified bytes and fails
unless SNAPSHOT holds, line for line, the rows they give, naming the rows each side lacks and the command that
regenerates the file. A missing SNAPSHOT, listing, jar or descriptor, a goal a descriptor lacks or gives no
<configuration>, a hash mismatch and a count other than one all fail it; it never passes without comparing the two.

tests/run.sh's java part runs it; tests/gate_properties_current_test.sh tests its failures with synthetic jars.
"""

import io
import re
import sys
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # -I drops the script's directory
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts" / "java"))
from vaadin_node_version import fail, lines, listed, verified

# artifactId -> (group path in the repository, goals whose properties the gates read)
PLUGINS = {
    "maven-compiler-plugin": ("org/apache/maven/plugins", ["compile", "testCompile"]),
    "maven-surefire-plugin": ("org/apache/maven/plugins", ["test"]),
    "maven-failsafe-plugin": ("org/apache/maven/plugins", ["integration-test", "verify"]),
    "jacoco-maven-plugin": ("org/jacoco", ["prepare-agent", "report", "check"]),
    "maven-checkstyle-plugin": ("org/apache/maven/plugins", ["check"]),
    "spotbugs-maven-plugin": ("com/github/spotbugs", ["check", "spotbugs"]),
    "maven-pmd-plugin": ("org/apache/maven/plugins", ["check", "cpd-check", "pmd", "cpd"]),
    "spotless-maven-plugin": ("com/diffplug/spotless", ["check"]),
    "license-maven-plugin": ("org/codehaus/mojo", ["add-third-party"]),
    "maven-enforcer-plugin": ("org/apache/maven/plugins", ["enforce"]),
    "maven-dependency-plugin": ("org/apache/maven/plugins", ["build-classpath"]),
    "cyclonedx-maven-plugin": ("org/cyclonedx", ["makeAggregateBom"]),
}
DESCRIPTOR = "META-INF/maven/plugin.xml"
BINDING = re.compile(r"\$\{([^${}]+)\}")
# the roots of Maven's own objects (a binding's text before its first dot), which a user property does not set
OWN = {
    "project",
    "session",
    "mojoExecution",
    "plugin",
    "settings",
    "reactorProjects",
    "basedir",
    "localRepository",
    "mojo",
}
AUDIT_PLUGIN = ("org/owasp", "dependency-check-maven", "aggregate")
AUDIT_CORE = ("org/owasp", "dependency-check-core", "dependencycheck.properties")
AUDIT_MOJO = "mojo.properties"  # in the plugin jar
# the default-value a descriptor holds where it differs from the default audit.py assumes: none, for a Boolean the
# plugin reads as true when unset
DESCRIPTOR_DEFAULT = {"jarAnalyzerEnabled": ""}
REGENERATE = (
    "python3 -I tests/gate_properties_current.py --write java/checksums/checksums.sha256 ~/.m2/repository "
    "tests/gate_properties.txt"
)


def jar(paths: dict[str, str], checksums: Path, artifact: str) -> str:
    """The one listed jar of ARTIFACT's plugin as its path; any other count fails naming what was found."""
    pattern = re.compile(re.escape(f"{PLUGINS[artifact][0]}/{artifact}/") + rf"([^/\s]+)/{re.escape(artifact)}-\1\.jar")
    found = sorted(path for path in paths if pattern.fullmatch(path))
    return (
        found[0]
        if len(found) == 1
        else fail(f"{checksums} must list exactly one {artifact} jar, found: {', '.join(found) or 'none'}")
    )


def escaped(value: str) -> str:
    """VALUE on one line: backslash, tab, line feed and carriage return written as escapes."""
    return value.replace("\\", "\\\\").replace("\t", "\\t").replace("\n", "\\n").replace("\r", "\\r")


def rows(artifact: str, data: bytes, label: str) -> set[str]:
    """The rows of the listed goals of ARTIFACT's descriptor in the jar bytes DATA, which LABEL names in failures."""
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            root = ET.fromstring(archive.read(DESCRIPTOR))
    except (KeyError, zipfile.BadZipFile, ET.ParseError) as error:
        fail(f"{label} holds no readable {DESCRIPTOR}: {error!r}")
    mojos = {mojo.findtext("goal"): mojo for mojo in root.iterfind("mojos/mojo")}
    result: set[str] = set()
    for goal in PLUGINS[artifact][1]:
        mojo = (
            mojos[goal]
            if goal in mojos
            else fail(f"{label} has no goal {goal}; fix PLUGINS in {Path(__file__).name} first")
        )
        configuration = mojo.find("configuration")
        configuration is not None or fail(
            f"{label} has no <configuration> for goal {goal}; fix PLUGINS in {Path(__file__).name} first"
        )
        fixed = {
            parameter.findtext("name")
            for parameter in mojo.iterfind("parameters/parameter")
            if (parameter.findtext("editable") or "").strip() == "false"
        }
        for child in configuration:
            binding = BINDING.fullmatch((child.text or "").strip())
            if binding and child.tag not in fixed and binding[1].split(".")[0] not in OWN:
                result.add(f"{artifact}\t{binding[1]}\t{child.tag}\t{escaped(child.get('default-value') or '')}")
    return result


def audit_problems(data: bytes, label: str) -> list[str]:
    """What the aggregate goal's descriptor in the jar bytes DATA holds other than audit.py expects, one line each."""
    import audit  # scripts/java/audit.py, which holds the settings it judges and audit.sh forces

    try:
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            root = ET.fromstring(archive.read(DESCRIPTOR))
    except (KeyError, zipfile.BadZipFile, ET.ParseError) as error:
        fail(f"{label} holds no readable {DESCRIPTOR}: {error!r}")
    goal = AUDIT_PLUGIN[2]
    mojo = next((m for m in root.iterfind("mojos/mojo") if m.findtext("goal") == goal), None)
    configuration = None if mojo is None else mojo.find("configuration")
    configuration is not None or fail(f"{label} has no <configuration> for goal {goal}")
    parameters = {child.tag: child for child in configuration}
    problems = []
    wanted = [(s.name, s.prop, DESCRIPTOR_DEFAULT.get(s.name, s.default)) for s in audit.SETTINGS] + [
        ("skip", audit.PROPERTY, "false")
    ]
    for name, prop, default in wanted:
        found = parameters.get(name)
        if found is None:
            problems.append(f"{name} is no parameter of {goal}")
            continue
        text, actual = (found.text or "").strip(), found.get("default-value") or ""
        if text != f"${{{prop}}}" or actual != default:
            problems.append(
                f"{name} is bound to {text!r} with default {actual!r},"
                f" audit.py expects ${{{prop}}} with default {default!r}"
            )
    problems += [f"{name} is no parameter of {goal}" for name in sorted(audit.READ_ONLY - parameters.keys())]
    return problems


def properties(data: bytes, name: str, label: str) -> dict[str, str]:
    """The keys and values of the properties file NAME in the jar bytes DATA (=, : or a blank between them; comments and
    blank lines dropped)."""
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            content = archive.read(name).decode("iso-8859-1")
    except (KeyError, zipfile.BadZipFile) as error:
        fail(f"{label} holds no readable {name}: {error!r}")
    held = {}
    for line in content.splitlines():
        if (line := line.strip()) and line[0] not in "#!" and (split := re.match(r"([^=:\s]+)\s*[=:]?\s*(.*)", line)):
            held[split[1]] = split[2].strip()
    return held


def internal_problems(core: bytes, plugin: bytes, label: str) -> list[str]:
    """What the properties of dependency-check-core in the jar bytes CORE hold other than audit.py's INTERNAL expects,
    and the keys of INTERNAL the plugin's mojo.properties, which is merged over them, names."""
    import audit  # scripts/java/audit.py

    held = properties(core, AUDIT_CORE[2], label)
    problems = []
    for key, value, fallback in audit.INTERNAL:
        actual = held.get(key, held.get(fallback) if fallback else None)
        if actual != value:
            problems.append(f"{key} is {actual!r} in {AUDIT_CORE[2]}, audit.py expects {value!r}")
    keys = {i.key for i in audit.INTERNAL}
    problems += [
        f"{AUDIT_MOJO} of the plugin names {key}, which overrides {AUDIT_CORE[2]} and audit.py reads there"
        for key in sorted(properties(plugin, AUDIT_MOJO, label).keys() & keys)
    ]
    return problems


def audit_main(checksums: Path, repo: Path) -> int:
    paths = listed(checksums)

    def one(group: str, artifact: str) -> str:
        pattern = re.compile(re.escape(f"{group}/{artifact}/") + rf"([^/\s]+)/{re.escape(artifact)}-\1\.jar")
        found = sorted(path for path in paths if pattern.fullmatch(path))
        return (
            found[0]
            if len(found) == 1
            else fail(f"{checksums} must list exactly one {artifact} jar, found: {', '.join(found) or 'none'}")
        )

    plugin, core = one(*AUDIT_PLUGIN[:2]), one(*AUDIT_CORE[:2])
    plugin_jar = verified(paths, plugin, repo, checksums)
    problems = audit_problems(plugin_jar, str(repo / plugin))
    problems += internal_problems(verified(paths, core, repo, checksums), plugin_jar, str(repo / core))
    if problems:
        fail(
            "\n".join(
                [
                    f"{AUDIT_PLUGIN[1]}'s {AUDIT_PLUGIN[2]} goal and {AUDIT_CORE[1]}"
                    " are not what make audit forces and judges:",
                    *(f"  {p}" for p in problems),
                    "follow the plugin in SETTINGS and INTERNAL of scripts/java/audit.py and in scripts/java/audit.sh",
                ]
            )
        )
    print(
        f"{AUDIT_PLUGIN[1]}'s {AUDIT_PLUGIN[2]} goal binds the settings make audit forces and judges as audit.py "
        f"expects, and {AUDIT_CORE[1]} holds the values of its internal keys"
    )
    return 0


def main(argv: list[str]) -> int:
    if argv[:1] == ["--audit"]:
        return audit_main(Path(argv[1]), Path(argv[2])) if len(argv) == 3 else (print(__doc__, file=sys.stderr) or 2)
    write = argv[:1] == ["--write"]
    args = argv[1:] if write else argv
    if len(args) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    checksums, repo, snapshot = Path(args[0]), Path(args[1]), Path(args[2])
    write or snapshot.is_file() or fail(f"{snapshot} is missing")
    paths = listed(checksums)
    computed: set[str] = set()
    for artifact in PLUGINS:
        rel = jar(paths, checksums, artifact)
        computed |= rows(artifact, verified(paths, rel, repo, checksums), str(repo / rel))
    generated = sorted(computed)
    if write:
        snapshot.write_text("".join(f"{row}\n" for row in generated), encoding="utf-8")
        print(f"wrote {len(generated)} rows to {snapshot}")
        return 0
    current = snapshot.read_text(encoding="utf-8").splitlines()
    if current != generated:
        extra = sorted(set(generated) - set(current))
        missing = sorted(set(current) - set(generated))
        shown = [[row.replace("\t", " | ") for row in side] for side in (extra, missing)]  # a tab shows as " | "
        detail = [*lines("only the descriptors have:", "+", shown[0]), *lines("only the snapshot has:", "-", shown[1])]
        fail(
            "\n".join(
                [
                    f"{snapshot} is not what the descriptors of the pinned gate plugins list",
                    *(detail or ["its rows are the computed ones in another order or with duplicates"]),
                    "classify each added or re-defaulted name: a pin in java/parent/pom.xml, a forced -D in "
                    "scripts/lib/forced_args.sh (a name without a default takes both, or an exception in "
                    "pins_forced of tests/run.sh), or another class docs/contract.md, Parent POM, gives, and give its "
                    "row a line with that class in tests/gate_properties_classified.txt "
                    "(the shell part fails without it)",
                    f"then regenerate the snapshot with: {REGENERATE}",
                ]
            )
        )
    print(f"{snapshot} is what the descriptors of the pinned gate plugins list ({len(generated)} rows)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
