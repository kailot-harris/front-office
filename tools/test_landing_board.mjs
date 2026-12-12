#!/usr/bin/env node
// Unit tests for the landing board's team cards (assets/landing/board.js, front-office#310).
// Followed-team fixtures (fo-teams values): tools/fixtures/landing/states/board_one_team.json,
// board_eight_teams.json and board_offseason_team.json, read against the digest fixtures in
// tools/fixtures/landing/<sport>/landing_digest.json (slate 2026-11-20).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';

const require = createRequire(import.meta.url);
const B = require('../assets/landing/board.js');
const T = require('../assets/fo-my-teams.js') && globalThis.FoMyTeams;
const json = (p) => JSON.parse(readFileSync(new URL(p, import.meta.url)));
const raw = (p) => readFileSync(new URL(p, import.meta.url), 'utf8').trim();
const SPORTS = ['nfl', 'nba', 'wnba', 'mlb'];
const digests = () => Object.fromEntries(SPORTS.map((s) => [s, json(`fixtures/landing/${s}/landing_digest.json`)]));
const teams = (name) => T.parse(raw(`fixtures/landing/states/${name}.json`));
const cardsFor = (list, d) => list.map((t) => B.teamCard(t.sport, t.team, d[t.sport] || null));

test('board with one team: today’s game with the team’s own win chance, and links', () => {
  const list = teams('board_one_team');
  assert.equal(list.length, 1);
  const [c] = cardsFor(list, digests());
  assert.equal(c.state, 'games');
  assert.equal(c.next.label, 'Today');
  assert.equal(c.next.game, 'SAC at LAL');
  assert.equal(c.next.chance, 'Win chance for LAL: 78%');
  assert.equal(c.last, null);
  assert.deepEqual(c.links.map((l) => l.href), ['nba/teams/LAL/', 'nba/matchups/?game=' + digests().nba.today.find((g) => g.home === 'LAL').game_id]);
  assert.deepEqual(B.layout(list), { cards: list, rows: [] });
});

test('board with eight teams: six cards, then two compact rows', () => {
  const list = teams('board_eight_teams');
  assert.equal(list.length, 8);
  const { cards, rows } = B.layout(list);
  assert.equal(cards.length, B.MAX_CARDS);
  assert.equal(B.MAX_CARDS, 6);
  assert.deepEqual(rows.map((t) => t.team), ['KC', 'DEN']);
  const d = digests();
  const lines = rows.map((t) => B.compactLine(B.teamCard(t.sport, t.team, d[t.sport])));
  assert.equal(lines[0], 'No game today or yesterday');
  assert.match(lines[1], /^Today: HOU at DEN · Win chance for DEN: 53%$/);
});

test('board with eight teams: yesterday’s results are marked hit or miss', () => {
  const d = digests();
  const hou = B.teamCard('nfl', 'HOU', d.nfl);
  assert.equal(hou.last.game, 'IND 3, HOU 26');
  assert.equal(hou.last.verdict, 'Hit');
  assert.equal(hou.last.verdictCls, 'dg-hit');
  assert.equal(hou.next, null);
  assert.ok(hou.links.some((l) => l.href === 'nfl/matchups/?game=2026_11_IND_HOU'));
  const nyk = B.teamCard('nba', 'NYK', d.nba);
  assert.equal(nyk.last.verdict, 'Miss');
  assert.equal(nyk.last.chance, 'Model favored MIN (52%)');
});

test('out-of-season team: next milestone, no game rows', () => {
  const [c] = cardsFor(teams('board_offseason_team'), digests());
  assert.equal(c.state, 'offseason');
  assert.equal(c.milestone, 'Off-season. Next: 2027 WNBA Draft Apr 12');
  assert.equal(c.next, null);
  assert.equal(c.last, null);
  assert.deepEqual(c.links, [{ href: 'wnba/teams/LV/', text: 'Team page' }]);
});

test('a team with no game today or yesterday says so and keeps its link', () => {
  const c = B.teamCard('nba', 'BOS', digests().nba);
  assert.equal(c.state, 'none');
  assert.equal(B.compactLine(c), 'No game today or yesterday');
  assert.equal(c.links.length, 1);
});

test('a failed digest for one sport does not touch the cards for the others', () => {
  const d = digests();
  delete d.nba;
  const cards = cardsFor(teams('board_eight_teams'), d);
  assert.deepEqual(cards.filter((c) => c.state === 'failed').map((c) => c.team), ['LAL', 'BOS', 'NYK', 'DEN']);
  assert.equal(cards.find((c) => c.team === 'HOU').state, 'games');
  assert.equal(cards.find((c) => c.team === 'LV').state, 'offseason');
  assert.equal(B.compactLine(cards.find((c) => c.team === 'LAL')), 'NBA data couldn’t be loaded');
});

test('live scores: a live game and a final today show the score, a final shows hit or miss', () => {
  const d = digests();
  const g = d.nba.today.find((x) => x.home === 'LAL');
  const live = B.teamCard('nba', 'LAL', d.nba, [{ ...g, home_score: 50, away_score: 48, live_state: 'in', live_detail: 'Q3 5:00' }]);
  assert.equal(live.next.label, 'Live');
  assert.equal(live.next.game, 'SAC 48, LAL 50');
  assert.equal(live.next.detail, 'Q3 5:00');
  const fin = B.teamCard('nba', 'LAL', d.nba, [{ ...g, home_score: 101, away_score: 99, final: true, hit: true }]);
  assert.equal(fin.next.label, 'Today, final');
  assert.equal(fin.next.verdict, 'Hit');
});

test('rating move: 7-day window first, then 1 and 21 days; absent when the team is not listed', () => {
  const d = { season_state: 'regular', today: [], yesterday: [], movers: { metric: 'power_rating', windows: {
    '1': { items: [{ team: 'KC', delta: 0.4 }] },
    '7': { items: [{ team: 'BUF', delta: -1.25 }] },
    '21': { items: [{ team: 'KC', delta: 3 }, { team: 'DET', delta: 2 }] } } } };
  assert.deepEqual(B.ratingMove(d, 'BUF'), { days: 7, delta: -1.25, text: '−1.3', metric: 'power rating', cls: 'dg-miss' });
  assert.equal(B.ratingMove(d, 'KC').days, 1);
  assert.equal(B.ratingMove(d, 'DET').text, '+2.0');
  assert.equal(B.ratingMove(d, 'NE'), null);
  assert.equal(B.teamCard('nfl', 'BUF', d).move.days, 7);
});

test('the board states its known limit on the page', () => {
  const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
  assert.match(html, /The board shows today and yesterday only/);
});

// Overnight rollover (front-office#417): once every slate game is published final and the Eastern
// date is past the slate, the board agrees with the lists: no Today game, the slate game is Yesterday.
test('board after rollover: the slate game is Yesterday and there is no Today game', () => {
  const d = digests();
  const slate = d.nba.today.map((g) => ({ ...g, final: true, home_score: 101, away_score: 99, hit: true }));
  const nba = { ...d.nba, today: slate };
  const before = B.teamCard('nba', 'LAL', nba, null, new Date('2026-11-20T23:30:00-05:00'));
  assert.equal(before.next.label, 'Today, final');
  const after = B.teamCard('nba', 'LAL', nba, null, new Date('2026-11-21T02:30:00-05:00'));
  assert.equal(after.next, null);
  assert.equal(after.last.label, 'Yesterday');
  assert.equal(after.last.game, B.teamCard('nba', 'LAL', nba, null, new Date('2026-11-20T23:30:00-05:00')).next.game);
  assert.equal(after.state, 'games');
});

test('board after midnight, not rolled over: the slate game stays Today', () => {
  const d = digests();
  const c = B.teamCard('nba', 'LAL', d.nba, null, new Date('2026-11-21T00:20:00-05:00'));
  assert.equal(c.next.label, 'Today');
});
