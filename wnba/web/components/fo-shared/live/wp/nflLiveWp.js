/**
 * NFL live win probability, score and clock (front-office#352, epic #354; moved from NFL
 * Analytics web/lib/live/liveWp.ts). Framework-free ES module, types in nflLiveWp.d.ts.
 * The situation-aware model that sits on top of it is nflSituationWp.js.
 *
 *   P(home win) = Phi((lead + m * f) / (sigma * sqrt(f)))
 *
 * lead  = home score - away score now
 * m     = the logged pre-game expected home margin (home field already in it)
 * f     = fraction of regulation time still to play (overtime: the OT time
 *         left over regulation length)
 * sigma = win_probability.margin_sigma from live_params.json (exported by R;
 *         never a literal here)
 *
 * At kickoff (lead 0, f 1) this is Phi(m / sigma), the pre-game probability.
 * Score and clock only: no possession, down, distance or field position term here.
 * Regular-season overtime can end tied; a tie settles at 0.5.
 *
 * No-made-up-numbers rule: a missing or invalid input the formula needs gives null, never a
 * figure. The arithmetic itself is unchanged; _fixtures/parity.json pins it.
 */
import { isFiniteNumber, isSigma, normCdf, settled } from './common.js';

export { TIPOFF_GATE, normCdf, normInv, pregameMargin, modelVsReality, upsetStatus } from './common.js';

// The NFL game clock (NFL Analytics web/lib/live/liveClock.ts). Regular-season overtime is one
// 10-minute period.
export const REGULATION_PERIODS = 4;
export const REGULATION_PERIOD_SEC = 900;
export const OT_PERIOD_SEC = 600;
export const REGULATION_SEC = REGULATION_PERIODS * REGULATION_PERIOD_SEC;

/** Seconds left in the game as scheduled now: regulation time left, or the current OT period's clock. */
export function secondsRemaining(period, clockSec) {
  const clock = Math.max(0, clockSec);
  if (period <= 0) return REGULATION_SEC;
  if (period <= REGULATION_PERIODS) return (REGULATION_PERIODS - period) * REGULATION_PERIOD_SEC + Math.min(clock, REGULATION_PERIOD_SEC);
  return Math.min(clock, OT_PERIOD_SEC);
}

/** f in the formula: time left over regulation length. */
export function remainingFraction(period, clockSec) {
  return secondsRemaining(period, clockSec) / REGULATION_SEC;
}

/** Share of regulation already played (1 in overtime). */
export function elapsedFraction(period, clockSec) {
  if (period > REGULATION_PERIODS) return 1;
  return 1 - remainingFraction(period, clockSec);
}

/** Live probability that the home team wins, or null when an input it needs is missing. */
export function liveHomeWp({ state, lead, period, clockSec, margin, sigma } = {}) {
  if (state !== 'pre' && state !== 'in' && state !== 'post') return null;
  if (state === 'post') return isFiniteNumber(lead) ? settled(lead) : null;
  if (!isFiniteNumber(margin) || !isSigma(sigma)) return null;
  if (state === 'pre') return normCdf(margin / sigma);
  if (!isFiniteNumber(lead) || !isFiniteNumber(period) || !isFiniteNumber(clockSec)) return null;
  const f = remainingFraction(period, clockSec);
  if (f <= 0) return settled(lead); // tied at 0:00 of the 4th goes to overtime: a coin flip until OT starts
  return normCdf((lead + margin * f) / (sigma * Math.sqrt(f)));
}

/** One-score game: within 8 points (a touchdown and a two-point conversion). */
export const ONE_SCORE = 8;
/** Clutch time: the last 5 minutes of the 4th quarter or any overtime, in a one-score game. */
export function isClutch(state, period, clockSec, lead) {
  if (state !== 'in' || Math.abs(lead) > ONE_SCORE) return false;
  return period > REGULATION_PERIODS || (period === REGULATION_PERIODS && clockSec <= 300);
}

/** How close the scoreboard is right now, independent of the model. Shares ONE_SCORE with isClutch. */
export function marginNote(state, lead) {
  if (state !== 'in' || !Number.isFinite(lead)) return null;
  if (lead === 0) return 'Tied';
  return Math.abs(lead) <= ONE_SCORE ? 'One score' : null;
}
