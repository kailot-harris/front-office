/**
 * "Why the model said this" (WM-1, front-office#320): the input shape for the shared game
 * detail block (ModelReasons.tsx) and the pure helpers it uses. No React, so a sport's adapter
 * and its tests can import it from plain Node.
 *
 * One object per game. Each sport writes an adapter from its own attribution file into this
 * shape (NBA: explainability/<game_id>.json, NFL: week_attribution/<season>_<week>.json);
 * the block never reads a sport file itself.
 *
 *   {
 *     "game_id": "401909097", "generated_at": "2026-12-11T07:35:41Z",
 *     "home_team": "BOS", "away_team": "NYK", "home_win_probability": 0.64,
 *     "unit": "points",
 *     "factors": [{ "key": "rest", "label": "Rest advantage", "favors": "home", "size": 1.2,
 *                   "description": "Boston had two days off; New York played last night." }]
 *   }
 *
 * - `unit` says what `size` measures: `points` (predicted margin) or `log_odds` (the model's
 *   internal win-chance scale). `size` is never negative; `favors` carries the direction.
 * - Factors are ordered largest first (`orderReasonFactors` does it for adapters).
 * - `model_label` (optional) names the model the factors explain when it is not the one behind
 *   the panel's headline forecast, so the block's own probability is never mistaken for it.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */

export type ModelReasonUnit = 'points' | 'log_odds';
export type ModelReasonSide = 'home' | 'away';

export interface ModelReasonFactor {
  /** Stable key from the sport file, e.g. 'diff_days_rest' or 'step_home_field'. */
  key: string;
  /** Plain label a newcomer can read, e.g. 'Rest'. */
  label: string;
  favors: ModelReasonSide;
  /** How far this factor pushed toward `favors`, in `unit`. Never negative. */
  size: number;
  /** One plain sentence about this game, e.g. 'Boston had two days off; New York played last night.' */
  description: string;
}

export interface ModelReasons {
  game_id: string;
  /** The attribution file's generated_at (ISO 8601), or null when the file has none. */
  generated_at: string | null;
  home_team: string;
  away_team: string;
  /** The explained model's home win probability (0-1), or null when it is not recorded. */
  home_win_probability: number | null;
  unit: ModelReasonUnit;
  /** Largest first. Empty means there is no breakdown for this game. */
  factors: ModelReasonFactor[];
  /** Set when the factors explain a model other than the panel's headline forecast. */
  model_label?: string | null;
}

/** Factors shown before "Show all". */
export const MODEL_REASONS_TOP = 4;

const isNum = (x: unknown): x is number => typeof x === 'number' && Number.isFinite(x);

/**
 * A signed contribution from a sport file (home perspective: positive helps the home team)
 * as a factor. Null for a zero, missing or non-numeric value: it pushes toward nobody, so it
 * is left out rather than drawn as an empty bar.
 */
export function signedFactor(
  key: string,
  label: string,
  homeValue: number | null | undefined,
  description: string,
): ModelReasonFactor | null {
  if (!isNum(homeValue) || homeValue === 0) return null;
  return { key, label, favors: homeValue > 0 ? 'home' : 'away', size: Math.abs(homeValue), description };
}

/** Largest first; ties keep their file order. Drops factors without a positive finite size. */
export function orderReasonFactors(factors: readonly (ModelReasonFactor | null)[]): ModelReasonFactor[] {
  return factors
    .filter((f): f is ModelReasonFactor => f !== null && isNum(f.size) && f.size > 0)
    .map((f, i) => ({ f, i }))
    .sort((a, b) => b.f.size - a.f.size || a.i - b.i)
    .map(({ f }) => f);
}

/** True when the block has something to draw. */
export function hasModelReasons(r: ModelReasons | null | undefined): r is ModelReasons {
  return Boolean(r && Array.isArray(r.factors) && r.factors.length > 0);
}

/** The size as shown beside its bar: '1.2 pts' or '0.24'. */
export function formatReasonSize(size: number, unit: ModelReasonUnit): string {
  return unit === 'points' ? `${size.toFixed(1)} pts` : size.toFixed(2);
}

/** One line under the list saying what the bar lengths measure. */
export function reasonScaleNote(unit: ModelReasonUnit): string {
  return unit === 'points'
    ? 'Bar lengths are points of predicted winning margin. Longer bars mattered more.'
    : 'Bar lengths are in log-odds, the model’s own scale for win chances. Longer bars mattered more.';
}

/**
 * The headline sentence. `name` turns a team code into what the reader sees (defaults to
 * the code). Examples:
 *   "The model gave BOS a 64% chance to win. The biggest factor, Rest, favored BOS."
 *   "The explainer model gave NYK a 52% chance to win. ..." (model_label 'explainer model')
 */
export function modelReasonsHeadline(r: ModelReasons, name: (team: string) => string = (t) => t): string {
  const who = r.model_label ? `The ${r.model_label}` : 'The model';
  const p = r.home_win_probability;
  let first: string;
  if (isNum(p) && p >= 0 && p <= 1) {
    const pct = Math.round(Math.max(p, 1 - p) * 100);
    if (pct === 50) first = `${who} saw this game as a toss-up, about 50% each.`;
    else first = `${who} gave ${name(p > 0.5 ? r.home_team : r.away_team)} a ${pct}% chance to win.`;
  } else {
    const net = r.factors.reduce((s, f) => s + (f.favors === 'home' ? f.size : -f.size), 0);
    first = net === 0 ? `${who} saw this game as even.` : `${who} leaned toward ${name(net > 0 ? r.home_team : r.away_team)}.`;
  }
  const top = r.factors[0];
  if (!top) return first;
  const side = name(top.favors === 'home' ? r.home_team : r.away_team);
  return `${first} The biggest factor, ${top.label}, favored ${side}.`;
}
