/**
 * Season lines contract (NFL_analytics#307 phase 1).
 *
 * public/data/live_season_lines.json is written by export_live_season_lines.R (pipeline
 * Stage 14.4d): one season total line per offensive player, keyed by the ESPN athlete id the
 * live box score returns. Checks the envelope, that the columnar block is rectangular, that
 * the key really is an ESPN athlete id (and unique), that every line is internally consistent
 * (completions <= attempts, receptions <= targets, no negative counts), that the season and
 * season type match config.R, and the manifest registration.
 */
import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import { DATA_MANIFEST_FILE, LIVE_SEASON_LINES_FILE, REPO_WEB_ROOT, loadRaw } from '../helpers/datasets';

const ROOT = path.resolve(REPO_WEB_ROOT, '..');
const configText = fs.readFileSync(path.join(ROOT, 'config.R'), 'utf-8');

type Payload = {
  schema_version: number;
  generated_at: string;
  season: number;
  season_type: string;
  through_date: string | null;
  through_week: number | null;
  stat_columns: string[];
  match_rate: number;
  player_count: number;
  players: Record<string, unknown[]>;
};
const d = loadRaw(LIVE_SEASON_LINES_FILE) as Payload;

const IDENTITY_COLUMNS = ['espn_athlete_id', 'gsis_id', 'name', 'position', 'team', 'games'];
const nums = (col: string) => (d.players[col] as number[]) ?? [];

describe('live_season_lines.json', () => {
  it('has the envelope every published artifact carries', () => {
    expect(d.schema_version).toBe(1);
    expect(d.generated_at).toMatch(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/);
    expect(d.player_count).toBeGreaterThan(0);
    expect(d.through_date).toMatch(/^\d{4}-\d{2}-\d{2}$/);
    expect(d.through_week).toBeGreaterThan(0);
  });

  it('covers the season and season type config.R names', () => {
    const season = configText.match(/^CURRENT_SEASON\s*<-\s*(\d{4})L?/m);
    expect(season).not.toBeNull();
    expect(d.season).toBe(Number(season![1]));
    const type = configText.match(/^LIVE_SEASON_LINES_SEASON_TYPE\s*<-\s*"([A-Z]+)"/m);
    expect(type).not.toBeNull();
    expect(d.season_type).toBe(type![1]);
  });

  it('clears the id match-rate floor in config.R', () => {
    const floor = configText.match(/^LIVE_SEASON_LINES_MIN_MATCH_RATE\s*<-\s*([0-9.]+)/m);
    expect(floor).not.toBeNull();
    expect(d.match_rate).toBeGreaterThanOrEqual(Number(floor![1]));
    expect(d.match_rate).toBeLessThanOrEqual(1);
  });

  it('is a rectangular columnar block, with every stat column the export declares', () => {
    const columns = Object.keys(d.players);
    expect(columns).toEqual([...IDENTITY_COLUMNS, ...d.stat_columns]);
    for (const col of columns) {
      expect(d.players[col]).toHaveLength(d.player_count);
    }
    // The three categories #307 requires, under the names the browser reads.
    for (const col of ['pass_attempts', 'passing_yards', 'carries', 'rushing_yards', 'receptions', 'receiving_yards']) {
      expect(d.stat_columns).toContain(col);
    }
  });

  it('is keyed by a unique ESPN athlete id, never by name', () => {
    const ids = d.players.espn_athlete_id as string[];
    for (const id of ids) expect(id).toMatch(/^\d+$/);
    expect(new Set(ids).size).toBe(ids.length);
    // gsis_id travels along for provenance, but it is not the key.
    for (const g of d.players.gsis_id as string[]) expect(g).toMatch(/^00-\d{7}$/);
  });

  it('carries a usable per-game denominator and non-negative counts', () => {
    const games = nums('games');
    for (const g of games) {
      expect(Number.isInteger(g)).toBe(true);
      expect(g).toBeGreaterThan(0);
      expect(g).toBeLessThanOrEqual(22); // a full regular season plus the ties nflverse can show
    }
    // Counts cannot be negative. Yardage can: a run or a catch can lose ground, so a player
    // with one carry for -3 has a legitimately negative season line.
    for (const col of d.stat_columns.filter((c) => !c.endsWith('_yards'))) {
      for (const v of nums(col)) expect(v).toBeGreaterThanOrEqual(0);
    }
    for (const col of d.stat_columns.filter((c) => c.endsWith('_yards'))) {
      for (const v of nums(col)) expect(Number.isFinite(v)).toBe(true);
    }
  });

  it('has lines that do not contradict themselves', () => {
    for (let i = 0; i < d.player_count; i += 1) {
      expect(nums('completions')[i]).toBeLessThanOrEqual(nums('pass_attempts')[i]);
      expect(nums('receptions')[i]).toBeLessThanOrEqual(nums('targets')[i]);
      expect(nums('passing_tds')[i]).toBeLessThanOrEqual(nums('completions')[i]);
      expect(nums('receiving_tds')[i]).toBeLessThanOrEqual(nums('receptions')[i]);
      expect(nums('rushing_tds')[i]).toBeLessThanOrEqual(nums('carries')[i]);
      // Every exported player had at least one pass attempt, carry or target: a line of all
      // zeros would make any snap tonight look like a career night.
      expect(nums('pass_attempts')[i] + nums('carries')[i] + nums('targets')[i]).toBeGreaterThan(0);
    }
  });

  it('names a team and position for each line', () => {
    for (const t of d.players.team as string[]) expect(t).toMatch(/^[A-Z]{2,3}$/);
    for (const n of d.players.name as string[]) expect(n.length).toBeGreaterThan(0);
    for (const p of d.players.position as string[]) expect(p.length).toBeGreaterThan(0);
  });

  it('is listed in the data manifest, game-dated', () => {
    const manifest = loadRaw(DATA_MANIFEST_FILE) as {
      datasets: Record<string, { builder: string; description: string; through_date: string | null }>;
    };
    const entry = manifest.datasets[LIVE_SEASON_LINES_FILE];
    expect(entry?.builder).toBe('export_live_season_lines.R');
    expect(entry?.description?.length).toBeGreaterThan(0);
    expect(entry?.through_date).toBe(d.through_date);
  });
});
