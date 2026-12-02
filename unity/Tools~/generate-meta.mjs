#!/usr/bin/env node
/**
 * Unity ignores a file of a package that has no .meta file next to it (a package installed from git is read-only, so Unity cannot make
 * them). This script writes the missing ones, with a GUID that is made from the file's path, so that running it again, or on another
 * machine, gives the same result. Run it after `node tools/sync-native.mjs` (which copies the Swift sources without .meta files) and
 * commit the result.
 *
 *   node unity/Tools~/generate-meta.mjs           write the missing .meta files
 *   node unity/Tools~/generate-meta.mjs --check   fail if one is missing (for CI)
 *
 * Folders that end in ~ (Samples~, Tools~) and names that start with a dot are not imported by Unity and get no .meta file.
 * Runtime/Plugins/Android/adsorix-sdk.aar.meta is always written, even while the .aar itself has not been built and added yet.
 */
import { createHash } from 'node:crypto';
import { existsSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const check = process.argv.includes('--check');

const guidOf = (relative) => createHash('md5').update(`com.adsorix.sdk:${relative}`).digest('hex');

const TAIL = '  userData: \n  assetBundleName: \n  assetBundleVariant: \n';
const header = (guid) => `fileFormatVersion: 2\nguid: ${guid}\n`;

const folder = (guid) => `${header(guid)}folderAsset: yes\nDefaultImporter:\n  externalObjects: {}\n${TAIL}`;
const mono = (guid) =>
  `${header(guid)}MonoImporter:\n  externalObjects: {}\n  serializedVersion: 2\n  defaultReferences: []\n  executionOrder: 0\n  icon: {instanceID: 0}\n${TAIL}`;
const simple = (guid, importer) => `${header(guid)}${importer}:\n  externalObjects: {}\n${TAIL}`;

/** A native plugin that is used on one platform only. */
const plugin = (guid, platformKey, platformName, settings) =>
  `${header(guid)}PluginImporter:
  externalObjects: {}
  serializedVersion: 2
  iconMap: {}
  executionOrder: {}
  defineConstraints: []
  isPreloaded: 0
  isOverridable: 0
  isExplicitlyReferenced: 0
  validateReferences: 1
  platformData:
  - first:
      Any:
    second:
      enabled: 0
      settings: {}
  - first:
      Editor: Editor
    second:
      enabled: 0
      settings:
        DefaultValueInitialized: true
  - first:
      ${platformKey}: ${platformName}
    second:
      enabled: 1
      settings:
${settings}
${TAIL}`;

const iosPlugin = (guid) => plugin(guid, 'iPhone', 'iOS', '        AddToEmbeddedBinaries: false\n        CPU: AnyCPU\n        CompileFlags: \n        FrameworkDependencies: ');
const androidPlugin = (guid) => plugin(guid, 'Android', 'Android', '        CPU: ARMv7');

function metaFor(relative, isDirectory) {
  const guid = guidOf(relative);
  if (isDirectory) return folder(guid);
  const ext = path.extname(relative).toLowerCase();
  const inIos = relative.startsWith('Runtime/Plugins/iOS/');
  const inAndroid = relative.startsWith('Runtime/Plugins/Android/');
  if (inIos && ['.swift', '.mm', '.m', '.h', '.c', '.cpp'].includes(ext)) return iosPlugin(guid);
  if (inAndroid && ['.aar', '.jar'].includes(ext)) return androidPlugin(guid);
  if (ext === '.cs') return mono(guid);
  if (ext === '.asmdef') return simple(guid, 'AssemblyDefinitionImporter');
  if (relative === 'package.json') return simple(guid, 'PackageManifestImporter');
  if (['.md', '.txt', '.xml', '.json'].includes(ext)) return simple(guid, 'TextScriptImporter');
  return simple(guid, 'DefaultImporter');
}

const ignored = (name) => name.startsWith('.') || name.endsWith('~') || name.endsWith('.meta');

const wanted = new Map(); // relative path -> meta text
function walk(dir, relativeDir) {
  for (const name of readdirSync(dir).sort()) {
    if (ignored(name)) continue;
    const relative = relativeDir ? `${relativeDir}/${name}` : name;
    const isDirectory = statSync(path.join(dir, name)).isDirectory();
    wanted.set(relative, metaFor(relative, isDirectory));
    if (isDirectory) walk(path.join(dir, name), relative);
  }
}
walk(root, '');
wanted.set('Runtime/Plugins/Android/adsorix-sdk.aar', androidPlugin(guidOf('Runtime/Plugins/Android/adsorix-sdk.aar')));

let written = 0;
let missing = 0;
for (const [relative, text] of wanted) {
  const file = path.join(root, `${relative}.meta`);
  if (existsSync(file)) continue;
  if (check) {
    missing += 1;
    console.error(`missing: ${relative}.meta`);
    continue;
  }
  writeFileSync(file, text);
  written += 1;
}
if (check) {
  if (missing > 0) process.exit(1);
  console.log('every file has its .meta file');
} else {
  console.log(`${written} .meta file(s) written`);
}
