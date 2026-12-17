import { describe, expect, it } from 'vitest';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { getTeamCodes } from '@/lib/teamPageData';
import { ledgerBacktestMadeOn, ledgerGameHref, readForecastLedger, teamModelVsReality } from '@/lib/teamModelVsReality';
import { MODEL_VS_REALITY_MIN_GAMES, resolvedRows } from '@/components/fo-shared/ledgerStats';
import { modelVsRealityKindLabel } from '@/components/fo-shared/ModelVsReality';

/** Team page "Model vs reality" (front-office#300, SB-7): which team pages get the section. */
describe('team page Model vs reality', () => {
  const ledger = readForecastLedger();

  it('reads the published forecast ledger', () => {
    expect(ledger).not.toBeNull();
    expect(ledger!.sport).toBe('mlb');
  });

  it('every team page shows the section exactly when the team has enough finished games', () => {
    const genuine = resolvedRows(ledger!, 'genuine');
    const backtest = resolvedRows(ledger!, 'backtest');
    const count = (rows: typeof genuine, t: string) => rows.filter((r) => r.home_team === t || r.away_team === t).length;
    for (const team of getTeamCodes()) {
      const t = team.toUpperCase();
      const enough =
        count(genuine, t) >= MODEL_VS_REALITY_MIN_GAMES || count(backtest, t) >= MODEL_VS_REALITY_MIN_GAMES;
      const m = teamModelVsReality(t, ledger);
      expect(m !== null, t).toBe(enough);
      if (m) expect(m.games).toBeGreaterThanOrEqual(MODEL_VS_REALITY_MIN_GAMES);
    }
  });

  it('with no genuine rows, a shown section uses backtest rows and says so', () => {
    if (resolvedRows(ledger!, 'genuine').length > 0) return;
    for (const team of getTeamCodes()) {
      const m = teamModelVsReality(team, ledger);
      if (!m) continue;
      expect(m.kind, team).toBe('backtest');
      expect(modelVsRealityKindLabel(m)).toMatch(/^Backtest, rebuilt after the games, so read as hindsight/);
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
    const nine = ledger!.rows.filter((r) => r.home_won !== null && (r.home_team === 'BOS' || r.away_team === 'BOS')).slice(0, 9);
    fs.writeFileSync(path.join(dir, 'forecast_ledger.json'), JSON.stringify({ ...ledger, rows: nine }));
    const short = readForecastLedger(dir);
    expect(short!.rows).toHaveLength(9);
    expect(teamModelVsReality('BOS', short)).toBeNull();
    expect(teamModelVsReality('bos', ledger)).not.toBeNull();
    fs.rmSync(dir, { recursive: true, force: true });
  });

  it('links misses to the Matchups game detail, like the team schedule', () => {
    expect(ledgerGameHref('823244')).toBe('/matchups?game=823244');
  });

  it('names the day the newest backtest row was made, and null without backtest rows', () => {
    const row = (kind: 'genuine' | 'backtest', at: string) => ({ ...ledger!.rows[0], kind, forecast_generated_at: at });
    const l = (rows: ReturnType<typeof row>[]) => ({ ...ledger!, rows });
    expect(ledgerBacktestMadeOn(l([row('backtest', '2026-12-07T10:00:00Z'), row('backtest', '2026-12-08T23:30:00Z')]))).toBe('8 December 2026');
    expect(ledgerBacktestMadeOn(l([row('genuine', '2026-12-08T23:30:00Z')]))).toBeNull();
    expect(ledgerBacktestMadeOn(null)).toBeNull();
  });
});
