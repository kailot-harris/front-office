/**
 * Situation-aware live WP evaluator (NFL_analytics#281) against a hand-built
 * synthetic model (tests/fixtures/live/wp_model_synthetic.json). Every expected
 * value is worked out by hand below from the fixture's numbers.
 */
import { describe, expect, it } from 'vitest';
import synthetic from '../../fixtures/live/wp_model_synthetic.json';
import {
  buildFeatures,
  chooseVariant,
  epOff,
  featureValue,
  interp1,
  interp2,
  logistic,
  parseLiveWpModel,
  situationHomeWp,
  situationHomeWpDetail,
  specLogit,
  variantHomeWp,
  xgbTreeLeaf,
  type CompleteState,
  type LiveWpModel,
  type ModelSpec,
  type XgbNode,
} from '@/components/fo-shared/live/wp/nflSituationWp';
import { liveHomeWp, normCdf } from '@/components/fo-shared/live/wp/nflLiveWp';

const parsed = parseLiveWpModel(synthetic.model);
if (!parsed.ok) throw new Error(`synthetic model failed the schema: ${parsed.error}`);
const base: LiveWpModel = parsed.model;
type Family = 'logistic' | 'gam' | 'xgboost' | 'nnet';
const specs = synthetic.specs as unknown as Record<Family, { full: ModelSpec; no_timeouts: ModelSpec }>;
const withFamily = (f: Family): LiveWpModel => {
  const r = parseLiveWpModel({ ...synthetic.model, selected_family: f, variants: specs[f] });
  if (!r.ok) throw new Error(`${f}: ${r.error}`);
  return r.model;
};

const SIGMA = 12.6; // test-only sigma for the fallback path

// Q4 7:24 left (864 s), home ball at midfield, 1st & 10, timeouts 2 (home) and 1 (away).
// frac_left = 864/3600 = 0.24, so lead_scaled = 3 / sqrt(0.24 + 0.01) = 3 / 0.5 = 6.
const S1: CompleteState = { lead: 3, period: 4, clockSec: 864, pregameMargin: 2, poss: 'home', down: 1, ydsToGo: 10, yardline100: 50, homeTimeouts: 2, awayTimeouts: 1 };
// Overtime, 6:00 left, away ball in the red zone (8 yards out), 3rd & 5.5, timeouts 0 and 3.
const S2: CompleteState = { lead: -3, period: 5, clockSec: 360, pregameMargin: -4, poss: 'away', down: 3, ydsToGo: 5.5, yardline100: 8, homeTimeouts: 0, awayTimeouts: 3 };
// EP for S2: down 3 table [[4,-2],[3,-3]] at ydstogo weight (5.5-1)/9 = 1/2 and yardline weight (8-1)/98 = 1/14:
// 4*(1/2)(13/14) + 3*(1/2)(13/14) - 2*(1/2)(1/14) - 3*(1/2)(1/14) = (91 - 5)/28.
const EP_S2 = 86 / 28;

describe('ep_table bilinear lookup', () => {
  it('interpolates within a down and clamps to the break range', () => {
    // down 1 at ydstogo 10 (last row [5, -3]), yardline 50 (weight 1/2): 1.
    expect(epOff(base.ep_table, 1, 10, 50)).toBeCloseTo(1, 12);
    expect(epOff(base.ep_table, 3, 5.5, 8)).toBeCloseTo(EP_S2, 12);
    expect(epOff(base.ep_table, 4, 1, 1)).toBe(3);
    expect(epOff(base.ep_table, 1, 25, 120)).toBe(-3); // clamped to (10, 99)
    expect(epOff(base.ep_table, 2, 0, -5)).toBe(5); // clamped to (1, 1)
  });
  it('interp1 / interp2 clamp to the grid', () => {
    expect(interp1([0, 0.5, 1], [0.4, 0, -0.4], 0.24)).toBeCloseTo(0.4 * 0.52, 12);
    expect(interp1([0, 1], [1, 3], -2)).toBe(1);
    expect(interp1([0, 1], [1, 3], 9)).toBe(3);
    expect(interp2([0, 100], [-1, 1], [[-0.5, 0.6], [0.3, -0.2]], 50, 1)).toBeCloseTo(0.2, 12);
    expect(interp2([0, 100], [-1, 1], [[-0.5, 0.6], [0.3, -0.2]], 150, -3)).toBe(0.3);
  });
});

describe('canonical features (contract section 2)', () => {
  it('Q4, home ball, both timeouts known', () => {
    const f = buildFeatures(S1, base, 'full');
    expect(f).toEqual({
      lead: 3, sec_left: 864, frac_left: 0.24, is_ot: 0, lead_scaled: 6, pregame_margin: 2, pregame_x_frac: 0.48,
      poss_home: 1, down: 1, ydstogo: 10, yardline_100: 50, ep_off: f.ep_off, ep_home: f.ep_home,
      home_timeouts: 2, away_timeouts: 1, timeouts_diff: 1,
    });
    expect(f.ep_off).toBeCloseTo(1, 12);
    expect(f.ep_home).toBeCloseTo(1, 12);
  });
  it('overtime, away ball in the red zone', () => {
    const f = buildFeatures(S2, base, 'full');
    expect(f.sec_left).toBe(360); // overtime: the OT clock only
    expect(f.frac_left).toBeCloseTo(0.1, 15);
    expect(f.is_ot).toBe(1);
    expect(f.lead_scaled).toBeCloseTo(-3 / Math.sqrt(0.11), 12);
    expect(f.pregame_x_frac).toBeCloseTo(-0.4, 12);
    expect(f.poss_home).toBe(-1);
    expect(f.ep_off).toBeCloseTo(EP_S2, 12);
    expect(f.ep_home).toBeCloseTo(-EP_S2, 12);
    expect(f.timeouts_diff).toBe(-3);
  });
  it('earlier quarters count the quarters still to play', () => {
    const f = buildFeatures({ ...S1, period: 2, clockSec: 600 }, base, 'full');
    expect(f.sec_left).toBe(2 * 900 + 600);
    expect(f.frac_left).toBeCloseTo(2400 / 3600, 15);
    expect(f.is_ot).toBe(0);
  });
  it('the no_timeouts variant has no timeout features', () => {
    const f = buildFeatures(S1, base, 'no_timeouts');
    expect('home_timeouts' in f || 'away_timeouts' in f || 'timeouts_diff' in f).toBe(false);
  });
  it('products multiply canonical features; unknown names are rejected', () => {
    const f = buildFeatures(S2, base, 'full');
    expect(featureValue(f, 'lead*is_ot')).toBe(-3);
    expect(featureValue(f, 'lead*is_ot*poss_home')).toBe(3);
    expect(featureValue(f, 'lead*nonsense')).toBeNull();
    expect(featureValue(f, 'lead*lead*lead*lead')).toBeNull();
  });
});

describe('family evaluators reproduce hand-computed logits', () => {
  const fS1 = buildFeatures(S1, base, 'full');
  const fS1n = buildFeatures(S1, base, 'no_timeouts');
  const fS2 = buildFeatures(S2, base, 'full');
  const fS2n = buildFeatures(S2, base, 'no_timeouts');

  it('logistic', () => {
    // 0.1 + 0.05*6 + 0.2*1 + 0.1*1 + 0.08*0.48 + 0.15*1 + 0.3*(3*0)
    expect(specLogit(specs.logistic.full, fS1)).toBeCloseTo(0.8884, 12);
    expect(specLogit(specs.logistic.no_timeouts, fS1n)).toBeCloseTo(0.7384, 12);
    const zS2 = 0.1 + 0.05 * (-3 / Math.sqrt(0.11)) + 0.2 * -1 + 0.1 * -EP_S2 + 0.08 * -0.4 + 0.15 * -3 + 0.3 * (-3 * 1);
    expect(specLogit(specs.logistic.full, fS2)).toBeCloseTo(zS2, 12);
  });
  it('gam: linear, smooth1d and smooth2d terms', () => {
    // -0.2 + 0.1*3 + 0.4*(1 - 0.48) + (0.6*0.5 + -0.2*0.5) + 0.05*2
    expect(specLogit(specs.gam.full, fS1)).toBeCloseTo(0.608, 12);
    expect(specLogit(specs.gam.no_timeouts, fS1n)).toBeCloseTo(0.508, 12);
    // -0.2 + 0.1*-3 + 0.4*(1 - 0.2) + (-0.5*0.92 + 0.3*0.08)
    expect(specLogit(specs.gam.no_timeouts, fS2n)).toBeCloseTo(-0.616, 12);
  });
  it('xgboost: yes when x < split_condition, missing on an absent value', () => {
    expect(specLogit(specs.xgboost.full, fS1)).toBeCloseTo(0.3 + 0.6 - 0.05, 12);
    expect(specLogit(specs.xgboost.full, fS2)).toBeCloseTo(0.3 - 0.4 + 0.1, 12);
    expect(specLogit(specs.xgboost.no_timeouts, fS2n)).toBeCloseTo(0.3 - 0.4 + 0.2, 12);
    const tree2 = (specs.xgboost.full as { trees: XgbNode[] }).trees[1];
    expect(xgbTreeLeaf(tree2, fS2n)).toBe(0.25); // home_timeouts absent -> missing -> node 4
    expect(xgbTreeLeaf(tree2, { ...fS2n, home_timeouts: NaN })).toBe(0.25);
    expect(xgbTreeLeaf(tree2, { ...fS2n, home_timeouts: 2 })).toBe(0.25); // 2 < 2 is false -> no
    expect(xgbTreeLeaf(tree2, { ...fS2n, home_timeouts: 1 })).toBe(0.1);
  });
  it('nnet: standardize, logistic hidden layer, linear output', () => {
    const x = [3 / 7, (0.24 - 0.5) / 0.25, (2 - 1.5) / 1];
    const a1 = 0.1 + 0.5 * x[0] - 0.2 * x[1] + 0.1 * x[2];
    const a2 = -0.1 - 0.3 * x[0] + 0.4 * x[1];
    expect(specLogit(specs.nnet.full, fS1)).toBeCloseTo(0.05 + 1.2 * logistic(a1) - 0.7 * logistic(a2), 12);
    const b1 = 0.1 + 0.5 * x[0] - 0.2 * x[1];
    const b2 = -0.1 - 0.3 * x[0] + 0.4 * x[1];
    expect(specLogit(specs.nnet.no_timeouts, fS1n)).toBeCloseTo(0.05 + 1.2 * logistic(b1) - 0.7 * logistic(b2), 12);
  });
  it('every family evaluates through the full model path', () => {
    for (const f of ['logistic', 'gam', 'xgboost', 'nnet'] as const) {
      const m = withFamily(f);
      expect(variantHomeWp(S1, m, 'full')).toBeCloseTo(logistic(specLogit(specs[f].full, fS1)), 14);
      expect(variantHomeWp(S1, m, 'no_timeouts')).toBeCloseTo(logistic(specLogit(specs[f].no_timeouts, fS1n)), 14);
    }
  });
});

describe('situationHomeWp: variant choice and fallbacks', () => {
  const fallback = (s: typeof S1, phase: 'pre' | 'in' | 'post' = 'in') =>
    liveHomeWp({ state: phase, lead: s.lead, period: s.period, clockSec: s.clockSec, margin: s.pregameMargin, sigma: SIGMA });

  it('uses the full variant when both timeout counts are known', () => {
    expect(chooseVariant(S1)).toBe('full');
    expect(situationHomeWpDetail(S1, base, { phase: 'in', sigma: SIGMA })).toEqual({ wp: logistic(specLogit(specs.logistic.full, buildFeatures(S1, base, 'full'))), source: 'situation_full' });
    expect(situationHomeWp(S1, base, { phase: 'in', sigma: SIGMA })).toBeCloseTo(logistic(0.8884), 12);
  });
  it('uses the no_timeouts variant when either count is unknown', () => {
    for (const s of [{ ...S1, awayTimeouts: null }, { ...S1, homeTimeouts: null }, { ...S1, homeTimeouts: null, awayTimeouts: null }]) {
      expect(chooseVariant(s)).toBe('no_timeouts');
      const d = situationHomeWpDetail(s, base, { phase: 'in', sigma: SIGMA });
      expect(d.source).toBe('situation_no_timeouts');
      expect(d.wp).toBeCloseTo(logistic(0.7384), 12);
    }
  });
  it('falls back to the score-and-clock formula when the situation is incomplete', () => {
    for (const s of [{ ...S1, poss: null }, { ...S1, down: null }, { ...S1, ydsToGo: null }, { ...S1, yardline100: null }]) {
      const d = situationHomeWpDetail(s, base, { phase: 'in', sigma: SIGMA });
      expect(d).toEqual({ wp: fallback(S1), source: 'score_clock' });
    }
  });
  it('falls back when there is no model or it did not ship', () => {
    expect(situationHomeWp(S1, null, { phase: 'in', sigma: SIGMA })).toBe(fallback(S1));
    const notShipped = parseLiveWpModel({ ...synthetic.model, status: 'not_shipped' });
    expect(notShipped.ok).toBe(true);
    if (notShipped.ok) expect(situationHomeWpDetail(S1, notShipped.model, { phase: 'in', sigma: SIGMA }).source).toBe('score_clock');
  });
  it('keeps the tipoff and final behavior of today\'s formula', () => {
    expect(situationHomeWp(S1, base, { phase: 'pre', sigma: SIGMA })).toBe(normCdf(2 / SIGMA));
    expect(situationHomeWp(S1, base, { phase: 'post', sigma: SIGMA })).toBe(1);
    expect(situationHomeWp({ ...S2, lead: 0 }, base, { phase: 'post', sigma: SIGMA })).toBe(0.5);
  });
  it('gives no figure (null) when an input is missing, never a stand-in (front-office#352)', () => {
    const none = { wp: null, source: null };
    expect(situationHomeWpDetail({ ...S1, lead: null }, base, { phase: 'in', sigma: SIGMA })).toEqual(none);
    expect(situationHomeWpDetail({ ...S1, pregameMargin: null }, base, { phase: 'in', sigma: SIGMA })).toEqual(none);
    expect(situationHomeWpDetail({ ...S1, clockSec: null, down: null }, null, { phase: 'in', sigma: SIGMA })).toEqual(none);
    // The score-and-clock path needs sigma; a missing or invalid one is no figure, not a default.
    expect(situationHomeWp({ ...S1, down: null }, base, { phase: 'in', sigma: null })).toBeNull();
    expect(situationHomeWp(S1, null, { phase: 'in', sigma: 0 })).toBeNull();
    expect(liveHomeWp({ state: 'in', lead: 3, period: null, clockSec: 600, margin: 2, sigma: SIGMA })).toBeNull();
    expect(normCdf(Number.NaN)).toBeNull();
  });
});

describe('model file validation', () => {
  const bad = (patch: object) => parseLiveWpModel({ ...synthetic.model, ...patch });
  it('accepts the synthetic export and every family', () => {
    expect(parsed.ok).toBe(true);
    for (const f of ['logistic', 'gam', 'xgboost', 'nnet'] as const) expect(() => withFamily(f)).not.toThrow();
  });
  it('rejects a shipped status without a passed gate', () => {
    expect(bad({ gate: { ...synthetic.model.gate, passed: false } }).ok).toBe(false);
  });
  it('rejects a no_timeouts variant that reads a timeout feature', () => {
    expect(bad({ variants: { ...synthetic.model.variants, no_timeouts: synthetic.model.variants.full } }).ok).toBe(false);
  });
  it('rejects non-canonical features, mismatched families and broken shapes', () => {
    expect(bad({ variants: { ...synthetic.model.variants, full: { family: 'logistic', intercept: 0, coef: { win_prob_external: 1 } } } }).ok).toBe(false);
    expect(bad({ selected_family: 'gam' }).ok).toBe(false);
    expect(bad({ ep_table: { ...synthetic.model.ep_table, values: synthetic.model.ep_table.values.slice(0, 3) } }).ok).toBe(false);
    const nn = specs.nnet;
    expect(bad({ selected_family: 'nnet', variants: { full: { ...nn.full, b1: [0] }, no_timeouts: nn.no_timeouts } }).ok).toBe(false);
    const xg = specs.xgboost.no_timeouts as { trees: XgbNode[] };
    expect(bad({ selected_family: 'xgboost', variants: { full: specs.xgboost.full, no_timeouts: { ...xg, features: ['lead'] } } }).ok).toBe(false);
    expect(parseLiveWpModel(null).ok).toBe(false);
    expect(parseLiveWpModel({ schema_version: 2 }).ok).toBe(false);
  });
});
