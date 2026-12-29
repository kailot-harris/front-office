#!/usr/bin/env node
/**
 * Copy the Front Office theme files from the aggregator into this app, byte for byte,
 * and record their sha256 in lib/fo-vendor.json (checked by tests/unit/foVendor.test.ts).
 *
 * The aggregator (kailot-harris/front-office) owns these files; the Design Studio
 * generates fo-themes.css and fo-ramps.json; fo-settings.js (the settings store), fo-switcher.js,
 * fo-site.css (switcher, icon sets, motion, headings, cosmos) and fo-cosmos.js are hand-written
 * there. Never edit the copies here: change them there, then run
 *
 *   node scripts/sync-fo-theme.mjs <path-to-front-office-checkout> [--only <path in this app>]...
 *
 * --only copies just the named files and leaves every other file and its recorded hash alone.
 */
import { createHash } from 'node:crypto';
import { copyFileSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const WEB = join(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = join(WEB, 'lib/fo-vendor.json');
const [src, ...flags] = process.argv.slice(2);
const only = flags.filter((_, i) => i % 2 === 1);
if (!src || src.startsWith('--') || flags.length % 2 || flags.some((f, i) => i % 2 === 0 && f !== '--only')) {
  console.error('usage: node scripts/sync-fo-theme.mjs <front-office checkout> [--only <path in this app>]...');
  process.exit(2);
}

// [aggregator path, path in this app]
const FILES = [
  ['assets/fo-themes.css', 'app/fo-themes.css'],
  ['assets/fo-ramps.json', 'lib/fo-ramps.json'],
  ['assets/fo-site.css', 'app/fo-site.css'],
  ['assets/fo-settings.js', 'public/fo/fo-settings.js'],
  ['assets/fo-switcher.js', 'public/fo/fo-switcher.js'],
  ['assets/fo-cosmos.js', 'public/fo/fo-cosmos.js'],
  ['tools/icon_sets/set1.json', 'lib/fo-icon-sets/set1.json'],
  ['tools/icon_sets/set2.json', 'lib/fo-icon-sets/set2.json'],
  ['assets/fonts/fonts.css', 'public/fo/fonts/fonts.css'],
  ['assets/fonts/Geist-Variable.woff2', 'public/fo/fonts/Geist-Variable.woff2'],
  ['assets/fonts/GeistMono-Variable.woff2', 'public/fo/fonts/GeistMono-Variable.woff2'],
  ['assets/fonts/LICENSE-Geist.txt', 'public/fo/fonts/LICENSE-Geist.txt'],
  ...readdirSync(join(src, 'assets/fonts/themes')).sort().map((f) => [`assets/fonts/themes/${f}`, `public/fo/fonts/themes/${f}`]),
];

const unknown = only.filter((o) => !FILES.some(([, to]) => to === o));
if (unknown.length) { console.error(`sync-fo-theme: not a theme file: ${unknown.join(', ')}`); process.exit(2); }

const recorded = only.length ? JSON.parse(readFileSync(MANIFEST, 'utf8')) : {};
const manifest = {};
let copied = 0;
for (const [from, to] of FILES) {
  if (only.length && !only.includes(to)) {
    if (recorded[to]) manifest[to] = recorded[to];
    continue;
  }
  mkdirSync(dirname(join(WEB, to)), { recursive: true });
  copyFileSync(join(src, from), join(WEB, to));
  manifest[to] = { from, sha256: createHash('sha256').update(readFileSync(join(WEB, to))).digest('hex') };
  copied += 1;
}
writeFileSync(MANIFEST, JSON.stringify(manifest, null, 2) + '\n');
console.log(`sync-fo-theme: copied ${copied} files from ${relative(WEB, src) || src}`);
