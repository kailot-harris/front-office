// @vitest-environment jsdom
import React from 'react';
import { afterEach, describe, expect, it } from 'vitest';
import { cleanup, render, screen, within } from '@testing-library/react';
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { TrackRecordTab, skillPhrase } from '../../components/fo-shared/TrackRecord';
import { trackRecord, type ForecastLedger, type LedgerRow } from '../../components/fo-shared/ledgerStats';

/**
 * Track record tab (SB-6, front-office#299). SYNCED FILE: source
 * front-office/shared-ui/_test/, copied by front-office/tools/sync-fo-shared-ui.mjs.
 * Never edit a sport repo copy.
 */
afterEach(() => cleanup());

const row = (i: number, p: number, homeWon: boolean | null, kind: LedgerRow['kind'] = 'genuine', date = `2026-11-${String(1 + (i % 28)).padStart(2, '0')}`): LedgerRow => ({
  game_id: `g${kind}${i}`,
  game_date: date,
  game_start: `${date}T23:00:00Z`,
  home_team: 'AAA',
  away_team: 'BBB',
  kind,
  forecast_generated_at: `${date}T12:00:00Z`,
  home_win_probability: p,
  baseline_coin_flip: 0.5,
  baseline_home_record: 0.55,
  home_won: homeWon,
});
const ledger = (rows: LedgerRow[], generated_at = '2026-12-01T06:00:00Z'): ForecastLedger => ({
  schema_version: 1,
  sport: 'nba',
  season: '2026-27',
  generated_at,
  rows,
});
// n genuine games, alternating results, probabilities on the right side 3 times in 4.
const genuine = (n: number, extra: LedgerRow[] = []) =>
  [...Array.from({ length: n }, (_, i) => row(i, i % 4 === 3 ? 0.3 : 0.7, i % 4 !== 3)), ...extra];
const view = (l: ForecastLedger | null) =>
  render(<TrackRecordTab ledger={l} sportLabel="NBA" methodologyHref="/diagnostics/methodology" />);
const text = (id: string) => screen.getByTestId(id).textContent ?? '';

describe('TrackRecord', () => {
  it('shows the genuine headline from ledgerStats once the minimum is reached', () => {
    const l = ledger(genuine(60, [row(99, 0.6, null)]));
    const g = trackRecord(l).genuine;
    view(l);
    expect(screen.getByTestId('track-record').getAttribute('data-state')).toBe('headline');
    expect(text('track-record-count')).toContain('60');
    expect(text('track-record-headline')).toContain(`${((g.accuracy as number) * 100).toFixed(1)}%`);
    expect(text('track-record-headline')).toContain(skillPhrase(g.skillVsCoinFlip, 'a coin flip'));
    expect(text('track-record-headline')).toContain(skillPhrase(g.skillVsHomeRecord, 'home team plus record'));
    expect(text('genuine-stats-brier')).toContain((g.brier as number).toFixed(4));
    expect(screen.getAllByTestId('calibration-chart').length).toBeGreaterThan(0);
    expect(screen.queryByTestId('track-record-early-days')).toBeNull();
  });

  it('shows "early days" below 50 genuine results: count and sentence, no skill figure', () => {
    view(ledger(genuine(49, [row(98, 0.6, null)])));
    expect(screen.getByTestId('track-record').getAttribute('data-state')).toBe('early-days');
    const early = text('track-record-early-days');
    expect(early).toContain('49');
    expect(early).toContain('Early days');
    expect(early).toContain('50');
    const box = screen.getByTestId('track-record-genuine');
    expect(within(box).queryByText(/better than|worse than|Skill/)).toBeNull();
    expect(within(box).queryByTestId('calibration-chart')).toBeNull();
  });

  it('labels backtest rows as hindsight beside the genuine column', () => {
    view(ledger(genuine(50, [row(1, 0.8, true, 'backtest'), row(2, 0.2, true, 'backtest')])));
    const bt = screen.getByTestId('track-record-backtest');
    expect(bt.textContent).toMatch(/Hindsight/);
    expect(text('track-record-backtest-count')).toContain('2');
    expect(text('backtest-stats-accuracy')).toContain('50.0%');
    expect(text('track-record-backtest-small')).toMatch(/small sample/);
  });

  it('phrases a negative skill honestly', () => {
    expect(skillPhrase(-0.0043, 'home team plus record')).toBe('0.4% worse than home team plus record');
    expect(skillPhrase(0.0866, 'a coin flip')).toBe('8.7% better than a coin flip');
    expect(skillPhrase(0.0004, 'x')).toBe('level with x');
  });

  it('dates a finished season out of season', () => {
    view(ledger(genuine(50), '2027-02-01T00:00:00Z'));
    expect(screen.getByTestId('track-record').getAttribute('data-season')).toBe('over');
    expect(text('track-record-off-season')).toMatch(/2026-27 season is over.*Nov 1, 2026 to Nov 28, 2026/);
  });

  it('stamps the ledger generated_at and links the methodology', () => {
    view(ledger(genuine(10), '2026-12-09T06:36:47Z'));
    expect(text('track-record-freshness')).toContain('2026-12-09');
    expect(text('track-record-freshness')).not.toContain('UTC');
    const link = within(screen.getByTestId('track-record-methodology')).getByRole('link');
    expect(link.getAttribute('href')).toBe('/diagnostics/methodology');
  });

  it('links Diagnostics only when detailHref is given', () => {
    view(ledger(genuine(10)));
    expect(screen.queryByTestId('track-record-detail-link')).toBeNull();
    cleanup();
    render(<TrackRecordTab ledger={ledger(genuine(10))} sportLabel="NBA" methodologyHref="/diagnostics/methodology" detailHref="/diagnostics" />);
    const link = within(screen.getByTestId('track-record-detail-link')).getByRole('link');
    expect(link.getAttribute('href')).toBe('/diagnostics');
  });

  it('says so when no ledger is published', () => {
    view(null);
    expect(screen.getByTestId('track-record').getAttribute('data-state')).toBe('missing');
  });

  it('uses no betting words', () => {
    view(ledger(genuine(60, [row(1, 0.8, true, 'backtest')])));
    const all = document.body.textContent ?? '';
    expect(all).not.toMatch(/\b(bets?|betting|wager\w*|stakes?|moneyline|parlay|sportsbook|bookmaker|vig|spreads?|gambl\w*)\b/i);
  });
});

// This sport's published ledger against its own diagnostics genuine block (same pipeline run).
const DATA = path.resolve(__dirname, '../../public/data');
const ledgerFile = path.join(DATA, 'forecast_ledger.json');
const diagFile = path.join(DATA, 'projections_diagnostics.json');
const diag = existsSync(diagFile) ? JSON.parse(readFileSync(diagFile, 'utf8')) : null;
const gf = diag?.genuineForecast ?? diag?.accuracy?.genuineForecast;
describe.skipIf(!existsSync(ledgerFile) || typeof gf?.totalGames !== 'number')('TrackRecord on this sport\'s ledger', () => {
  it('shows the diagnostics genuine figures', () => {
    const l = JSON.parse(readFileSync(ledgerFile, 'utf8')) as ForecastLedger;
    const g = trackRecord(l).genuine;
    expect(g.games).toBe(gf.totalGames);
    expect(Math.abs((g.brier as number) - gf.brierScore)).toBeLessThan(1e-4);
    expect(Math.abs((g.accuracy as number) - gf.overallAccuracy)).toBeLessThan(1e-4);
    expect(Math.abs((g.calibrationError as number) - gf.weightedCalibError)).toBeLessThan(1e-3);
    view(l);
    if (g.earlyDays) {
      expect(text('track-record-early-days')).toContain(String(gf.totalGames));
      return;
    }
    expect(text('track-record-count')).toContain(String(gf.totalGames));
    expect(text('track-record-headline')).toContain(`${(gf.overallAccuracy * 100).toFixed(1)}%`);
    expect(text('genuine-stats-brier')).toContain(gf.brierScore.toFixed(4));
    expect(text('genuine-stats-calibration-error')).toContain(`${(gf.weightedCalibError * 100).toFixed(1)}%`);
  });
});
