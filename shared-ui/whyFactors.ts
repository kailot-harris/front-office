/**
 * "Why the model said this" (WM-1, front-office#320): the one input shape for a game's
 * forecast factors, and the pure helpers the block uses. No React.
 *
 * Each sport adapts its own files to `WhyModelInput` (NBA: explainability/<game_id>.json,
 * NFL: week_attribution/<season>_<week>.json, WNBA: the pipeline file from WM-2 #321):
 *
 *   {
 *     "game_id": "…", "generated_at": "…", "home_team": "BOS", "away_team": "NYK",
 *     "home_win_probability": 0.64, "unit": "points",
 *     "factors": [{ "key": "rest", "label": "Rest advantage", "favors": "home", "size": 1.2,
 *                   "description": "Boston had two days off; New York played last night." }]
 *   }
 *
 * `unit` says what `size` measures: `points` (of the projected home margin) or `log_odds`
 * (of the home win chance). `favors` is `home` or `away`; `size` is never negative.
 * Factors are ordered largest first (sortFactors() enforces it).
 *
 * Optional fields: `base` (the model's starting point in the same unit, so base plus the
 * signed factors gives the forecast; factorsReconcile() checks that), `model_label` and
 * `note` (shown under the headline, e.g. when the factors come from a second model).
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */

export type WhyUnit = 'points' | 'log_odds';
export type WhySide = 'home' | 'away';

export interface WhyFactor {
  /** Stable id, e.g. "rest". */
  key: string;
  /** Plain-language name a newcomer can read, e.g. "Rest advantage". */
  label: string;
  favors: WhySide;
  /** How far this factor pushes toward `favors`, in `unit`. Never negative. */
  size: number;
  /** One plain sentence backed by the numbers. */
  description?: string | null;
}

export interface WhyModelInput {
  game_id: string;
  generated_at: string;
  home_team: string;
  away_team: string;
  /** The forecast these factors explain, 0-1. */
  home_win_probability: number;
  unit: WhyUnit;
  factors: WhyFactor[];
  /** Starting point before any factor, in `unit` (home side). */
  base?: number | null;
  /** Which model the factors come from, in plain words. */
  model_label?: string | null;
  /** A short note shown under the headline. */
  note?: string | null;
}

/** Home-side signed size: positive pushes toward the home team. */
export const signedSize = (f: WhyFactor): number => (f.favors === 'home' ? f.size : -f.size);

/** Largest first; ties keep their order. Zero-size factors are dropped. */
export function sortFactors(factors: WhyFactor[]): WhyFactor[] {
  return factors
    .filter((f) => Number.isFinite(f.size) && f.size > 0)
    .map((f, i) => ({ f, i }))
    .sort((x, y) => y.f.size - x.f.size || x.i - y.i)
    .map(({ f }) => f);
}

/** Home-side signed total of all factors. */
export const factorTotal = (input: Pick<WhyModelInput, 'factors'>): number =>
  input.factors.reduce((s, f) => s + signedSize(f), 0);

const plogis = (x: number) => 1 / (1 + Math.exp(-x));

/**
 * Whether base plus the factors gives the published forecast, to rounding.
 * log_odds: plogis(base + total) against home_win_probability (within `tol`, default 0.005).
 * points: needs `margin` (the published projected home margin); base + total against it
 * (within `tol`, default 0.05 points). Returns null when that cannot be checked.
 */
export function factorsReconcile(input: WhyModelInput, opts: { margin?: number; tol?: number } = {}): boolean | null {
  if (typeof input.base !== 'number') return null;
  const total = input.base + factorTotal(input);
  if (input.unit === 'log_odds') return Math.abs(plogis(total) - input.home_win_probability) <= (opts.tol ?? 0.005);
  if (typeof opts.margin !== 'number') return null;
  return Math.abs(total - opts.margin) <= (opts.tol ?? 0.05);
}

/** Structural check for adapters and pipeline tests. Returns problems; empty when fine. */
export function whyInputProblems(input: unknown): string[] {
  const out: string[] = [];
  const o = input as Partial<WhyModelInput> | null;
  if (!o || typeof o !== 'object') return ['not an object'];
  for (const k of ['game_id', 'generated_at', 'home_team', 'away_team'] as const) {
    if (typeof o[k] !== 'string' || !o[k]) out.push(`${k} must be a non-empty string`);
  }
  if (typeof o.home_win_probability !== 'number' || o.home_win_probability < 0 || o.home_win_probability > 1) {
    out.push('home_win_probability must be in [0, 1]');
  }
  if (o.unit !== 'points' && o.unit !== 'log_odds') out.push('unit must be points or log_odds');
  if (!Array.isArray(o.factors)) out.push('factors must be a list');
  else {
    let prev = Infinity;
    o.factors.forEach((f, i) => {
      if (!f || typeof f.key !== 'string' || typeof f.label !== 'string' || !f.label) out.push(`factors[${i}] needs key and label`);
      if (f?.favors !== 'home' && f?.favors !== 'away') out.push(`factors[${i}].favors must be home or away`);
      if (typeof f?.size !== 'number' || !(f.size >= 0)) out.push(`factors[${i}].size must be a number >= 0`);
      else {
        if (f.size > prev + 1e-9) out.push(`factors[${i}] is larger than the one before (largest first)`);
        prev = f.size;
      }
    });
  }
  return out;
}

/** "a 64%" but "an 85%", "an 8%", "an 11%", "an 18%" (said aloud). */
const aPct = (p: number) => {
  const n = Math.round(p * 100);
  return `${n === 8 || n === 11 || n === 18 || (n >= 80 && n < 90) ? 'an' : 'a'} ${n}%`;
};

/** Team name for text; falls back to the code. */
export type WhyTeamName = (code: string) => string;

/**
 * The headline sentence, e.g. "The model gives Boston a 64% chance to win at home against
 * New York. The biggest factor, rest advantage, favors Boston."
 */
export function whyHeadline(input: WhyModelInput, teamName: WhyTeamName = (c) => c): string {
  const p = input.home_win_probability;
  const home = teamName(input.home_team);
  const away = teamName(input.away_team);
  const first =
    Math.round(p * 100) === 50
      ? `The model sees this game as even: ${home} and ${away} each have about a 50% chance to win.`
      : p > 0.5
        ? `The model gives ${home} ${aPct(p)} chance to win at home against ${away}.`
        : `The model gives ${away} ${aPct(1 - p)} chance to win at ${home}.`;
  const top = sortFactors(input.factors)[0];
  if (!top) return first;
  const toward = top.favors === 'home' ? home : away;
  return `${first} The biggest factor, ${lowerFirst(top.label)}, favors ${toward}.`;
}

/** Lower-cases an ordinary first word; keeps names and acronyms ("Elo", "QB") as they are. */
function lowerFirst(s: string): string {
  return /^[A-Z][a-z]/.test(s) && !/^Elo\b/.test(s) ? s.charAt(0).toLowerCase() + s.slice(1) : s;
}

/**
 * One factor's size in words. Points: "1.2 points". Log-odds: the change in the home win
 * chance it makes on its own, "about 5.6 percentage points" (from `base` when given,
 * else around the forecast itself).
 */
export function factorSizeText(
  f: WhyFactor,
  input: Pick<WhyModelInput, 'unit' | 'base' | 'home_win_probability'>,
): string {
  if (input.unit === 'points') return `${f.size.toFixed(1)} ${f.size.toFixed(1) === '1.0' ? 'point' : 'points'}`;
  const s = signedSize(f);
  let dp: number;
  if (typeof input.base === 'number') dp = plogis(input.base + s) - plogis(input.base);
  else {
    const p = input.home_win_probability;
    dp = p * (1 - p) * s;
  }
  return `about ${Math.abs(dp * 100).toFixed(1)} percentage points`;
}

/** "7 Dec 2026, 14:09 UTC" from an ISO time; the raw string when it does not parse. */
export function generatedAtText(iso: string): string {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return iso;
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  const hh = String(d.getUTCHours()).padStart(2, '0');
  const mm = String(d.getUTCMinutes()).padStart(2, '0');
  return `${d.getUTCDate()} ${months[d.getUTCMonth()]} ${d.getUTCFullYear()}, ${hh}:${mm} UTC`;
}
