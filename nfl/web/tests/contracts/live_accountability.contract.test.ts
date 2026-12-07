/**
 * Model accountability contract (NFL_analytics#306).
 *
 * public/data/live_accountability.json is written by export_live_accountability.R
 * (pipeline Stage 14.0d). Checks the shape, the start-date window it shares with
 * config.R and live_params.json, that every row is a logged pre-game forecast with a
 * result, and the manifest registration.
 */
import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import {
  DATA_MANIFEST_FILE,
  LIVE_ACCOUNTABILITY_FILE,
  LIVE_PARAMS_FILE,
  REPO_WEB_ROOT,
  loadRaw,
} from '../helpers/datasets';
import { computeAccountability, type AccountabilityGameInput } from '@/lib/live/accountability';

const ROOT = path.resolve(REPO_WEB_ROOT, '..');
const configText = fs.readFileSync(path.join(ROOT, 'config.R'), 'utf-8');

type Payload = {
  schema_version: number;
  generated_at: string;
  since_date: string;
  game_count: number;
  games: AccountabilityGameInput[];
};
const d = loadRaw(LIVE_ACCOUNTABILITY_FILE) as Payload;
const params = loadRaw(LIVE_PARAMS_FILE) as { accountability_start_date?: string };

describe('live_accountability.json', () => {
  it('has the envelope every published artifact carries', () => {
    expect(d.schema_version).toBe(1);
    expect(d.generated_at).toMatch(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/);
    expect(Array.isArray(d.games)).toBe(true);
    expect(d.game_count).toBe(d.games.length);
  });

  it('uses the start date in config.R, and surfaces the same one in live_params.json', () => {
    const m = configText.match(/^LIVE_ACCOUNTABILITY_START_DATE\s*<-\s*"(\d{4}-\d{2}-\d{2})"/m);
    expect(m).not.toBeNull();
    expect(d.since_date).toBe(m![1]);
    expect(params.accountability_start_date).toBe(m![1]);
  });

  it('exports only graded logged pre-game forecasts, in the window', () => {
    for (const g of d.games) {
      expect(g.projection_basis).toBe('logged_pregame');
      expect(g.is_completed).toBe(true);
      expect(g.game_date >= d.since_date).toBe(true);
      expect(g.game_id).toMatch(/^\d{4}_\d{2}_[A-Z]{2,3}_[A-Z]{2,3}$/);
      expect([g.home_team, g.away_team]).toContain(g.predicted_winner);
      expect([g.home_team, g.away_team]).toContain(g.actual_winner);
      expect(g.home_win_prob).toBeGreaterThan(0);
      expect(g.home_win_prob).toBeLessThan(1);
      // The exporter's own verdict has to agree with the teams it published, or the bar
      // would show a record the rows next to it contradict.
      expect(g.correct).toBe(g.predicted_winner === g.actual_winner);
    }
  });

  it('has no duplicate games', () => {
    expect(new Set(d.games.map((g) => g.game_id)).size).toBe(d.games.length);
  });

  it('grades to a record the bar can show', () => {
    const s = computeAccountability(d.games, d.since_date);
    expect(s.graded).toBe(d.games.length);
    expect(s.correct).toBeLessThanOrEqual(s.graded);
    if (s.graded > 0) {
      expect(s.accuracyPct).toBeGreaterThanOrEqual(0);
      expect(s.accuracyPct).toBeLessThanOrEqual(100);
      expect(s.brierScore).toBeGreaterThanOrEqual(0);
      expect(s.brierScore).toBeLessThanOrEqual(1);
    }
  });

  it('is listed in the data manifest', () => {
    const manifest = loadRaw(DATA_MANIFEST_FILE) as {
      datasets: Record<string, { builder: string; description: string }>;
    };
    const entry = manifest.datasets[LIVE_ACCOUNTABILITY_FILE];
    expect(entry?.builder).toBe('export_live_accountability.R');
    expect(entry?.description?.length).toBeGreaterThan(0);
  });
});
