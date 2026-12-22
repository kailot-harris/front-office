/** change_board.json contract (written by build_change_board.R; the /change board). */
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { DATA_DIR } from '../helpers/datasets';
import type { ChangeBoardPayload, ChangeRow } from '@/lib/changeBoardTypes';

// CLAUDE.md "Betting-term policy" banned list.
const BANNED_RE = /\b(spreads?|wagers?|stakes?|bets?|betting|betting odds|odds-on|gambling|moneylines?|parlays?|sportsbooks?|bookmakers?|vig|vigorish|over\/under|american_odds|decimal_odds|fractional_odds|market_odds|implied_probability)\b/i;

const RAW = fs.readFileSync(path.join(DATA_DIR, 'change_board.json'), 'utf8');
const DATA = JSON.parse(RAW) as ChangeBoardPayload;
const ISO = /^\d{4}-\d{2}-\d{2}$/;
const STATS = ['pra', 'pts', 'reb', 'ast', 'fg3m', 'blk'];
const allRows = (): { row: ChangeRow; list: 'improved' | 'slumped' }[] =>
  DATA.windows.flatMap((w) => w.stats.flatMap((s) => (['improved', 'slumped'] as const).flatMap((list) => s[list].map((row) => ({ row, list })))));

describe('change_board.json', () => {
  it('has the windows, stats and rules the page reads', () => {
    expect(DATA.windows.map((w) => w.n)).toEqual([9, 18]);
    expect(DATA.rules.windows).toEqual([9, 18]);
    for (const w of DATA.windows) expect(w.stats.map((s) => s.key)).toEqual(STATS);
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

  it('puts each row in the list its change sign says (never 0), largest published change first', () => {
    for (const w of DATA.windows) for (const s of w.stats) {
      expect(s.tested).toBeGreaterThanOrEqual(s.improved.length + s.slumped.length);
      for (const p of s.improved) expect(p.change36).toBeGreaterThan(0);
      for (const p of s.slumped) expect(p.change36).toBeLessThan(0);
      for (const list of [s.improved, s.slumped]) {
        // Non-increasing |change36|; equal neighbours are allowed (ties are broken by the unrounded change).
        list.forEach((p, i) => { if (i > 0) expect(Math.abs(p.change36)).toBeLessThanOrEqual(Math.abs(list[i - 1].change36)); });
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
      // change36 is the unrounded change rounded once; the two shown rates are each rounded too.
      expect(Math.abs(p.change36 - (p.recent36 - p.earlier36))).toBeLessThanOrEqual(0.1 + 1e-9);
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
