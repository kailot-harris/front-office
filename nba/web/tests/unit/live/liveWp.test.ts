import { describe, expect, it } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import {
  elapsedFraction,
  isClutch,
  marginNote,
  liveHomeWp,
  modelVsReality,
  normCdf,
  normInv,
  pregameMargin,
  remainingFraction,
  TIPOFF_GATE,
  upsetStatus,
} from '@/components/fo-shared/live/wp/nbaLiveWp';

const params = JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public/data/live_params.json'), 'utf-8'));
const SIGMA: number = params.win_probability.margin_sigma;

describe('normal helpers', () => {
  it('normCdf matches known values', () => {
    expect(normCdf(0)).toBeCloseTo(0.5, 6);
    expect(normCdf(1.959964)).toBeCloseTo(0.975, 5);
    expect(normCdf(-1)).toBeCloseTo(0.158655, 5);
  });
  it('normInv inverts normCdf', () => {
    for (const p of [0.01, 0.2472, 0.5, 0.5341, 0.9]) expect(normCdf(normInv(p))).toBeCloseTo(p, 6);
    expect(() => normInv(1)).toThrow(RangeError);
  });
});

describe('game clock fractions', () => {
  it('full game before tip, half at halftime, none at the final horn', () => {
    expect(remainingFraction(1, 720)).toBe(1);
    expect(remainingFraction(2, 0)).toBeCloseTo(0.5);
    expect(remainingFraction(4, 0)).toBe(0);
    expect(elapsedFraction(3, 360)).toBeCloseTo(0.625);
  });
  it('overtime is a 5-minute period over regulation length', () => {
    expect(remainingFraction(5, 300)).toBeCloseTo(300 / 2880);
    expect(elapsedFraction(5, 120)).toBe(1);
  });
});

describe('live win probability', () => {
  it('at tip-off equals the pre-game probability', () => {
    expect(liveHomeWp({ state: 'in', lead: 0, period: 1, clockSec: 720, margin: 3, sigma: SIGMA })).toBeCloseTo(normCdf(3 / SIGMA), 10);
    expect(liveHomeWp({ state: 'pre', lead: 0, period: 0, clockSec: 720, margin: 3, sigma: SIGMA })).toBeCloseTo(normCdf(3 / SIGMA), 10);
  });
  it('a lead matters more as time runs out', () => {
    const early = liveHomeWp({ state: 'in', lead: 6, period: 1, clockSec: 600, margin: 0, sigma: SIGMA });
    const late = liveHomeWp({ state: 'in', lead: 6, period: 4, clockSec: 60, margin: 0, sigma: SIGMA });
    expect(early).not.toBeNull();
    expect(late).toBeGreaterThan(early!);
    expect(late).toBeGreaterThan(0.95);
  });
  it('is settled at the final and a coin flip when tied at 0.0', () => {
    expect(liveHomeWp({ state: 'post', lead: 4, period: 4, clockSec: 0, margin: -5, sigma: SIGMA })).toBe(1);
    expect(liveHomeWp({ state: 'post', lead: -1, period: 5, clockSec: 0, margin: 5, sigma: SIGMA })).toBe(0);
    expect(liveHomeWp({ state: 'in', lead: 0, period: 4, clockSec: 0, margin: 5, sigma: SIGMA })).toBe(0.5);
  });
});

describe('tip-off gate on the published slate', () => {
  const ds = JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public/data/matchups_slates.json'), 'utf-8'));
  const pending = (ds.matchups as Array<Record<string, unknown>>).filter(
    (g) => !g.is_completed && typeof g.predicted_home_win_prob === 'number',
  );
  it('has pending games to check', () => expect(pending.length).toBeGreaterThan(0));
  it('every pending game starts within 1 point of its logged probability', () => {
    for (const g of pending) {
      const pm = pregameMargin(g as never, SIGMA);
      expect(pm).not.toBeNull();
      const atTip = liveHomeWp({ state: 'in', lead: 0, period: 1, clockSec: 720, margin: pm!.margin, sigma: SIGMA });
      expect(atTip).not.toBeNull();
      expect(Math.abs(atTip! - (g.predicted_home_win_prob as number))).toBeLessThanOrEqual(TIPOFF_GATE);
    }
  });
  it('backs the margin out of the probability when the logged margin would fail the gate', () => {
    const pm = pregameMargin({ predicted_margin: 10, predicted_home_win_prob: 0.55 }, SIGMA)!;
    expect(pm.source).toBe('implied_by_logged_prob');
    expect(normCdf(pm.margin / SIGMA)).toBeCloseTo(0.55, 6);
  });
  it('returns null with no projection', () => {
    expect(pregameMargin({ predicted_margin: null, predicted_home_win_prob: null }, SIGMA)).toBeNull();
  });
});

describe('model vs. reality, upsets, clutch', () => {
  it('flags a game off script by more than sigma * sqrt(elapsed)', () => {
    const half = modelVsReality(2, 2, SIGMA, 0.5)!;
    expect(half.status).toBe('on_script');
    expect(modelVsReality(-12, 2, SIGMA, 0.5)!.status).toBe('away_ahead');
    expect(modelVsReality(15, 2, SIGMA, 0.5)!.status).toBe('home_ahead');
    expect(modelVsReality(0, 2, SIGMA, 0)).toBeNull();
  });
  it('upset: the winner was under 50% pre-game', () => {
    const fin = upsetStatus(0.2472, 'post', 1, 3);
    expect(fin.underdog).toBe('home');
    expect(fin.final).toBe(true);
    expect(fin.magnitude).toBeCloseTo(0.2528);
    expect(upsetStatus(0.7, 'post', 1, 3).final).toBe(false);
    expect(upsetStatus(0.7, 'in', 0.4, -5).inProgress).toBe(true);
    expect(upsetStatus(0.5, 'in', 0.4, -5).underdog).toBeNull();
  });
  it('margin note states the scoreboard, not the model', () => {
    // The case that prompted this: tied on the scoreboard while the model sits at
    // 29/71, so every win-probability signal reads "not close".
    expect(marginNote('in', 0)).toBe('Tied');
    expect(marginNote('in', 3)).toBe('One possession');
    expect(marginNote('in', -3)).toBe('One possession');
    expect(marginNote('in', 4)).toBeNull();
    // Only while the game is actually in progress.
    expect(marginNote('post', 0)).toBeNull();
    expect(marginNote('pre', 0)).toBeNull();
    expect(marginNote('in', Number.NaN)).toBeNull();
  });
  it('clutch: last 5 minutes of the 4th or OT within 5', () => {
    expect(isClutch('in', 4, 299, -5)).toBe(true);
    expect(isClutch('in', 4, 301, 0)).toBe(false);
    expect(isClutch('in', 5, 100, 6)).toBe(false);
    expect(isClutch('post', 4, 0, 1)).toBe(false);
  });
});

describe('missing inputs give no figure (front-office#352)', () => {
  const base = { state: 'in' as const, lead: 4, period: 3, clockSec: 300, margin: 2, sigma: SIGMA };
  it('liveHomeWp is null when the margin, sigma, lead or clock is missing', () => {
    expect(liveHomeWp({ ...base, margin: null })).toBeNull();
    expect(liveHomeWp({ ...base, sigma: null })).toBeNull();
    expect(liveHomeWp({ ...base, lead: null })).toBeNull();
    expect(liveHomeWp({ ...base, clockSec: null })).toBeNull();
    expect(liveHomeWp({ ...base, state: 'pre', margin: null })).toBeNull();
  });
  it('an omitted possession or injury term means "not used"; null or NaN means missing', () => {
    const scoreOnly = liveHomeWp(base);
    expect(scoreOnly).not.toBeNull();
    expect(liveHomeWp({ ...base, possessionPoints: undefined, injuryAdj: undefined })).toBe(scoreOnly);
    expect(liveHomeWp({ ...base, possessionPoints: 0, injuryAdj: 0 })).toBe(scoreOnly);
    expect(liveHomeWp({ ...base, possessionPoints: null })).toBeNull();
    expect(liveHomeWp({ ...base, injuryAdj: Number.NaN })).toBeNull();
  });
  it('pregameMargin, modelVsReality and upsetStatus do not invent a value', () => {
    expect(pregameMargin({ predicted_margin: 3, predicted_home_win_prob: 0.6 }, null)).toBeNull();
    expect(modelVsReality(2, null, SIGMA, 0.5)).toBeNull();
    expect(modelVsReality(2, 2, null, 0.5)).toBeNull();
    const u = upsetStatus(0.3, 'in', null, 5);
    expect(u.inProgress).toBe(false);
    expect(u.underdog).toBe('home');
  });
});
