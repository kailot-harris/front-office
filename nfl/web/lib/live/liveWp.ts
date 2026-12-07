/**
 * Live win probability for the NFL in-game companion (beta).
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
 *
 * Beta scope: score and clock only. No possession, down, distance or field
 * position term, and no in-game injury input (the pre-game margin already carries
 * the backup-QB penalty), so a team driving at the goal line
 * shows the same number as one punting from its own end zone.
 * Regular-season overtime can end tied; a tie settles at 0.5.
 */
import { OT_PERIOD_SEC, REGULATION_PERIODS, REGULATION_PERIOD_SEC } from '@/lib/live/liveClock';

export const REGULATION_SEC = REGULATION_PERIODS * REGULATION_PERIOD_SEC;
/** The kickoff gate: live WP at kickoff within 1 point of the logged probability. */
export const TIPOFF_GATE = 0.01;

export interface LiveParams {
  sigma: number;
  modelVersion: string;
}

/** Standard normal CDF (Abramowitz-Stegun 7.1.26 via erf; abs error < 1.5e-7). */
export function normCdf(z: number): number {
  const x = Math.abs(z) / Math.SQRT2;
  const t = 1 / (1 + 0.3275911 * x);
  const erf =
    1 -
    ((((1.061405429 * t - 1.453152027) * t + 1.421413741) * t - 0.284496736) * t + 0.254829592) *
      t *
      Math.exp(-x * x);
  return z >= 0 ? (1 + erf) / 2 : (1 - erf) / 2;
}

/** Inverse standard normal CDF (Acklam; relative error < 1.2e-9). */
export function normInv(p: number): number {
  if (!(p > 0 && p < 1)) throw new RangeError(`normInv: p must be in (0, 1), got ${p}`);
  const a = [-39.69683028665376, 220.9460984245205, -275.9285104469687, 138.357751867269, -30.66479806614716, 2.506628277459239];
  const b = [-54.47609879822406, 161.5858368580409, -155.6989798598866, 66.80131188771972, -13.28068155288572];
  const c = [-0.007784894002430293, -0.3223964580411365, -2.400758277161838, -2.549732539343734, 4.374664141464968, 2.938163982698783];
  const d = [0.007784695709041462, 0.3224671290700398, 2.445134137142996, 3.754408661907416];
  const lo = 0.02425;
  if (p < lo) {
    const q = Math.sqrt(-2 * Math.log(p));
    return (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) / ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
  }
  if (p > 1 - lo) return -normInv(1 - p);
  const q = p - 0.5;
  const r = q * q;
  return ((((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) * q) / (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1);
}

/** Seconds left in the game as scheduled now: regulation time left, or the current OT period's clock. */
export function secondsRemaining(period: number, clockSec: number): number {
  const clock = Math.max(0, clockSec);
  if (period <= 0) return REGULATION_SEC;
  if (period <= REGULATION_PERIODS) return (REGULATION_PERIODS - period) * REGULATION_PERIOD_SEC + Math.min(clock, REGULATION_PERIOD_SEC);
  return Math.min(clock, OT_PERIOD_SEC);
}

/** f in the formula: time left over regulation length. */
export function remainingFraction(period: number, clockSec: number): number {
  return secondsRemaining(period, clockSec) / REGULATION_SEC;
}

/** Share of regulation already played (1 in overtime). */
export function elapsedFraction(period: number, clockSec: number): number {
  if (period > REGULATION_PERIODS) return 1;
  return 1 - remainingFraction(period, clockSec);
}

export interface PregameInput {
  predicted_margin: number | null;
  predicted_home_win_prob: number | null;
}

export interface PregameMargin {
  margin: number;
  /** 'logged_margin': the logged margin passes the kickoff gate as is.
   *  'implied_by_logged_prob': it did not (the logged probability used a wider sigma), so the
   *  margin is backed out of the logged probability, which passes the gate by construction. */
  source: 'logged_margin' | 'implied_by_logged_prob';
}

/** The pre-game margin m the live model starts from, or null if the game has no usable projection. */
export function pregameMargin(game: PregameInput, sigma: number): PregameMargin | null {
  const p = game.predicted_home_win_prob;
  const m = game.predicted_margin;
  if (p == null || !Number.isFinite(p) || p <= 0 || p >= 1) {
    return m != null && Number.isFinite(m) ? { margin: m, source: 'logged_margin' } : null;
  }
  if (m != null && Number.isFinite(m) && Math.abs(normCdf(m / sigma) - p) <= TIPOFF_GATE) {
    return { margin: m, source: 'logged_margin' };
  }
  return { margin: sigma * normInv(p), source: 'implied_by_logged_prob' };
}

export type GamePhase = 'pre' | 'in' | 'post';

export interface WpInput {
  state: GamePhase;
  lead: number; // home minus away
  period: number;
  clockSec: number;
  margin: number;
  sigma: number;
}

const settled = (lead: number) => (lead > 0 ? 1 : lead < 0 ? 0 : 0.5);

/** Live probability that the home team wins. */
export function liveHomeWp({ state, lead, period, clockSec, margin, sigma }: WpInput): number {
  if (state === 'pre') return normCdf(margin / sigma);
  if (state === 'post') return settled(lead);
  const f = remainingFraction(period, clockSec);
  if (f <= 0) return settled(lead); // tied at 0:00 of the 4th goes to overtime: a coin flip until OT starts
  return normCdf((lead + margin * f) / (sigma * Math.sqrt(f)));
}

export type ScriptStatus = 'on_script' | 'home_ahead' | 'away_ahead';

export interface ModelVsReality {
  status: ScriptStatus;
  expectedLead: number; // the locked projection's lead at this point in the game
  actualLead: number;
  threshold: number; // sigma * sqrt(elapsed fraction)
}

/** Is the game running off the locked pre-game projection by more than sigma * sqrt(elapsed)? */
export function modelVsReality(lead: number, margin: number, sigma: number, elapsed: number): ModelVsReality | null {
  if (!(elapsed > 0)) return null;
  const e = Math.min(1, elapsed);
  const expectedLead = margin * e;
  const threshold = sigma * Math.sqrt(e);
  const diff = lead - expectedLead;
  const status: ScriptStatus = diff > threshold ? 'home_ahead' : diff < -threshold ? 'away_ahead' : 'on_script';
  return { status, expectedLead, actualLead: lead, threshold };
}

export interface UpsetStatus {
  underdog: 'home' | 'away' | null;
  /** Pre-game win probability of the underdog. */
  underdogPregameProb: number | null;
  inProgress: boolean; // live: underdog's live WP above 50%
  final: boolean; // finished: the underdog won (winner's logged pre-game probability under 50%)
  magnitude: number | null; // 0.5 - underdog's pre-game probability
}

export function upsetStatus(pregameHomeProb: number | null, state: GamePhase, homeWp: number, lead: number): UpsetStatus {
  if (pregameHomeProb == null || !Number.isFinite(pregameHomeProb) || pregameHomeProb === 0.5) {
    return { underdog: null, underdogPregameProb: null, inProgress: false, final: false, magnitude: null };
  }
  const underdog = pregameHomeProb < 0.5 ? 'home' : 'away';
  const p = underdog === 'home' ? pregameHomeProb : 1 - pregameHomeProb;
  const underdogWp = underdog === 'home' ? homeWp : 1 - homeWp;
  const underdogLead = underdog === 'home' ? lead : -lead;
  return {
    underdog,
    underdogPregameProb: p,
    inProgress: state === 'in' && underdogWp > 0.5,
    final: state === 'post' && underdogLead > 0,
    magnitude: 0.5 - p,
  };
}

/** One-score game: within 8 points (a touchdown and a two-point conversion). */
export const ONE_SCORE = 8;
/** Clutch time: the last 5 minutes of the 4th quarter or any overtime, in a one-score game. */
export function isClutch(state: GamePhase, period: number, clockSec: number, lead: number): boolean {
  if (state !== 'in' || Math.abs(lead) > ONE_SCORE) return false;
  return period > REGULATION_PERIODS || (period === REGULATION_PERIODS && clockSec <= 300);
}

/**
 * How close the scoreboard is right now, independent of the model.
 *
 * The wall's other signals are all functions of win probability: the bar, the rank
 * (wallRank's closeness) and the excitement index. When the model holds a strong
 * pregame prior, a tied game can sit well off a coin flip and every one of those
 * signals correctly reads "not close" while the scoreboard a reader is looking at
 * says otherwise. This is the scoreboard's own view, so the tile can state the plain
 * fact alongside the forecast rather than appearing to contradict it.
 *
 * Shares ONE_SCORE with isClutch; clutch is that margin *and* late, this is that
 * margin at any point in the game.
 */
export type MarginNote = 'Tied' | 'One score';

export function marginNote(state: GamePhase, lead: number): MarginNote | null {
  if (state !== 'in' || !Number.isFinite(lead)) return null;
  if (lead === 0) return 'Tied';
  return Math.abs(lead) <= ONE_SCORE ? 'One score' : null;
}
