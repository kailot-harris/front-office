// Tests for the browser settings store (NBA_analytics#643): the key list in
// shared-ui/settingsKeys.js, the store in assets/fo-settings.js, and the check that no
// storage key is used without being listed. No browser needed.
// Run: node --test tools/test_fo_settings.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';
import { SETTINGS_KEYS } from '../shared-ui/settingsKeys.js';
import { applyKeyList } from './build_fo_settings.mjs';
import { findKeyProblems, scanRepo } from './check_settings_keys.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const SOURCE = readFileSync(join(ROOT, 'assets', 'fo-settings.js'), 'utf8');

class FakeStorage {
  constructor(seed = {}) { this.map = new Map(Object.entries(seed)); this.blocked = false; }
  getItem(k) { if (this.blocked) throw new Error('SecurityError'); return this.map.has(k) ? this.map.get(k) : null; }
  setItem(k, v) { if (this.blocked) throw new Error('QuotaExceededError'); this.map.set(k, String(v)); }
  removeItem(k) { if (this.blocked) throw new Error('SecurityError'); this.map.delete(k); }
  clear() { throw new Error('the store must never clear all storage'); }
}

// Marquee-like neutral tokens, enough for the temperature tint.
const TOKENS = {
  '--fo-surface': 'oklch(0.97 0.0039 48)', '--fo-surface-raised': 'oklch(0.99 0.002 48)',
  '--fo-surface-raised-2': 'oklch(0.95 0.005 48)', '--fo-border': 'oklch(0.86 0.01 48)',
  '--fo-text': 'oklch(0.22 0.01 48)', '--fo-text-muted': 'oklch(0.38 0.01 48)',
  '--fo-text-faint': 'oklch(0.44 0.01 48)', '--fo-focus': 'oklch(0.5 0.1 48)',
};

/** Loads the store against a fake page, as the <head> script does. */
function load(seed = {}, { blocked = false, mediaQuery = { addEventListener() {} } } = {}) {
  const storage = new FakeStorage(seed);
  storage.blocked = blocked;
  const attrs = new Map();
  const inline = new Map();
  const root = {
    setAttribute: (k, v) => attrs.set(k, String(v)),
    removeAttribute: (k) => attrs.delete(k),
    getAttribute: (k) => attrs.get(k) ?? null,
    style: { setProperty: (k, v) => inline.set(k, v), removeProperty: (k) => inline.delete(k) },
  };
  const win = new EventTarget();
  Object.assign(win, {
    localStorage: storage,
    document: { documentElement: root },
    matchMedia: () => ({ matches: false, ...mediaQuery }),
    getComputedStyle: () => ({ getPropertyValue: (k) => inline.get(k) ?? TOKENS[k] ?? '' }),
  });
  const events = [];
  win.addEventListener('fo-settings-change', (e) => events.push(e.detail));
  vm.runInThisContext(`(function (window) {\n${SOURCE}\n})`)(win);
  const atLoad = events.splice(0);
  const fromOtherTab = (key, value) => {
    if (key !== null) { if (value === null) storage.map.delete(key); else storage.map.set(key, value); }
    win.dispatchEvent(Object.assign(new Event('storage'), { key }));
  };
  return { s: win.foSettings, storage, attrs, inline, events, atLoad, fromOtherTab };
}

test('the key list covers every setting, with its default and reset rule', () => {
  const cleared = Object.keys(SETTINGS_KEYS).filter((k) => SETTINGS_KEYS[k].reset).sort();
  assert.deepEqual(cleared, ['fo-clock', 'fo-density', 'fo-detail-wide', 'fo-hide-scores', 'fo-icons', 'fo-live',
    'fo-mode', 'fo-motion', 'fo-rg', 'fo-sidebar-collapsed', 'fo-temp', 'fo-text', 'fo-theme', 'fo-tz', 'fo:score-view']);
  const kept = Object.keys(SETTINGS_KEYS).filter((k) => !SETTINGS_KEYS[k].reset).sort();
  assert.deepEqual(kept, ['fo-revealed', 'fo-teams', 'fo-visited', 'fo-wp-history']);
});

test('the theme names match assets/fo-themes.css', () => {
  const css = readFileSync(join(ROOT, 'assets', 'fo-themes.css'), 'utf8');
  const names = [...new Set([...css.matchAll(/^\[data-theme="([\w-]+)"\] \{/gm)].map((m) => m[1]))];
  assert.deepEqual([...SETTINGS_KEYS['fo-theme'].values], names);
});

test('assets/fo-settings.js carries the current key list', () => {
  assert.equal(applyKeyList(SOURCE), SOURCE, 'run: node tools/build_fo_settings.mjs');
});

test('the script can be inlined in a page', () => {
  assert.doesNotMatch(SOURCE, /<\/script|<!--/i);
});

test('get returns the default when nothing usable is stored', () => {
  for (const seed of [{}, { 'fo-theme': '', 'fo-mode': '', 'fo-temp': '', 'fo-text': '' },
    { 'fo-theme': 'nope', 'fo-mode': 'dim', 'fo-temp': 'warm', 'fo-text': 'xl' }]) {
    const { s } = load(seed);
    assert.equal(s.get('fo-theme'), 'marquee');
    assert.equal(s.get('fo-mode'), '');
    assert.equal(s.get('fo-temp'), 6500);
    assert.equal(s.get('fo-text'), '');
    assert.equal(s.get('fo:score-view'), 'raw');
  }
});

test('loading writes nothing to storage', () => {
  const { storage } = load();
  assert.equal(storage.map.size, 0);
});

test('stored choices are on <html> as soon as the script has run', () => {
  const { attrs, inline } = load({ 'fo-theme': 'lantern', 'fo-mode': 'dark', 'fo-motion': 'off', 'fo-icons': '2',
    'fo-text': 'l', 'fo-density': 'compact', 'fo-rg': 'safe', 'fo-hide-scores': 'on', 'fo-temp': '3000', 'fo-live': 'off' });
  assert.deepEqual(Object.fromEntries(attrs), { 'data-theme': 'lantern', 'data-mode': 'dark', 'data-motion': 'off',
    'data-icons': '2', 'data-text': 'l', 'data-density': 'compact', 'data-rg': 'safe', 'data-hide-scores': 'on' });
  assert.match(inline.get('--fo-surface'), /^oklch\(/);
});

test('set stores the value, updates <html> and announces it once', () => {
  const { s, storage, attrs, events } = load();
  s.set('fo-density', 'compact');
  assert.equal(storage.getItem('fo-density'), 'compact');
  assert.equal(attrs.get('data-density'), 'compact');
  assert.deepEqual(events, [{ key: 'fo-density', value: 'compact' }]);
});

test("set with '' or null goes back to the default by removing the key", () => {
  for (const empty of ['', null]) {
    const { s, storage, attrs } = load({ 'fo-mode': 'dark' });
    s.set('fo-mode', empty);
    assert.equal(storage.getItem('fo-mode'), null);
    assert.equal(attrs.has('data-mode'), false);
  }
});

test('set refuses an unknown key or value and changes nothing', () => {
  const { s, storage, events } = load();
  assert.throws(() => s.set('fo-nope', 'x'), /fo-nope/);
  assert.throws(() => s.get('fo-nope'), /fo-nope/);
  assert.throws(() => s.set('fo-text', 'xl'), /fo-text/);
  assert.throws(() => s.set('fo-temp', 'warm'), /fo-temp/);
  assert.throws(() => s.set('fo-teams', '{}'), /fo-teams/); // has its own module
  assert.equal(storage.map.size, 0);
  assert.equal(events.length, 0);
});

test('color temperature is kept between 1000 and 10000, and 6500 leaves no inline color', () => {
  const { s, inline } = load();
  s.set('fo-temp', 50); assert.equal(s.get('fo-temp'), 1000);
  assert.ok(inline.size > 0);
  s.set('fo-temp', '99999'); assert.equal(s.get('fo-temp'), 10000);
  s.set('fo-temp', 6500); assert.equal(inline.size, 0);
});

test('reset removes what its keys left in storage and on <html>, and touches no other key', () => {
  const kept = { 'fo-teams': 'T', 'fo-visited': '1', 'fo-revealed': 'R', 'someone-else': 'x' };
  const seed = { ...kept, 'fo-theme': 'verdant', 'fo-mode': 'dark', 'fo-motion': 'off', 'fo-icons': 'off', 'fo-temp': '2000',
    'fo:score-view': 'z', 'fo-text': 's', 'fo-density': 'compact', 'fo-rg': 'safe', 'fo-live': 'off', 'fo-tz': 'et',
    'fo-clock': '24', 'fo-hide-scores': 'on', 'fo-detail-wide': '1', 'fo-sidebar-collapsed': '1' };
  const { s, storage, attrs, inline, events } = load(seed);
  s.reset();
  assert.deepEqual(Object.fromEntries(storage.map), kept);
  assert.equal(attrs.size, 0);
  assert.equal(inline.size, 0);
  assert.deepEqual(events, [{ key: null, value: null }]);
});

test('a browser whose media queries only have addListener loads fully and still repaints', () => {
  const repaint = [];
  const { atLoad, inline } = load({ 'fo-temp': '3000' }, { mediaQuery: { addListener: (fn) => repaint.push(fn) } });
  assert.deepEqual(atLoad, [{ key: null, value: null }]);
  assert.equal(repaint.length, 2); // contrast and color scheme
  const tinted = [...inline];
  inline.clear();
  repaint[0]();
  assert.deepEqual([...inline], tinted);
});

test('a browser that cannot watch media queries at all still loads fully', () => {
  assert.deepEqual(load({}, { mediaQuery: {} }).atLoad, [{ key: null, value: null }]);
});

test("another tab's change is applied and announced here", () => {
  const { s, attrs, events, fromOtherTab } = load();
  fromOtherTab('fo-theme', 'current');
  assert.equal(s.get('fo-theme'), 'current');
  assert.equal(attrs.get('data-theme'), 'current');
  assert.deepEqual(events, [{ key: 'fo-theme', value: 'current' }]);
  fromOtherTab('someone-else', 'x');
  fromOtherTab('fo-teams', '{}');
  assert.equal(events.length, 1);
});

test('all storage cleared in another tab puts the defaults back here', () => {
  const { storage, attrs, events, fromOtherTab } = load({ 'fo-theme': 'current' });
  storage.map.clear();
  fromOtherTab(null, null);
  assert.equal(attrs.size, 0);
  assert.deepEqual(events, [{ key: null, value: null }]);
});

test('blocked storage: a choice still applies to this page, and reset undoes it', () => {
  const { s, attrs } = load({}, { blocked: true });
  s.set('fo-mode', 'dark');
  assert.equal(s.get('fo-mode'), 'dark');
  assert.equal(attrs.get('data-mode'), 'dark');
  s.reset();
  assert.equal(s.get('fo-mode'), '');
  assert.equal(attrs.has('data-mode'), false);
});

/* ---- every key used under assets/ and shared-ui/ is listed ---- */

test('every storage key used in the shared code is in the list', () => {
  const { problems, files, keys } = scanRepo(ROOT);
  assert.deepEqual(problems, []);
  assert.ok(files > 40, `only ${files} files scanned`);
  // the scan really sees the known uses, so an empty result means something
  for (const k of ['fo-teams', 'fo-visited', 'fo-detail-wide', 'fo:score-view', 'fo-wp-history']) assert.ok(keys.has(k), k);
});

for (const [name, code] of [
  ['a literal key', "localStorage.setItem('fo-new', '1')"],
  ['a key held in a constant', "const K = 'fo-new';\nwindow.localStorage.getItem(K)"],
  ['a key built from a constant', "const P = 'fo-new';\nconst keyOf = (a) => `${P}:${a}`;\nstore.getItem(keyOf('x'))"],
  ['removeItem', "localStorage.removeItem('fo-new')"],
  ['a key the scan cannot read', 'localStorage.getItem(a + b)'],
  ['property access', "localStorage.foNew = '1'"],
  ['bracket access', "localStorage['fo-new']"],
  ['clearing all storage', 'localStorage.clear()'],
  ['the store API', "window.foSettings.get('fo-new')"],
  ['the React hook', "useFoSetting('fo-new')"],
]) {
  test(`the scan reports ${name}`, () => {
    assert.equal(findKeyProblems(code, 'x.js').problems.length, 1);
  });
}

test('the scan gives the right line after a block comment', () => {
  assert.match(findKeyProblems("a();\n/* one\n two */\nlocalStorage.getItem('fo-new')", 'x.js').problems[0], /^x\.js:4:/);
});

test('the scan accepts listed keys and ignores comments', () => {
  const ok = "// localStorage.setItem('fo-new')\n/* localStorage.clear() */\nlocalStorage.getItem('fo-theme'); foSettings.set('fo-text', 's');";
  assert.deepEqual(findKeyProblems(ok, 'x.js').problems, []);
});
