import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { NBA_REASON_LABELS, NBA_STEP_LABELS, nbaModelReasons, nbaReasonDescription, nbaStepDescription } from '@/lib/modelReasons';
import type { GameExplainabilityEnvelope, XgboostShapFactorKey } from '@/lib/gameDetailTypes';

/** NBA adapter for the shared "Why the model said this" block (front-office#320). */
const DIR = join(__dirname, '../../public/data/explainability');
const files = readdirSync(DIR).filter((f) => f.endsWith('.json')).sort();
const read = (f: string) => JSON.parse(readFileSync(join(DIR, f), 'utf8')) as GameExplainabilityEnvelope;

const input = (env: GameExplainabilityEnvelope) => ({
  gameId: env.game_id,
  generatedAt: env.generated_at,
  homeTeam: 'HOM',
  awayTeam: 'AWY',
  explainability: env.data,
});

describe('nbaModelReasons', () => {
  it('leads with the main forecast: every published waterfall step but rounding, its own chance (the header number)', () => {
    expect(files.length).toBeGreaterThan(0);
    let withMain = 0;
    for (const f of files) {
      const env = read(f);
      const r = nbaModelReasons(input(env));
      const steps = (env.data.margin_waterfall ?? []).filter((s) => s.key !== 'rounding' && s.points !== 0);
      if (steps.length === 0) {
        if (r) {
          expect(r.factors).toEqual([]);
          expect(r.home_win_probability).toBeNull();
          expect(r.missing_note).toMatch(/isn’t available/);
        }
        continue;
      }
      withMain += 1;
      expect(r).not.toBeNull();
      expect(r!.unit).toBe('points');
      expect(r!.model_label).toBe('main forecast');
      expect(r!.generated_at).toBe(env.generated_at);
      expect(r!.home_win_probability).toBe(env.data.predicted_home_win_prob);
      expect(r!.factors).toHaveLength(steps.length);
      for (const s of steps) {
        const got = r!.factors.find((g) => g.key === s.key)!;
        expect(got.favors).toBe(s.points > 0 ? 'home' : 'away');
        expect(got.size).toBeCloseTo(Math.abs(s.points), 10);
        expect(got.label).not.toMatch(/BPM|APM|embedding/i);
        expect(got.description.length).toBeGreaterThan(0);
      }
      const sizes = r!.factors.map((g) => g.size);
      expect([...sizes].sort((x, y) => y - x)).toEqual(sizes);
    }
    // 870 of the 875 files on 2026-12-12; a lower count means the data changed.
    expect(withMain).toBeGreaterThan(files.length * 0.9);
  });

  it('adds the SHAP factors as a separate, labelled explainer section with its own chance', () => {
    for (const f of files.slice(0, 120)) {
      const env = read(f);
      const r = nbaModelReasons(input(env));
      const shap = env.data.xgboost_shap;
      if (!shap) {
        expect(r?.second ?? null).toBeNull();
        continue;
      }
      const sec = r!.second!;
      expect(sec.title).toBe('A second model: the explainer');
      expect(sec.intro).toMatch(/not the forecast above/);
      expect(sec.unit).toBe('log_odds');
      expect(sec.model_label).toBe('explainer model');
      expect(sec.home_win_probability).toBe(shap.predicted_home_win_prob);
      const nonZero = shap.factors.filter((x) => x.shap_log_odds !== 0);
      expect(sec.factors).toHaveLength(nonZero.length);
      for (const x of nonZero) {
        const got = sec.factors.find((g) => g.key === x.feature)!;
        expect(got.favors).toBe(x.shap_log_odds > 0 ? 'home' : 'away');
        expect(got.size).toBeCloseTo(Math.abs(x.shap_log_odds), 10);
      }
    }
  });

  it('shows the explainer alone, with a note, when margin_waterfall is null', () => {
    const nulls = files.filter((x) => read(x).data.margin_waterfall === null);
    for (const f of nulls) {
      const r = nbaModelReasons(input(read(f)));
      if (!read(f).data.xgboost_shap) continue;
      expect(r!.factors).toEqual([]);
      expect(r!.missing_note).toMatch(/isn’t available/);
      expect(r!.second!.factors.length).toBeGreaterThan(0);
    }
  });

  it('returns null without an attribution payload or with neither breakdown', () => {
    expect(nbaModelReasons({ gameId: '1', generatedAt: null, homeTeam: 'A', awayTeam: 'B', explainability: null })).toBeNull();
    const env = read(files[0]);
    expect(nbaModelReasons(input({ ...env, data: { ...env.data, xgboost_shap: null, margin_waterfall: null } }))).toBeNull();
  });

  it('describes waterfall steps in plain words, with the team numbers from the file', () => {
    const d = (key: 'bottom_up' | 'home_court' | 'schedule' | 'rapm', detail: string, points = 1) =>
      nbaStepDescription({ key, detail, points }, 'MIA', 'CHA', true);
    expect(d('bottom_up', '35% BPM blend (MIA +2.87 vs CHA -5.46)')).toBe(
      'The gap between MIA and CHA in player ratings built from box-score stats (Box Plus-Minus). ' +
        'It makes up 35% of the forecast. Team ratings: MIA +2.87, CHA −5.46.',
    );
    expect(d('rapm', 'Logged pregame 25% RAPM blend differential')).toMatch(/It makes up 25% of the forecast\.$/);
    expect(d('home_court', 'MIA home-court constant (+2.40 pts)', 2.4)).toBe('MIA plays at home, worth 2.4 points in this model, the same for every team.');
    expect(d('schedule', 'CHA fatigue 0.26 minus MIA fatigue 2.26')).toBe(
      'Rest days, back-to-backs and travel for each team. Fatigue scores: MIA 2.26, CHA 0.26 (higher is more tired).',
    );
    for (const label of Object.values(NBA_STEP_LABELS)) expect(label).toMatch(/^[A-Z][a-z]/);
  });

  it('has a plain label for every raw feature name', () => {
    const keys: XgboostShapFactorKey[] = [
      'diff_roll_pts', 'diff_roll_efg', 'diff_roll_ts', 'diff_roll_tovp', 'diff_roll_oreb', 'diff_roll_dreb',
      'diff_roll_ast', 'diff_roll_stl', 'diff_roll_blk', 'diff_days_rest', 'diff_fatigue_index', 'diff_is_b2b',
      'style_similarity',
    ];
    for (const k of keys) {
      expect(NBA_REASON_LABELS[k]).toMatch(/^[A-Z][a-z]/);
      expect(NBA_REASON_LABELS[k]).not.toMatch(/diff|roll|_/i);
    }
  });

  it('describes values in plain words', () => {
    const d = (feature: XgboostShapFactorKey, feature_value: number) => nbaReasonDescription({ feature, feature_value }, 'BOS', 'NYK', 18);
    expect(d('diff_roll_pts', -6.8333)).toBe('Over their last 18 games, BOS averaged 6.8 fewer points per game than NYK.');
    expect(d('diff_roll_tovp', 0.0127)).toBe(
      'Over their last 18 games, BOS’s turnover rate (share of plays ending in a turnover) was 1.3 percentage points higher than NYK’s.',
    );
    expect(d('diff_days_rest', 1)).toBe('BOS had 1 more day of rest than NYK.');
    expect(d('diff_days_rest', 0)).toBe('BOS and NYK had the same number of days of rest.');
    expect(d('diff_is_b2b', -1)).toBe('NYK played the night before; BOS did not.');
    expect(d('diff_roll_ast', 0.01)).toBe('Over their last 18 games, BOS and NYK averaged about the same assists per game.');
  });
});
