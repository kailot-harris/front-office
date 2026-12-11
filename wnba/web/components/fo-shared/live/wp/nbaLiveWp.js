/**
 * NBA live win probability (front-office#352, epic #354; moved from NBA Analytics
 * web/lib/live/liveWp.ts, NBA_analytics#352). Framework-free ES module, types in
 * nbaLiveWp.d.ts. The NBA app imports it from components/fo-shared/live/wp/nbaLiveWp and the
 * landing page loads the same file, so both show the same number for the same game state.
 *
 *   P(home win) = Phi((lead + a + (m + injury_adj) * f) / (sigma * sqrt(f)))
 *
 * lead  = home score - away score now
 * a     = possession term in home points (the sport app's possession.ts): half a possession's
 *         value to whoever has the ball, less after a miss while the rebound is pending.
 *         Only where the play-by-play is read (the game detail panel); the scoreboard
 *         cards have no plays and leave it out (score only).
 * m     = the logged pre-game expected home margin (home court already in it)
 * f     = fraction of regulation time still to play (overtime: the OT time
 *         left over regulation length, so OT is handled as 5-minute periods)
 * sigma = margin_sigma from live_params.json (exported by R; never a literal here)
 *
 * At tip-off (lead 0, f 1) this is Phi(m / sigma), the pre-game probability.
 *
 * No-made-up-numbers rule: a missing or invalid input the formula needs (lead, period, clock,
 * margin, sigma, or a possession / injury term passed as null or NaN) gives null, never a
 * figure. Leaving `possessionPoints` / `injuryAdj` out (undefined) means "not used", as in the
 * sport code. The arithmetic itself is unchanged; _fixtures/parity.json pins it.
 */
import { isFiniteNumber, isSigma, normCdf, settled } from './common.js';

export { TIPOFF_GATE, normCdf, normInv, pregameMargin, modelVsReality, upsetStatus } from './common.js';

// The NBA game clock (NBA Analytics web/lib/gameClock.ts).
export const REGULATION_PERIOD_SEC = 720;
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
export function liveHomeWp({ state, lead, period, clockSec, margin, sigma, possessionPoints = 0, injuryAdj = 0 } = {}) {
  if (state !== 'pre' && state !== 'in' && state !== 'post') return null;
  if (state === 'post') return isFiniteNumber(lead) ? settled(lead) : null;
  if (!isFiniteNumber(margin) || !isSigma(sigma) || !isFiniteNumber(injuryAdj)) return null;
  const adjMargin = margin + injuryAdj;
  if (state === 'pre') return normCdf(adjMargin / sigma);
  if (!isFiniteNumber(lead) || !isFiniteNumber(period) || !isFiniteNumber(clockSec) || !isFiniteNumber(possessionPoints)) return null;
  const f = remainingFraction(period, clockSec);
  if (f <= 0) return settled(lead); // tied at 0.0 goes to overtime: a coin flip until OT starts
  return normCdf((lead + possessionPoints + adjMargin * f) / (sigma * Math.sqrt(f)));
}

/** End-of-quarter heave detector: Q1-Q3, <= 3s left, long heave / >= 35-foot shot. Mirrors R/live_wp.R. */
export function isEoqHeave(period, clockSec, playText = '') {
  if (!Number.isFinite(period) || !Number.isFinite(clockSec) || period < 1 || period >= REGULATION_PERIODS || clockSec > 3) {
    return false;
  }
  return /heave|half[- ]?court|[3-9]\d-foot/i.test(playText);
}

/** Intentional foul detector: Q4/OT, <= 60s left, margin 1..8 pts, personal/take foul. Mirrors R/live_wp.R. */
export function isIntentionalFoul(period, clockSec, lead, playText = '', playType = '') {
  const absLead = Math.abs(lead);
  if (!Number.isFinite(period) || !Number.isFinite(clockSec) || period < REGULATION_PERIODS || clockSec > 60 || absLead < 1 || absLead > 8) {
    return false;
  }
  return /personal take foul|intentional foul|personal foul/i.test(`${playType} ${playText}`);
}

const RULED_OUT_RE = /\b(out|ruled out|inactive|doubtful - out)\b/i;

/**
 * Net home margin shift from official ruled-out / late-scratch injuries, using the R-exported
 * player_values from live_params.json. Mirrors R/live_wp.R. No player values or no injuries:
 * no shift (the model's documented beta scope), never an estimate.
 */
export function computeInjuryAdjustment(injuries, playerValues, homeTeamId, awayTeamId) {
  if (!playerValues || !injuries.length) {
    return { homeDeltaPts: 0, awayDeltaPts: 0, netHomeAdj: 0, playersOut: [] };
  }
  const seen = new Set();
  let homeDelta = 0;
  let awayDelta = 0;
  const playersOut = [];

  for (const inj of injuries) {
    if (!RULED_OUT_RE.test(inj.status)) continue;
    if (seen.has(inj.athleteId)) continue;
    const entry = playerValues.by_athlete_id[inj.athleteId];
    if (!entry || !Number.isFinite(entry.impact_pts) || entry.impact_pts <= 0) continue;
    const side = inj.teamId === homeTeamId ? 'home' : inj.teamId === awayTeamId ? 'away' : null;
    if (!side) continue;
    seen.add(inj.athleteId);
    if (side === 'home') homeDelta += entry.impact_pts;
    else awayDelta += entry.impact_pts;
    playersOut.push({ athleteId: inj.athleteId, name: entry.name || inj.name, side, impactPts: entry.impact_pts });
  }

  return {
    homeDeltaPts: Math.round(homeDelta * 100) / 100,
    awayDeltaPts: Math.round(awayDelta * 100) / 100,
    netHomeAdj: Math.round((awayDelta - homeDelta) * 100) / 100,
    playersOut,
  };
}

/** Clutch time: last 5 minutes of the 4th quarter or any overtime, within 5 points. */
export function isClutch(state, period, clockSec, lead) {
  return state === 'in' && period >= REGULATION_PERIODS && clockSec <= 300 && Math.abs(lead) <= 5;
}

/**
 * How close the scoreboard is right now, independent of the model. One possession is 3 in
 * the NBA (a tying three).
 */
export function marginNote(state, lead) {
  if (state !== 'in' || !Number.isFinite(lead)) return null;
  if (lead === 0) return 'Tied';
  return Math.abs(lead) <= 3 ? 'One possession' : null;
}
