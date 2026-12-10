// Parity test for the shared live win-probability models (front-office#352).
// Run: node --test tools/test_live_wp_parity.mjs
//
// shared-ui/live/wp/_fixtures/parity.json holds game states and the outputs of the sport
// TypeScript (NBA and NFL web/lib/live/*.ts on integrate/live-scores) for each. The shared JS
// must reproduce every one exactly (===). The same fixture runs in each sport app's vitest
// against its synced copy (shared-ui/_test/liveWpParity.test.ts).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as nbaLiveWp from '../shared-ui/live/wp/nbaLiveWp.js';
import * as nflLiveWp from '../shared-ui/live/wp/nflLiveWp.js';
import * as nflSituationWp from '../shared-ui/live/wp/nflSituationWp.js';
import * as wnbaLiveWp from '../shared-ui/live/wp/wnbaLiveWp.js';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const fixture = JSON.parse(readFileSync(join(ROOT, 'shared-ui/live/wp/_fixtures/parity.json'), 'utf8'));
const MODULES = { nbaLiveWp, nflLiveWp, nflSituationWp, wnbaLiveWp };

/** Exact equality: numbers with ===, objects and arrays key by key. */
function same(a, b) {
  if (typeof a === 'number' || typeof b === 'number') return a === b;
  if (a === null || b === null || typeof a !== 'object' || typeof b !== 'object') return a === b;
  if (Array.isArray(a) !== Array.isArray(b)) return false;
  const ka = Object.keys(a).filter((k) => a[k] !== undefined).sort();
  const kb = Object.keys(b).filter((k) => b[k] !== undefined).sort();
  return ka.length === kb.length && ka.every((k, i) => k === kb[i] && same(a[k], b[k]));
}

const models = {};
for (const [k, raw] of Object.entries(fixture.nfl.models)) {
  const r = nflSituationWp.parseLiveWpModel(raw);
  assert.ok(r.ok, `model ${k}: ${r.error}`);
  models[k] = r.model;
}
const resolve = (a) => {
  if (a && typeof a === 'object' && '$model' in a) return models[a.$model];
  if (a && typeof a === 'object' && '$epTable' in a) return models[a.$epTable].ep_table;
  return a;
};
const allCases = [...fixture.nba.cases, ...fixture.nfl.cases, ...fixture.wnba.cases];

function check(c) {
  const fn = MODULES[c.module]?.[c.fn];
  assert.equal(typeof fn, 'function', `${c.module}.${c.fn} is not exported`);
  const args = c.args.map(resolve);
  if (c.expected && typeof c.expected === 'object' && '$throws' in c.expected) {
    assert.throws(() => fn(...args), (e) => e.constructor.name === c.expected.$throws, c.id);
    return;
  }
  const got = fn(...args);
  assert.ok(same(got, c.expected), `${c.id}: got ${JSON.stringify(got)}, expected ${JSON.stringify(c.expected)}`);
}

test('the shared JS reproduces every golden value exactly', () => {
  for (const c of allCases) check(c);
});

test('the fixture covers at least 30 game states per sport, pre, in and post', () => {
  const states = (cases, fn) => cases.filter((c) => c.fn === fn && !c.missing).map((c) => c.args[0]);
  const nba = states(fixture.nba.cases, 'liveHomeWp');
  const nfl = [...states(fixture.nfl.cases, 'liveHomeWp'), ...states(fixture.nfl.cases, 'situationHomeWp')];
  const wnba = states(fixture.wnba.cases, 'liveHomeWp');
  assert.ok(nba.length >= 30, `NBA game states: ${nba.length}`);
  assert.ok(wnba.length >= 30, `WNBA game states: ${wnba.length}`);
  for (const s of ['pre', 'in', 'post']) assert.ok(wnba.some((x) => x.state === s), `WNBA ${s}`);
  for (const p of [1, 2, 3, 4, 5, 6]) assert.ok(wnba.some((x) => x.period === p), `WNBA period ${p}`);
  assert.ok(nfl.length >= 30, `NFL game states: ${nfl.length}`);
  for (const s of ['pre', 'in', 'post']) assert.ok(nba.some((x) => x.state === s), `NBA ${s}`);
  for (const s of ['pre', 'in', 'post']) assert.ok(nfl.some((x) => x.state === s) || fixture.nfl.cases.some((c) => c.args[2]?.phase === s), `NFL ${s}`);
  // Every period and overtime.
  for (const p of [1, 2, 3, 4, 5, 6]) assert.ok(nba.some((x) => x.period === p), `NBA period ${p}`);
  for (const p of [1, 2, 3, 4, 5]) assert.ok(nfl.some((x) => x.period === p), `NFL period ${p}`);
  // Every model source.
  const sources = new Set(fixture.nfl.cases.filter((c) => c.fn === 'situationHomeWpDetail').map((c) => c.expected?.source));
  for (const s of ['situation_full', 'situation_no_timeouts', 'score_clock']) assert.ok(sources.has(s), s);
});

test('a missing input gives null, not a number, for every exported probability function', () => {
  const probabilityFns = {
    nbaLiveWp: ['liveHomeWp', 'normCdf', 'pregameMargin', 'modelVsReality'],
    nflLiveWp: ['liveHomeWp', 'normCdf', 'pregameMargin', 'modelVsReality'],
    nflSituationWp: ['situationHomeWp', 'situationHomeWpDetail', 'variantHomeWp', 'logistic'],
    wnbaLiveWp: ['liveHomeWp', 'normCdf', 'pregameMargin', 'modelVsReality'],
  };
  for (const [mod, fns] of Object.entries(probabilityFns)) {
    for (const fn of fns) {
      const cases = allCases.filter((c) => c.module === mod && c.fn === fn && (c.missing || (c.why && /missing/.test(c.why))));
      assert.ok(cases.length > 0, `${mod}.${fn} has no missing-input case`);
      for (const c of cases) {
        const got = MODULES[mod][fn](...c.args.map(resolve));
        const wp = got && typeof got === 'object' && 'wp' in got ? got.wp : got;
        assert.equal(wp, null, `${c.id} (missing ${c.missing ?? c.why}) gave ${JSON.stringify(got)}`);
      }
    }
  }
});

test('WNBA: the 40-minute clock (10-minute quarters, 5-minute overtime)', () => {
  assert.equal(wnbaLiveWp.REGULATION_SEC, 2400);
  assert.equal(wnbaLiveWp.remainingFraction(1, 600), 1);
  assert.equal(wnbaLiveWp.remainingFraction(3, 0), 0.25);
  assert.equal(wnbaLiveWp.remainingFraction(5, 300), 0.125);
});

test('WNBA in regulation equals NBA at the same share of regulation left (same formula, own clock)', () => {
  for (const c of fixture.wnba.cases.filter((x) => x.fn === 'liveHomeWp' && !x.missing)) {
    const a = c.args[0];
    if (a.state !== 'in' || !(a.period >= 1 && a.period <= 4) || !(a.clockSec >= 0 && a.clockSec <= 600)) continue;
    const nba = nbaLiveWp.liveHomeWp({ ...a, clockSec: a.clockSec * 1.2 });
    assert.ok(Math.abs(nba - c.expected) < 1e-12, `${c.id}: wnba ${c.expected} vs nba ${nba}`);
  }
});

test('parseLiveWpModel accepts exactly what the sport zod schema accepted, with the same result', () => {
  for (const v of fixture.nfl.validation) {
    const raw = v.model ? fixture.nfl.models[v.model] : v.raw;
    const r = nflSituationWp.parseLiveWpModel(raw);
    assert.equal(r.ok, v.ok, `${v.id}: zod ok=${v.ok} (${v.zod_error ?? ''}), shared ok=${r.ok} (${r.error ?? ''})`);
    if (v.ok) assert.deepEqual(r.model, v.parsed_equals_raw ? raw : v.parsed, v.id);
    else assert.match(r.error, /: /, v.id);
  }
});

test('the shared modules import nothing outside shared-ui/live/wp', () => {
  const dir = join(ROOT, 'shared-ui/live/wp');
  for (const f of readdirSync(dir).filter((n) => n.endsWith('.js'))) {
    const src = readFileSync(join(dir, f), 'utf8');
    for (const m of src.matchAll(/\bfrom\s+'([^']+)'/g)) assert.match(m[1], /^\.\/[\w]+\.js$/, `${f} imports ${m[1]}`);
  }
});
