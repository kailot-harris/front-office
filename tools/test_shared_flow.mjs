// Tests for the shared flow layer, shared-ui/live/flow (front-office#429), and its sport list.
// Run: node --test tools/test_shared_flow.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as archive from '../shared-ui/live/flow/archive.js';
import * as contracts from '../shared-ui/live/flow/contracts.js';
import * as gate from '../shared-ui/live/flow/gate.js';
import * as producer from '../shared-ui/live/flow/producer.js';
import * as replay from '../shared-ui/live/flow/replay.js';
import * as sports from '../shared-ui/live/flow/sports.js';
import { runMatchCheck } from './flow_match_check.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const FLOW = join(ROOT, 'shared-ui/live/flow');
const sportList = JSON.parse(readFileSync(join(FLOW, 'sports.json'), 'utf8'));
const mirrorArchives = (sport) => {
  const d = join(ROOT, sport, 'web/public/data/flow');
  return existsSync(d) ? readdirSync(d).filter(archive.isArchiveFileName).map((f) => join(d, f)) : [];
};

// ---------------------------------------------------------------- archive format

test('every NBA, NFL and WNBA archive in the mirrors reads as the shared format (version 1)', () => {
  for (const sport of ['nba', 'nfl', 'wnba']) {
    const files = mirrorArchives(sport);
    assert.ok(files.length > 100, `${sport}: ${files.length} archives`);
    for (const f of files) {
      const a = JSON.parse(readFileSync(f, 'utf8'));
      assert.deepEqual(archive.archiveProblems(a), [], f);
      assert.equal(archive.archiveModelVersion(a), null, `${f}: version 1 records no model version`);
    }
  }
});

const team = (id, abbr) => ({ id, abbr, name: abbr, score: 0 });
const play = (i, extra = {}) => ({ order: i, period: 1, clockSec: 700 - i, wallclock: null, homeScore: 0, awayScore: 0, side: null, type: 'x', text: 'x', scoring: false, athleteIds: [], homeWp: 0.5, ...extra });
const v2 = (over = {}) => ({
  schemaVersion: 2, sport: 'mlb', gameId: '1', season: 2026, date: '2026-04-01', generatedAt: '2026-04-02T00:00:00Z', status: 'final',
  home: team('h', 'HOM'), away: team('a', 'AWY'), periods: 1, wpInputs: { pregameHomeWp: 0.55 }, modelVersion: 'mlb-we-2025', plays: [play(0), play(1)], ...over,
});

test('version 2 needs a model version; other named inputs are allowed', () => {
  assert.deepEqual(archive.archiveProblems(v2()), []);
  assert.equal(archive.archiveModelVersion(v2()), 'mlb-we-2025');
  assert.match(archive.archiveProblems(v2({ modelVersion: undefined }))[0], /^modelVersion: version 2 needs/);
  assert.match(archive.archiveProblems(v2({ modelVersion: '' }))[0], /^modelVersion/);
  assert.match(archive.archiveProblems({ ...v2(), schemaVersion: 1 }).join('\n'), /version 1 needs margin and sigma[\s\S]*modelVersion: only in version 2/);
});

test('the format rules: order, homeWp with inputs, own sport block, probability range', () => {
  const p = (over) => archive.archiveProblems(v2(over)).join('\n');
  assert.match(p({ plays: [play(0), play(0)] }), /plays\.1\.order: 0 at index 1/);
  assert.match(p({ plays: [play(0), play(1, { homeWp: null })] }), /plays\.1\.homeWp: missing although wpInputs are set/);
  assert.match(p({ wpInputs: { pregameHomeWp: null } }), /homeWp: set without wpInputs/);
  assert.match(p({ plays: [play(0, { nba: {} }), play(1)] }), /plays\.0\.nba: a mlb archive carries only its own sport block/);
  assert.match(p({ plays: [play(0, { homeWp: 1.2 }), play(1)] }), /homeWp: not a probability/);
  assert.match(p({ sport: 'nhl' }), /sport: "nhl" is not one of/);
  assert.equal(p({ plays: [play(0, { text: null }), play(1)] }), '', 'null text is allowed');
  assert.equal(archive.parseArchive(v2({ status: 'live' })).ok, false);
  assert.ok(archive.isArchiveFileName('401.json') && !archive.isArchiveFileName('_state.json'));
});

// ---------------------------------------------------------------- gate and replay (moved from NBA)

test('gate: expected end, back-off, bootstrap and medians', () => {
  const m = { regulationSec: 7200, regulationN: 3, perOtSec: 900, perOtN: 1 };
  assert.equal(gate.expectedEnd('2026-12-01T00:00:00Z', 0, m), '2026-12-01T02:00:00.000Z');
  assert.equal(gate.expectedEnd('2026-12-01T00:00:00Z', 2, m), '2026-12-01T02:30:00.000Z');
  assert.equal(gate.expectedEnd('2026-12-01T00:00:00Z', 1, { ...m, perOtSec: null }), null);
  const g = gate.initialGameState('2026-12-01T00:00:00Z', 0, m);
  const t = (iso) => Date.parse(iso);
  assert.deepEqual(gate.gateGame(g, t('2026-11-30T23:00:00Z')), { due: false, reason: 'not_started' });
  assert.deepEqual(gate.gateGame(g, t('2026-12-01T01:00:00Z')), { due: false, reason: 'before_expected_end' });
  assert.deepEqual(gate.gateGame(g, t('2026-12-01T02:00:00Z')), { due: true, reason: 'due' });
  const g2 = gate.afterNotFinal(g, t('2026-12-01T02:00:00Z'));
  assert.equal(g2.nextCheck, '2026-12-01T02:05:00.000Z');
  assert.equal(gate.backoffMs(9), 60 * 60_000);
  const boot = gate.initialGameState('2026-12-01T00:00:00Z', 0, gate.EMPTY_MEDIANS);
  assert.deepEqual(gate.gateGame(boot, t('2026-12-01T00:01:00Z')), { due: true, reason: 'bootstrap' });
  assert.equal(gate.afterNotFinal(boot, 0), boot);
  assert.equal(gate.median([3, 1, 2, 10]), 2.5);
  const at = (period, iso) => ({ period, wallclock: iso });
  assert.deepEqual(gate.gameSpans({ plays: [at(1, '2026-12-01T00:00:00Z'), at(4, '2026-12-01T02:00:00Z'), at(5, '2026-12-01T02:20:00Z')] }, 4), { regulationSec: 7200, otSec: [1200] });
});

test('gate and replay agree with the NBA code they came from on every NBA archive (medians)', () => {
  const archives = mirrorArchives('nba').map((f) => JSON.parse(readFileSync(f, 'utf8')));
  const m = gate.computeMedians(archives, 4);
  const state = JSON.parse(readFileSync(join(ROOT, 'nba/web/public/data/flow/_state.json'), 'utf8'));
  // The NBA producer writes the medians it computed from the same archives into _state.json.
  assert.deepEqual(m, state.medians);
});

test('replay: bursts, steps, points', () => {
  const ends = replay.burstEnds([0, 0, 1, 3, 3], 5);
  assert.deepEqual(ends, [1, 2, 2, 4, 4]);
  assert.equal(replay.stepForward(1, ends), 2);
  assert.equal(replay.stepForward(4, ends), 4);
  assert.equal(replay.stepBack(4, ends), 2);
  assert.equal(replay.burstAt(3, ends), 3);
  assert.equal(replay.clampIndex(9.6, 5), 4);
  const plays = [play(0, { homeScore: 2 }), play(1, { homeScore: 2, awayScore: 3, homeWp: null })];
  assert.deepEqual(replay.scoreAt(plays, 1), { home: 2, away: 3 });
  const pts = replay.flowPoints(plays, (p) => 700 - p.clockSec);
  assert.deepEqual(pts.map((p) => [p.x, p.margin]), [[0, 2], [1, -1]]);
  assert.equal(replay.hasStoredWp(pts), false);
  assert.equal(replay.indexAtX(pts, 0.5), 0);
});

// ---------------------------------------------------------------- contracts and producer

/** A toy sport: win probability is a logistic in the lead, shifted by the pre-game probability. */
const toyModel = { sport: 'mlb', version: 'toy-1', homeWp: (x) => (x == null ? null : 1 / (1 + Math.exp(-(x.lead + x.shift)))) };
function toyAdapter(feed) {
  return {
    sport: 'mlb',
    regulationPeriods: 9,
    scheduleDate: (iso) => iso.slice(0, 10),
    listGames: async (date, fetchJson) => ({ ok: true, games: (await fetchJson(`list/${date}`)) ?? [] }),
    buildArchive: async (id, o) => {
      const g = await o.fetchJson(`game/${id}`);
      return { ok: true, rows: { gameId: id, season: 2026, date: g.date, generatedAt: o.generatedAt, home: team('h', 'HOM'), away: team('a', 'AWY'), plays: g.plays } };
    },
    wpInputsFor: (id) => feed.inputs[id] ?? null,
    modelInputs: (game) => game.plays.map((p) => {
      const pre = game.wpInputs.pregameHomeWp;
      return pre == null ? null : { lead: p.homeScore - p.awayScore, shift: Math.log(pre / (1 - pre)) };
    }),
    liveInput: (s) => s,
    gameSec: (p) => p.period,
    burstOf: (p) => p.period,
  };
}
const rowPlay = (period, h, a) => ({ period, clockSec: 0, wallclock: `2026-04-01T17:${String(period * 5).padStart(2, '0')}:00Z`, homeScore: h, awayScore: a, side: null, type: 't', text: 't', scoring: false, athleteIds: [] });
function memStore(initial = {}) {
  const files = new Map(Object.entries(initial));
  let state = null;
  return {
    files, get state() { return state; },
    readState: () => state, writeState: (s) => { state = structuredClone(s); },
    listArchives: () => [...files.values()], hasArchive: (id) => files.has(id), writeArchive: (id, a) => files.set(id, a),
  };
}

test('contracts: a model and an adapter are checked; playHomeWps is all or nothing', () => {
  const feed = { inputs: {} };
  assert.deepEqual(contracts.modelProblems(toyModel), []);
  assert.deepEqual(contracts.adapterProblems(toyAdapter(feed)), []);
  assert.match(contracts.modelProblems({ sport: 'x', homeWp: () => 0 })[0], /model\.version/);
  assert.match(contracts.adapterProblems({ sport: 'x', regulationPeriods: 4 }).join(), /adapter\.listGames: not a function/);
  const game = { wpInputs: { pregameHomeWp: 0.5 }, plays: [rowPlay(1, 0, 0), rowPlay(2, 1, 0)] };
  const wps = contracts.playHomeWps(game, toyAdapter(feed), toyModel);
  assert.equal(wps[0], 0.5);
  assert.ok(wps[1] > 0.7);
  assert.equal(contracts.playHomeWps({ ...game, wpInputs: { pregameHomeWp: null } }, toyAdapter(feed), toyModel), null);
  const halfModel = { ...toyModel, homeWp: (x) => (x.lead > 0 ? null : 0.5) };
  assert.equal(contracts.playHomeWps(game, toyAdapter(feed), halfModel), null, 'one missing play: no curve at all');
});

test('producer: archives final games with homeWp from the model and the model version; idempotent', async () => {
  const feed = {
    inputs: { g1: { pregameHomeWp: 0.6 } },
    'list/2026-04-01': [
      { gameId: 'g1', startTime: '2026-04-01T17:00:00Z', final: true, calledOff: false, otPeriods: 0 },
      { gameId: 'g2', startTime: '2026-04-01T17:00:00Z', final: true, calledOff: false, otPeriods: 0 },
      { gameId: 'g3', startTime: '2026-04-01T23:00:00Z', final: false, calledOff: false, otPeriods: 0 },
      { gameId: 'g4', startTime: '2026-04-01T17:00:00Z', final: false, calledOff: true, otPeriods: 0 },
    ],
    'game/g1': { date: '2026-04-01', plays: [rowPlay(1, 0, 0), rowPlay(9, 3, 1)] },
    'game/g2': { date: '2026-04-01', plays: [rowPlay(1, 0, 2), rowPlay(9, 0, 2)] },
  };
  const fetched = [];
  const fetchJson = async (u) => { fetched.push(u); return feed[u]; };
  const store = memStore();
  const o = { adapter: toyAdapter(feed), model: toyModel, store, now: new Date('2026-04-02T05:00:00Z'), dates: ['2026-04-01'], fetchJson, delayMs: 0, sleep: async () => {} };
  const s = await producer.runProducer(o);
  assert.deepEqual(s.errors, []);
  assert.deepEqual(s.written, ['g1', 'g2']);
  assert.deepEqual(s.noWpInputs, ['g2']);
  assert.equal(s.modelVersion, 'toy-1');
  const a1 = store.files.get('g1');
  assert.deepEqual(archive.archiveProblems(a1), []);
  assert.equal(a1.schemaVersion, 2);
  assert.equal(a1.modelVersion, 'toy-1');
  assert.equal(a1.periods, 9);
  assert.deepEqual(a1.wpInputs, { pregameHomeWp: 0.6 });
  assert.ok(Math.abs(a1.plays[0].homeWp - 0.6) < 1e-12);
  assert.deepEqual(a1.plays.map((p) => p.order), [0, 1]);
  const a2 = store.files.get('g2');
  assert.deepEqual(a2.wpInputs, { margin: null, sigma: null });
  assert.ok(a2.plays.every((p) => p.homeWp === null));
  assert.equal(a2.modelVersion, 'toy-1');
  assert.equal(store.state.games.g3.status, 'pending');
  assert.equal(store.state.games.g4, undefined, 'called off: dropped');
  assert.equal(store.state.medians.regulationN, 2);
  // Second run: nothing is fetched again for the archived games.
  fetched.length = 0;
  const s2 = await producer.runProducer(o);
  assert.equal(s2.newFiles, 0);
  assert.equal(s2.skippedExisting, 2);
  assert.ok(!fetched.some((u) => u.startsWith('game/')));
});

test('producer: the gated run skips a date whose games are not due, and dry runs write nothing', async () => {
  const feed = { inputs: {}, 'list/2026-04-01': [{ gameId: 'g3', startTime: '2026-04-01T23:00:00Z', final: false, calledOff: false, otPeriods: 0 }] };
  const store = memStore();
  const fetched = [];
  const base = { adapter: toyAdapter(feed), model: toyModel, store, dates: null, fetchJson: async (u) => { fetched.push(u); return feed[u]; } };
  await producer.runProducer({ ...base, now: new Date('2026-04-01T23:30:00Z') });
  assert.ok(fetched.includes('list/2026-04-01'));
  assert.equal(store.state.games.g3.expectedEnd, null, 'bootstrap: no medians yet');
  const dry = memStore();
  const sd = await producer.runProducer({ ...base, store: dry, dryRun: true, now: new Date('2026-04-01T23:30:00Z') });
  assert.equal(dry.state, null);
  assert.equal(sd.dryRun, true);
  assert.deepEqual(producer.datesBetween('2026-02-27', '2026-03-01'), ['2026-02-27', '2026-02-28', '2026-03-01']);
});

test('the shared flow modules import nothing outside shared-ui/live', () => {
  for (const f of readdirSync(FLOW).filter((n) => n.endsWith('.js'))) {
    const src = readFileSync(join(FLOW, f), 'utf8');
    for (const m of src.matchAll(/\bfrom\s+'([^']+)'/g)) assert.match(m[1], /^\.\.?\/(?:\w+\/)*\w+(?:\.\w+)*\.js$/, `${f} imports ${m[1]}`);
    assert.doesNotMatch(src, /\brequire\(|node:/, `${f} must stay framework- and I/O-free`);
  }
  for (const f of readdirSync(FLOW).filter((n) => n.endsWith('.js'))) assert.ok(existsSync(join(FLOW, f.replace(/\.js$/, '.d.ts'))), `${f} has no .d.ts`);
});

// ---------------------------------------------------------------- the sport list

test('sport list: valid, and every flag matches the repo', async () => {
  assert.deepEqual(sports.sportListProblems(sportList), []);
  assert.deepEqual(Object.keys(sportList.sports), archive.FLOW_SPORTS, 'one entry per sport, in FLOW_SPORTS order');
  for (const [sport, e] of Object.entries(sportList.sports)) {
    const hasModel = existsSync(join(ROOT, 'shared-ui/live/wp', `${sport}LiveWp.js`));
    assert.equal(e.modelPresent, hasModel, `${sport}.modelPresent: shared model file ${hasModel ? 'exists' : 'is missing'}`);
    const hasArchives = mirrorArchives(sport).length > 0;
    assert.equal(e.archivesPresent, hasArchives, `${sport}.archivesPresent: mirror has ${mirrorArchives(sport).length} archives`);
  }
  const claimed = Object.entries(sportList.sports).filter(([, e]) => e.matchCheckPassed).map(([s]) => s);
  if (claimed.length) {
    for (const r of await runMatchCheck({ sports: claimed })) assert.equal(r.passed, true, `${r.sport}.matchCheckPassed is true but the match check fails`);
  }
});

test('sport list: a sport is ready only with all three flags', () => {
  const list = { schema_version: 1, sports: { a: { modelPresent: true, archivesPresent: true, matchCheckPassed: true }, b: { modelPresent: true, archivesPresent: true, matchCheckPassed: false } } };
  assert.equal(sports.replayReady(list, 'a'), true);
  assert.equal(sports.replayReady(list, 'b'), false);
  assert.equal(sports.replayReady(list, 'zz'), false);
  assert.deepEqual(sports.readySports(list), ['a']);
  assert.deepEqual(sports.readySports(sportList), ['nba', 'mlb'], 'NBA switched over in #430 and MLB in #434; NFL and WNBA follow in #431, #432');
  assert.match(sports.sportListProblems({ schema_version: 1, sports: { c: { modelPresent: false, archivesPresent: true, matchCheckPassed: true } } })[0], /without a model and archives/);
  assert.match(sports.sportListProblems({ schema_version: 1, sports: { c: { modelPresent: 'yes' } } }).join(), /modelPresent: not true or false/);
});
