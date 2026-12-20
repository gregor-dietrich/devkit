'use strict';
// What the pnpm that devkit.vaadinPnpm in tests/pnpm-yaml/package.json names reads from a pnpm-lock.yaml and a
// pnpm-workspace.yaml, for tests/pnpm_readers.py. A bump of that pnpm re-reads the functions named in the comments
// below, and REFUSED in the Python file.
//
// Usage: node pnpm_readers_truth.js PARSER_DIR, the directory of the installed @zkochan/js-yaml, the fork pnpm
// bundles. It reads JSON lines on stdin and prints one JSON line for each, in order:
//   a first line {"settings": [...], "packages": [...], "snapshots": [...]}: the settings, and the fields of an entry
//     in each section, that the reader must refuse (it prints nothing for it),
//   then {"kind": "lockfile" | "workspace", "text": FILE}.
// The answer is null where the parser or pnpm rejects the file, or a workspace file is empty: no finding, whatever
// the reader does. Else it is
// {"project": [[name, version], ...], "config": [...], "refused": [[where, what], ...]}: what pnpm reads from the
// project's document (the workspace file's too) and from a lockfile's first, config document, and what the reader
// must refuse. A version is a string, or the number or boolean of a "version:" field; a dependency whose version is no
// string is left out. A lockfile with git conflict markers is null although pnpm merges it: the reader refuses any
// line at column 0 that is no key. Where this file mirrors pnpm, the function it follows is named.
const path = require('node:path');
const readline = require('node:readline');

const yaml = require(path.resolve(process.argv[2]));
let refusals = null;

const isObject = (value) => value !== null && typeof value === 'object';
const stripBom = (text) => (text.charCodeAt(0) === 0xfeff ? text.slice(1) : text);

// dependency-path: removePeersSuffix over indexOfDepPathSuffix (not removeSuffix2, which also cuts a patch hash).
function removePeersSuffix(text) {
  if (!text.endsWith(')')) return text;
  let open = 1;
  for (let at = text.length - 2; at >= 0; at--) {
    if (text[at] === '(') open--;
    else if (text[at] === ')') open++;
    else if (!open) {
      const cut = text.substring(at + 1).startsWith('(patch_hash=') ? text.indexOf('(', at + 2) : at + 1;
      return cut < 0 ? text : text.substring(0, cut);
    }
  }
  return text;
}

const add = (facts, name, version) => {
  facts.push([name, typeof version === 'string' ? removePeersSuffix(version) : version]);
};

// lockfile/fs: readLockfileMainDocument, extractMainDocument: [config document or null, main document, which is
// blank where a leading "---" has no second one].
function documents(text) {
  text = stripBom(text).replace(/\r\n/g, '\n');
  if (!text.startsWith('---\n')) return [null, text];
  const end = text.indexOf('\n---\n', 4);
  return end < 0 ? [null, ''] : [text.slice(4, end), text.slice(end + 5)];
}

// lockfile/fs: convertToLockfileObject and revertProjectSnapshot, then dependency-path's refToRelative and parse and
// lockfile/utils' nameVerFromPkgSnapshot. Throws where pnpm does, but not on a config document, of which pnpm reads
// only parts (lockfile/fs readEnvLockfile, hasEnvLockfileShape; normalizeFromLockfile, buildLockfileFromEnvLockfile):
// there it leaves out what is no map.
function walk(doc, config = false) {
  const facts = [];
  const fields = ['dependencies', 'devDependencies', 'optionalDependencies'];
  if (config) fields.push('configDependencies', 'packageManagerDependencies');
  const refused = [];
  for (const importer of Object.values(doc.importers ?? {})) {
    if (config && !isObject(importer)) continue;
    const specifiers = new Map();
    for (const field of fields) {
      if (importer[field] == null) continue;
      for (const [name, entry] of Object.entries(importer[field])) {
        if (config && !isObject(entry)) continue;
        const { specifier, version } = entry; // throws for null, as pnpm's destructuring does
        if (!config && specifiers.has(name) && specifiers.get(name) != null && specifiers.get(name) !== specifier) {
          throw new Error('conflicting specifiers');
        }
        specifiers.set(name, specifier);
        if (typeof version === 'string') add(facts, name, version);
      }
    }
  }
  for (const section of ['packages', 'snapshots']) {
    for (const [key, entry] of Object.entries(doc[section] ?? {})) {
      const at = key.indexOf('@', 1); // dependency-path parse: no name, no version, or both
      const named = at > 0 && at < key.length - 1;
      if (section === 'packages' && named) add(facts, key.slice(0, at), key.slice(at + 1));
      if (!isObject(entry)) continue;
      if (named && entry.version != null && !isObject(entry.version)) add(facts, key.slice(0, at), entry.version);
      for (const field of refusals[section]) {
        if (entry[field] != null) refused.push([section, field]);
      }
      if (section === 'snapshots') {
        for (const field of ['dependencies', 'optionalDependencies']) {
          for (const [name, ref] of Object.entries(isObject(entry[field]) ? entry[field] : {})) {
            if (typeof ref === 'string') add(facts, name, ref);
          }
        }
      }
    }
  }
  return { facts, refused };
}

// The project's document, and the config document before it, which gives no facts where it does not parse or is no
// object. Refused are a blank project document (readLockfileMainDocument), another lockfileVersion
// (isCompatibleLockfileVersion) and no importers: key; a bare or empty one, which pnpm treats alike, the reader
// accepts.
function lockfile(text) {
  const [first, main] = documents(text);
  if (!main.trim()) return { project: [], config: [], refused: [['lockfile', 'blank project document']] };
  const doc = yaml.load(main);
  if (!isObject(doc)) return null;
  const project = walk(doc);
  let config = { facts: [], refused: [] };
  try {
    const other = first === null ? null : yaml.load(first);
    if (isObject(other)) config = walk(other, true);
  } catch {
    // no facts
  }
  const refused = [...project.refused, ...config.refused];
  if (String(doc.lockfileVersion).split('.')[0] !== '9') refused.push(['lockfile', 'a lockfileVersion that is not 9']);
  if (!('importers' in doc)) refused.push(['lockfile', 'no importers: key']);
  return { project: project.facts, config: config.facts, refused };
}

// validate-npm-package-name, the errors that make it not valid for old packages.
function validForOldPackages(name) {
  if (!name.length || /^[._-]/.test(name) || name.trim() !== name) return false;
  if (['node_modules', 'favicon.ico'].includes(name.toLowerCase())) return false;
  if (encodeURIComponent(name) === name) return true;
  const match = name.match(/^(?:@([^/]+?)[/])?([^/]+?)$/);
  return Boolean(match) && !match[2].startsWith('.') && encodeURIComponent(match[1]) === match[1]
    && encodeURIComponent(match[2]) === match[2];
}

// config/parse-overrides: parsePkgSelector with parseWantedDependency.
function selectorPackage(selector) {
  selector = selector.trim();
  const at = selector.indexOf('@', 1);
  const name = at < 0 ? selector : selector.slice(0, at);
  if (!validForOldPackages(name)) throw new Error('invalid selector');
  return { name, spec: at < 0 ? undefined : selector.slice(at + 1) };
}

// config/parse-overrides: parseOverrides, parsePkgAndParentSelector and markConvergeOverride; the package a
// selector targets.
function overrideTarget(selector, spec) {
  selector = selector.trim();
  let split = selector.search(/[^ |@]>/);
  let parent;
  if (split !== -1) {
    split++;
    parent = selectorPackage(selector.substring(0, split));
  }
  const target = selectorPackage(split === -1 ? selector : selector.substring(split + 1));
  if (parent !== undefined && (parent.spec === '' || target.spec === '')) throw new Error('empty range');
  // A convergence override, "pkg@", must be an exact version.
  if (target.spec === '' && !/^\s*[=v]*\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?\s*$/.test(spec)) {
    throw new Error('not an exact version');
  }
  return target.name;
}

// workspace-manifest-reader: validateWorkspaceManifest.
function validateManifest(manifest) {
  if (manifest === null || manifest === undefined) return;
  if (!isObject(manifest) || Array.isArray(manifest)) throw new Error('not an object');
  if (manifest.packages != null) {
    if (!Array.isArray(manifest.packages) || !manifest.packages.every((item) => item && typeof item === 'string')) {
      throw new Error('invalid packages');
    }
  }
  const catalogs = [];
  if (manifest.catalog != null) catalogs.push(manifest.catalog);
  if (manifest.catalogs != null) {
    if (!isObject(manifest.catalogs) || Array.isArray(manifest.catalogs)) throw new Error('invalid catalogs');
    catalogs.push(...Object.values(manifest.catalogs));
  }
  for (const catalog of catalogs) {
    if (!isObject(catalog) || Array.isArray(catalog)) throw new Error('invalid catalog');
    if (!Object.values(catalog).every((specifier) => typeof specifier === 'string')) throw new Error('invalid entry');
  }
  if (manifest.catalog != null && manifest.catalogs?.default != null) throw new Error('default defined twice');
}

// config/reader: addSettingsFromWorkspaceManifestToConfig for the settings, normalizeOverrides for the overrides.
function workspace(text) {
  const manifest = yaml.load(stripBom(text));
  if (!isObject(manifest)) return null;
  validateManifest(manifest);
  const refused = Object.keys(manifest)
    .filter((key) => refusals.settings.includes(key))
    .map((key) => ['setting', key]);
  const facts = [];
  const overrides = manifest.overrides;
  if (overrides) {
    if (!isObject(overrides) || Array.isArray(overrides)) throw new Error('invalid overrides');
    for (const [selector, spec] of Object.entries(overrides)) {
      if (typeof spec !== 'string') throw new Error('invalid override');
      facts.push([overrideTarget(selector, spec), spec]);
    }
  }
  return { project: facts, config: [], refused };
}

const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
rl.on('line', (line) => {
  const input = JSON.parse(line);
  if (refusals === null) {
    refusals = input;
    return;
  }
  let answer = null;
  try {
    answer = input.kind === 'lockfile' ? lockfile(input.text) : workspace(input.text);
  } catch {
    // pnpm refuses the file
  }
  console.log(JSON.stringify(answer));
});
