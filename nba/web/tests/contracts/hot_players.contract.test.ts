/** hot_players.json contract (written by build_hot_players.R; the /hot-players board). */
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { DATA_DIR } from '../helpers/datasets';
import { HOT_STAT_FIELDS, hotStat, type HotPlayersPayload } from '@/lib/hotPlayersTypes';

const RAW = fs.readFileSync(path.join(DATA_DIR, 'hot_players.json'), 'utf8');
const DATA = JSON.parse(RAW) as HotPlayersPayload;

describe('hot_players.json', () => {
  it('has the windows, stats and field order the page reads', () => {
    expect(DATA.stat_fields).toEqual([...HOT_STAT_FIELDS]);
    expect(DATA.windows.map((w) => w.games)).toEqual([5, 9, 18]);
    expect(DATA.boards.map((b) => b.games)).toEqual([5, 9, 18]);
    expect(DATA.default_window).toBe(9);
    expect(DATA.default_stat).toBe('pra');
    expect(DATA.rules.min_league_games).toBe(150);
    if (DATA.league_games < DATA.rules.min_league_games) expect(DATA.windows.every((w) => w.player_count === 0)).toBe(true);
    for (const w of DATA.windows) for (const s of w.stats) expect(s.diff_status).toBe('hidden');
    if (DATA.windows.some((w) => w.player_count > 0)) expect(DATA.through_date).toMatch(/^\d{4}-\d{2}-\d{2}$/);
    else expect(DATA.through_date === null || /^\d{4}-\d{2}-\d{2}$/.test(DATA.through_date)).toBe(true);
  });

  it('sets each status from the reliability bars', () => {
    for (const s of DATA.windows.flatMap((w) => w.stats)) {
      expect(s.status).toBe(s.reliability >= 0.7 ? 'ranked' : s.reliability >= 0.5 ? 'early_read' : 'hidden');
      if (s.status !== 'ranked' || s.diff_reliability === null) expect(s.diff_status).toBe('hidden');
      else expect(s.diff_status).toBe(s.diff_reliability >= 0.7 ? 'ranked' : s.diff_reliability >= 0.5 ? 'early_read' : 'hidden');
    }
  });

  it('keeps every row inside the rules, with scores that add up', () => {
    DATA.boards.forEach((b, i) => {
      const w = DATA.windows[i];
      expect(b.players).toHaveLength(w.player_count);
      expect(new Set(b.players.map((p) => p.player_id)).size).toBe(b.players.length);
      for (const p of b.players) {
        expect(p.minutes).toBeGreaterThanOrEqual(DATA.rules.min_minutes);
        expect(p.player).toBeTruthy();
        expect(['East', 'West']).toContain(p.conference);
        expect(['G', 'F', 'C', null]).toContain(p.position);
        expect([true, false, null]).toContain(p.rookie);
        for (const s of w.stats) {
          if (s.status === 'hidden') {
            expect(p.stats[s.key]).toBeUndefined();
            continue;
          }
          expect(p.stats[s.key]).toHaveLength(HOT_STAT_FIELDS.length);
          const [z, u, d] = (['z', 'usual_z', 'diff'] as const).map((f) => hotStat(p, s.key, f));
          if (s.status === 'early_read') expect([z, u, d, hotStat(p, s.key, 'rank')]).toEqual([null, null, null, null]);
          expect(hotStat(p, s.key, 'usual_avg') === null).toBe(p.earlier_games < DATA.rules.usual_min_games);
          if (s.diff_status === 'hidden') expect(d).toBeNull();
          else if (z !== null && u !== null) expect(d).toBeCloseTo(z - u, 2);
          else expect(d).toBeNull();
        }
      }
    });
  });

  it('ranks the league by z-score', () => {
    DATA.boards.forEach((b, i) => {
      for (const s of DATA.windows[i].stats.filter((x) => x.status === 'ranked')) {
        const rows = [...b.players].sort((a, c) => hotStat(a, s.key, 'rank')! - hotStat(c, s.key, 'rank')!);
        for (const p of rows) expect(hotStat(p, s.key, 'rank') === null).toBe(hotStat(p, s.key, 'z') === null);
        if (rows.some((p) => hotStat(p, s.key, 'z') === null)) continue;
        for (let k = 1; k < rows.length; k++) expect(hotStat(rows[k], s.key, 'z')!).toBeLessThanOrEqual(hotStat(rows[k - 1], s.key, 'z')!);
      }
    });
  });

  it('uses no betting terms', () => {
    expect(RAW).not.toMatch(/\b(spreads?|wagers?|bets?|betting|moneyline|parlay|sportsbook)\b/i);
  });
});
