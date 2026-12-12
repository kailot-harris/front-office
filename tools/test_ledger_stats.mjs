// Tests for the shared forecast ledger figures (front-office#297, SB-6 / SB-7).
// Run: node --test tools/test_ledger_stats.mjs   (Node 22.18+ strips the TypeScript types)
//
// Checks shared-ui/ledgerStats.ts on small hand-made ledgers, and against the NBA
// mirror's projections_diagnostics.json genuine block, which comes from the same run as
// its forecast_ledger.json.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const S = await import(pathToFileURL(join(ROOT, 'shared-ui', 'ledgerStats.ts')).href);

const row = (id, p, homeWon, kind = 'genuine', extra = {}) => ({
  game_id: String(id),
  game_date: `2026-10-${String(10 + (id % 20)).padStart(2, '0')}`,
  game_start: '2026-10-10T23:00:00Z',
  home_team: 'AAA',
  away_team: 'BBB',
  kind,
  forecast_generated_at: '2026-10-09T12:00:00Z',
  home_win_probability: p,
  baseline_coin_flip: 0.5,
  baseline_home_record: 0.55,
  home_won: homeWon,
  ...extra,
});
const ledger = (rows) => ({ schema_version: 1, sport: 'nba', season: '2026-27', generated_at: '2026-12-09T00:00:00Z', rows });

test('unplayed games count as forecasts but not in any figure', () => {
  const t = S.trackRecord(ledger([row(1, 0.7, true), row(2, 0.6, null)]));
  assert.equal(t.genuine.forecasts, 2);
  assert.equal(t.genuine.games, 1);
  assert.equal(t.genuine.accuracy, 1);
});

test('the home team is the pick at exactly 0.5', () => {
  const t = S.trackRecord(ledger([row(1, 0.5, true), row(2, 0.5, false)]));
  assert.equal(t.genuine.accuracy, 0.5);
});

test('skill against a coin flip is 1 - Brier / 0.25', () => {
  const t = S.trackRecord(ledger([row(1, 0.8, true), row(2, 0.3, false)]));
  // Brier = (0.04 + 0.09) / 2 = 0.065
  assert.equal(t.genuine.brier, 0.065);
  assert.equal(t.genuine.brierCoinFlip, 0.25);
  assert.equal(t.genuine.skillVsCoinFlip, 0.74);
  // Home-record baseline 0.55: (0.2025 + 0.3025) / 2 = 0.2525
  assert.equal(t.genuine.brierHomeRecord, 0.2525);
  assert.equal(t.genuine.skillVsHomeRecord, Math.round((1 - 0.065 / 0.2525) * 1e4) / 1e4);
});

test('genuine below the minimum is early days; backtest never is', () => {
  const few = Array.from({ length: S.TRACK_RECORD_MIN_GENUINE - 1 }, (_, i) => row(i, 0.6, true));
  assert.equal(S.trackRecord(ledger(few)).genuine.earlyDays, true);
  const enough = [...few, row(999, 0.6, true)];
  assert.equal(S.trackRecord(ledger(enough)).genuine.earlyDays, false);
  const bt = S.trackRecord(ledger([row(1, 0.6, true, 'backtest')]));
  assert.equal(bt.backtest.earlyDays, false);
  assert.equal(bt.genuine.games, 0);
  assert.equal(bt.genuine.accuracy, null);
});

test('calibration puts 1.0 in the last bin and 0.1 in the second', () => {
  const t = S.trackRecord(ledger([row(1, 0.999, true), row(2, 0.1, false)]));
  const c = t.genuine.calibration;
  assert.equal(c.length, 10);
  assert.equal(c[9].count, 1);
  assert.equal(c[1].count, 1);
  assert.equal(c[1].bin, '10-20%');
  assert.equal(c[0].meanPredicted, null);
});

test('model vs reality sees the team from its own side, home or away', () => {
  const rows = [];
  for (let i = 0; i < 6; i++) rows.push(row(i, 0.7, false)); // AAA at home, favoured, lost
  for (let i = 6; i < 12; i++) rows.push(row(i, 0.7, true, 'genuine', { home_team: 'CCC', away_team: 'AAA' })); // AAA away underdog, lost
  const m = S.modelVsReality(ledger(rows), 'AAA');
  assert.equal(m.kind, 'genuine');
  assert.equal(m.games, 12);
  assert.equal(m.actualWins, 0);
  assert.equal(m.expectedWins, 6);
  assert.equal(m.lostAsFavourite, 6);
  assert.equal(m.wonAsUnderdog, 0);
  assert.equal(m.biggestMisses[0].miss, 0.7);
  assert.equal(m.biggestMisses[0].home, true);
});

test('model vs reality falls back to backtest rows, then hides', () => {
  const bt = Array.from({ length: S.MODEL_VS_REALITY_MIN_GAMES }, (_, i) => row(i, 0.6, true, 'backtest'));
  assert.equal(S.modelVsReality(ledger([row(100, 0.6, true), ...bt]), 'AAA').kind, 'backtest');
  assert.equal(S.modelVsReality(ledger(bt.slice(1)), 'AAA'), null);
  assert.equal(S.modelVsReality(ledger(bt), 'ZZZ'), null);
});

const NBA = join(ROOT, 'nba', 'web', 'public', 'data');
test('NBA genuine figures match projections_diagnostics.json', { skip: !existsSync(join(NBA, 'forecast_ledger.json')) }, () => {
  const read = (f) => JSON.parse(readFileSync(join(NBA, f), 'utf8'));
  const diag = read('projections_diagnostics.json');
  const gf = diag?.genuineForecast ?? diag?.accuracy?.genuineForecast;
  if (!gf || typeof gf.totalGames !== 'number') return;
  const g = S.trackRecord(read('forecast_ledger.json')).genuine;
  assert.equal(g.games, gf.totalGames);
  assert.ok(Math.abs(g.brier - gf.brierScore) < 1e-4, `brier ${g.brier} vs ${gf.brierScore}`);
  assert.ok(Math.abs(g.accuracy - gf.overallAccuracy) < 1e-4, `accuracy ${g.accuracy} vs ${gf.overallAccuracy}`);
  assert.ok(Math.abs(g.logLoss - gf.logLoss) < 1e-3, `log loss ${g.logLoss} vs ${gf.logLoss}`);
  // brierSkillScore there is rounded from the unrounded Brier; allow rounding.
  assert.ok(Math.abs(g.skillVsCoinFlip - gf.brierSkillScore) < 6e-4, `skill ${g.skillVsCoinFlip} vs ${gf.brierSkillScore}`);
  for (let i = 0; i < 10; i++) assert.equal(g.calibration[i].count, gf.calibration[i].count, gf.calibration[i].bin);
  assert.ok(Math.abs(g.calibrationError - gf.weightedCalibError) < 1e-3, `calib ${g.calibrationError} vs ${gf.weightedCalibError}`);
});

test('season status: pending games or a recent last game mean in season', () => {
  const at = (rows, generated_at) => ({ ...ledger(rows), generated_at });
  // row(id) dates fall on 2026-10-(10 + id % 20).
  const done = [row(1, 0.6, true), row(5, 0.4, false, 'backtest')];
  assert.deepEqual(S.ledgerSeasonStatus(at(done, '2026-10-20T00:00:00Z')),
    { season: '2026-27', inSeason: true, pending: 0, firstGameDate: '2026-10-11', lastGameDate: '2026-10-15' });
  assert.equal(S.ledgerSeasonStatus(at(done, '2026-10-29T00:00:00Z')).inSeason, true); // exactly 14 days
  assert.equal(S.ledgerSeasonStatus(at(done, '2026-10-29T00:00:01Z')).inSeason, false);
  assert.equal(S.ledgerSeasonStatus(at([...done, row(2, 0.5, null)], '2027-03-01T00:00:00Z')).inSeason, true);
  assert.deepEqual(S.ledgerSeasonStatus(at([], '2027-03-01T00:00:00Z')),
    { season: '2026-27', inSeason: true, pending: 0, firstGameDate: null, lastGameDate: null });
});

test('wins above expected is actual minus expected, signed', () => {
  const won = Array.from({ length: 10 }, (_, i) => row(200 + i, 0.6, true));
  const m = S.modelVsReality(ledger(won), 'AAA');
  assert.equal(m.expectedWins, 6);
  assert.equal(S.winsAboveExpected(m), 4);
  const lost = Array.from({ length: 10 }, (_, i) => row(300 + i, 0.6, true));
  assert.equal(S.winsAboveExpected(S.modelVsReality(ledger(lost), 'BBB')), -4);
});

test('pickWasWrong agrees with wonAsUnderdog and lostAsFavourite', () => {
  const rows = [
    ...Array.from({ length: 4 }, (_, i) => row(400 + i, 0.7, true)), // pick won
    row(410, 0.7, false), // AAA the pick, lost
    row(411, 0.5, false), // AAA the pick at exactly 0.5, lost
    row(412, 0.3, true), // AAA not the pick, won
    ...Array.from({ length: 3 }, (_, i) => row(420 + i, 0.2, false)), // pick (BBB) won
  ];
  const m = S.modelVsReality(ledger(rows), 'AAA', 20);
  const wrong = m.biggestMisses.filter(S.pickWasWrong);
  assert.equal(wrong.length, m.wonAsUnderdog + m.lostAsFavourite);
  assert.deepEqual(wrong.map((g) => g.gameId).sort(), ['410', '411', '412']);
});

test('at exactly 0.5 the home team is the pick, from either side', () => {
  const rows = Array.from({ length: 10 }, (_, i) => row(500 + i, 0.5, true));
  const home = S.modelVsReality(ledger(rows), 'AAA');
  const away = S.modelVsReality(ledger(rows), 'BBB');
  assert.equal(home.biggestMisses.every((g) => g.pick), true);
  assert.equal(away.biggestMisses.every((g) => !g.pick), true);
  assert.equal(away.lostAsFavourite, 0);
  assert.equal(home.wonAsUnderdog, 0);
});
