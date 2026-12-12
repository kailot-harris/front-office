/**
 * NBA adapter for the shared "Why the model said this" block (front-office#320, WM-1).
 *
 * Owner decision 2026-12-12 ("hybrid: show and contextualize both"): two labelled sections.
 *
 * 1. The main forecast, the one in the panel header: `margin_waterfall` of
 *    explainability/<game_id>.json (or the same payload inside games/<game_id>.json), points,
 *    home perspective, adding up to `predicted_margin`. Its chance is `predicted_home_win_prob`,
 *    the header's number. The rounding step is arithmetic, not a reason, and is left out.
 *    `margin_waterfall` is null in 5 of 875 files (forecasts logged without their ratings);
 *    then the block says so (`missing_note`) and shows only section 2.
 * 2. `second`: `xgboost_shap.factors`, one TreeSHAP row per feature with `shap_log_odds` (home
 *    perspective) and `feature_value` (home minus away over each team's last `window_games`
 *    games). They explain a separate explainer model, so the section says so and gives that
 *    model's own chance ("The explainer model gave ..."). Never added to section 1.
 *
 * Plain labels and sentences below replace the raw names (e.g. "Bottom-up BPM" -> "Player
 * ratings from box scores", "18-Game Turnover Rate Diff" -> "Turnovers").
 */
import {
  orderReasonFactors,
  signedFactor,
  type ModelReasons,
} from '@/components/fo-shared/reasonShape';
import type {
  GameExplainabilityPayload,
  MarginWaterfallStep,
  XgboostShapFactor,
  XgboostShapFactorKey,
} from './gameDetailTypes';

type StepKey = MarginWaterfallStep['key'];

/** Plain labels for the main forecast's waterfall steps (listed in the WM-1 pull request). */
export const NBA_STEP_LABELS: Record<Exclude<StepKey, 'rounding'>, string> = {
  bottom_up: 'Player ratings from box scores',
  rapm: 'Player impact on the score',
  shot_fatigue: 'Shot quality and fatigue',
  embeddings: 'Player style profiles',
  home_court: 'Home court',
  schedule: 'Schedule and travel',
};

/** What each blend component is, in one plain clause. */
const STEP_WHAT: Record<'bottom_up' | 'rapm' | 'shot_fatigue' | 'embeddings', string> = {
  bottom_up: 'player ratings built from box-score stats (Box Plus-Minus)',
  rapm: 'how the score has moved with each team’s players on the court (regularized adjusted plus-minus)',
  shot_fatigue: 'shot quality and fatigue',
  embeddings: 'machine-learned profiles of each player’s style (player embeddings)',
};

const signed = (n: string) => (n.startsWith('-') ? `−${n.slice(1)}` : n.startsWith('+') ? n : `+${n}`);

/** One plain sentence for a waterfall step, built from its `detail` where that has numbers. */
export function nbaStepDescription(step: Pick<MarginWaterfallStep, 'key' | 'detail' | 'points'>, home: string, away: string, travelKnown: boolean): string {
  const detail = step.detail ?? '';
  switch (step.key) {
    case 'bottom_up':
    case 'rapm':
    case 'shot_fatigue':
    case 'embeddings': {
      // "35% BPM blend (MIA +2.87 vs CHA -5.46)"; logged forecasts: "Logged pregame 35% BPM blend differential".
      const weight = detail.match(/(\d+)%/)?.[1];
      const m = detail.match(/\(([A-Z]{2,4}) ([-+]?[\d.]+) vs ([A-Z]{2,4}) ([-+]?[\d.]+)\)/);
      const share = weight ? ` It makes up ${weight}% of the forecast.` : '';
      const nums = m ? ` Team ratings: ${m[1]} ${signed(m[2])}, ${m[3]} ${signed(m[4])}.` : '';
      return `The gap between ${home} and ${away} in ${STEP_WHAT[step.key]}.${share}${nums}`;
    }
    case 'home_court':
      return `${home} plays at home, worth ${Math.abs(step.points).toFixed(1)} points in this model, the same for every team.`;
    case 'schedule': {
      if (!travelKnown) return 'Travel data was unavailable for this game, so this step is left at its default.';
      // "CHA fatigue 0.26 minus MIA fatigue 2.26": away fatigue minus home fatigue.
      const m = detail.match(/([A-Z]{2,4}) fatigue ([\d.]+) minus ([A-Z]{2,4}) fatigue ([\d.]+)/);
      const nums = m ? ` Fatigue scores: ${m[3]} ${m[4]}, ${m[1]} ${m[2]} (higher is more tired).` : '';
      return `Rest days, back-to-backs and travel for each team.${nums}`;
    }
    default:
      return detail;
  }
}

/** The forecast in the panel header, as the first headline names it. */
export const NBA_MAIN_MODEL_LABEL = 'main forecast';

/** Heading and intro of the explainer section. */
export const NBA_SECOND_TITLE = 'A second model: the explainer';
export const NBA_SECOND_INTRO =
  'These factors come from a separate, simpler model (XGBoost) trained on the two teams’ recent box-score stats. ' +
  'It is not the forecast above; it is shown because its factors are easy to read, and it gives its own chance.';
export const NBA_MISSING_NOTE =
  'The main forecast was recorded before the game without the ratings behind it, so its breakdown isn’t available. ' +
  'The explainer model below is shown on its own.';

/** Plain labels for the 13 raw feature names (listed in the WM-1 pull request). */
export const NBA_REASON_LABELS: Record<XgboostShapFactorKey, string> = {
  diff_roll_pts: 'Recent scoring',
  diff_roll_efg: 'Shot-making',
  diff_roll_ts: 'Scoring efficiency',
  diff_roll_tovp: 'Turnovers',
  diff_roll_oreb: 'Offensive rebounds',
  diff_roll_dreb: 'Defensive rebounds',
  diff_roll_ast: 'Assists',
  diff_roll_stl: 'Steals',
  diff_roll_blk: 'Blocks',
  diff_days_rest: 'Rest',
  diff_fatigue_index: 'Schedule fatigue',
  diff_is_b2b: 'Back-to-back games',
  style_similarity: 'Style match-up',
};

/** The model the factors explain, as the headline names it. */
export const NBA_REASON_MODEL_LABEL = 'explainer model';

const per = (n: number, digits = 1) => Math.abs(n).toFixed(digits);

/** "per game" box-score counts: 'BOS averaged 2.2 more defensive rebounds per game than NYK ...'. */
function countSentence(v: number, what: string, home: string, away: string, window: number): string {
  if (per(v) === '0.0') return `Over their last ${window} games, ${home} and ${away} averaged about the same ${what} per game.`;
  return `Over their last ${window} games, ${home} averaged ${per(v)} ${v > 0 ? 'more' : 'fewer'} ${what} per game than ${away}.`;
}

/** Rates stored as fractions (0.0127 = 1.3 percentage points). */
function rateSentence(v: number, what: string, home: string, away: string, window: number): string {
  const pp = per(v * 100);
  if (pp === '0.0') return `Over their last ${window} games, ${home} and ${away} had about the same ${what}.`;
  return `Over their last ${window} games, ${home}’s ${what} was ${pp} percentage points ${v > 0 ? 'higher' : 'lower'} than ${away}’s.`;
}

/** One plain sentence about this game for one feature. */
export function nbaReasonDescription(f: Pick<XgboostShapFactor, 'feature' | 'feature_value'>, home: string, away: string, window: number): string {
  const v = f.feature_value;
  switch (f.feature) {
    case 'diff_roll_pts':
      return countSentence(v, 'points', home, away, window);
    case 'diff_roll_oreb':
      return countSentence(v, 'offensive rebounds', home, away, window);
    case 'diff_roll_dreb':
      return countSentence(v, 'defensive rebounds', home, away, window);
    case 'diff_roll_ast':
      return countSentence(v, 'assists', home, away, window);
    case 'diff_roll_stl':
      return countSentence(v, 'steals', home, away, window);
    case 'diff_roll_blk':
      return countSentence(v, 'blocks', home, away, window);
    case 'diff_roll_efg':
      return rateSentence(v, 'effective field-goal percentage (made shots, with threes counted extra)', home, away, window);
    case 'diff_roll_ts':
      return rateSentence(v, 'true shooting percentage (points per shot, free throws included)', home, away, window);
    case 'diff_roll_tovp':
      return rateSentence(v, 'turnover rate (share of plays ending in a turnover)', home, away, window);
    case 'diff_days_rest': {
      const d = Math.round(Math.abs(v));
      if (d === 0) return `${home} and ${away} had the same number of days of rest.`;
      return `${home} had ${d} ${v > 0 ? 'more' : 'fewer'} ${d === 1 ? 'day' : 'days'} of rest than ${away}.`;
    }
    case 'diff_fatigue_index':
      if (v === 0) return `${home} and ${away} came in on equally tiring schedules (back-to-backs, three games in four nights, travel).`;
      return `${home}’s recent schedule was ${v > 0 ? 'more' : 'less'} tiring than ${away}’s (back-to-backs, three games in four nights, travel).`;
    case 'diff_is_b2b':
      if (v > 0) return `${home} played the night before; ${away} did not.`;
      if (v < 0) return `${away} played the night before; ${home} did not.`;
      return `Neither team was on the second night of a back-to-back, or both were.`;
    case 'style_similarity':
      return `How alike the two teams play: ${v.toFixed(2)} on a scale from −1 (opposite styles) to 1 (the same style).`;
    default:
      return '';
  }
}

export interface NbaModelReasonsInput {
  gameId: string;
  /** The fetched file's generated_at. */
  generatedAt: string | null;
  homeTeam: string;
  awayTeam: string;
  /** null when the game has no attribution file. */
  explainability: GameExplainabilityPayload | null;
}

/** The block's input for one NBA game, or null when the game has neither breakdown. */
export function nbaModelReasons({ gameId, generatedAt, homeTeam, awayTeam, explainability }: NbaModelReasonsInput): ModelReasons | null {
  if (!explainability) return null;
  const steps = Array.isArray(explainability.margin_waterfall) ? explainability.margin_waterfall : [];
  const travelKnown = explainability.schedule_context_available !== false;
  const factors = orderReasonFactors(
    steps
      .filter((s) => s.key !== 'rounding' && !(s.key === 'schedule' && !travelKnown))
      .map((s) =>
        signedFactor(
          s.key,
          NBA_STEP_LABELS[s.key as Exclude<StepKey, 'rounding'>] ?? s.label,
          s.points,
          nbaStepDescription(s, homeTeam, awayTeam, travelKnown),
        ),
      ),
  );

  const shap = explainability.xgboost_shap;
  const shapFactors =
    shap && Array.isArray(shap.factors)
      ? orderReasonFactors(
          shap.factors.map((f) =>
            signedFactor(
              f.feature,
              NBA_REASON_LABELS[f.feature] ?? f.label,
              f.shap_log_odds,
              nbaReasonDescription(f, homeTeam, awayTeam, shap.window_games),
            ),
          ),
        )
      : [];
  if (factors.length === 0 && shapFactors.length === 0) return null;

  const p = explainability.predicted_home_win_prob;
  return {
    game_id: gameId,
    generated_at: generatedAt,
    home_team: homeTeam,
    away_team: awayTeam,
    home_win_probability: factors.length > 0 && Number.isFinite(p) ? p : null,
    unit: 'points',
    factors,
    model_label: NBA_MAIN_MODEL_LABEL,
    missing_note: factors.length === 0 ? NBA_MISSING_NOTE : null,
    second:
      shapFactors.length > 0 && shap
        ? {
            title: NBA_SECOND_TITLE,
            intro: NBA_SECOND_INTRO,
            home_win_probability: Number.isFinite(shap.predicted_home_win_prob) ? shap.predicted_home_win_prob : null,
            unit: 'log_odds',
            factors: shapFactors,
            model_label: NBA_REASON_MODEL_LABEL,
          }
        : null,
  };
}
