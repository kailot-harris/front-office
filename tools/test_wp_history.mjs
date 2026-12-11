// Tests for shared-ui/live/wpHistory.js (front-office#353). Run: node --test tools/test_wp_history.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  appendPoint,
  COLLECTING_TEXT,
  describe,
  dropGame,
  historyKey,
  MIN_POINTS,
  parseHistory,
  readHistory,
  WINDOW_MS,
} from '../shared-ui/live/wpHistory.js';

class FakeStorage {
  map = new Map();
  failGet = false;
  failSet = false;
  quota = Infinity;
  getItem(k) {
    if (this.failGet) throw new Error('SecurityError');
    return this.map.has(k) ? this.map.get(k) : null;
  }
  setItem(k, v) {
    if (this.failSet || v.length > this.quota) throw new Error('QuotaExceededError');
    this.map.set(k, String(v));
  }
  removeItem(k) {
    if (this.failGet) throw new Error('SecurityError');
    this.map.delete(k);
  }
}
const T0 = Date.UTC(2026, 11, 10, 1, 0, 0);
const at = (sec) => T0 + sec * 1000;

test('constants match the spec: 10 minutes, 3 points, "collecting…"', () => {
  assert.equal(WINDOW_MS, 600_000);
  assert.equal(MIN_POINTS, 3);
  assert.equal(COLLECTING_TEXT, 'collecting…');
  assert.equal(historyKey('nba', '401'), 'fo-wp-history:nba:401');
});

test('keeps the last 10 minutes of points, keyed by sport and game', () => {
  const storage = new FakeStorage();
  let now = at(0);
  const opts = { storage, now: () => now };
  for (let s = 0; s <= 900; s += 30) {
    now = at(s);
    appendPoint('nba', 'g1', { t: now, wp: 0.5 + s / 3000 }, opts);
  }
  const pts = readHistory('nba', 'g1', opts);
  assert.equal(pts[0].t, at(300));
  assert.equal(pts[pts.length - 1].t, at(900));
  assert.equal(pts.length, 21); // 300 s .. 900 s every 30 s
  assert.ok(pts.every((p, i) => i === 0 || p.t > pts[i - 1].t));
  // Exactly the recorded probabilities.
  assert.deepEqual(pts.map((p) => p.wp), pts.map((p) => 0.5 + (p.t - T0) / 1000 / 3000));
  // Another sport with the same game id is separate.
  assert.deepEqual(readHistory('nfl', 'g1', opts), []);
  appendPoint('nfl', 'g1', { t: now, wp: 0.2 }, opts);
  assert.equal(readHistory('nfl', 'g1', opts).length, 1);
  assert.equal(readHistory('nba', 'g1', opts).length, 21);
});

test('reading after time away shows only the last 10 minutes of real time', () => {
  const storage = new FakeStorage();
  const opts = { storage, now: () => at(0) };
  appendPoint('nba', 'g', { t: at(0), wp: 0.4 }, opts);
  appendPoint('nba', 'g', { t: at(30), wp: 0.5 }, { storage, now: () => at(30) });
  assert.equal(readHistory('nba', 'g', { storage, now: () => at(620) }).length, 1);
  assert.equal(readHistory('nba', 'g', { storage, now: () => at(700) }).length, 0);
});

test('the same poll is stored once; points arriving out of order are sorted', () => {
  const storage = new FakeStorage();
  const opts = { storage, now: () => at(60) };
  appendPoint('nfl', 'g', { t: at(30), wp: 0.6 }, opts);
  appendPoint('nfl', 'g', { t: at(30), wp: 0.6 }, opts);
  appendPoint('nfl', 'g', { t: at(30), wp: 0.61 }, opts);
  appendPoint('nfl', 'g', { t: at(0), wp: 0.55 }, opts);
  assert.deepEqual(readHistory('nfl', 'g', opts), [{ t: at(0), wp: 0.55 }, { t: at(30), wp: 0.6 }]);
});

test('a point without a real probability or time is not stored (no made-up numbers)', () => {
  const storage = new FakeStorage();
  const opts = { storage, now: () => at(0) };
  for (const p of [null, { t: at(0), wp: null }, { t: at(0), wp: NaN }, { t: at(0), wp: 1.2 }, { t: NaN, wp: 0.5 }, { t: at(0) }]) {
    assert.deepEqual(appendPoint('nba', 'g', p, opts), []);
  }
  assert.equal(storage.map.size, 0);
});

test('survives storage that is missing, blocked or full: keeps nothing, never throws', () => {
  assert.deepEqual(appendPoint('nba', 'g', { t: at(0), wp: 0.5 }, { storage: null }), []);
  assert.deepEqual(readHistory('nba', 'g', { storage: null }), []);
  assert.doesNotThrow(() => dropGame('nba', 'g', { storage: null }));

  const blocked = new FakeStorage();
  blocked.failGet = true;
  blocked.failSet = true;
  assert.deepEqual(appendPoint('nba', 'g', { t: at(0), wp: 0.5 }, { storage: blocked }), []);
  assert.deepEqual(readHistory('nba', 'g', { storage: blocked }), []);
  assert.doesNotThrow(() => dropGame('nba', 'g', { storage: blocked }));

  const full = new FakeStorage();
  const opts = { storage: full, now: () => at(60) };
  appendPoint('nba', 'g', { t: at(0), wp: 0.5 }, opts);
  appendPoint('nba', 'g', { t: at(30), wp: 0.52 }, opts);
  full.quota = 10;
  assert.deepEqual(appendPoint('nba', 'g', { t: at(60), wp: 0.53 }, opts), []);
  assert.deepEqual(readHistory('nba', 'g', opts), []); // the partial history is not left behind

  // With no injected storage and none in Node, it still does not throw.
  assert.deepEqual(appendPoint('nba', 'g', { t: at(0), wp: 0.5 }), []);
});

test('corrupt or foreign stored values read as empty', () => {
  for (const raw of [null, '', '{', '[]', '{"v":2,"points":[[1,0.5]]}', '{"v":1,"points":"x"}']) {
    assert.deepEqual(parseHistory(raw), []);
  }
  assert.deepEqual(parseHistory('{"v":1,"points":[[2,0.5],[1,"x"],[1,0.4],["a",0.1],[2,0.6]]}'), [
    { t: 1, wp: 0.4 },
    { t: 2, wp: 0.5 },
  ]);
});

test('dropGame forgets one game only', () => {
  const storage = new FakeStorage();
  const opts = { storage, now: () => at(0) };
  appendPoint('nba', 'a', { t: at(0), wp: 0.5 }, opts);
  appendPoint('nba', 'b', { t: at(0), wp: 0.5 }, opts);
  dropGame('nba', 'a', opts);
  assert.deepEqual(readHistory('nba', 'a', opts), []);
  assert.equal(readHistory('nba', 'b', opts).length, 1);
});

test('describe: null under 3 points, the moved-from-to text otherwise', () => {
  assert.equal(describe([]), null);
  assert.equal(describe(null), null);
  assert.equal(describe([{ t: at(0), wp: 0.54 }, { t: at(30), wp: 0.6 }]), null);
  const pts = [
    { t: at(0), wp: 0.54 },
    { t: at(300), wp: 0.6 },
    { t: at(600), wp: 0.712 },
  ];
  assert.equal(describe(pts), 'Win probability moved from 54% to 71% over the last 10 min');
  assert.equal(describe(pts, 'BOS'), 'BOS win probability moved from 54% to 71% over the last 10 min');
  assert.equal(
    describe([{ t: at(0), wp: 0.5 }, { t: at(10), wp: 0.52 }, { t: at(20), wp: 0.497 }]),
    'Win probability stayed at 50% over the last 1 min',
  );
  assert.equal(describe([{ t: at(0), wp: 0.9 }, { t: at(100), wp: 0.5 }, { t: at(170), wp: 0.3 }]), 'Win probability moved from 90% to 30% over the last 3 min');
});
