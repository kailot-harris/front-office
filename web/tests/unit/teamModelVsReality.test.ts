import { afterEach, describe, expect, it, vi } from 'vitest';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { getTeamCodes } from '@/lib/teamPageData';
import { ledgerGameHref, readForecastLedger, teamModelVsReality } from '@/lib/teamModelVsReality';
import {
  MODEL_VS_REALITY_MIN_GAMES,
  resolvedRows,
  type ForecastLedger,
  type LedgerKind,
  type LedgerRow,
} from '@/components/fo-shared/ledgerStats';

/** Team page "Model vs reality" (front-office#300, SB-7): which team pages get the section. */
describe('team page Model vs reality', () => {
  const ledger = readForecastLedger();

  it('reads the published forecast ledger', () => {
    expect(ledger).not.toBeNull();
    expect(ledger!.sport).toBe('nfl');
  });

  it('every team page shows the section exactly when the team has enough finished games', () => {
    const genuine = resolvedRows(ledger!, 'genuine');
    const backtest = resolvedRows(ledger!, 'backtest');
    // Regular-season games only (NFL_analytics#525): weeks 1-18 of the current seasons.
    const count = (rows: typeof genuine, t: string) =>
      rows.filter((r) => (r.home_team === t || r.away_team === t) && Number(r.game_id.slice(5, 7)) <= 18).length;
    for (const team of getTeamCodes()) {
      const t = team.toUpperCase();
      const enough =
        count(genuine, t) >= MODEL_VS_REALITY_MIN_GAMES || count(backtest, t) >= MODEL_VS_REALITY_MIN_GAMES;
      const m = teamModelVsReality(t, ledger);
      expect(m !== null, t).toBe(enough);
      if (m) expect(m.games).toBeGreaterThanOrEqual(MODEL_VS_REALITY_MIN_GAMES);
    }
  });

  it('ledger team codes are team page codes, so no team silently loses its section', () => {
    const pages = new Set(getTeamCodes().map((t) => t.toUpperCase()));
    for (const r of ledger!.rows) {
      expect(pages.has(r.home_team), r.home_team).toBe(true);
      expect(pages.has(r.away_team), r.away_team).toBe(true);
    }
  });

  it('is absent with a missing or short ledger', () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mvr-'));
    expect(readForecastLedger(dir)).toBeNull();
    const nine = ledger!.rows.filter((r) => r.home_won !== null && (r.home_team === 'SEA' || r.away_team === 'SEA')).slice(0, 9);
    fs.writeFileSync(path.join(dir, 'forecast_ledger.json'), JSON.stringify({ ...ledger, rows: nine }));
    const short = readForecastLedger(dir);
    expect(short!.rows).toHaveLength(9);
    expect(teamModelVsReality('SEA', short)).toBeNull();
    expect(teamModelVsReality('sea', ledger)).not.toBeNull();
    fs.rmSync(dir, { recursive: true, force: true });
  });

  it('links misses to the Matchups game detail, the same link the team schedule uses', () => {
    expect(ledgerGameHref('2026_01_NE_SEA')).toBe('/matchups?game=2026_01_NE_SEA');
  });
});

/** NFL_analytics#525: the ledger records playoff games, the team page totals leave them out. */
describe('team page Model vs reality counts regular-season games only', () => {
  const row = (week: number | string, kind: LedgerKind = 'genuine'): LedgerRow => {
    const id = typeof week === 'number' ? `2026_${String(week).padStart(2, '0')}_NE_SEA` : week;
    return {
      game_id: id,
      game_date: '2026-12-01',
      game_start: '2026-12-01T18:00:00Z',
      home_team: 'SEA',
      away_team: 'NE',
      kind,
      forecast_generated_at: '2026-11-30T09:00:00Z',
      home_win_probability: 0.6,
      baseline_coin_flip: 0.5,
      baseline_home_record: 0.55,
      home_won: true,
    };
  };
  const weeks = (n: number, kind: LedgerKind = 'genuine') => Array.from({ length: n }, (_, i) => row(i + 1, kind));
  const playoffs = [row(19), row(20), row(21), row(22)];
  const of = (rows: LedgerRow[]): ForecastLedger => ({
    schema_version: 1,
    sport: 'nfl',
    season: '2026',
    generated_at: '2027-02-15T09:00:00Z',
    rows,
  });

  afterEach(() => vi.restoreAllMocks());

  it('leaves playoff rows out of every total in a mixed ledger', () => {
    const m = teamModelVsReality('SEA', of([...playoffs, ...weeks(12)]))!;
    expect(m.games).toBe(12);
    expect(m.actualWins).toBe(12);
    expect(m.expectedWins).toBe(7.2);
    expect(m.biggestMisses.map((g) => g.gameId).filter((id) => Number(id.slice(5, 7)) > 18)).toEqual([]);
  });

  it('gives the same section for 10 regular games with or without playoff rows', () => {
    const regular = teamModelVsReality('SEA', of(weeks(10)));
    expect(regular!.games).toBe(10);
    expect(teamModelVsReality('SEA', of([...weeks(10), ...playoffs]))).toEqual(regular);
  });

  it('does not let a playoff game make up the minimum', () => {
    expect(teamModelVsReality('SEA', of([...weeks(9), row(19)]))).toBeNull();
  });

  it('falls back to backtest rows when playoff rows are all that make genuine reach the minimum', () => {
    const m = teamModelVsReality('SEA', of([...weeks(9), row(19), ...weeks(11, 'backtest')]))!;
    expect(m.kind).toBe('backtest');
    expect(m.games).toBe(11);
  });

  it('does not count a row whose id cannot be classified, and names it in a warning', () => {
    const warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
    const bad = '2026_XX_NE_SEA';
    expect(teamModelVsReality('SEA', of([...weeks(9), row(bad)]))).toBeNull();
    expect(teamModelVsReality('SEA', of([...weeks(10), row(bad)]))!.games).toBe(10);
    expect(warn).toHaveBeenCalledTimes(1);
    expect(warn.mock.calls[0][0]).toContain(bad);
  });
});
