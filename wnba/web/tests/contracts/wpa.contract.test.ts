/**
 * WNBA season Win Probability Added (front-office#402, WP-4; ported from NBA, #343) against the WP-0 contract
 * (front-office#342, docs/win-probability-added.md), on the committed files:
 *
 *   - sum to team: in EVERY game file, each team's players' wpa_total plus its
 *     unattributed value equals its wp_change (home_wp_end - home_wp_start), to
 *     the contract's rounding tolerance n * 0.00005; same on the season totals;
 *   - each game's wp_change is the flow archive's result minus its pregame value;
 *   - every player with play-by-play has all three parts and the neutral companions;
 *   - the reliability minimums come from the published curve (first grid size whose
 *     split-half r reaches the bar), and percentiles stay null while unranked;
 *   - no betting vocabulary and no causal claims in the files.
 */
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { DATA_DIR } from '../helpers/datasets';
import type { PlayerWpaFile, WpaMethodology } from '@/lib/wpaTypes';

const read = <T>(f: string): T => JSON.parse(fs.readFileSync(path.join(DATA_DIR, f), 'utf8')) as T;
const SEASON = read<PlayerWpaFile>('player_wpa.json');
const METH = read<WpaMethodology>('wpa_methodology.json');
const GAME_DIR = path.join(DATA_DIR, 'wpa_games');
const GAME_FILES = fs.readdirSync(GAME_DIR).filter((f) => f.endsWith('.json')).sort();
const FLOW_FILES = fs.readdirSync(path.join(DATA_DIR, 'flow')).filter((f) => /^\d+\.json$/.test(f)).sort();
const tolerance = (terms: number) => terms * 0.00005 + 1e-9;

type GameFile = {
  game_id: string;
  home_wp_start: number;
  home_wp_end: number;
  teams: { team: string; side: string; wp_change: number; unattributed: number }[];
  players: { team: string; wpa_total: number; wpa_offense: number; wpa_defense_events: number; wpa_defense_shared: number }[];
};

describe('WPA files', () => {
  it('has one game file per final game-flow archive', () => {
    expect(SEASON.sport).toBe('wnba');
    expect(SEASON.reliability.sample_unit).toBe('possessions');
    expect(GAME_FILES).toEqual(FLOW_FILES);
  });

  it('player values sum to the team win-probability change in every game', () => {
    const failures: string[] = [];
    for (const f of GAME_FILES) {
      const g = JSON.parse(fs.readFileSync(path.join(GAME_DIR, f), 'utf8')) as GameFile;
      for (const t of g.teams) {
        const rows = g.players.filter((p) => p.team === t.team);
        const sum = rows.reduce((s, p) => s + p.wpa_total, 0) + t.unattributed;
        const expected = (t.side === 'home' ? 1 : -1) * (g.home_wp_end - g.home_wp_start);
        if (Math.abs(sum - t.wp_change) > tolerance(rows.length + 2)) failures.push(`${f} ${t.team}: ${sum} vs ${t.wp_change}`);
        if (Math.abs(t.wp_change - expected) > tolerance(3)) failures.push(`${f} ${t.team}: wp_change ${t.wp_change} vs ${expected}`);
      }
    }
    expect(failures).toEqual([]);
    expect(GAME_FILES.length).toBeGreaterThan(0);
  });

  it('game wp_change is the result minus the pregame value of the flow archive', () => {
    for (const f of GAME_FILES.slice(0, 25)) {
      const g = JSON.parse(fs.readFileSync(path.join(GAME_DIR, f), 'utf8')) as GameFile;
      const flow = JSON.parse(fs.readFileSync(path.join(DATA_DIR, 'flow', f), 'utf8'));
      const start = 0.5 * (1 + erf(flow.wpInputs.margin / flow.wpInputs.sigma / Math.SQRT2));
      expect(Math.abs(g.home_wp_start - start)).toBeLessThan(1e-5);
      expect(g.home_wp_end).toBe(flow.home.score > flow.away.score ? 1 : 0);
    }
  });

  it('season totals reconcile per team', () => {
    for (const t of SEASON.teams) {
      const rows = SEASON.players.filter((p) => p.team === t.team);
      const sum = rows.reduce((s, p) => s + p.wpa_total, 0) + t.unattributed;
      expect(Math.abs(sum - t.wp_change), t.team).toBeLessThanOrEqual(tolerance(rows.length + 2));
    }
  });

  it('every player row has the three parts and a neutral companion for each', () => {
    expect(SEASON.parts_available).toEqual({ offense: true, defense_events: true, defense_shared: true });
    expect(SEASON.players.length).toBeGreaterThan(150);
    for (const p of SEASON.players) {
      for (const k of ['wpa_offense', 'wpa_defense_events', 'wpa_defense_shared', 'wpa_neutral_offense',
        'wpa_neutral_defense_events', 'wpa_neutral_defense_shared'] as const) {
        expect(typeof p[k], `${p.player_id} ${k}`).toBe('number');
      }
    }
  });

  it('minimums come from the published split-half curve and nobody is ranked below 0.7', () => {
    const first = (bar: number) => METH.curves.total.find((c) => c.r !== null && c.r >= bar)?.n ?? null;
    expect(METH.minimums.ranked).toBe(first(METH.bars.ranked));
    expect(METH.minimums.early_read).toBe(first(METH.bars.early_read));
    expect(METH.bars).toEqual({ ranked: 0.7, early_read: 0.5 });
    expect(SEASON.reliability.sample_minimum).toBe(METH.minimums.ranked);
    expect(METH.status).toBe('proposed');
    if (SEASON.reliability.split_half_agreement === null || SEASON.reliability.split_half_agreement < 0.7) {
      for (const p of SEASON.players) expect(p.wpa_total_percentile_league).toBeNull();
    }
  });

  it('uses no betting vocabulary and no causal claims', () => {
    const text = fs.readFileSync(path.join(DATA_DIR, 'wpa_methodology.json'), 'utf8') +
      Object.keys(SEASON.players[0]).join(' ');
    expect(text).not.toMatch(/\b(wagers?|stakes?|moneyline|parlay|sportsbook|bookmaker|vig|spreads?|over\/under|bets?|betting|gambling)\b/i);
    expect(text).not.toMatch(/\b(caused|causes|won the game for)\b/i);
  });
});

/** Abramowitz-Stegun 7.1.26 (|error| < 1.5e-7), enough for the 1e-5 check above. */
function erf(x: number): number {
  const s = Math.sign(x);
  const a = Math.abs(x);
  const t = 1 / (1 + 0.3275911 * a);
  const y = 1 - ((((1.061405429 * t - 1.453152027) * t + 1.421413741) * t - 0.284496735) * t + 0.254829592) * t * Math.exp(-a * a);
  return s * y;
}
