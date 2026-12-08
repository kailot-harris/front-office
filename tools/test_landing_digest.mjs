#!/usr/bin/env node
// Unit tests for the pure helpers in assets/landing/digest.js (front-office#202-#204).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';

const require = createRequire(import.meta.url);
const D = require('../assets/landing/digest.js');
const fixture = (s, f) => JSON.parse(readFileSync(new URL(`fixtures/landing/${s}/${f}.json`, import.meta.url)));

test('easternDate uses America/New_York', () => {
  // 03:00 UTC on Nov 20 is still Nov 19 in New York.
  assert.equal(D.easternDate(new Date('2026-11-20T03:00:00Z')), '2026-11-19');
  assert.equal(D.easternDate(new Date('2026-11-20T06:00:00Z')), '2026-11-20');
});

test('isStale compares slate_date with today in Eastern time', () => {
  const now = new Date('2026-11-20T15:00:00Z');
  assert.equal(D.isStale({ slate_date: '2026-11-20' }, now), false);
  assert.equal(D.isStale({ slate_date: '2026-11-19' }, now), true);
  assert.equal(D.isStale(null, now), false);
});

test('formatStart handles missing and invalid times', () => {
  assert.equal(D.formatStart(null), 'Time TBD');
  assert.equal(D.formatStart('nope'), 'Time TBD');
  assert.match(D.formatStart('2026-11-20T00:00:00Z'), /\d/);
});

test('favorite and predictionText', () => {
  const g = { home: 'ATL', away: 'CHA', home_win_prob: 0.71, away_win_prob: 0.29 };
  assert.deepEqual(D.favorite(g), { team: 'ATL', p: 0.71 });
  assert.equal(D.predictionText(g), 'ATL 71%');
  assert.equal(D.predictionText({ home: 'A', away: 'B', home_win_prob: null, prediction_status: 'no_model' }), 'No model prediction');
  assert.equal(D.predictionText({ home: 'A', away: 'B' }), 'Prediction pending');
});

test('hitText covers hit, miss and exclusions', () => {
  assert.equal(D.hitText({ hit: true }), 'Hit');
  assert.equal(D.hitText({ hit: false }), 'Miss');
  assert.equal(D.hitText({ hit: null, status: 'Postponed' }), 'Postponed');
  assert.equal(D.hitText({ hit: null, status: 'cancelled' }), 'Cancelled');
  assert.equal(D.hitText({ hit: null, final: false }), 'Not final');
  assert.equal(D.hitText({ hit: null, final: true }), 'Not graded');
});

test('recordText', () => {
  assert.equal(D.recordText(null), '');
  assert.equal(D.recordText({ season: { hits: 0, games: 0 } }), '');
  assert.equal(D.recordText({ season: { hits: 92, games: 148, excluded: 3 }, last_7: { hits: 10, games: 14 } }),
    'Model: 92–56 season · 10–4 last 7 days · 3 excluded');
});

test('defaultSport picks the first in-season sport in page order', () => {
  assert.equal(D.defaultSport({ wnba: { season_state: 'offseason' }, nba: { season_state: 'regular' } }), 'nba');
  assert.equal(D.defaultSport({ mlb: { season_state: 'offseason' } }), 'mlb');
  assert.equal(D.defaultSport({}), null);
});

test('freshness summarizes a manifest', () => {
  const m = { schedule_through_date: '2026-11-19', datasets: {
    a: { through_date: '2026-11-19', max_lag_days: 1 },
    b: { through_date: '2026-11-10', max_lag_days: 2 },
    c: { through_date_source: 'not_game_dated' },
    d: { static: true } } };
  assert.deepEqual(D.freshness(m), { through: '2026-11-19', stale: 1, undated: 1 });
  assert.equal(D.freshness(null), null);
});

test('todayRow shows score and hit/miss for a final game', () => {
  const g = { home: 'HOM', away: 'AWY', home_win_prob: 0.4, away_win_prob: 0.6, start_time_utc: '2026-11-25T00:00:00Z',
    status: 'final', final: true, home_score: 99, away_score: 101, predicted_winner: 'AWY', hit: true };
  assert.deepEqual(D.todayRow(g), { primary: 'AWY 101, HOM 99', secondary: 'Model: AWY 60%', right: 'Hit', rightClass: 'dg-hit' });
  assert.deepEqual(D.todayRow({ ...g, hit: false }).rightClass, 'dg-miss');
  assert.equal(D.todayRow({ ...g, hit: null }).right, 'Not graded');
  // Same rendering as a Yesterday row.
  assert.deepEqual(D.todayRow(g), D.resultRow(g));
});

test('todayRow keeps start time and prediction for non-final and old-shape rows', () => {
  const old = { home: 'PHI', away: 'MIA', start_time_utc: '2026-11-25T22:00:00Z', status: 'scheduled',
    home_win_prob: 0.539, away_win_prob: 0.461, prediction_status: 'available' };
  const r = D.todayRow(old);
  assert.equal(r.primary, 'MIA at PHI');
  assert.equal(r.secondary, D.formatStart(old.start_time_utc));
  assert.equal(r.right, 'PHI 54%');
  assert.equal(r.rightClass, '');
  const notFinal = { ...old, final: false, home_score: null, away_score: null, predicted_winner: 'PHI', hit: null };
  assert.deepEqual(D.todayRow(notFinal), r);
  // final without numeric scores falls back to the scheduled display.
  assert.equal(D.todayRow({ ...old, final: true, home_score: null, away_score: null }).primary, 'MIA at PHI');
  assert.equal(D.todayRow({ home: 'A', away: 'B' }).rightClass, 'dg-muted');
});

test('todayEmptyLine handles today_pending, off-season and old shape', () => {
  assert.equal(D.todayEmptyLine({ today: [], today_pending: true, season_state: 'regular' }),
    'Today’s games and predictions post after the morning update');
  assert.equal(D.todayEmptyLine({ today: [], season_state: 'regular' }), 'No games today');
  assert.equal(D.todayEmptyLine({ today: [], season_state: 'offseason' }), 'Off-season');
  assert.match(D.todayEmptyLine({ today: [], season_state: 'regular', next_milestone: { label: 'Playoffs', date: '2027-04-18' } }),
    /^No games today\. Next: Playoffs /);
});

test('scoreText', () => {
  assert.equal(D.scoreText({ home: 'H', away: 'A', home_score: 3, away_score: 0 }), 'A 0, H 3');
  assert.equal(D.scoreText({ home: 'H', away: 'A', home_score: null, away_score: null }), 'A at H');
});

test('real sport fixtures parse and summarize', () => {
  for (const s of D.SPORTS) {
    const dg = fixture(s, 'landing_digest');
    assert.equal(dg.sport.toLowerCase(), s);
    for (const g of [...dg.today, ...dg.yesterday]) assert.equal(typeof D.predictionText(g), 'string');
    for (const g of dg.today) assert.equal(typeof D.todayRow(g).primary, 'string');
    assert.equal(typeof D.todayEmptyLine(dg), 'string');
    assert.ok(D.freshness(fixture(s, 'data_manifest')).through);
  }
});

test('archivedIds keeps only archived games from flow/_state.json', () => {
  assert.deepEqual(D.archivedIds({ games: { a: { status: 'archived' }, b: { status: 'pending' }, c: null } }), { a: true });
  assert.deepEqual(D.archivedIds(null), {});
  assert.deepEqual(D.archivedIds({ games: {} }), {});
});

test('eventIdMap maps nflverse game_id to ESPN event id', () => {
  assert.deepEqual(D.eventIdMap({ games: [
    { game_id: '2026_13_KC_LA', espn_event_id: '401872999' },
    { game_id: '2026_13_X_Y', espn_event_id: 401873000 },
    { game_id: '2026_13_NO_EV', espn_event_id: '' },
    { espn_event_id: '1' }
  ] }), { '2026_13_KC_LA': '401872999', '2026_13_X_Y': '401873000' });
  assert.deepEqual(D.eventIdMap(null), {});
});

test('replayHref links final games with a published archive to the Game flow tab', () => {
  const nba = { archived: { '401909450': true }, eventIds: null };
  const g = { game_id: '401909450', final: true };
  assert.equal(D.replayHref('nba', g, nba), 'nba/matchups/?game=401909450&section=flow');
  assert.equal(D.replayHref('nba', { ...g, final: false }, nba), null);
  assert.equal(D.replayHref('nba', { ...g, game_id: '401909451' }, nba), null);
  assert.equal(D.replayHref('nba', g, undefined), null);
  assert.equal(D.replayHref('wnba', g, nba), null);
  assert.equal(D.replayHref('mlb', g, nba), null);

  const nfl = { archived: { '401872999': true }, eventIds: { '2026_13_KC_LA': '401872999' } };
  assert.equal(D.replayHref('nfl', { game_id: '2026_13_KC_LA', final: true }, nfl),
    'nfl/matchups/?game=2026_13_KC_LA&section=flow');
  assert.equal(D.replayHref('nfl', { game_id: '2026_13_BUF_NYJ', final: true }, nfl), null);
  // NFL is never matched on the raw game_id.
  assert.equal(D.replayHref('nfl', { game_id: '401872999', final: true }, nfl), null);
});

// ---- live scores (Today list) ----
const board = {
  events: [
    { id: '401909452', competitions: [{ status: { type: { state: 'in', shortDetail: 'Q3 4:21', completed: false } },
      competitors: [{ homeAway: 'home', score: '70', team: { abbreviation: 'DET' } },
                    { homeAway: 'away', score: '75', team: { abbreviation: 'BOS' } }] }] },
    { id: '401909453', competitions: [{ status: { type: { state: 'post', shortDetail: 'Final', completed: true } },
      competitors: [{ homeAway: 'home', score: '110', team: { abbreviation: 'POR' } },
                    { homeAway: 'away', score: '104', team: { abbreviation: 'MEM' } }] }] },
    { id: '401909454', competitions: [{ status: { type: { state: 'pre', shortDetail: '7:00 PM' } },
      competitors: [{ homeAway: 'home', score: '0', team: { abbreviation: 'NY' } },
                    { homeAway: 'away', score: '0', team: { abbreviation: 'MIA' } }] }] },
  ],
};
const g = (o) => ({ game_date: '2026-12-05', start_time_utc: '2026-12-06T00:30:00Z', home_win_prob: 0.4,
  away_win_prob: 0.6, home_score: null, away_score: null, final: false, hit: null, ...o });

test('scoreboardUrl and scoreboardDates', () => {
  assert.equal(D.scoreboardUrl('nba', '20261205'),
    'https://site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard?dates=20261205');
  assert.deepEqual(D.scoreboardDates([g({}), g({}), g({ game_date: '2026-12-06' }), { game_date: null }]),
    ['20261205', '20261206']);
  // The NFL digest carries no game_date: fall back to the Eastern date of the kickoff.
  // A 8:20 PM EST kickoff is 01:20Z the next day and must still map to the Eastern date.
  const nfl = (t) => ({ game_id: '2026_13_CIN_CLE', start_time_utc: t });
  assert.deepEqual(D.scoreboardDates([nfl('2026-12-06T18:00:00Z'), nfl('2026-12-07T01:20:00Z'),
    nfl('not a time'), {}]), ['20261206']);
});

test('parseScoreboard reads state, clock text and scores', () => {
  const p = D.parseScoreboard(board);
  assert.equal(p['401909452'].state, 'in');
  assert.equal(p['401909452'].detail, 'Q3 4:21');
  assert.deepEqual(p['401909452'].home, { abbr: 'DET', score: 70 });
  assert.equal(p['401909453'].completed, true);
  assert.deepEqual(D.parseScoreboard(null), {});
});

test('findEvent matches by ESPN id, crosswalk, then team abbreviations', () => {
  const p = D.parseScoreboard(board);
  assert.equal(D.findEvent(g({ game_id: '401909452' }), p).detail, 'Q3 4:21');
  assert.equal(D.findEvent(g({ game_id: '2026_14_MEM_POR' }), p, { '2026_14_MEM_POR': '401909453' }).detail, 'Final');
  assert.equal(D.findEvent(g({ game_id: 'x', home: 'NY', away: 'MIA' }), p).state, 'pre');
  assert.equal(D.findEvent(g({ game_id: 'x', home: 'LAL', away: 'GS' }), p), null);
});

test('applyLive marks live games and grades finals against the favorite', () => {
  const p = D.parseScoreboard(board);
  const live = D.applyLive(g({ game_id: '401909452', home: 'DET', away: 'BOS' }), p['401909452']);
  assert.equal(live.live_state, 'in');
  assert.equal(live.home_score, 70);
  assert.equal(live.final, false);
  const todayLive = D.todayRow(live);
  assert.match(todayLive.secondary, /^Live · Q3 4:21/);
  // MEM favored (away 0.6), POR won -> miss
  const fin = D.applyLive(g({ game_id: '401909453', home: 'POR', away: 'MEM' }), p['401909453']);
  assert.equal(fin.final, true);
  assert.equal(fin.hit, false);
  const pre = g({ game_id: '401909454' });
  assert.equal(D.applyLive(pre, p['401909454']), pre);
  // a tie is not graded
  const tie = D.applyLive(g({ game_id: '1' }), { state: 'post', completed: true, detail: 'Final',
    home: { abbr: 'A', score: 20 }, away: { abbr: 'B', score: 20 } });
  assert.equal(tie.final, true);
  assert.equal(tie.hit, null);
});

test('liveFlowHref links live and finished games for NBA and NFL only', () => {
  assert.equal(D.liveFlowHref('nba', { game_id: '401909452', live_state: 'in' }), 'nba/matchups/?live=401909452');
  assert.equal(D.liveFlowHref('nfl', { game_id: '2026_14_A_B', live_state: 'post' }), 'nfl/matchups/?live=2026_14_A_B');
  assert.equal(D.liveFlowHref('nba', { game_id: '1', live_state: 'pre' }), null);
  assert.equal(D.liveFlowHref('nba', { game_id: '1' }), null);
  assert.equal(D.liveFlowHref('wnba', { game_id: '1', live_state: 'in' }), null);
});

test('pollDelay is fast near or during games and stops when all are over', () => {
  const now = new Date('2026-12-06T00:00:00Z');
  assert.equal(D.pollDelay([g({ live_state: 'in' })], now), 30000);
  assert.equal(D.pollDelay([g({ start_time_utc: '2026-12-06T00:10:00Z' })], now), 30000);
  assert.equal(D.pollDelay([g({ start_time_utc: '2026-12-06T03:00:00Z' })], now), 300000);
  assert.equal(D.pollDelay([g({ final: true }), g({ live_state: 'post' })], now), null);
});

// ---- live-score fetch failure (front-office#268) ----------------------------
function liveFetcher(impl) {
  let clock = 0;
  const sleeps = [];
  const calls = [];
  const f = D.createLiveFetcher({
    fetch: async (u, init) => { calls.push([u, init]); return impl(calls.length); },
    now: () => clock,
    sleep: async (ms) => { sleeps.push(ms); },
  });
  return { f, calls, sleeps, advance: (ms) => { clock += ms; } };
}
const ok = (body) => ({ ok: true, status: 200, json: async () => body });
const SB = D.scoreboardUrl('nba', '20261207');

test('live fetch retries a failed request once, then succeeds', async () => {
  const { f, calls, sleeps } = liveFetcher((n) => { if (n === 1) throw new TypeError('Failed to fetch'); return ok({ events: [] }); });
  assert.deepEqual(await f.getJson(SB), { events: [] });
  assert.equal(calls.length, 2);
  assert.equal(sleeps.length, 1);
  assert.equal(calls[0][1].headers, undefined, 'plain GET: no custom headers, so no CORS preflight');
});

test('live fetch retries a non-OK status once, then gives up without logging', async (t) => {
  const error = t.mock.method(console, 'error');
  const warn = t.mock.method(console, 'warn');
  const { f, calls } = liveFetcher(() => ({ ok: false, status: 503, json: async () => ({}) }));
  await assert.rejects(f.getJson(SB), /HTTP 503/);
  assert.equal(calls.length, 2);
  assert.equal(error.mock.callCount(), 0);
  assert.equal(warn.mock.callCount(), 0);
});

test('live fetch requests each date once for concurrent callers, and again after the share window', async () => {
  const { f, calls, advance } = liveFetcher(() => ok({ events: [] }));
  const other = D.scoreboardUrl('nba', '20261208');
  await Promise.all([f.getJson(SB), f.getJson(SB), f.getJson(other), f.getJson(other)]);
  assert.deepEqual(calls.map((c) => c[0]).sort(), [SB, other].sort());
  advance(1000);
  await f.getJson(SB);
  assert.equal(calls.length, 2, 'reused inside the share window');
  advance(1000);
  await f.getJson(SB);
  assert.equal(calls.length, 3, 'a later poll fetches again');
});

test('live fallback text matches the issue wording', () => {
  assert.equal(D.LIVE_UNAVAILABLE, 'Live scores unavailable; showing last published results');
});
