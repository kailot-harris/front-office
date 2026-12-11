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
  assert.equal(D.hitText({ hit: null, status: 'cancelled' }), 'Canceled');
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
  // A league waiting for its new file shows no text: nothing mentions the morning update (#417).
  assert.equal(D.todayEmptyLine({ today: [], today_pending: true, season_state: 'regular' }), '');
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
  assert.deepEqual(p['401909452'].home, { abbr: 'DET', id: null, score: 70 });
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

test('budgetGames maps digest rows to the shared budget shape (front-office#350)', () => {
  const p = D.parseScoreboard(board);
  const live = D.applyLive(g({ game_id: '401909452', home: 'DET', away: 'BOS' }), p['401909452']);
  const [b] = D.budgetGames([live]);
  assert.equal(b.state, 'in');
  assert.equal(b.homeScore, 70);
  assert.equal(typeof b.inBreak, 'boolean');
  assert.equal(D.budgetGames([g({ final: true })])[0].state, 'post');
  assert.equal(D.budgetGames([g({})])[0].state, 'pre');
  assert.equal(D.budgetGames([g({ start_time_utc: '2026-12-06T00:10:00Z' })])[0].startTime, '2026-12-06T00:10:00Z');
});

test('the landing page no longer keeps its own fetcher or poll schedule', () => {
  assert.equal(D.createLiveFetcher, undefined);
  assert.equal(D.pollDelay, undefined);
  assert.equal(D.LIVE_CREDIT, 'Live scores: ESPN');
});

test('live fallback text matches the issue wording', () => {
  assert.equal(D.LIVE_UNAVAILABLE, 'Live scores unavailable; showing last published results');
});

// ---- live cards (front-office#351-#353) ----
// The landing loads the shared models from assets/shared-live (the byte-identical mirror of
// shared-ui/live, checked by tools/test_sync_fo_shared_ui.mjs); the tests load the same files.
const nbaLiveWp = await import('../assets/shared-live/wp/nbaLiveWp.js');
const nflLiveWp = await import('../assets/shared-live/wp/nflLiveWp.js');
const nflSituationWp = await import('../assets/shared-live/wp/nflSituationWp.js');
const wpHistory = await import('../assets/shared-live/wpHistory.js');
const parity = JSON.parse(readFileSync(new URL('../shared-ui/live/wp/_fixtures/parity.json', import.meta.url)));
const MODS = { nba: { wp: nbaLiveWp }, nfl: { wp: nflLiveWp, situation: nflSituationWp } };

// An ESPN event as parseScoreboard returns it.
const ev = (o) => ({ state: 'in', detail: 'Q3 4:21', completed: false, period: 3, clockSec: 261, inBreak: false,
  home: { abbr: 'DET', id: '8', score: 70 }, away: { abbr: 'BOS', id: '2', score: 75 }, situation: null, ...o });
const nbaCtx = (o = {}) => MODS.nba && D.LIVE_WP.nba.prepare({
  'matchups_slates.json': { matchups: [{ game_id: '401909452', has_projection: true, predicted_margin: -2.5,
    predicted_home_win_prob: 0.416, ...o.row }] },
  'live_params.json': o.params === undefined ? { win_probability: { margin_sigma: 11.8 } } : o.params,
  ...o.files
}, MODS.nba);
const nflCtx = (o = {}) => D.LIVE_WP.nfl.prepare({
  'matchups_current_week.json': { matchups: [{ game_id: '2026_14_MIN_NE', projected_margin: -1.2, home_win_prob: 0.46, ...o.row }] },
  'live_params.json': { win_probability: { margin_sigma: 12.6 } },
  'live_wp_model.json': 'model' in o ? o.model : parity.nfl.models.published,
  ...o.files
}, MODS.nfl);
const nbaGame = g({ game_id: '401909452', home: 'DET', away: 'BOS', predicted_winner: 'BOS' });
const nflGame = g({ game_id: '2026_14_MIN_NE', home: 'NE', away: 'MIN' });

function memoryStorage() {
  const m = new Map();
  return { getItem: (k) => (m.has(k) ? m.get(k) : null), setItem: (k, v) => m.set(k, String(v)), removeItem: (k) => m.delete(k), map: m };
}

test('card state: scheduled, live, final not yet published, published (#351)', () => {
  const sched = g({ game_id: '1', home: 'NY', away: 'MIA' });
  assert.equal(D.cardPhase(sched, null), 'scheduled');
  assert.equal(D.cardPhase(sched, ev({ state: 'pre' })), 'scheduled');
  assert.equal(D.cardPhase(sched, ev({})), 'live');
  assert.equal(D.cardPhase(sched, ev({ state: 'post', completed: true })), 'final-unpublished');
  // ESPN "post" without a completed game (postponed) is not a final.
  assert.equal(D.cardPhase(sched, ev({ state: 'post', completed: false })), 'scheduled');
  // The published row takes over, whatever ESPN says.
  assert.equal(D.cardPhase(g({ final: true, home_score: 1, away_score: 0 }), ev({})), 'published');

  // Row content in each state.
  const s1 = D.todayRow(D.applyLive(sched, ev({ state: 'pre' })));
  assert.equal(s1.primary, 'MIA at NY');
  assert.match(s1.secondary, /\d/);
  const live = D.applyLive(nbaGame, ev({}));
  assert.equal(live.card_phase, 'live');
  const r2 = D.todayRow(live);
  assert.equal(r2.primary, 'BOS 75, DET 70');
  assert.equal(r2.secondary, 'Live · Q3 4:21');
  assert.equal(r2.right, 'BOS 60%', 'the right column stays the pre-game call');
  const fin = D.applyLive(nbaGame, ev({ state: 'post', completed: true, detail: 'Final' }));
  assert.equal(fin.card_phase, 'final-unpublished');
  assert.equal(fin.final, true);
  const r3 = D.todayRow(fin);
  assert.equal(r3.primary, 'BOS 75, DET 70');
  assert.equal(r3.secondary, 'Final, not yet in season totals · Picked BOS');
  assert.equal(r3.right, '✓ Pick correct');
  assert.equal(r3.rightClass, 'dg-hit');
  assert.equal(D.FINAL_UNPUBLISHED_LABEL, 'Final, not yet in season totals');
  const pub = g({ game_id: '401909452', home: 'DET', away: 'BOS', final: true, home_score: 99, away_score: 90, hit: false });
  assert.equal(D.applyLive(pub, ev({ state: 'post', completed: true })), pub, 'published row is used as is');
  assert.deepEqual(D.todayRow(pub), D.resultRow(pub));
  assert.equal(D.todayRow(pub).right, 'Miss');
});

test('grading uses the committed pick: predicted_winner, else the favoured side; no pick, no mark (#351)', () => {
  assert.equal(D.committedPick({ predicted_winner: 'NYK', home: 'CHA', away: 'NYK', home_win_prob: 0.7, away_win_prob: 0.3 }), 'NYK');
  assert.equal(D.committedPick({ home: 'CHA', away: 'NYK', home_win_prob: 0.36, away_win_prob: 0.64 }), 'NYK');
  assert.equal(D.committedPick({ home: 'CHA', away: 'NYK', prediction_status: 'no_model' }), null);
  assert.equal(D.gradePick('NYK', 'CHA', 'NYK', 100, 110), 'correct');
  assert.equal(D.gradePick('nyk', 'CHA', 'NYK', 100, 110), 'correct');
  assert.equal(D.gradePick('CHA', 'CHA', 'NYK', 100, 110), 'incorrect');
  assert.equal(D.gradePick('CHA', 'CHA', 'NYK', 20, 20), null, 'a tie gets no mark');
  assert.equal(D.gradePick(null, 'CHA', 'NYK', 100, 110), null, 'no pick, no mark');

  const post = ev({ state: 'post', completed: true, home: { abbr: 'DET', score: 70 }, away: { abbr: 'BOS', score: 75 } });
  // predicted_winner wins over the probabilities.
  const a = D.applyLive(g({ game_id: '1', home: 'DET', away: 'BOS', home_win_prob: 0.6, away_win_prob: 0.4, predicted_winner: 'BOS' }), post);
  assert.equal(a.live_grade, 'correct');
  assert.equal(a.hit, true);
  const b = D.applyLive(g({ game_id: '1', home: 'DET', away: 'BOS', home_win_prob: 0.6, away_win_prob: 0.4 }), post);
  assert.equal(b.live_grade, 'incorrect');
  assert.equal(D.todayRow(b).right, '✗ Pick incorrect');
  assert.equal(D.todayRow(b).rightClass, 'dg-miss');
  const none = D.applyLive(g({ game_id: '1', home: 'DET', away: 'BOS', home_win_prob: null, away_win_prob: null }), post);
  assert.equal(none.live_grade, null);
  assert.equal(none.hit, null);
  assert.equal(D.todayRow(none).right, 'No pick');
  assert.equal(D.todayRow(none).rightClass, 'dg-muted');
  const tie = D.applyLive(g({ game_id: '1', home: 'DET', away: 'BOS' }), ev({ state: 'post', completed: true,
    home: { abbr: 'DET', score: 20 }, away: { abbr: 'BOS', score: 20 } }));
  assert.equal(D.todayRow(tie).right, 'Not graded');
});

test('live win probability: NBA and NFL only, each with its methodology section (#352)', () => {
  assert.deepEqual(Object.keys(D.LIVE_WP).sort(), ['nba', 'nfl']);
  assert.equal(D.LIVE_WP.nba.methodology, 'nba/matchups/methodology/#live');
  assert.equal(D.LIVE_WP.nfl.methodology, 'nfl/matchups/methodology/#live');
  assert.equal(D.HOW_COMPUTED_TEXT, 'How this is computed');
  // Both anchors exist in the sport apps.
  for (const s of ['nba', 'nfl']) {
    const src = readFileSync(new URL(`../${s}/web/app/matchups/methodology/page.tsx`, import.meta.url), 'utf8');
    assert.match(src, /<MethodologySection id="live"/, `${s} methodology has id="live"`);
  }
  // WNBA and MLB stay scoreboard-only.
  assert.equal(D.liveCardWp('wnba', g({}), ev({}), {}, {}).wp, null);
  assert.equal(D.liveCardWp('mlb', g({}), ev({}), {}, {}).wp, null);
  assert.equal(D.wpText({ home: 'DET', away: 'BOS' }, 0.58), 'Live win probability: BOS 42%, DET 58%');
});

test('NBA: the landing card number is the sport card number (cardHomeWp) for the same state (#352)', () => {
  const sigma = 11.8;
  const row = { predicted_margin: -2.5, predicted_home_win_prob: 0.416 };
  const pm = nbaLiveWp.pregameMargin(row, sigma);
  const sport = nbaLiveWp.liveHomeWp({ state: 'in', lead: -5, period: 3, clockSec: 261, margin: pm.margin, sigma });
  const got = D.liveCardWp('nba', nbaGame, ev({}), nbaCtx(), MODS.nba);
  assert.deepEqual(got, { wp: sport, missing: [] });
  assert.ok(sport > 0 && sport < 1);
  // Through the real scoreboard parser too.
  const raw = { events: [{ id: '401909452', status: { clock: 261, period: 3, type: { state: 'in', shortDetail: 'Q3 4:21', completed: false, name: 'STATUS_IN_PROGRESS' } },
    competitions: [{ status: { clock: 261, period: 3, type: { state: 'in', shortDetail: 'Q3 4:21', completed: false, name: 'STATUS_IN_PROGRESS' } },
      competitors: [{ homeAway: 'home', score: '70', team: { id: '8', abbreviation: 'DET' } },
                    { homeAway: 'away', score: '75', team: { id: '2', abbreviation: 'BOS' } }] }] }] };
  const parsed = D.parseScoreboard(raw)['401909452'];
  assert.equal(D.liveCardWp('nba', nbaGame, parsed, nbaCtx(), MODS.nba).wp, sport);
});

test('NBA parity: every in-progress score-only fixture state gives the golden value (parity.json)', () => {
  const cases = parity.nba.cases.filter((c) => c.fn === 'liveHomeWp' && c.args[0].state === 'in' && !c.missing && !c.why);
  let n = 0;
  for (const c of cases) {
    const a = c.args[0];
    if (a.possessionPoints || a.injuryAdj) continue; // cards are score only (no possession, no injury term)
    if (![a.lead, a.period, a.clockSec, a.margin, a.sigma].every((x) => typeof x === 'number' && Number.isFinite(x))) continue;
    if (!Number.isInteger(a.period) || a.period < 1 || a.clockSec < 0) continue; // the ESPN adapter rejects these events
    const home = Math.max(0, a.lead) + 50, away = home - a.lead;
    const ctx = nbaCtx({ row: { predicted_margin: a.margin, predicted_home_win_prob: null }, params: { win_probability: { margin_sigma: a.sigma } } });
    const got = D.liveCardWp('nba', nbaGame, ev({ period: a.period, clockSec: a.clockSec,
      home: { abbr: 'DET', score: home }, away: { abbr: 'BOS', score: away } }), ctx, MODS.nba);
    assert.equal(got.wp, c.expected, c.id);
    n++;
  }
  assert.ok(n >= 10, `checked ${n} NBA cases`);
});

test('NFL parity: situation and score-and-clock fixture states give the golden value (parity.json)', () => {
  let n = 0;
  for (const c of parity.nfl.cases) {
    if (c.missing || c.why) continue;
    let s, modelKey, sigma, state;
    if (c.fn === 'situationHomeWp' && c.args[2] && c.args[2].phase === 'in') {
      s = c.args[0]; modelKey = c.args[1] && c.args[1].$model; sigma = c.args[2].sigma; state = 'in';
    } else if (c.module === 'nflLiveWp' && c.fn === 'liveHomeWp' && c.args[0].state === 'in') {
      const a = c.args[0];
      s = { lead: a.lead, period: a.period, clockSec: a.clockSec, pregameMargin: a.margin }; sigma = a.sigma; state = 'in'; modelKey = null;
    } else continue;
    if (![s.lead, s.period, s.clockSec, s.pregameMargin, sigma].every((x) => typeof x === 'number' && Number.isFinite(x))) continue;
    if (!Number.isInteger(s.period) || s.period < 1 || s.clockSec < 0 || !(sigma > 0)) continue;
    const home = Math.max(0, s.lead) + 30, away = home - s.lead;
    const ctx = D.LIVE_WP.nfl.prepare({
      'matchups_current_week.json': { matchups: [{ game_id: nflGame.game_id, projected_margin: s.pregameMargin, home_win_prob: null }] },
      'live_params.json': { win_probability: { margin_sigma: sigma } },
      'live_wp_model.json': modelKey ? parity.nfl.models[modelKey] : null
    }, MODS.nfl);
    const situation = s.poss === undefined ? null : { possSide: s.poss ?? null, down: s.down ?? null, distance: s.ydsToGo ?? null,
      yardline100: s.yardline100 ?? null, homeTimeouts: s.homeTimeouts ?? null, awayTimeouts: s.awayTimeouts ?? null };
    const got = D.liveCardWp('nfl', nflGame, ev({ state, period: s.period, clockSec: s.clockSec, situation,
      home: { abbr: 'NE', score: home }, away: { abbr: 'MIN', score: away } }), ctx, MODS.nfl);
    assert.equal(got.wp, c.expected, c.id);
    n++;
  }
  assert.ok(n >= 20, `checked ${n} NFL cases`);
});

test('NFL: the landing card number is the sport card number (LiveToday cardWp) for the same state (#352)', () => {
  const sigma = 12.6;
  const model = nflSituationWp.parseLiveWpModel(parity.nfl.models.published).model;
  const pm = nflLiveWp.pregameMargin({ predicted_margin: -1.2, predicted_home_win_prob: 0.46 }, sigma);
  const sit = { possSide: 'home', down: 2, distance: 6, yardline100: 40, homeTimeouts: 3, awayTimeouts: 2 };
  const sport = nflSituationWp.situationHomeWp({ lead: 3, period: 2, clockSec: 400, pregameMargin: pm.margin, poss: 'home', down: 2,
    ydsToGo: 6, yardline100: 40, homeTimeouts: 3, awayTimeouts: 2 }, model.status === 'shipped' ? model : null, { phase: 'in', sigma });
  const e = ev({ period: 2, clockSec: 400, situation: sit, home: { abbr: 'NE', score: 10 }, away: { abbr: 'MIN', score: 7 } });
  assert.deepEqual(D.liveCardWp('nfl', nflGame, e, nflCtx(), MODS.nfl), { wp: sport, missing: [] });
  // No situation: the score-and-clock formula, as on the sport card.
  const sc = nflLiveWp.liveHomeWp({ state: 'in', lead: 3, period: 2, clockSec: 400, margin: pm.margin, sigma });
  assert.equal(D.liveCardWp('nfl', nflGame, ev({ ...e, situation: null }), nflCtx(), MODS.nfl).wp, sc);
  // An absent live_wp_model.json (404) is score and clock, as in the sport app's build.
  assert.equal(D.liveCardWp('nfl', nflGame, e, nflCtx({ model: null }), MODS.nfl).wp,
    nflSituationWp.situationHomeWp({ lead: 3, period: 2, clockSec: 400, pregameMargin: pm.margin, poss: 'home', down: 2,
      ydsToGo: 6, yardline100: 40, homeTimeouts: 3, awayTimeouts: 2 }, null, { phase: 'in', sigma }));
});

test('no figure for each missing input (no-made-up-numbers rule, #352)', () => {
  const none = (r, re) => { assert.equal(r.wp, null); assert.ok(r.missing.some((m) => re.test(m)), JSON.stringify(r.missing)); };
  const e = ev({});
  // NBA
  none(D.liveCardWp('nba', nbaGame, e, nbaCtx({ params: undefined, files: { 'live_params.json': undefined } }), MODS.nba), /margin_sigma/);
  none(D.liveCardWp('nba', nbaGame, e, nbaCtx({ params: { win_probability: { margin_sigma: 0 } } }), MODS.nba), /margin_sigma/);
  none(D.liveCardWp('nba', nbaGame, e, nbaCtx({ params: { win_probability: {} } }), MODS.nba), /margin_sigma/);
  none(D.liveCardWp('nba', nbaGame, e, nbaCtx({ files: { 'matchups_slates.json': undefined } }), MODS.nba), /matchups_slates.json matchups/);
  none(D.liveCardWp('nba', { ...nbaGame, game_id: '999' }, e, nbaCtx(), MODS.nba), /row for 999/);
  none(D.liveCardWp('nba', nbaGame, e, nbaCtx({ row: { has_projection: false } }), MODS.nba), /has_projection/);
  none(D.liveCardWp('nba', nbaGame, e, nbaCtx({ row: { predicted_margin: null, predicted_home_win_prob: null } }), MODS.nba), /predicted_margin/);
  none(D.liveCardWp('nba', nbaGame, ev({ home: { abbr: 'DET', score: null } }), nbaCtx(), MODS.nba), /ESPN score/);
  none(D.liveCardWp('nba', nbaGame, ev({ clockSec: null }), nbaCtx(), MODS.nba), /clock/);
  none(D.liveCardWp('nba', nbaGame, ev({ period: 0 }), nbaCtx(), MODS.nba), /period/);
  none(D.liveCardWp('nba', nbaGame, e, null, MODS.nba), /not loaded/);
  none(D.liveCardWp('nba', nbaGame, e, nbaCtx(), null), /not loaded/);
  // NFL
  none(D.liveCardWp('nfl', nflGame, e, nflCtx({ files: { 'live_params.json': undefined } }), MODS.nfl), /margin_sigma/);
  none(D.liveCardWp('nfl', nflGame, e, nflCtx({ files: { 'matchups_current_week.json': undefined } }), MODS.nfl), /matchups_current_week.json/);
  none(D.liveCardWp('nfl', { ...nflGame, game_id: 'x' }, e, nflCtx(), MODS.nfl), /row for x/);
  none(D.liveCardWp('nfl', nflGame, e, nflCtx({ row: { projected_margin: null, home_win_prob: null } }), MODS.nfl), /projected_margin/);
  // A failed (not absent) live_wp_model.json fetch is a missing input: no score-and-clock stand-in.
  none(D.liveCardWp('nfl', nflGame, e, nflCtx({ model: undefined }), MODS.nfl), /live_wp_model.json/);
  none(D.liveCardWp('nfl', nflGame, ev({ away: { abbr: 'MIN', score: 7.5 } }), nflCtx(), MODS.nfl), /ESPN score/);
});

test('parseScoreboard reads the NFL situation as the NFL ESPN adapter does', () => {
  const home = { abbr: 'NE', id: '17' }, away = { abbr: 'MIN', id: '16' };
  assert.deepEqual(D.parseSituation({ possession: '17', down: 2, distance: 6, possessionText: 'NE 30', homeTimeouts: 3, awayTimeouts: 2 }, home, away),
    { possSide: 'home', down: 2, distance: 6, yardline100: 70, homeTimeouts: 3, awayTimeouts: 2 });
  assert.equal(D.parseSituation({ possession: '16', possessionText: 'NE 30' }, home, away).yardline100, 30);
  assert.equal(D.parseSituation({ possession: '16', possessionText: '50' }, home, away).yardline100, 50);
  // No possessionText: yardLine counts from the home goal line.
  assert.equal(D.parseSituation({ possession: '17', yardLine: 20, shortDownDistanceText: '1st & 10' }, home, away).yardline100, 80);
  const bad = D.parseSituation({ possession: '17', down: 5, distance: 0, possessionText: 'XX 30', homeTimeouts: 4 }, home, away);
  assert.deepEqual(bad, { possSide: 'home', down: null, distance: null, yardline100: null, homeTimeouts: null, awayTimeouts: null });
  assert.equal(D.parseSituation({}, home, away), null);
  assert.equal(D.parseSituation(null, home, away), null);
  const board2 = { events: [{ id: '9', competitions: [{ status: { period: 2, clock: 400, type: { state: 'in', completed: false } },
    situation: { possession: '17', down: 1, distance: 10, possessionText: 'MIN 40' },
    competitors: [{ homeAway: 'home', score: '10', team: { id: '17', abbreviation: 'NE' } },
                  { homeAway: 'away', score: '7', team: { id: '16', abbreviation: 'MIN' } }] }] }] };
  assert.deepEqual(D.parseScoreboard(board2)['9'].situation, { possSide: 'home', down: 1, distance: 10, yardline100: 40, homeTimeouts: null, awayTimeouts: null });
});

test('sparkline history: one point per poll, shared key, dropped once published (#353)', () => {
  const storage = memoryStorage();
  let now = 1_800_000_000_000;
  const opts = { storage, now: () => now };
  const key = wpHistory.historyKey('nba', '401909452');
  assert.equal(key, 'fo-wp-history:nba:401909452', 'the key the NBA app uses (wpSpark.ts, WP_SPORT nba + game_id)');
  const rows = (e) => [{ game: nbaGame, ev: e }, { game: g({ game_id: '2', home: 'NY', away: 'MIA' }), ev: ev({ state: 'pre' }) }];
  const ctx = nbaCtx();
  const out1 = D.recordPoll('nba', rows(ev({})), ctx, MODS.nba, wpHistory, now, opts);
  assert.deepEqual(Object.keys(out1), ['401909452'], 'only the game in progress gets a number');
  assert.equal(wpHistory.readHistory('nba', '401909452', opts).length, 1);
  // The same poll result seen twice adds nothing; each new poll adds exactly one point.
  D.recordPoll('nba', rows(ev({})), ctx, MODS.nba, wpHistory, now, opts);
  assert.equal(wpHistory.readHistory('nba', '401909452', opts).length, 1);
  now += 30_000;
  D.recordPoll('nba', rows(ev({ clockSec: 231, home: { abbr: 'DET', score: 72 } })), ctx, MODS.nba, wpHistory, now, opts);
  now += 30_000;
  const out3 = D.recordPoll('nba', rows(ev({ clockSec: 200, home: { abbr: 'DET', score: 75 } })), ctx, MODS.nba, wpHistory, now, opts);
  const pts = wpHistory.readHistory('nba', '401909452', opts);
  assert.equal(pts.length, 3);
  assert.equal(pts[2].wp, out3['401909452'].wp, 'the point is the number the card shows');
  // No point without a figure, or for a final not yet published.
  now += 30_000;
  D.recordPoll('nba', rows(ev({ clockSec: null })), ctx, MODS.nba, wpHistory, now, opts);
  D.recordPoll('nba', rows(ev({ state: 'post', completed: true })), ctx, MODS.nba, wpHistory, now + 1, opts);
  assert.equal(wpHistory.readHistory('nba', '401909452', opts).length, 3);
  // Published final: dropped.
  D.recordPoll('nba', [{ game: { ...nbaGame, final: true, home_score: 99, away_score: 90 }, ev: null }], ctx, MODS.nba, wpHistory, now, opts);
  assert.equal(storage.map.has(key), false);
  // NFL keys by the digest game_id (the nflverse id the NFL app uses), not the ESPN event id.
  D.recordPoll('nfl', [{ game: nflGame, ev: ev({ home: { abbr: 'NE', score: 7 }, away: { abbr: 'MIN', score: 3 } }) }], nflCtx(), MODS.nfl, wpHistory, now, opts);
  assert.ok(storage.map.has('fo-wp-history:nfl:2026_14_MIN_NE'));
});

test('sparkline shows "collecting…" under 3 points, else a line named by describe() (#353)', () => {
  const p = (t, wp) => ({ t, wp });
  const c = D.sparklineModel([p(0, 0.5), p(60000, 0.6)], 'DET', wpHistory, 96, 24);
  assert.equal(c.state, 'collecting');
  assert.equal(c.text, 'collecting…');
  assert.equal(c.srPrefix, 'DET win probability line: ');
  const pts = [p(0, 0.54), p(300000, 0.6), p(600000, 0.71)];
  const l = D.sparklineModel(pts, 'DET', wpHistory, 96, 24);
  assert.equal(l.state, 'line');
  assert.equal(l.text, 'DET win probability moved from 54% to 71% over the last 10 min');
  assert.equal(l.text, wpHistory.describe(pts, 'DET'));
  assert.equal(l.path, '0,11.04 48,9.6 96,6.96');
  assert.equal(D.sparklineModel([], 'DET', null, 96, 24).state, 'collecting');
});

// ---- overnight rollover, late-file badge, whole-row click (front-office#417) ----
// Fake clock: Eastern wall times on the night of a 2026-12-10 slate (EST, UTC-5).
const ET = (ymd, hm) => new Date(`${ymd}T${hm}:00-05:00`);
const slate = (finals, extra = {}) => ({
  slate_date: '2026-12-10', season_state: 'regular',
  today: finals.map((f, i) => ({ game_id: String(401909500 + i), game_date: '2026-12-10', home: 'CHA', away: 'NYK',
    start_time_utc: '2026-12-11T00:00:00Z', home_win_prob: 0.4, away_win_prob: 0.6, final: f,
    home_score: f ? 99 : null, away_score: f ? 101 : null, hit: f ? true : null })),
  yesterday: [{ game_id: '401909400', home: 'BOS', away: 'DET', final: true, home_score: 1, away_score: 2, hit: false }],
  ...extra
});

test('rollover 11:30 PM: the slate is live under Today, not rolled over, no badge (#417)', () => {
  const d = slate([false, false]);
  const now = ET('2026-12-10', '23:30');
  assert.equal(D.isRolledOver(d, now), false);
  assert.equal(D.isLate(d, now), false);
});

test('rollover 12:20 AM: ESPN finals stay under Today (not rolled over until published final), no badge (#417)', () => {
  const now = ET('2026-12-11', '00:20');
  // ESPN has both games over; the published file does not, so the league has not rolled over.
  const d = slate([true, false]);
  assert.equal(D.isRolledOver(d, now), false);
  assert.equal(D.isLate(d, now), false);
  // The ESPN final keeps the Game flow link (live view) until its archive is on the site, then Replay.
  const espnFinal = { ...d.today[1], live_state: 'post', card_phase: 'final-unpublished', final: true, home_score: 100, away_score: 90 };
  assert.deepEqual(D.rowTarget('nba', espnFinal, { archived: {}, eventIds: null }, true),
    { href: 'nba/matchups/?live=401909501', kind: 'live' });
  assert.equal(D.replayWatch('nba', d, [d.today[0], espnFinal], { archived: {}, eventIds: null }, now), true);
  const archived = { archived: { '401909500': true, '401909501': true }, eventIds: null };
  assert.deepEqual(D.rowTarget('nba', espnFinal, archived, true),
    { href: 'nba/matchups/?game=401909501&section=flow', kind: 'replay' });
  // Every finished game archived: the re-check stops.
  assert.equal(D.replayWatch('nba', d, [d.today[0], espnFinal], archived, now), false);
  assert.equal(D.REPLAY_RECHECK_MS, 5 * 60 * 1000);
});

test('rollover: all slate games published final and past slate_date rolls over; not before midnight (#417)', () => {
  const d = slate([true, true]);
  assert.equal(D.isRolledOver(d, ET('2026-12-10', '23:59')), false);
  assert.equal(D.isRolledOver(d, ET('2026-12-11', '00:01')), true);
  // Rolled over: no more polling or archive re-checks for this league.
  assert.equal(D.replayWatch('nba', d, d.today, { archived: {}, eventIds: null }, ET('2026-12-11', '02:00')), false);
  // A file with no slate games never rolls over (it keeps its own Today line and Yesterday list).
  assert.equal(D.isRolledOver({ slate_date: '2026-12-10', today: [] }, ET('2026-12-11', '09:00')), false);
  assert.equal(D.isRolledOver(null), false);
});

test('rollover: two leagues roll over independently (#417)', () => {
  const now = ET('2026-12-11', '01:30');
  const nba = slate([true, true]);
  const nfl = { ...slate([true, false]), today: slate([true, false]).today.map((g) => ({ ...g, game_id: '2026_14_NYK_CHA' })) };
  assert.equal(D.isRolledOver(nba, now), true);
  assert.equal(D.isRolledOver(nfl, now), false);
});

test('badge: a late file shows "Data as of" from 11:00 AM Eastern, not at 10:59 (#417)', () => {
  const d = slate([true, true]);
  assert.equal(D.LATE_FILE_HOUR_ET, 11);
  assert.equal(D.isLate(d, ET('2026-12-11', '10:59')), false);
  assert.equal(D.isLate(d, ET('2026-12-11', '11:00')), true);
  // Today's file is never late.
  assert.equal(D.isLate({ ...d, slate_date: '2026-12-11' }, ET('2026-12-11', '23:00')), false);
  // More than a day old: late at any hour.
  assert.equal(D.isLate({ ...d, slate_date: '2026-12-09' }, ET('2026-12-11', '00:05')), true);
});

test('badge: an off-season file keeps its badge (#417)', () => {
  const off = { slate_date: '2026-11-20', season_state: 'offseason', today: [], yesterday: [] };
  assert.equal(D.isLate(off, ET('2026-12-11', '08:00')), true);
  assert.equal(D.isLate(off, ET('2026-12-11', '12:00')), true);
});

test('row-click targets for each state and sport (#417)', () => {
  const none = { archived: {}, eventIds: null };
  const T = (sport, game, replay = none, fromSlate = true) => D.rowTarget(sport, game, replay, fromSlate);
  const sched = { game_id: '401909500', final: false };
  const live = { ...sched, live_state: 'in' };
  const espnFinal = { ...sched, live_state: 'post', final: true };
  const pub = { ...sched, final: true };
  const arch = { archived: { '401909500': true }, eventIds: null };
  // NBA: scheduled -> game details, live -> live view, finished without archive -> live view, archived -> Replay.
  assert.deepEqual(T('nba', sched), { href: 'nba/matchups/?game=401909500', kind: 'details' });
  assert.deepEqual(T('nba', live), { href: 'nba/matchups/?live=401909500', kind: 'live' });
  assert.deepEqual(T('nba', espnFinal), { href: 'nba/matchups/?live=401909500', kind: 'live' });
  assert.deepEqual(T('nba', pub), { href: 'nba/matchups/?live=401909500', kind: 'live' });
  assert.deepEqual(T('nba', pub, arch), { href: 'nba/matchups/?game=401909500&section=flow', kind: 'replay' });
  // The file's own yesterday rows: Replay when archived, else game details.
  assert.deepEqual(T('nba', pub, arch, false).kind, 'replay');
  assert.deepEqual(T('nba', pub, none, false), { href: 'nba/matchups/?game=401909500', kind: 'details' });
  // NFL: nflverse game_id in the link; Replay through the ESPN-id crosswalk.
  const nfl = { game_id: '2026_14_MIN_NE', final: false };
  const nflArch = { archived: { '401872999': true }, eventIds: { '2026_14_MIN_NE': '401872999' } };
  assert.deepEqual(T('nfl', nfl), { href: 'nfl/matchups/?game=2026_14_MIN_NE', kind: 'details' });
  assert.deepEqual(T('nfl', { ...nfl, live_state: 'in' }), { href: 'nfl/matchups/?live=2026_14_MIN_NE', kind: 'live' });
  assert.deepEqual(T('nfl', { ...nfl, live_state: 'post', final: true }), { href: 'nfl/matchups/?live=2026_14_MIN_NE', kind: 'live' });
  assert.deepEqual(T('nfl', { ...nfl, final: true }, nflArch), { href: 'nfl/matchups/?game=2026_14_MIN_NE&section=flow', kind: 'replay' });
  // MLB: game details (?game=<game_pk>) in every state; no archives, so no Replay.
  const mlb = { game_id: '776543', final: false };
  for (const g of [mlb, { ...mlb, live_state: 'in' }, { ...mlb, live_state: 'post', final: true }, { ...mlb, final: true }]) {
    assert.deepEqual(T('mlb', g, { archived: { '776543': true }, eventIds: null }), { href: 'mlb/matchups/?game=776543', kind: 'details' });
  }
  // WNBA: not clickable in any state, and not a Replay sport.
  const w = { game_id: '401800001', final: false };
  for (const g of [w, { ...w, live_state: 'in' }, { ...w, live_state: 'post', final: true }, { ...w, final: true }]) {
    assert.equal(T('wnba', g, { archived: { '401800001': true }, eventIds: null }), null);
  }
  assert.equal(D.REPLAY_SPORTS.wnba, undefined);
  // No game_id, no link.
  assert.equal(T('nba', { final: false }), null);
  // Accessible names start with the visible text and say where the link goes.
  assert.equal(D.rowLinkName('NYK at CHA', { kind: 'details' }), 'NYK at CHA, game details');
  assert.equal(D.rowLinkName('NYK 50, CHA 48', { kind: 'live' }), 'NYK 50, CHA 48, live game flow');
  assert.equal(D.rowLinkName('NYK 101, CHA 99', { kind: 'replay' }), 'NYK 101, CHA 99, replay');
});
