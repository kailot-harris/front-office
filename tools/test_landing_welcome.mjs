#!/usr/bin/env node
// Unit tests for the landing welcome's example game (assets/landing/welcome.js, front-office#309).
// Fixtures: a day with games (tools/fixtures/landing/<sport>/landing_digest.json, slate
// 2026-11-20), a day with none (tools/fixtures/landing/states/day_without_games.json), and
// failed digests (a sport missing from the loaded set, as digest.js leaves it).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';

const require = createRequire(import.meta.url);
const W = require('../assets/landing/welcome.js');
const json = (p) => JSON.parse(readFileSync(new URL(p, import.meta.url)));
const SPORTS = ['nfl', 'nba', 'wnba', 'mlb'];
const dayWithGames = () => Object.fromEntries(SPORTS.map((s) => [s, json(`fixtures/landing/${s}/landing_digest.json`)]));
const dayWithout = () => { const d = json('fixtures/landing/states/day_without_games.json'); delete d._note; return d; };
// 19:00 Eastern on the fixture slate date, so the fixture digests are today's.
const NOW = new Date('2026-11-20T19:00:00-05:00');

test('day with games: the first in-season sport with a forecast game today is the example', () => {
  const ex = W.pickExample(dayWithGames(), NOW);
  // NFL comes first in page order but has no game today in the fixture, so NBA it is.
  assert.equal(ex.kind, 'today');
  assert.equal(ex.sport, 'nba');
  assert.equal(ex.game.game_id, '401909305');
  assert.deepEqual(ex.record.season, { hits: 140, games: 217, excluded: 0 });
});

test('day with games: the example labels win chance for each team, the season record and the detail link', () => {
  const ex = W.pickExample(dayWithGames(), NOW);
  const names = { CHA: 'Charlotte Hornets', ATL: 'Atlanta Hawks' };
  const v = W.exampleView(ex, (s, c) => names[c]);
  assert.equal(v.kicker, 'Today’s example · NBA');
  assert.equal(v.matchup, 'Charlotte Hornets at Atlanta Hawks');
  assert.deepEqual(v.sides.map((x) => [x.team, x.pct, x.favored]), [['CHA', '29%', false], ['ATL', '71%', true]]);
  assert.deepEqual(v.record, { line: '140 right, 77 wrong', share: '65%' });
  assert.equal(v.href, 'nba/matchups/?game=401909305&section=why');
  assert.match(v.when, /^Starts /);
  assert.equal(v.result, null);
});

test('a game already over loses to one still to come; a final today shows its result', () => {
  const d = dayWithGames();
  d.nba.today[0] = { ...d.nba.today[0], final: true, home_score: 110, away_score: 100, hit: true };
  const ex = W.pickExample(d, NOW);
  assert.equal(ex.game.game_id, d.nba.today[1].game_id);
  d.nba.today = [d.nba.today[0]];
  const v = W.exampleView(W.pickExample(d, NOW));
  assert.equal(v.result.text, 'Final: CHA 100, ATL 110');
  assert.equal(v.result.cls, 'dg-hit');
});

test('games without a forecast are skipped', () => {
  const d = dayWithGames();
  d.nba.today = d.nba.today.map((g) => ({ ...g, home_win_prob: null, away_win_prob: null, prediction_status: 'pending' }));
  const ex = W.pickExample(d, NOW);
  assert.equal(ex.kind, 'yesterday');
});

test('a stale digest does not count as today', () => {
  const ex = W.pickExample(dayWithGames(), new Date('2026-11-23T19:00:00-05:00'));
  assert.equal(ex.kind, 'yesterday');
});

test('day with no games: falls back to yesterday’s graded game, shown as hit or miss', () => {
  const ex = W.pickExample(dayWithout(), NOW);
  assert.equal(ex.kind, 'yesterday');
  assert.equal(ex.sport, 'nfl');
  const v = W.exampleView(ex);
  assert.equal(v.kicker, 'Yesterday’s example · NFL');
  assert.equal(v.result.text, 'Final: IND 3, HOU 26');
  assert.match(v.result.verdict, /^Hit/);
  assert.equal(v.when, null);
  assert.equal(v.href, 'nfl/matchups/?game=2026_11_IND_HOU&section=why');
});

test('day with no games and nothing graded: no live example, the static one stays', () => {
  const d = dayWithout();
  d.nfl.yesterday = [];
  assert.equal(W.pickExample(d, NOW), null);
});

test('failed digest: a sport that did not load is skipped, the next one is used', () => {
  const d = dayWithGames();
  delete d.nba;
  const ex = W.pickExample(d, NOW);
  assert.equal(ex.kind, 'yesterday');
  assert.equal(ex.sport, 'nfl');
});

test('every digest failed: no live example, the static one stays', () => {
  assert.equal(W.pickExample({}, NOW), null);
  assert.equal(W.pickExample(undefined, NOW), null);
});

test('recordWords', () => {
  assert.equal(W.recordWords(null), null);
  assert.equal(W.recordWords({ season: { hits: 0, games: 0 } }), null);
  assert.deepEqual(W.recordWords({ season: { hits: 1375, games: 2426 } }), { line: '1375 right, 1051 wrong', share: '57%' });
});

test('the static example in index.html matches its published game and says "Example"', () => {
  const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
  const ex = html.slice(html.indexOf('id="lp-example"'), html.indexOf('</article>'));
  assert.match(ex, /Example · NBA, Nov 19, 2026/);
  const g = json('fixtures/landing/nba/landing_digest.json').yesterday.find((x) => x.game_id === '401910020');
  assert.match(ex, new RegExp(`${Math.round(g.away_win_prob * 100)}%`));
  assert.match(ex, new RegExp(`${Math.round(g.home_win_prob * 100)}%`));
  assert.match(ex, /Final: POR 124, MIL 114/);
  assert.match(ex, /href="nba\/matchups\/\?game=401910020&amp;section=why"/);
});

test('the welcome sentence is the owner-approved wording, and the three guide links exist', () => {
  const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
  assert.ok(html.includes('Front Office forecasts NBA, NFL, WNBA and MLB games, shows its reasoning, and keeps score on itself.'));
  const guide = readFileSync(new URL('../guide/index.html', import.meta.url), 'utf8');
  for (const id of ['whos-going-to-win-tonight-and-why', 'how-good-is-my-team-really', 'can-i-trust-these-numbers']) {
    assert.ok(html.includes(`href="guide/#${id}"`), id);
    assert.ok(guide.includes(`id="${id}"`), `guide has #${id}`);
  }
  assert.doesNotMatch(html, /modules/i, 'no stale "modules" wording');
});

// Overnight rollover (front-office#417): the example follows the Today and Yesterday lists.
test('after midnight, not rolled over: last night’s slate is still Today’s example', () => {
  const ex = W.pickExample(dayWithGames(), new Date('2026-11-21T00:20:00-05:00'));
  assert.equal(ex.kind, 'today');
  assert.equal(ex.sport, 'nba');
});

test('after rollover: the rolled-over slate gives Yesterday’s example, not the file’s older list', () => {
  // NBA alone, so no other league's own `yesterday` list can supply the example.
  const nba = dayWithGames().nba;
  const d = { nba: { ...nba, today: nba.today.map((g) => ({ ...g, final: true, home_score: 101, away_score: 99, hit: true })) } };
  const ex = W.pickExample(d, new Date('2026-11-21T02:30:00-05:00'));
  assert.equal(ex.kind, 'yesterday');
  assert.equal(ex.sport, 'nba');
  assert.ok(d.nba.today.some((g) => g.game_id === ex.game.game_id));
  assert.ok(!(nba.yesterday || []).some((g) => g.game_id === ex.game.game_id));
});

test('the example links to the "Why the model said this" block only where the sport has it (front-office#320)', () => {
  const game = { game_id: 'g1', home: 'AAA', away: 'BBB', home_win_prob: 0.6, away_win_prob: 0.4 };
  for (const [sport, why] of [['nba', true], ['nfl', true], ['wnba', false], ['mlb', false]]) {
    const v = W.exampleView({ kind: 'today', sport, game, record: null });
    assert.equal(v.href, `${sport}/matchups/?game=g1${why ? '&section=why' : ''}`, sport);
  }
});
