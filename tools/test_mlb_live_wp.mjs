// Tests for the MLB live win-probability module (front-office#433).
// Run: node --test tools/test_mlb_live_wp.mjs
//
// shared-ui/live/wp/_fixtures/mlb_live_wp_model.json is MLB-Analytics
// web/public/data/live/live_wp_model.json as exported by mlb_live_wp_model.R (fit 2023-2025,
// 2026 held out). Its parity_sample holds R's table value and live value for a set of game
// states; mlbLiveWp.js must give the same table value exactly and the same live value to the
// accuracy of the shared normal CDF / inverse (common.js, ~1.5e-7).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as mlb from '../shared-ui/live/wp/mlbLiveWp.js';
import * as mlbLanding from '../assets/shared-live/wp/mlbLiveWp.js';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const raw = JSON.parse(readFileSync(join(ROOT, 'shared-ui/live/wp/_fixtures/mlb_live_wp_model.json'), 'utf8'));
const parsed = mlb.parseMlbLiveWpModel(raw);
assert.ok(parsed.ok, parsed.error);
const model = parsed.model;
const regular = (s) => mlb.liveHomeWp({ state: 'in', model, pregameHomeProb: 0.6, ...s });

test('the export passes the check and is the fit that holds 2026 out', () => {
  assert.equal(model.modelVersion, raw.model_version);
  assert.deepEqual(raw.held_out_seasons, [2026]);
  assert.ok(raw.fit.seasons.every((y) => y < 2026));
  assert.equal(model.regulationOuts, 54);
});

test('parity with R: table values exactly, live values within the normal-CDF accuracy', () => {
  assert.ok(raw.parity_sample.length >= 100);
  for (const c of raw.parity_sample) {
    const state = { inning: c.inning, half: c.half, outs: c.outs, bases: c.bases, lead: c.lead };
    const id = JSON.stringify(c);
    assert.equal(mlb.tableWp(model, state, c.variant), c.table_wp, id);
    const wp = mlb.liveHomeWp({ state: 'in', model, pregameHomeProb: c.pregame_home_prob, postseason: c.variant === 'postseason', ...state });
    assert.ok(Math.abs(wp - c.wp) < 1e-6, `${id}: got ${wp}`);
  }
});

test('the first pitch shows the pre-game probability (start gate)', () => {
  for (const p of [0.31, 0.5, 0.5432, 0.68]) {
    const wp = mlb.liveHomeWp({ state: 'in', model, pregameHomeProb: p, inning: 1, half: 'top', outs: 0, bases: 0, lead: 0 });
    assert.ok(Math.abs(wp - p) <= 1e-6, `${p} -> ${wp}`);
    assert.ok(Math.abs(wp - p) <= mlb.TIPOFF_GATE);
    assert.equal(mlb.liveHomeWp({ state: 'pre', model, pregameHomeProb: p, lead: 0 }), p);
  }
});

test('game rules: end of halves, walk-offs and settled games', () => {
  // Home ahead after the top of the 9th: the game is over.
  assert.equal(regular({ inning: 9, half: 'top', outs: 3, bases: 0, lead: 2 }), 1);
  // Home ahead in the bottom of the 9th or later: walk-off.
  assert.equal(regular({ inning: 10, half: 'bottom', outs: 1, bases: 0, lead: 1 }), 1);
  // Bottom of the 9th over with the home team behind: lost.
  assert.equal(regular({ inning: 9, half: 'bottom', outs: 3, bases: 0, lead: -1 }), 0);
  // A finished half moves to the start of the next one.
  assert.deepEqual(mlb.nextState({ inning: 4, half: 'top', outs: 3, bases: 5, lead: 0 }, model), { inning: 4, half: 'bottom', outs: 0, bases: 0, lead: 0 });
  assert.deepEqual(mlb.nextState({ inning: 9, half: 'bottom', outs: 3, bases: 1, lead: 0 }, model), { inning: 10, half: 'top', outs: 0, bases: 2, lead: 0 });
  assert.deepEqual(mlb.nextState({ inning: 9, half: 'bottom', outs: 3, bases: 1, lead: 0 }, model, 'postseason'), { inning: 10, half: 'top', outs: 0, bases: 0, lead: 0 });
  assert.equal(regular({ inning: 6, half: 'top', outs: 3, bases: 0, lead: 1 }), regular({ inning: 6, half: 'bottom', outs: 0, bases: 0, lead: 1 }));
  assert.equal(mlb.liveHomeWp({ state: 'post', lead: 3 }), 1);
  assert.equal(mlb.liveHomeWp({ state: 'post', lead: -3 }), 0);
});

test('it moves the right way', () => {
  const base = { inning: 7, half: 'bottom', outs: 1, bases: 0, lead: 0 };
  assert.ok(regular({ ...base, lead: 1 }) > regular(base));
  assert.ok(regular({ ...base, bases: mlb.basesMask(false, false, true) }) > regular(base));
  assert.ok(regular({ ...base, outs: 2 }) < regular(base));
  const weak = mlb.liveHomeWp({ state: 'in', model, pregameHomeProb: 0.4, ...base });
  assert.ok(weak < regular(base));
  // The pre-game edge fades: the gap between a strong and a weak home team shrinks.
  const gap = (inning) => {
    const s = { inning, half: 'top', outs: 0, bases: 0, lead: 0 };
    return mlb.liveHomeWp({ state: 'in', model, pregameHomeProb: 0.65, ...s }) - mlb.liveHomeWp({ state: 'in', model, pregameHomeProb: 0.35, ...s });
  };
  assert.ok(gap(2) > gap(5) && gap(5) > gap(8) && gap(8) > 0);
  // Leads beyond the table are clamped to its edge.
  assert.equal(mlb.tableWp(model, { ...base, lead: 30 }), mlb.tableWp(model, { ...base, lead: model.leadMax }));
});

test('no made-up numbers: missing or invalid input gives null', () => {
  const ok = { state: 'in', model, pregameHomeProb: 0.55, inning: 3, half: 'top', outs: 1, bases: 0, lead: 0 };
  assert.equal(typeof mlb.liveHomeWp(ok), 'number');
  for (const bad of [
    { pregameHomeProb: null }, { pregameHomeProb: 1 }, { pregameHomeProb: NaN }, { model: null },
    { inning: null }, { inning: 0 }, { half: 'middle' }, { outs: 4 }, { outs: null }, { bases: 8 },
    { bases: undefined }, { lead: null }, { lead: 0.5 }, { state: 'live' },
  ]) {
    assert.equal(mlb.liveHomeWp({ ...ok, ...bad }), null, JSON.stringify(bad));
  }
  assert.equal(mlb.liveHomeWp({ state: 'post', lead: null }), null);
});

test('parseMlbLiveWpModel rejects a broken export', () => {
  const clone = () => JSON.parse(JSON.stringify(raw));
  const cases = [
    [(m) => { m.sport = 'nba'; }, /sport/],
    [(m) => { m.schema_version = 2; }, /schema_version/],
    [(m) => { m.tables.postseason.pop(); }, /innings/],
    [(m) => { m.tables.regular_season[3][1][2][4].pop(); }, /leads/],
    [(m) => { m.tables.regular_season[0][0][0][0][0] = 1.2; }, /\[0, 1\]/],
    [(m) => { m.pregame_shift.regulation_outs = 0; }, /regulation_outs/],
    [(m) => { delete m.extras_start_bases; }, /extras_start_bases/],
  ];
  for (const [mutate, re] of cases) {
    const m = clone();
    mutate(m);
    const r = mlb.parseMlbLiveWpModel(m);
    assert.equal(r.ok, false);
    assert.match(r.error, re);
  }
  assert.equal(mlb.parseMlbLiveWpModel(null).ok, false);
});

test('the landing mirror is the same module', () => {
  assert.deepEqual(Object.keys(mlbLanding).sort(), Object.keys(mlb).sort());
});
