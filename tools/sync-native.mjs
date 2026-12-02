#!/usr/bin/env node
/**
 * The Android SDK (Kotlin) and the iOS SDK (Swift) are written once, in android/ and ios/. The Flutter plugin, the React Native module
 * and the Unity package each ship their own copy, so that every package builds from a plain checkout (or from its own npm/pub
 * archive) with nothing else to download. This script makes the copies.
 *
 *   node tools/sync-native.mjs           copy the sources into the packages
 *   node tools/sync-native.mjs --check   fail if any copy differs (CI runs this)
 */
import { cpSync, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const check = process.argv.includes('--check');

const KOTLIN = 'android/adsorix-sdk/src/main/kotlin/com/adsorix/sdk';
const SWIFT = 'ios/Sources/AdsorixSDK';

/** [source folder, copy folder] */
const COPIES = [
  [KOTLIN, 'flutter/adsorix_rewarded/android/src/main/kotlin/com/adsorix/sdk'],
  [KOTLIN, 'react-native/android/src/main/kotlin/com/adsorix/sdk'],
  [SWIFT, 'flutter/adsorix_rewarded/ios/Classes/AdsorixSDK'],
  [SWIFT, 'react-native/ios/AdsorixSDK'],
  [SWIFT, 'unity/Runtime/Plugins/iOS/AdsorixSDK'],
];

/** The licence is kept once, in the root, and copied into every package (the registries want it inside the package). */
const LICENSE_COPIES = ['android/LICENSE', 'ios/LICENSE', 'flutter/adsorix_rewarded/LICENSE', 'react-native/LICENSE', 'unity/LICENSE'];

// Unity's .meta files sit next to the copies (made by unity/Tools~/generate-meta.mjs); they are not part of what is compared.
const files = (dir) => (existsSync(dir) ? readdirSync(dir).filter((name) => !name.endsWith('.meta') && statSync(path.join(dir, name)).isFile()).sort() : []);

let differences = 0;
for (const [from, to] of COPIES) {
  const source = path.join(root, from);
  const target = path.join(root, to);
  if (!existsSync(source)) {
    console.warn(`skip: ${from} does not exist yet`);
    continue;
  }
  const names = files(source);
  if (check) {
    const have = files(target);
    const same = names.length === have.length && names.every((name, i) => name === have[i] && readFileSync(path.join(source, name)).equals(readFileSync(path.join(target, name))));
    if (!same) {
      differences += 1;
      console.error(`out of date: ${to} (run: node tools/sync-native.mjs)`);
    }
    continue;
  }
  rmSync(target, { recursive: true, force: true });
  mkdirSync(target, { recursive: true });
  for (const name of names) cpSync(path.join(source, name), path.join(target, name));
  console.log(`${to}: ${names.length} files`);
}
const license = readFileSync(path.join(root, 'LICENSE'));
for (const to of LICENSE_COPIES) {
  const target = path.join(root, to);
  if (check) {
    if (!existsSync(target) || !readFileSync(target).equals(license)) {
      differences += 1;
      console.error(`out of date: ${to}`);
    }
  } else {
    mkdirSync(path.dirname(target), { recursive: true });
    writeFileSync(target, license);
    console.log(`${to}`);
  }
}
if (!check) {
  // Unity ignores a file without a .meta file: make them for the copies.
  const meta = spawnSync(process.execPath, [path.join(root, 'unity/Tools~/generate-meta.mjs')], { stdio: 'inherit' });
  if (meta.status !== 0) process.exit(meta.status ?? 1);
}
if (check) {
  if (differences > 0) process.exit(1);
  console.log('all copies are in sync');
}
