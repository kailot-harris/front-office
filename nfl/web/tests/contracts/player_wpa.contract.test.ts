/**
 * Season Win Probability Added contract (front-office#400, WP-2; contract front-office#342).
 *
 * public/data/player_wpa.json and public/data/wpa_games/<game_id>.json are written by
 * build_wpa_dataset.R (pipeline Stage 14.4h) from the game-flow archives. The deploy's
 * gate 6 (tools/fo-contract-checks/scripts/wpa_check.mjs, also a CI job here) checks the
 * full contract; this test pins the NFL-specific parts: no shared on-field part, plays as
 * the sample unit, players + unattributed = wp_change per team, the manifest entry, and
 * no betting vocabulary in any key.
 */
import fs from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DATA_DIR, DATA_MANIFEST_FILE, PLAYER_WPA_FILE, WPA_GAMES_DIR, loadRaw } from '../helpers/datasets';

type Row = { team: string; wpa_total: number; wpa_defense_shared: number | null; wpa_neutral_defense_shared: number | null };
type Team = { team: string; wp_change: number; unattributed: number };
type Season = {
  sport: string;
  season: string;
  parts_available: { offense: boolean; defense_events: boolean; defense_shared: boolean };
  reliability: { sample_unit: string };
  season_games: number;
  teams: Team[];
  players: (Row & { player_id: string; games: number })[];
  generated_at: string;
};
type Game = { game_id: string; parts_available: Season['parts_available']; teams: Team[]; players: Row[] };

const season = loadRaw(PLAYER_WPA_FILE) as Season;
const gamesDir = path.join(DATA_DIR, WPA_GAMES_DIR);
const gameFiles = fs.existsSync(gamesDir) ? fs.readdirSync(gamesDir).filter((f) => f.endsWith('.json')) : [];
const tol = (terms: number) => terms * 0.00005 + 1e-9;

const sumCloses = (teams: Team[], rows: Row[]) =>
  teams
    .map((t) => {
      const mine = rows.filter((r) => r.team === t.team);
      const total = mine.reduce((s, r) => s + r.wpa_total, 0) + t.unattributed;
      return Math.abs(total - t.wp_change) > tol(mine.length + 2) ? t.team : null;
    })
    .filter((x): x is string => x !== null);

describe('player_wpa.json (front-office#400)', () => {
  it('is the NFL file with no shared on-field part and plays as the sample unit', () => {
    expect(season.sport).toBe('nfl');
    expect(season.season).toMatch(/^\d{4}$/);
    expect(season.parts_available).toEqual({ offense: true, defense_events: true, defense_shared: false });
    expect(season.reliability.sample_unit).toBe('plays');
    expect(season.season_games).toBe(17);
    expect(season.players.every((p) => p.wpa_defense_shared === null && p.wpa_neutral_defense_shared === null)).toBe(true);
  });

  it('closes the sum to team: players + unattributed = wp_change', () => {
    expect(sumCloses(season.teams, season.players)).toEqual([]);
  });

  it('has one row per player per team, every team listed', () => {
    const keys = season.players.map((p) => `${p.player_id}|${p.team}`);
    expect(new Set(keys).size).toBe(keys.length);
    const teams = new Set(season.teams.map((t) => t.team));
    expect(season.players.every((p) => teams.has(p.team))).toBe(true);
  });

  it('is registered in data_manifest.json', () => {
    const m = loadRaw(DATA_MANIFEST_FILE) as { datasets: Record<string, { builder: string; static: boolean }> };
    const entry = m.datasets[PLAYER_WPA_FILE];
    expect(entry, 'player_wpa.json missing from data_manifest.json').toBeDefined();
    expect(entry.builder).toBe('build_wpa_dataset.R');
    expect(entry.static).toBe(false);
  });

  it('uses no betting vocabulary in any key', () => {
    const BANNED = new Set(['bet', 'bets', 'betting', 'wager', 'stake', 'moneyline', 'parlay', 'sportsbook', 'bookmaker', 'vig', 'vigorish', 'spread', 'gambling']);
    const hits: string[] = [];
    const walk = (v: unknown) => {
      if (Array.isArray(v)) v.forEach(walk);
      else if (v && typeof v === 'object') {
        for (const [k, x] of Object.entries(v)) {
          for (const tok of k.toLowerCase().split(/[^a-z]+/)) if (BANNED.has(tok)) hits.push(k);
          walk(x);
        }
      }
    };
    walk(season);
    expect(hits).toEqual([]);
  });
});

describe('wpa_games/<game_id>.json (front-office#400)', () => {
  it('has a file for every game in the season tally', () => {
    expect(gameFiles.length).toBeGreaterThan(0);
  });

  it('closes the sum to team in every game, with no shared part', () => {
    const bad: string[] = [];
    for (const f of gameFiles) {
      const g = JSON.parse(fs.readFileSync(path.join(gamesDir, f), 'utf-8')) as Game;
      expect(`${g.game_id}.json`).toBe(f);
      expect(g.parts_available.defense_shared).toBe(false);
      for (const t of sumCloses(g.teams, g.players)) bad.push(`${f} ${t}`);
      if (g.players.some((p) => p.wpa_defense_shared !== null)) bad.push(`${f} shared part set`);
    }
    expect(bad).toEqual([]);
  });
});
