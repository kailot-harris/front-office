/**
 * change_board.json contract (written by build_change_board.R; the /change board).
 * CHANGE_BOARD_FILE checks another written file (for example a schema-2 build in a temp folder).
 */
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { DATA_DIR } from '../helpers/datasets';
import type { ChangeBoardPayload, ChangeRow } from '@/lib/changeBoardTypes';

// CLAUDE.md "Betting-term policy" banned list.
const BANNED_RE = /\b(spreads?|wagers?|stakes?|bets?|betting|betting odds|odds-on|gambling|moneylines?|parlays?|sportsbooks?|bookmakers?|vig|vigorish|over\/under|american_odds|decimal_odds|fractional_odds|market_odds|implied_probability)\b/i;

const RAW = fs.readFileSync(process.env.CHANGE_BOARD_FILE ?? path.join(DATA_DIR, 'change_board.json'), 'utf8');
const DATA = JSON.parse(RAW) as ChangeBoardPayload;
const ISO = /^\d{4}-\d{2}-\d{2}$/;
const STAT_KEYS = ['pts', 'reb', 'oreb', 'dreb', 'ast', 'fg3m', 'blk', 'tov', 'ft_pct', 'ts_pct', 'usg'];
// Owner decisions 2026-12-24 and 2026-12-26 (study NBA_analytics#620): the only views the file may hold
// (free-throw % over 18 games hidden on 2026-12-26), and the three shown as early reads with their counts.
const SHOWN: Record<number, string[]> = {
  5: ['dreb', 'ast', 'usg'],
  9: ['pts', 'reb', 'oreb', 'dreb', 'ast', 'usg'],
  18: ['pts', 'reb', 'dreb', 'ast', 'usg'],
};
const EARLY_READ: Record<string, { real: number; chance: number }> = {
  'oreb:9': { real: 20, chance: 5 },
  'dreb:5': { real: 28, chance: 7 },
  'dreb:9': { real: 17, chance: 4 },
};
const allRows = (): { row: ChangeRow; list: 'improved' | 'slumped' }[] =>
  DATA.windows.flatMap((w) => w.stats.flatMap((s) => (['improved', 'slumped'] as const).flatMap((list) => s[list].map((row) => ({ row, list })))));

describe('change_board.json', () => {
  it('has the windows, stats and rules the page reads', () => {
    expect(DATA.schema_version).toBe(2);
    expect(DATA.windows.map((w) => w.n)).toEqual(DATA.rules.windows);
    expect(DATA.rules.windows).toEqual([5, 9, 18]);
    for (const w of DATA.windows) expect(w.stats.map((s) => s.key)).toEqual(SHOWN[w.n]);
    expect(DATA.rules.min_league_games).toBe(150);
    expect(DATA.rules.q).toBe(0.1);
    expect(DATA.date_display).toBe('date');
    if (DATA.league_games < DATA.rules.min_league_games) {
      expect(allRows()).toHaveLength(0);
      expect(DATA.through_date === null || ISO.test(DATA.through_date)).toBe(true);
    } else {
      expect(DATA.through_date).toMatch(ISO);
    }
  });

  it('gives every board a unit and a direction, and never the old or hidden stats', () => {
    for (const w of DATA.windows) for (const s of w.stats) {
      expect(['per36', 'pct']).toContain(s.unit);
      expect(['up', 'down']).toContain(s.better);
      expect(STAT_KEYS).toContain(s.key);
      expect(['pra', 'stl', 'fg3m', 'blk', 'tov', 'ts_pct']).not.toContain(s.key);
      // No published board has a minimum (free-throw %, the one that had, is hidden).
      expect(s.min_den).toBeNull();
      expect(s.unit).toBe(s.key === 'usg' ? 'pct' : 'per36');
      const er = EARLY_READ[`${s.key}:${w.n}`];
      expect(s.status).toBe(er ? 'early_read' : 'shown');
      expect(s.past_listings).toEqual(er ?? null);
    }
    expect(RAW).not.toMatch(/"(pra|stl)"/);
    expect(RAW).not.toMatch(/(earlier|recent|change)36/);
  });

  it('puts each row in the list its change sign says (never 0), largest published change first', () => {
    for (const w of DATA.windows) for (const s of w.stats) {
      expect(s.tested).toBeGreaterThanOrEqual(s.improved.length + s.slumped.length);
      // A stat that is better down lists a fall as Improved; no shown view is one yet.
      const [up, down] = s.better === 'up' ? [s.improved, s.slumped] : [s.slumped, s.improved];
      for (const p of up) expect(p.change).toBeGreaterThan(0);
      for (const p of down) expect(p.change).toBeLessThan(0);
      for (const list of [s.improved, s.slumped]) {
        // Non-increasing |change|; equal neighbours are allowed (ties are broken by the unrounded change).
        list.forEach((p, i) => { if (i > 0) expect(Math.abs(p.change)).toBeLessThanOrEqual(Math.abs(list[i - 1].change)); });
      }
    }
  });

  it('keeps every row inside the rules, with a change that adds up', () => {
    for (const { row: p } of allRows()) {
      expect(p.id).toBeTruthy();
      expect(p.name).toBeTruthy();
      expect(['East', 'West']).toContain(p.conference);
      expect(['G', 'F', 'C', null]).toContain(p.position);
      expect([true, false, null]).toContain(p.rookie);
      // change is the unrounded change rounded once; the two shown values are each rounded too.
      expect(Math.abs(p.change - (p.recent - p.earlier))).toBeLessThanOrEqual(0.1 + 1e-9);
      expect(p.min_earlier).toBeGreaterThanOrEqual(DATA.rules.min_minutes);
      expect(p.min_recent).toBeGreaterThanOrEqual(DATA.rules.min_minutes);
    }
  });

  it('dates the start as a day on or before the last game, with no range', () => {
    for (const { row: p } of allRows()) {
      expect(p).not.toHaveProperty('since_low');
      expect(p).not.toHaveProperty('since_high');
      if (p.since === null) continue;
      expect(p.since).toMatch(ISO);
      expect(Number.isNaN(Date.parse(p.since))).toBe(false);
      expect(p.since <= DATA.through_date!).toBe(true);
      expect(Number.isInteger(p.games_since)).toBe(true);
      expect(p.games_since!).toBeGreaterThanOrEqual(1);
    }
  });

  it('uses no betting terms', () => {
    // CLAUDE.md "Betting-term policy" banned list; bare "odds", favorite, upset and juice stay allowed.
    expect(RAW).not.toMatch(BANNED_RE);
    expect('odds, playoff odds, log_odds, favorite, favorites, upset, upsets, juice').not.toMatch(BANNED_RE);
  });
});
