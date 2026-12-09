// Tests for My Teams storage (front-office#312, MT-1).
// Run: node --test tools/test_fo_my_teams.mjs   (Node 22.18+ strips the TypeScript types)
//
// Proves the plain-JS twin (assets/fo-my-teams.js) and the shared React-side module
// (shared-ui/myTeams.ts) read and write the same `fo-teams` value, byte for byte, and
// that the highlight tokens meet contrast in all 7 themes (assets/fo-themes.css).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import vm from 'node:vm';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const ts = await import(pathToFileURL(join(ROOT, 'shared-ui', 'myTeams.ts')).href);

class FakeStorage {
  constructor() { this.map = new Map(); this.failGet = false; this.failSet = false; }
  getItem(k) { if (this.failGet) throw new Error('SecurityError'); return this.map.has(k) ? this.map.get(k) : null; }
  setItem(k, v) { if (this.failSet) throw new Error('QuotaExceededError'); this.map.set(k, String(v)); }
}

/** Load a fresh copy of the twin against a fake window (same realm, so deepEqual works). */
function loadTwin(storage = new FakeStorage(), { blockAccess = false } = {}) {
  const win = new EventTarget();
  Object.defineProperty(win, 'localStorage', {
    get() { if (blockAccess) throw new Error('SecurityError'); return storage; },
  });
  const code = readFileSync(join(ROOT, 'assets', 'fo-my-teams.js'), 'utf8');
  vm.runInThisContext(`(function (window) {\n${code}\n})`)(win);
  return { win, storage, js: win.FoMyTeams };
}

const SAMPLE = [
  { sport: 'nba', team: 'BOS' },
  { sport: 'nfl', team: 'KC' },
  { sport: 'wnba', team: 'LV' },
  { sport: 'mlb', team: 'NYY' },
];

test('same key, version and event name on both sides', () => {
  const { js } = loadTwin();
  assert.equal(js.KEY, 'fo-teams');
  assert.equal(ts.FO_TEAMS_KEY, js.KEY);
  assert.equal(ts.FO_TEAMS_VERSION, js.VERSION);
  assert.equal(ts.FO_TEAMS_EVENT, js.EVENT);
  assert.deepEqual([...ts.FO_SPORTS], js.SPORTS);
});

test('round trip: the TS side writes, the JS twin reads the same list (and back)', () => {
  const { js, storage } = loadTwin();
  assert.equal(ts.writeMyTeams(SAMPLE, storage), true);
  const raw = storage.getItem('fo-teams');
  assert.equal(raw, '{"v":1,"teams":[{"sport":"nba","team":"BOS"},{"sport":"nfl","team":"KC"},{"sport":"wnba","team":"LV"},{"sport":"mlb","team":"NYY"}]}');
  assert.deepEqual(js.read(), SAMPLE);

  // the twin changes it; the TS side sees exactly that
  js.unfollow('nfl', 'KC');
  js.follow('nba', 'LAL');
  js.move(3, 0);
  const expected = [{ sport: 'nba', team: 'LAL' }, { sport: 'nba', team: 'BOS' }, { sport: 'wnba', team: 'LV' }, { sport: 'mlb', team: 'NYY' }];
  assert.deepEqual(ts.readMyTeams(storage), expected);
  // and both would write the identical bytes for it
  assert.equal(storage.getItem('fo-teams'), ts.serializeMyTeams(expected));
  assert.equal(js.serialize(expected), ts.serializeMyTeams(expected));
});

test('both sides parse odd stored values identically and tolerantly', () => {
  const { js } = loadTwin();
  const cases = [
    null, undefined, '', 'not json', '[]', 'null', '42', '"x"',
    '{"teams":[{"sport":"nba","team":"BOS"}]}', // no version
    '{"v":2,"teams":[{"sport":"nba","team":"BOS"}]}', // future version
    '{"v":"1","teams":[{"sport":"nba","team":"BOS"}]}',
    '{"v":1}', '{"v":1,"teams":{}}',
    '{"v":1,"teams":[null,1,"BOS",{"sport":"nhl","team":"BOS"},{"sport":"nba"},{"sport":"nba","team":7}]}',
    '{"v":1,"teams":[{"sport":"nba","team":" BOS "},{"sport":"nba","team":"BOS"},{"sport":"nfl","team":"BOS"}]}',
    '{"v":1,"teams":[{"sport":"nba","team":"a b"},{"sport":"nba","team":"<x>"},{"sport":"mlb","team":"TOOLONGTEAMCODE"}]}',
    '{"v":1,"teams":[{"sport":"nba","team":"BOS","extra":true}],"other":1}',
  ];
  for (const raw of cases) {
    assert.deepEqual(js.parse(raw), ts.parseMyTeams(raw), `parse ${raw}`);
  }
  assert.deepEqual(ts.parseMyTeams(cases[14]), [{ sport: 'nba', team: 'BOS' }, { sport: 'nfl', team: 'BOS' }]);
  assert.deepEqual(ts.parseMyTeams(cases[9]), []);
  assert.equal(js.serialize([{ sport: 'nba', team: 'BOS', extra: 1 }]), ts.serializeMyTeams([{ sport: 'nba', team: 'BOS', extra: 1 }]));
});

test('missing and blocked storage never throw; blocked writes live in memory', () => {
  const missing = loadTwin();
  assert.deepEqual(missing.js.read(), []);
  assert.deepEqual(ts.readMyTeams(new FakeStorage()), []);

  // localStorage access itself throws (Safari private mode, blocked cookies)
  const blocked = loadTwin(new FakeStorage(), { blockAccess: true });
  assert.deepEqual(blocked.js.read(), []);
  assert.equal(blocked.js.follow('nba', 'BOS'), false);
  assert.deepEqual(blocked.js.read(), [{ sport: 'nba', team: 'BOS' }]);

  // getItem / setItem throw
  const s = new FakeStorage();
  s.failGet = true; s.failSet = true;
  // (the TS module's in-memory copy is per page, so it may hold an earlier test's list)
  assert.doesNotThrow(() => ts.readMyTeams(s));
  assert.equal(ts.writeMyTeams([{ sport: 'nfl', team: 'KC' }], s), false);
  assert.deepEqual(ts.readMyTeams(s), [{ sport: 'nfl', team: 'KC' }]);
  const t = loadTwin(s);
  assert.equal(t.js.follow('nfl', 'KC'), false);
  assert.deepEqual(t.js.read(), [{ sport: 'nfl', team: 'KC' }]);

  // full storage: getItem works but setItem throws; the change still shows in this tab
  const full = new FakeStorage();
  full.setItem('fo-teams', ts.serializeMyTeams([{ sport: 'mlb', team: 'NYY' }]));
  full.failSet = true;
  assert.equal(ts.writeMyTeams([], full), false);
  assert.deepEqual(ts.readMyTeams(full), []);
});

test('the twin reacts to other tabs (storage event) and its own writes, and ignores other keys', () => {
  const { js, win } = loadTwin();
  let calls = 0;
  const off = js.subscribe(() => { calls++; });
  const storageEvent = (key) => { const e = new Event('storage'); e.key = key; win.dispatchEvent(e); };
  storageEvent('fo-teams');
  storageEvent('fo-theme');
  storageEvent(null); // another tab cleared storage
  assert.equal(calls, 2);
  js.follow('nba', 'BOS');
  assert.equal(calls, 3);
  off();
  storageEvent('fo-teams');
  assert.equal(calls, 3);
});

test('list helpers agree: follow is idempotent, move clamps', () => {
  const { js } = loadTwin();
  js.write(SAMPLE);
  js.follow('nba', 'BOS');
  assert.deepEqual(js.read(), SAMPLE);
  assert.deepEqual(ts.withTeam(SAMPLE, 'nba', 'BOS'), SAMPLE);
  js.move(0, 99);
  assert.deepEqual(js.read(), ts.moveTeam(SAMPLE, 0, 99));
  assert.deepEqual(ts.moveTeam(SAMPLE, 9, 0), SAMPLE);
  assert.equal(js.followLabel(false, 'Boston Celtics'), 'Follow Boston Celtics');
  assert.equal(js.followLabel(true, 'Boston Celtics'), 'Following');
});

test('teams_index.json: same parsing on both sides; a missing file is no teams, not an error', async () => {
  const { js } = loadTwin();
  const doc = {
    generated_at: '2026-12-09T00:00:00Z',
    teams: [
      { team: 'BOS', name: 'Boston Celtics', short_name: 'Celtics', espn_abbr: 'BOS' },
      { team: 'BOS', name: 'dup' },
      { team: 'LAL' },
      { name: 'no code' },
    ],
  };
  assert.deepEqual(js.parseTeamsIndex(doc), ts.parseTeamsIndex(doc));
  assert.deepEqual(ts.parseTeamsIndex(doc), [
    { team: 'BOS', name: 'Boston Celtics', short_name: 'Celtics', espn_abbr: 'BOS' },
    { team: 'LAL', name: 'LAL' },
  ]);
  assert.deepEqual(js.parseTeamsIndex(doc.teams), ts.parseTeamsIndex(doc.teams));
  assert.deepEqual(ts.parseTeamsIndex(null), []);
  assert.equal(ts.teamsIndexUrl('nba', '/front-office/'), '/front-office/nba/data/teams_index.json');
  assert.equal(js.teamsIndexUrl('nba', '/front-office/'), ts.teamsIndexUrl('nba', '/front-office/'));
  assert.equal(ts.teamsIndexUrl('mlb'), '/mlb/data/teams_index.json');

  const notFound = async () => ({ ok: false, json: async () => ({}) });
  const offline = async () => { throw new TypeError('Failed to fetch'); };
  const badJson = async () => ({ ok: true, json: async () => { throw new SyntaxError('bad'); } });
  const good = async () => ({ ok: true, json: async () => doc });
  for (const f of [notFound, offline, badJson]) {
    assert.deepEqual(await ts.loadTeamsIndex('nba', '', f), []);
    assert.deepEqual(await js.loadTeamsIndex('nba', '', f), []);
  }
  assert.equal((await ts.loadTeamsIndex('nba', '', good)).length, 2);
  assert.equal((await js.loadTeamsIndex('nba', '', good)).length, 2);
});

// ---- contrast of the highlight tokens in all 7 themes ------------------------------
function oklchToLinearRgb(L, C, h) {
  const a = C * Math.cos((h * Math.PI) / 180), b = C * Math.sin((h * Math.PI) / 180);
  const l = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3;
  const m = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3;
  const s = (L - 0.0894841775 * a - 1.291485548 * b) ** 3;
  const clamp = (v) => Math.min(1, Math.max(0, v));
  return [
    clamp(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
    clamp(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
    clamp(-0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s),
  ];
}
function luminance(value) {
  const ok = /oklch\(\s*([\d.]+)\s+([\d.]+)\s+([\d.]+)\s*\)/.exec(value);
  if (ok) { const [r, g, b] = oklchToLinearRgb(+ok[1], +ok[2], +ok[3]); return 0.2126 * r + 0.7152 * g + 0.0722 * b; }
  const hex = /^#([0-9a-f]{6})$/i.exec(value.trim());
  if (hex) {
    const ch = [0, 2, 4].map((i) => parseInt(hex[1].slice(i, i + 2), 16) / 255)
      .map((c) => (c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4));
    return 0.2126 * ch[0] + 0.7152 * ch[1] + 0.0722 * ch[2];
  }
  return null;
}
const contrast = (a, b) => { const [x, y] = [luminance(a), luminance(b)].sort((p, q) => q - p); return (x + 0.05) / (y + 0.05); };

test('highlight tokens meet contrast in all 7 themes, light and dark, for every sport accent', () => {
  const css = readFileSync(join(ROOT, 'assets', 'fo-themes.css'), 'utf8');
  const re = /\[data-theme="([a-z]+)"\]\[data-mode="(light|dark)"\]\s*\{([^}]*)\}/g;
  const seen = new Set();
  let checked = 0;
  const failures = [];
  for (const [, theme, mode, body] of css.matchAll(re)) {
    const vars = Object.fromEntries([...body.matchAll(/(--fo-[a-z0-9-]+)\s*:\s*([^;]+);/g)].map((m) => [m[1], m[2].trim()]));
    if (!vars['--fo-surface']) continue; // the prefers-contrast blocks only set border width
    seen.add(`${theme}/${mode}`);
    const surfaces = ['--fo-surface', '--fo-surface-raised', '--fo-surface-raised-2'];
    // graphics (row bar, button border): 3:1; text (marker, pressed label, ring): 4.5:1
    const graphics = ['--fo-accent', '--fo-nfl-accent', '--fo-nba-accent', '--fo-wnba-accent', '--fo-mlb-accent'];
    const texts = ['--fo-accent-text', '--fo-nfl-accent-text', '--fo-nba-accent-text', '--fo-wnba-accent-text', '--fo-mlb-accent-text', '--fo-text'];
    for (const bg of surfaces) {
      for (const [list, floor] of [[graphics, 3], [texts, 4.5]]) {
        for (const fg of list) {
          const r = contrast(vars[fg], vars[bg]);
          checked++;
          // the studio tuned some values to exactly the floor at 4-decimal OKLCH precision
          if (!(r >= floor - 0.01)) failures.push(`${theme}/${mode} ${fg} on ${bg}: ${r.toFixed(2)} < ${floor}`);
        }
      }
    }
  }
  assert.equal(seen.size, 14, `expected 7 themes x 2 modes, saw ${[...seen].join(', ')}`);
  assert.deepEqual(failures, []);
  assert.ok(checked >= 14 * 3 * 11);
});
