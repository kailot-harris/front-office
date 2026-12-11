/**
 * Parts of the live win-probability model that NBA and NFL share word for word
 * (front-office#352, epic #354). Framework-free ES module: no imports from any package,
 * so the plain-HTML landing page can load it with <script type="module"> and each
 * sport's Next app imports it from components/fo-shared/live/wp/.
 * Types live in common.d.ts beside this file.
 *
 * Copied from each sport repo's web/lib/live/liveWp.ts (integrate/live-scores; the NBA and
 * NFL copies of these functions are identical). The arithmetic is unchanged; the only
 * additions return null where an input is missing or invalid, so no figure is shown
 * (no-made-up-numbers rule). shared-ui/live/wp/_fixtures/parity.json pins every output to
 * the sport TypeScript's.
 */

/** The tip-off / kickoff gate: live WP at the start within 1 point of the logged probability. */
export const TIPOFF_GATE = 0.01;

/** A real, finite number (the test for "this input is present"). */
export const isFiniteNumber = (v) => typeof v === 'number' && Number.isFinite(v);

/** Standard normal CDF, unguarded (Abramowitz-Stegun 7.1.26 via erf; abs error < 1.5e-7). */
function phi(z) {
  const x = Math.abs(z) / Math.SQRT2;
  const t = 1 / (1 + 0.3275911 * x);
  const erf =
    1 -
    ((((1.061405429 * t - 1.453152027) * t + 1.421413741) * t - 0.284496736) * t + 0.254829592) *
      t *
      Math.exp(-x * x);
  return z >= 0 ? (1 + erf) / 2 : (1 - erf) / 2;
}

/** Standard normal CDF; null when z is not a number (missing), never a coin flip. */
export function normCdf(z) {
  if (typeof z !== 'number' || Number.isNaN(z)) return null;
  return phi(z);
}

/** Inverse standard normal CDF (Acklam; relative error < 1.2e-9). Throws outside (0, 1). */
export function normInv(p) {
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

/** A usable margin sigma: finite and above zero. */
export const isSigma = (sigma) => isFiniteNumber(sigma) && sigma > 0;

/**
 * The pre-game margin m the live model starts from, or null if the game has no usable
 * projection (or sigma is needed and missing).
 *   'logged_margin': the logged margin passes the start gate as is.
 *   'implied_by_logged_prob': it did not (the logged probability used a wider sigma), so the
 *   margin is backed out of the logged probability, which passes the gate by construction.
 */
export function pregameMargin(game, sigma) {
  if (game == null || typeof game !== 'object') return null;
  const p = game.predicted_home_win_prob;
  const m = game.predicted_margin;
  if (p == null || !Number.isFinite(p) || p <= 0 || p >= 1) {
    return m != null && Number.isFinite(m) ? { margin: m, source: 'logged_margin' } : null;
  }
  if (!isSigma(sigma)) return null;
  if (m != null && Number.isFinite(m) && Math.abs(phi(m / sigma) - p) <= TIPOFF_GATE) {
    return { margin: m, source: 'logged_margin' };
  }
  return { margin: sigma * normInv(p), source: 'implied_by_logged_prob' };
}

/** A settled result: home won 1, away won 0, tied 0.5. */
export const settled = (lead) => (lead > 0 ? 1 : lead < 0 ? 0 : 0.5);

/**
 * Is the game running off the locked pre-game projection by more than sigma * sqrt(elapsed)?
 * Null before any time has run, or when the lead, margin or sigma is missing.
 */
export function modelVsReality(lead, margin, sigma, elapsed) {
  if (!(elapsed > 0)) return null;
  if (!isFiniteNumber(lead) || !isFiniteNumber(margin) || !isSigma(sigma)) return null;
  const e = Math.min(1, elapsed);
  const expectedLead = margin * e;
  const threshold = sigma * Math.sqrt(e);
  const diff = lead - expectedLead;
  const status = diff > threshold ? 'home_ahead' : diff < -threshold ? 'away_ahead' : 'on_script';
  return { status, expectedLead, actualLead: lead, threshold };
}

/**
 * Underdog status from the logged pre-game probability. An upset is only "in progress" when a
 * live probability exists (homeWp null means no figure, so no claim either).
 */
export function upsetStatus(pregameHomeProb, state, homeWp, lead) {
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
    inProgress: state === 'in' && isFiniteNumber(homeWp) && underdogWp > 0.5,
    final: state === 'post' && underdogLead > 0,
    magnitude: 0.5 - p,
  };
}
