/**
 * Live QB rosters contract (NFL_analytics#282, contract section 5).
 *
 * public/data/live_qb_rosters.json is written by export_live_qb_rosters.R
 * (pipeline Stage 14.0c). Checks: the shape (lib/live/qbChange.ts's schema),
 * all 32 nflverse teams with a starter among their quarterbacks, the status
 * consistent with the back-test fit it copies (tools/live_qb_change/qb_change_fit.json),
 * the rule's pass count equal to config.R, and the manifest registration.
 */
import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import { DATA_MANIFEST_FILE, LIVE_QB_ROSTERS_FILE, REPO_WEB_ROOT, TEAM_CROSSWALK_FILE, loadRaw } from '../helpers/datasets';
import { LiveQbRostersSchema, type LiveQbRosters } from '@/lib/live/qbChange';
import { getLiveQbRosters } from '@/lib/data';

const ROOT = path.resolve(REPO_WEB_ROOT, '..');
const configText = fs.readFileSync(path.join(ROOT, 'config.R'), 'utf-8');
const fit = JSON.parse(fs.readFileSync(path.join(ROOT, 'tools', 'live_qb_change', 'qb_change_fit.json'), 'utf-8')) as {
  status: string;
  margin_shift_pts: number;
  min_consecutive_passes: number;
  backtest: { passed: boolean; shifted_log_loss: number; unshifted_log_loss: number; diff_ci95: [number, number] };
};

const raw = loadRaw(LIVE_QB_ROSTERS_FILE);
const d = raw as LiveQbRosters;
const xw = loadRaw(TEAM_CROSSWALK_FILE) as { teams: { nflverse_abbr: string }[] };

describe('live_qb_rosters.json', () => {
  it('matches the schema', () => {
    const r = LiveQbRostersSchema.safeParse(raw);
    expect(r.success ? [] : r.error.issues.slice(0, 10).map((i) => `${i.path.join('.')}: ${i.message}`)).toEqual([]);
  });

  it('has every nflverse team once, each with a starter among its quarterbacks', () => {
    const teams = xw.teams.map((t) => t.nflverse_abbr).sort();
    expect(teams.length).toBe(32);
    expect(Object.keys(d.teams).sort()).toEqual(teams);
    expect(d.teams.LA).toBeDefined();
    expect(d.teams.LAR).toBeUndefined();
    for (const [team, t] of Object.entries(d.teams)) {
      expect(t.qbs.map((q) => q.short), team).toContain(t.starter);
      const shorts = t.qbs.map((q) => q.short);
      expect(new Set(shorts).size, `${team} duplicate short names`).toBe(shorts.length);
      for (const q of t.qbs) {
        expect(q.gsis_id).toMatch(/^00-\d{7}$/);
        expect(q.espn_short).toContain(q.short);
        expect(q.short).toMatch(/^[A-Z]\.[A-Z]/);
      }
    }
  });

  it('status follows the back-test gate it copies', () => {
    const gate = fit.backtest.shifted_log_loss <= fit.backtest.unshifted_log_loss && fit.backtest.diff_ci95[0] <= 0;
    expect(fit.backtest.passed).toBe(gate);
    expect(d.status).toBe(gate && fit.status === 'shipped' ? 'shipped' : 'not_shipped');
    expect(d.qb_change.backtest.passed).toBe(gate);
    expect(d.qb_change.margin_shift_pts).toBe(fit.margin_shift_pts);
  });

  it('uses the pass count in config.R', () => {
    const m = configText.match(/^LIVE_QB_CHANGE_MIN_CONSECUTIVE_PASSES\s*<-\s*(\d+)L?/m);
    expect(m).not.toBeNull();
    expect(d.qb_change.min_consecutive_passes).toBe(Number(m![1]));
    expect(fit.min_consecutive_passes).toBe(Number(m![1]));
  });

  it('is listed in the data manifest and served by getLiveQbRosters()', () => {
    const manifest = loadRaw(DATA_MANIFEST_FILE) as { datasets: Record<string, { builder: string }> };
    expect(manifest.datasets[LIVE_QB_ROSTERS_FILE]?.builder).toBe('export_live_qb_rosters.R');
    const got = getLiveQbRosters();
    expect(got?.teams.KC?.starter).toBe(d.teams.KC.starter);
  });
});
