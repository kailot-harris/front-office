import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';

/**
 * scripts/sync-fo-theme.mjs, run on a scratch app and a scratch front-office checkout:
 * a plain run copies every theme file, and --only copies just the files it names.
 */
const SCRIPT = path.resolve(__dirname, '../../scripts/sync-fo-theme.mjs');
const SOURCES = [
  'assets/fo-themes.css', 'assets/fo-ramps.json', 'assets/fo-site.css', 'assets/fo-settings.js',
  'assets/fo-switcher.js', 'assets/fo-cosmos.js', 'tools/icon_sets/set1.json', 'tools/icon_sets/set2.json',
  'assets/fonts/fonts.css', 'assets/fonts/Geist-Variable.woff2', 'assets/fonts/GeistMono-Variable.woff2',
  'assets/fonts/LICENSE-Geist.txt', 'assets/fonts/themes/themes.css',
];
const STORE = 'public/fo/fo-settings.js';
const SWITCHER = 'public/fo/fo-switcher.js';

let dir: string;
let front: string;
let web: string;

const put = (file: string, text: string) => {
  mkdirSync(path.dirname(file), { recursive: true });
  writeFileSync(file, text);
};
const run = (...args: string[]) =>
  spawnSync(process.execPath, [path.join(web, 'scripts/sync-fo-theme.mjs'), ...args], { encoding: 'utf8' });
const manifestText = () => readFileSync(path.join(web, 'lib/fo-vendor.json'), 'utf8');
const manifest = (): Record<string, { from: string; sha256: string }> => JSON.parse(manifestText());
const text = (to: string) => readFileSync(path.join(web, to), 'utf8');
const sha = (to: string) => createHash('sha256').update(readFileSync(path.join(web, to))).digest('hex');
const publish = (version: string) => SOURCES.forEach((f) => put(path.join(front, f), `${f} ${version}`));

beforeAll(() => { dir = mkdtempSync(path.join(tmpdir(), 'sync-fo-theme-')); });
afterAll(() => rmSync(dir, { recursive: true, force: true }));
beforeEach(() => {
  front = mkdtempSync(path.join(dir, 'front-'));
  web = mkdtempSync(path.join(dir, 'web-'));
  mkdirSync(path.join(web, 'scripts'));
  copyFileSync(SCRIPT, path.join(web, 'scripts/sync-fo-theme.mjs'));
  publish('v1');
});

describe('sync-fo-theme.mjs', () => {
  it('copies and records every file on a plain run', () => {
    expect(run(front).status).toBe(0);
    publish('v2');
    expect(run(front).status).toBe(0);
    expect(Object.values(manifest()).map((e) => e.from)).toEqual(SOURCES);
    for (const [to, { from, sha256 }] of Object.entries(manifest())) {
      expect(text(to)).toBe(`${from} v2`);
      expect(sha(to)).toBe(sha256);
    }
  });

  it('copies only the named files with --only, and keeps the other hashes', () => {
    run(front);
    const before = manifest();
    publish('v2');
    expect(run(front, '--only', STORE, '--only', SWITCHER).status).toBe(0);
    const after = manifest();
    expect(Object.keys(after)).toEqual(Object.keys(before));
    for (const to of Object.keys(after)) {
      const named = to === STORE || to === SWITCHER;
      expect(text(to)).toBe(`${after[to].from} ${named ? 'v2' : 'v1'}`);
      expect(after[to].sha256 === before[to].sha256).toBe(!named);
      expect(sha(to)).toBe(after[to].sha256);
    }
  });

  it('does not record a left-out file this app has never had', () => {
    put(path.join(web, 'lib/fo-vendor.json'), '{}');
    expect(run(front, '--only', SWITCHER).status).toBe(0);
    expect(Object.keys(manifest())).toEqual([SWITCHER]);
    expect(existsSync(path.join(web, STORE))).toBe(false);
  });

  it.each([
    ['a name that is not a theme file', ['--only', 'public/fo/nope.js']],
    ['--only without a name', ['--only']],
    ['an unknown option', ['--just', SWITCHER]],
  ])('changes nothing when given %s', (_, flags) => {
    run(front);
    const before = manifestText();
    publish('v2');
    expect(run(front, ...flags).status).toBe(2);
    expect(manifestText()).toBe(before);
    expect(text(SWITCHER)).toBe('assets/fo-switcher.js v1');
  });
});
