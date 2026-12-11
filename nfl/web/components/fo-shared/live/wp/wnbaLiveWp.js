/**
 * WNBA live win probability (front-office#401, epic #333). The shared formula from #352 with
 * the WNBA clock; nothing else differs from nbaLiveWp.js. Framework-free ES module, types in
 * wnbaLiveWp.d.ts. The WNBA app imports it from components/fo-shared/live/wp/wnbaLiveWp and
 * the landing page can load the same file.
 *
 *   P(home win) = Phi((lead + a + m * f) / (sigma * sqrt(f)))
 *
 * lead  = home score - away score now
 * a     = possession term in home points (the WNBA app's possession reading, as NBA's);
 *         scoreboard cards have no plays and leave it out (score only)
 * m     = the pre-game expected home margin from the site's WNBA ratings (home edge in it)
 * f     = fraction of the 40-minute regulation still to play (four 10-minute quarters;
 *         overtime: the 5-minute OT period's clock over regulation length)
 * sigma = margin_sigma from the WNBA live_params.json (exported by R; never a literal here)
 *
 * At tip-off (lead 0, f 1) this is Phi(m / sigma), the pre-game probability.
 *
 * No-made-up-numbers rule: a missing or invalid input the formula needs gives null, never a
 * figure. Leaving `possessionPoints` out (undefined) means "not used". The WNBA R pipeline
 * (WNBA Analytics R/live_wp.R) writes the per-game curves with the same arithmetic;
 * _fixtures/parity.json pins both.
 */
import { isFiniteNumber, isSigma, normCdf, settled } from './common.js';

export { TIPOFF_GATE, normCdf, normInv, pregameMargin, modelVsReality, upsetStatus } from './common.js';

// The WNBA game clock.
export const REGULATION_PERIOD_SEC = 600;
export const OT_PERIOD_SEC = 300;
export const REGULATION_PERIODS = 4;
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
export function liveHomeWp({ state, lead, period, clockSec, margin, sigma, possessionPoints = 0 } = {}) {
  if (state !== 'pre' && state !== 'in' && state !== 'post') return null;
  if (state === 'post') return isFiniteNumber(lead) ? settled(lead) : null;
  if (!isFiniteNumber(margin) || !isSigma(sigma)) return null;
  if (state === 'pre') return normCdf(margin / sigma);
  if (!isFiniteNumber(lead) || !isFiniteNumber(period) || !isFiniteNumber(clockSec) || !isFiniteNumber(possessionPoints)) return null;
  const f = remainingFraction(period, clockSec);
  if (f <= 0) return settled(lead); // tied at 0.0 goes to overtime: a coin flip until OT starts
  return normCdf((lead + possessionPoints + margin * f) / (sigma * Math.sqrt(f)));
}

/** Clutch time: last 5 minutes of the 4th quarter or any overtime, within 5 points. */
export function isClutch(state, period, clockSec, lead) {
  return state === 'in' && period >= REGULATION_PERIODS && clockSec <= 300 && Math.abs(lead) <= 5;
}

/** How close the scoreboard is right now, independent of the model. One possession is 3 (a tying three). */
export function marginNote(state, lead) {
  if (state !== 'in' || !Number.isFinite(lead)) return null;
  if (lead === 0) return 'Tied';
  return Math.abs(lead) <= 3 ? 'One possession' : null;
}
