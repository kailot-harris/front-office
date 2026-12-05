/**
 * Layer 1/2 — Game detail contract & mathematical invariants (v3 §6 item 6).
 *
 * Verifies every generated `web/public/data/games/<game_id>.json` against
 * `matchups_slates.json` and the `GameDetailEnvelope` contract in
 * `lib/gameDetailTypes.ts`.
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import type { z } from 'zod';
import type {
  EfficiencyFactorItem,
  EnteringBaseline,
  GameDetailEnvelope,
  GameFlowPayload,
  GameExplainabilityEnvelope,
  GameExplainabilityPayload,
  PlayerBoxRow,
  TeamBoxTotals,
  XgboostShapPayload,
} from '@/lib/gameDetailTypes';
import {
  DATA_DIR,
  GAMES_DIR,
  listGameDetailIds,
  readGameDetailFile,
  readJsonFile,
} from '../helpers/datasets';
import type { MatchupGame, MatchupsDataset } from '@/lib/matchupTypes';
import {
  GameDetailEnvelopeSchema,
  GameExplainabilityEnvelopeSchema,
  GameExplainabilityPayloadSchema,
  GameFlowPayloadSchema,
} from './schemas';

// Semantic invariants of a filled game_flow (play-by-play score timeline) against the
// game's final score. Returns failure messages; empty when the payload is consistent.
export function gameFlowInvariantFailures(
  gf: GameFlowPayload,
  finalHome: number | null,
  finalAway: number | null,
): string[] {
  const out: string[] = [];
  const ls = gf.linescore;
  if (ls.periods.length < 4) out.push(`linescore has ${ls.periods.length} periods (< 4)`);
  if (ls.away_period_pts.length !== ls.periods.length || ls.home_period_pts.length !== ls.periods.length) {
    out.push('linescore arrays differ in length from periods');
  }
  ls.periods.forEach((label, i) => {
    const want = i < 4 ? String(i + 1) : `OT${i - 3}`;
    if (label !== want) out.push(`period label ${i} is ${label}, expected ${want}`);
  });
  const sum = (a: number[]) => a.reduce((x, y) => x + y, 0);
  if (sum(ls.home_period_pts) !== finalHome) out.push(`home linescore sums to ${sum(ls.home_period_pts)}, final ${finalHome}`);
  if (sum(ls.away_period_pts) !== finalAway) out.push(`away linescore sums to ${sum(ls.away_period_pts)}, final ${finalAway}`);
  const tl = gf.timeline;
  if (tl.length === 0) return [...out, 'empty timeline'];
  const first = tl[0];
  if (first.elapsed_sec !== 0 || first.period !== 1 || first.home_score !== 0 || first.away_score !== 0) {
    out.push('timeline does not start with a 0-0 tip-off point');
  }
  const last = tl[tl.length - 1];
  if (last.home_score !== finalHome || last.away_score !== finalAway) {
    out.push(`timeline final ${last.home_score}-${last.away_score} vs box score ${finalHome}-${finalAway}`);
  }
  let maxHome = 0;
  let maxAway = 0;
  tl.forEach((p, i) => {
    if (p.margin !== p.home_score - p.away_score) out.push(`point ${i}: margin ${p.margin} != home - away`);
    if (p.model_home_win_prob !== null) out.push(`point ${i}: model_home_win_prob must be null`);
    if (p.period > ls.periods.length) out.push(`point ${i}: period ${p.period} beyond linescore`);
    const pStart = p.period <= 4 ? (p.period - 1) * 720 : 2880 + (p.period - 5) * 300;
    const pLen = p.period <= 4 ? 720 : 300;
    if (i > 0 && (p.elapsed_sec < pStart || p.elapsed_sec > pStart + pLen)) {
      out.push(`point ${i}: elapsed_sec ${p.elapsed_sec} outside period ${p.period}`);
    }
    if (i > 0) {
      const prev = tl[i - 1];
      if (p.elapsed_sec < prev.elapsed_sec) out.push(`point ${i}: elapsed_sec goes backwards`);
      if (p.home_score < prev.home_score || p.away_score < prev.away_score) out.push(`point ${i}: score decreases`);
    }
    maxHome = Math.max(maxHome, p.margin);
    maxAway = Math.max(maxAway, -p.margin);
  });
  if (gf.largest_lead_home !== maxHome) out.push(`largest_lead_home ${gf.largest_lead_home} vs ${maxHome}`);
  if (gf.largest_lead_away !== maxAway) out.push(`largest_lead_away ${gf.largest_lead_away} vs ${maxAway}`);
  return out;
}

// Per-game attribution files for games WITHOUT a detail file (issue #147).
const EXPLAINABILITY_DIR = path.join(DATA_DIR, 'explainability');

function listExplainabilityIds(): string[] {
  if (!fs.existsSync(EXPLAINABILITY_DIR)) return [];
  return fs
    .readdirSync(EXPLAINABILITY_DIR)
    .filter((f) => f.endsWith('.json'))
    .map((f) => f.replace(/\.json$/, ''))
    .sort();
}

const EXACT_COUNTING_STATS = [
  'points',
  'fgm',
  'fga',
  'fg3m',
  'fg3a',
  'ftm',
  'fta',
  'ast',
  'stl',
  'blk',
  'tov',
  'pf',
] as const;

const REBOUND_STATS = ['oreb', 'dreb', 'reb'] as const;

// Betting-term policy (CLAUDE.md, "price forms only"): only words for actual
// bets are banned. Bare "odds", log_odds, favorite(s), upset(s) and juice are
// allowed. sharp_book and value_bets are retired NBA betting field names.
const FORBIDDEN_BETTING_RE =
  /\b(betting[ _-]odds|odds[ _-]on|american_odds|decimal_odds|fractional_odds|market_odds|implied_probability|wagers?|stakes?|moneyline|parlay|sportsbook|bookmaker|vig|vigorish|spreads?|over_under|over\/under|overUnder|bets?|betting|gambling|sharp_book|value_bets)\b/i;

const ALLOWED_LOG_SOURCES = new Set([
  'LOGGED_PREGAME',
  'BACKTEST_PREWEEK',
  'BACKTEST_SEEDED',
]);

// Commit 15decf5 landed P2-b component snapshots on 2026-11-15; rows logged
// before this cutoff (and all backtest rows) carry NA component columns and
// must keep margin_waterfall === null so current ratings never leak onto them.
const P2B_SNAPSHOT_CUTOFF_MS = Date.parse('2026-11-15T00:00:00Z');

const WATERFALL_CORE_KEYS = [
  'bottom_up',
  'rapm',
  'shot_fatigue',
  'embeddings',
  'home_court',
  'schedule',
] as const;

const ENTERING_FACTOR_KEYS = ['efg_pct', 'tov_pct', 'oreb_pct', 'fta_rate', 'ortg'] as const;

const XGBOOST_SHAP_FEATURES = new Set([
  'diff_roll_pts',
  'diff_roll_efg',
  'diff_roll_ts',
  'diff_roll_tovp',
  'diff_roll_oreb',
  'diff_roll_dreb',
  'diff_roll_ast',
  'diff_roll_stl',
  'diff_roll_blk',
  'diff_days_rest',
  'diff_fatigue_index',
  'diff_is_b2b',
  'style_similarity',
]);

/** Error function approximation (Abramowitz & Stegun 7.1.26, max error <= 1.5e-7). */
function erf(x: number): number {
  const sign = x < 0 ? -1 : 1;
  const ax = Math.abs(x);
  const t = 1 / (1 + 0.3275911 * ax);
  const y =
    1 -
    ((((1.061405429 * t - 1.453152027) * t + 1.421413741) * t - 0.284496736) * t +
      0.254829592) *
      t *
      Math.exp(-ax * ax);
  return sign * y;
}

function normalCdf(z: number): number {
  return 0.5 * (1 + erf(z / Math.SQRT2));
}

function formatIssues(issues: z.ZodIssue[], max = 6): string {
  return (
    issues
      .slice(0, max)
      .map((i) => `  • [${i.path.join('.')}] ${i.message} (${i.code})`)
      .join('\n') + (issues.length > max ? `\n  ... and ${issues.length - max} more` : '')
  );
}

function sumStat(players: PlayerBoxRow[], stat: keyof PlayerBoxRow): number {
  return players.reduce((acc, row) => acc + (row[stat] as number), 0);
}

function collectNonFiniteNumbers(val: unknown, trail = 'root', out: string[] = []): string[] {
  if (typeof val === 'number') {
    if (!Number.isFinite(val)) out.push(`${trail}=${String(val)}`);
    return out;
  }
  if (Array.isArray(val)) {
    for (let i = 0; i < val.length; i++) {
      collectNonFiniteNumbers(val[i], `${trail}[${i}]`, out);
    }
    return out;
  }
  if (val !== null && typeof val === 'object') {
    for (const [k, v] of Object.entries(val)) {
      collectNonFiniteNumbers(v, `${trail}.${k}`, out);
    }
  }
  return out;
}

function assertShootingDenomNulls(
  row: Pick<
    TeamBoxTotals | PlayerBoxRow,
    'fga' | 'fg_pct' | 'fg3a' | 'fg3_pct' | 'fta' | 'ft_pct' | 'efg_pct' | 'ts_pct'
  >,
  label: string,
  failures: string[],
  allowZeroEfgTs: boolean,
): void {
  const pctChecks: [string, number | null, number, number][] = [
    ['fg_pct', row.fg_pct, 0, 100],
    ['fg3_pct', row.fg3_pct, 0, 100],
    ['ft_pct', row.ft_pct, 0, 100],
  ];
  for (const [field, val, lo, hi] of pctChecks) {
    if (val !== null && (!Number.isFinite(val) || val < lo || val > hi)) {
      failures.push(`${label} ${field}=${val} outside [${lo}, ${hi}]`);
    }
  }

  for (const field of ['efg_pct', 'ts_pct'] as const) {
    const val = row[field];
    if (val === null) continue;
    const inRange = Number.isFinite(val) && val <= 150 && (allowZeroEfgTs ? val >= 0 : val > 0);
    if (!inRange) {
      failures.push(
        `${label} ${field}=${val} outside ${allowZeroEfgTs ? '[0, 150]' : '(0, 150]'}`,
      );
    }
  }

  if (row.fga === 0) {
    if (row.fg_pct !== null) failures.push(`${label} fga=0 requires fg_pct=null, got ${row.fg_pct}`);
    if (row.efg_pct !== null) failures.push(`${label} fga=0 requires efg_pct=null, got ${row.efg_pct}`);
  } else {
    if (row.fg_pct === null) failures.push(`${label} fga=${row.fga} > 0 had fg_pct=null`);
    if (row.efg_pct === null) failures.push(`${label} fga=${row.fga} > 0 had efg_pct=null`);
  }

  if (row.fg3a === 0 && row.fg3_pct !== null) {
    failures.push(`${label} fg3a=0 requires fg3_pct=null, got ${row.fg3_pct}`);
  } else if (row.fg3a > 0 && row.fg3_pct === null) {
    failures.push(`${label} fg3a=${row.fg3a} > 0 had fg3_pct=null`);
  }

  if (row.fta === 0 && row.ft_pct !== null) {
    failures.push(`${label} fta=0 requires ft_pct=null, got ${row.ft_pct}`);
  } else if (row.fta > 0 && row.ft_pct === null) {
    failures.push(`${label} fta=${row.fta} > 0 had ft_pct=null`);
  }

  if (row.fga === 0 && row.fta === 0) {
    if (row.ts_pct !== null) failures.push(`${label} fga=0 & fta=0 requires ts_pct=null, got ${row.ts_pct}`);
  } else if (row.ts_pct === null) {
    failures.push(`${label} fga=${row.fga}, fta=${row.fta} had ts_pct=null`);
  }
}

function assertWaterfallAndVeracity(
  label: string,
  ex: GameExplainabilityPayload,
  slateLogSource: string | null | undefined,
  // True only once the pipeline has graded the game from its box score. The
  // live-results refresh (tools/refresh_live_results.R) marks a game completed
  // from the final score alone, before any box score exists; the Brier and
  // log-loss components are written later, when prediction_accuracy_logger.R
  // grades it. Callers must not pass bare is_completed here.
  isGraded: boolean,
  failures: string[],
): { isPrimaryEnsemble: boolean; isLegacyLogged: boolean; hasWaterfall: boolean } {
  const isPrimaryEnsemble = ex.projection_basis === 'primary_ensemble';
  if (isPrimaryEnsemble) {
    if (ex.margin_waterfall === null) {
      failures.push(`${label}: primary_ensemble requires non-null margin_waterfall`);
    }
    if (ex.sigma_game === null || !Number.isFinite(ex.sigma_game) || ex.sigma_game <= 0) {
      failures.push(`${label}: primary_ensemble requires finite positive sigma_game, got ${ex.sigma_game}`);
    }
    if (ex.logged_forecast !== null) {
      failures.push(`${label}: primary_ensemble must have logged_forecast=null`);
    }
    if (slateLogSource !== null && slateLogSource !== undefined) {
      failures.push(`${label}: primary_ensemble must have null log_source, got ${slateLogSource}`);
    }
  }

  let isLegacyLogged = false;
  if (ex.logged_forecast !== null) {
    const lf = ex.logged_forecast;
    const ls = lf.log_source;
    if ((ls as string) === 'SEEDED_HINDSIGHT' || !ALLOWED_LOG_SOURCES.has(ls)) {
      failures.push(`${label}: invalid logged_forecast.log_source=${String(ls)}`);
    }
    if ((slateLogSource as string) === 'SEEDED_HINDSIGHT' || ls !== slateLogSource) {
      failures.push(`${label}: logged_forecast.log_source (${ls}) !== MatchupGame.log_source (${String(slateLogSource)})`);
    }

    const tsMs = Date.parse(lf.prediction_timestamp);
    if (!Number.isFinite(tsMs)) {
      failures.push(`${label}: unparseable logged_forecast.prediction_timestamp=${lf.prediction_timestamp}`);
    } else {
      isLegacyLogged =
        tsMs < P2B_SNAPSHOT_CUTOFF_MS ||
        ls === 'BACKTEST_PREWEEK' ||
        ls === 'BACKTEST_SEEDED';
      if (isLegacyLogged) {
        if (ex.margin_waterfall !== null) {
          failures.push(`${label}: legacy pre-P2-b logged row (${ls} @ ${lf.prediction_timestamp}) leaked non-null margin_waterfall`);
        }
        if (ex.sigma_game !== null) {
          failures.push(`${label}: legacy pre-P2-b logged row (${ls} @ ${lf.prediction_timestamp}) leaked non-null sigma_game`);
        }
      }
    }

    if (isGraded) {
      if (lf.brier_component === null || lf.log_loss_component === null) {
        failures.push(`${label}: graded logged game missing brier_component or log_loss_component`);
      }
    } else if (lf.brier_component !== null || lf.log_loss_component !== null) {
      failures.push(`${label}: ungraded logged game must have null brier_component & log_loss_component`);
    }
  } else if (slateLogSource !== null && slateLogSource !== undefined) {
    failures.push(`${label}: non-null log_source=${slateLogSource} requires non-null logged_forecast`);
  }

  const hasWaterfall = ex.margin_waterfall !== null;
  if (ex.margin_waterfall !== null) {
    const wf = ex.margin_waterfall;
    const seenKeys = new Set<string>();
    const roundingSteps = wf.filter((s) => s.key === 'rounding');

    for (const step of wf) {
      if (seenKeys.has(step.key)) {
        failures.push(`${label}: duplicate margin_waterfall step key "${step.key}"`);
      }
      seenKeys.add(step.key);
    }
    for (const coreKey of WATERFALL_CORE_KEYS) {
      if (!seenKeys.has(coreKey)) {
        failures.push(`${label}: margin_waterfall missing core step "${coreKey}"`);
      }
    }
    // schedule_context_available === false means travel data was missing: the schedule
    // step must say so and contribute nothing, never carry an invented number.
    const schedStep = wf.find((x) => x.key === 'schedule');
    if (ex.schedule_context_available === false) {
      if (!schedStep || schedStep.points !== 0 || schedStep.detail !== 'Travel data unavailable') {
        failures.push(`${label}: schedule_context_available=false requires a 0-point schedule step labelled "Travel data unavailable"`);
      }
    } else if (schedStep?.detail === 'Travel data unavailable') {
      failures.push(`${label}: "Travel data unavailable" schedule step requires schedule_context_available=false`);
    }
    for (const rs of roundingSteps) {
      if (Math.abs(rs.points) > 0.02) {
        failures.push(`${label}: margin_waterfall rounding step |${rs.points}| > 0.02`);
      }
    }

    if (ex.predicted_margin === null) {
      failures.push(`${label}: non-null margin_waterfall requires non-null predicted_margin`);
    } else {
      const stepSum = wf.reduce((acc, step) => acc + step.points, 0);
      if (Math.abs(stepSum - ex.predicted_margin) > 0.01) {
        failures.push(
          `${label}: margin_waterfall sum=${stepSum.toFixed(4)} deviates from predicted_margin=${ex.predicted_margin} by > 0.01`,
        );
      }
    }

    if (
      ex.sigma_game !== null &&
      ex.sigma_game > 0 &&
      ex.predicted_margin !== null &&
      ex.predicted_home_win_prob !== null
    ) {
      const cdfProb = normalCdf(ex.predicted_margin / ex.sigma_game);
      if (Math.abs(cdfProb - ex.predicted_home_win_prob) > 0.002) {
        failures.push(
          `${label}: normalCdf(${ex.predicted_margin}/${ex.sigma_game})=${cdfProb.toFixed(5)} vs predicted_home_win_prob=${ex.predicted_home_win_prob}`,
        );
      }
    }
  }

  return { isPrimaryEnsemble, isLegacyLogged, hasWaterfall };
}

function assertXgboostShap(
  label: string,
  shap: XgboostShapPayload,
  failures: string[],
): void {
  if (shap.away_prior_games_n < 1 || shap.home_prior_games_n < 1) {
    failures.push(
      `${label}: xgboost_shap requires prior_games_n >= 1 (away=${shap.away_prior_games_n}, home=${shap.home_prior_games_n})`,
    );
  }
  if (shap.factors.length !== 13) {
    failures.push(`${label}: xgboost_shap.factors length=${shap.factors.length}, expected 13`);
    return;
  }

  const seenFeatures = new Set<string>();
  let shapSum = 0;
  for (let i = 0; i < shap.factors.length; i++) {
    const f = shap.factors[i];
    if (!XGBOOST_SHAP_FEATURES.has(f.feature)) {
      failures.push(`${label}: unrecognized xgboost_shap feature "${f.feature}"`);
    }
    seenFeatures.add(f.feature);
    shapSum += f.shap_log_odds;

    if (i > 0) {
      const prevAbs = Math.abs(shap.factors[i - 1].shap_log_odds);
      const curAbs = Math.abs(f.shap_log_odds);
      if (curAbs > prevAbs + 1e-12) {
        failures.push(
          `${label}: xgboost_shap.factors not sorted descending by |shap_log_odds| at index ${i} (${curAbs} > ${prevAbs})`,
        );
      }
    }
  }
  if (seenFeatures.size !== 13) {
    failures.push(`${label}: xgboost_shap.factors has ${seenFeatures.size} unique features, expected 13`);
  }

  const additivityErr = Math.abs((shap.base_value_log_odds + shapSum) - shap.total_log_odds);
  if (additivityErr > 0.002) {
    failures.push(`${label}: xgboost_shap additivity error=${additivityErr.toFixed(6)} > 0.002`);
  }

  const logisticProb = 1 / (1 + Math.exp(-shap.total_log_odds));
  const probErr = Math.abs(logisticProb - shap.predicted_home_win_prob);
  if (probErr > 0.001) {
    failures.push(
      `${label}: sigmoid(total_log_odds)=${logisticProb.toFixed(5)} vs predicted_home_win_prob=${shap.predicted_home_win_prob} (err=${probErr.toFixed(5)} > 0.001)`,
    );
  }
}

function assertEnteringBaselines(
  label: string,
  baselines: EnteringBaseline[] | null,
  isCompleted: boolean,
  awayAbbr: string,
  homeAbbr: string,
  efficiencyFactors: EfficiencyFactorItem[] | null,
  failures: string[],
): boolean {
  if (!isCompleted) {
    if (baselines !== null) {
      failures.push(`${label}: pending game must have entering_baselines=null`);
    }
    return false;
  }
  if (baselines === null) return false;

  if (baselines.length !== 2) {
    failures.push(`${label}: entering_baselines length=${baselines.length}, expected 2`);
    return true;
  }
  if (baselines[0].teamAbbr !== awayAbbr || baselines[1].teamAbbr !== homeAbbr) {
    failures.push(
      `${label}: entering_baselines order=[${baselines[0].teamAbbr}, ${baselines[1].teamAbbr}], expected [${awayAbbr}, ${homeAbbr}]`,
    );
  }

  const efByKey = efficiencyFactors
    ? new Map(efficiencyFactors.map((item) => [item.key, item]))
    : null;

  for (const [idx, side] of baselines.entries()) {
    if (side.prior_games_n < 1) {
      failures.push(`${label}.${side.teamAbbr}: prior_games_n=${side.prior_games_n} must be >= 1`);
    }
    const factorByKey = new Map(side.factors.map((f) => [f.key, f]));
    if (side.factors.length !== ENTERING_FACTOR_KEYS.length) {
      failures.push(`${label}.${side.teamAbbr}: entering_baselines factor count=${side.factors.length}, expected 5`);
    }
    for (const key of ENTERING_FACTOR_KEYS) {
      const f = factorByKey.get(key);
      if (!f) {
        failures.push(`${label}.${side.teamAbbr}: entering_baselines missing factor "${key}"`);
        continue;
      }
      if (f.entering !== null && f.realized !== null) {
        const expectedDiff = Math.round((f.realized - f.entering) * 10) / 10;
        if (f.difference === null || Math.abs(f.difference - expectedDiff) > 0.01) {
          failures.push(
            `${label}.${side.teamAbbr}.${key}: difference=${String(f.difference)} vs round(realized-entering, 1)=${expectedDiff}`,
          );
        }
      }
      if (efByKey) {
        const efItem = efByKey.get(key);
        const expectedRealized = idx === 0 ? efItem?.away_value : efItem?.home_value;
        if (f.realized !== expectedRealized) {
          failures.push(
            `${label}.${side.teamAbbr}.${key}: entering_baselines.realized=${String(f.realized)} !== efficiency_factors=${String(expectedRealized)}`,
          );
        }
      }
    }
  }

  return true;
}

describe('Game detail dataset contracts (v3 §6 item 6)', () => {
  const matchups = readJsonFile<MatchupsDataset>('matchups_slates.json');
  const rawSlates = fs.readFileSync(path.join(DATA_DIR, 'matchups_slates.json'), 'utf-8');
  const gameIds = listGameDetailIds();
  const gameById = new Map(matchups.matchups.map((g) => [g.game_id, g]));
  const loadedGames: { gameId: string; raw: string; envelope: GameDetailEnvelope }[] = gameIds.map(
    (gameId) => ({
      gameId,
      raw: fs.readFileSync(path.join(GAMES_DIR, `${gameId}.json`), 'utf-8'),
      envelope: readGameDetailFile(gameId),
    }),
  );
  const detailById = new Map(loadedGames.map((g) => [g.gameId, g.envelope]));
  const explIds = listExplainabilityIds();
  const loadedExpl: { gameId: string; raw: string; envelope: GameExplainabilityEnvelope }[] = explIds.map(
    (gameId) => {
      const raw = fs.readFileSync(path.join(EXPLAINABILITY_DIR, `${gameId}.json`), 'utf-8');
      return { gameId, raw, envelope: JSON.parse(raw) as GameExplainabilityEnvelope };
    },
  );
  const explById = new Map(loadedExpl.map((e) => [e.gameId, e.envelope]));

  // The one attribution source of a MatchupGame row: games/<id>.json when it has a
  // detail file, explainability/<id>.json otherwise. Null when the row has neither.
  function attributionFor(g: MatchupGame): { label: string; ex: GameExplainabilityPayload | null } | null {
    if (g.has_game_detail) {
      const detail = detailById.get(g.game_id);
      return detail ? { label: `games/${g.game_id}.json`, ex: detail.data.explainability } : null;
    }
    if (g.has_explainability) {
      const expl = explById.get(g.game_id);
      return expl ? { label: `explainability/${g.game_id}.json`, ex: expl.data } : null;
    }
    return null;
  }

  it('1. envelope & strict schema parity: every games/<game_id>.json satisfies GameDetailEnvelope without predictedWinProb', () => {
    expect(fs.existsSync(GAMES_DIR), `Missing games directory: ${GAMES_DIR}`).toBe(true);
    expect(loadedGames.length, 'Expected at least one game detail file').toBeGreaterThan(0);

    const schemaFailures: string[] = [];
    const metadataFailures: string[] = [];

    for (const { gameId, raw, envelope } of loadedGames) {
      expect(raw).not.toMatch(/:\s*NaN\b/);
      expect(raw).not.toMatch(/:\s*-?Infinity\b/);
      expect(raw).not.toMatch(/:\s*"NA"/);

      const parsed = GameDetailEnvelopeSchema.safeParse(envelope);
      if (!parsed.success) {
        schemaFailures.push(`games/${gameId}.json:\n${formatIssues(parsed.error.issues)}`);
        continue;
      }

      const d = envelope.data;
      if (envelope.schema_version !== '1.0') metadataFailures.push(`${gameId}: schema_version=${envelope.schema_version}`);
      if (envelope.endpoint !== 'game_detail') metadataFailures.push(`${gameId}: endpoint=${envelope.endpoint}`);
      if (envelope.sport !== 'nba') metadataFailures.push(`${gameId}: sport=${envelope.sport}`);
      if (typeof envelope.season !== 'number' || envelope.season !== matchups.season) {
        metadataFailures.push(`${gameId}: season=${envelope.season} vs ${matchups.season}`);
      }
      if (!envelope.season_label || envelope.season_label !== matchups.season_label) {
        metadataFailures.push(`${gameId}: season_label=${envelope.season_label} vs ${matchups.season_label}`);
      }
      if (!envelope.generated_at) metadataFailures.push(`${gameId}: empty generated_at`);
      if (d.game_flow !== null) {
        if (!d.has_box_score) metadataFailures.push(`${gameId}: game_flow present without a box score`);
        for (const f of gameFlowInvariantFailures(d.game_flow, d.home_team.score, d.away_team.score)) {
          metadataFailures.push(`${gameId}: game_flow ${f}`);
        }
      }
      if ('predictedWinProb' in d.away_team || 'predictedWinProb' in d.home_team) {
        metadataFailures.push(`${gameId}: GameTeamSummary must not carry predictedWinProb`);
      }
      if (d.game_id !== gameId) {
        metadataFailures.push(`${gameId}: payload game_id=${d.game_id} disagrees with filename`);
      }

      const slateGame = gameById.get(gameId);
      if (slateGame) {
        if (d.slate !== slateGame.slate) metadataFailures.push(`${gameId}: slate ${d.slate} vs ${slateGame.slate}`);
        if (d.game_date !== slateGame.game_date) {
          metadataFailures.push(`${gameId}: game_date ${d.game_date} vs ${slateGame.game_date}`);
        }
        if (d.away_team.teamAbbr !== slateGame.away_team) {
          metadataFailures.push(`${gameId}: away_team ${d.away_team.teamAbbr} vs ${slateGame.away_team}`);
        }
        if (d.home_team.teamAbbr !== slateGame.home_team) {
          metadataFailures.push(`${gameId}: home_team ${d.home_team.teamAbbr} vs ${slateGame.home_team}`);
        }
        if (d.away_team.score !== slateGame.away_score || d.home_team.score !== slateGame.home_score) {
          metadataFailures.push(`${gameId}: team score disagrees with matchups_slates.json`);
        }
      }
    }

    expect(schemaFailures, schemaFailures.slice(0, 5).join('\n')).toEqual([]);
    expect(metadataFailures, metadataFailures.slice(0, 10).join('\n')).toEqual([]);
  });

  it('2. file bijection: has_game_detail === true iff games/<game_id>.json exists, and unplayed games have no box score or detail', () => {
    const flaggedIds = new Set(
      matchups.matchups.filter((g) => g.has_game_detail === true).map((g) => g.game_id),
    );
    const diskIds = new Set(gameIds);

    const missingOnDisk = [...flaggedIds].filter((id) => !diskIds.has(id));
    const orphanOnDisk = [...diskIds].filter((id) => !flaggedIds.has(id));

    expect(missingOnDisk, `Games with has_game_detail=true missing files: ${missingOnDisk.join(', ')}`).toEqual([]);
    expect(orphanOnDisk, `Orphan files in public/data/games/: ${orphanOnDisk.join(', ')}`).toEqual([]);

    const flagViolations: string[] = [];
    for (const g of matchups.matchups) {
      if (!g.is_completed) {
        if (g.has_box_score !== false || g.has_game_detail !== false) {
          flagViolations.push(
            `${g.game_id}: is_completed=false requires has_box_score=false & has_game_detail=false`,
          );
        }
      }
      if (g.has_game_detail && (!g.is_completed || !g.has_box_score)) {
        flagViolations.push(`${g.game_id}: has_game_detail=true requires is_completed & has_box_score`);
      }
    }
    expect(flagViolations, flagViolations.slice(0, 10).join('\n')).toEqual([]);
  });

  it('3. box score presence invariant: box_score, efficiency_factors, and context_splits are non-null iff has_box_score === true', () => {
    const violations: string[] = [];
    for (const { gameId, envelope } of loadedGames) {
      const d = envelope.data;
      if ((d.box_score !== null) !== d.has_box_score) {
        violations.push(`${gameId}: box_score nullability disagrees with has_box_score=${d.has_box_score}`);
      }
      if ((d.efficiency_factors !== null) !== d.has_box_score) {
        violations.push(`${gameId}: efficiency_factors nullability disagrees with has_box_score=${d.has_box_score}`);
      }
      if ((d.context_splits !== null) !== d.has_box_score) {
        violations.push(`${gameId}: context_splits nullability disagrees with has_box_score=${d.has_box_score}`);
      }
    }
    expect(violations, violations.join('\n')).toEqual([]);
  });

  it('4. numeric sanity & zero-denominator nulls across team totals, efficiency factors, and player box rows', () => {
    const failures: string[] = [];

    for (const { gameId, envelope } of loadedGames) {
      const nonFinite = collectNonFiniteNumbers(envelope, gameId);
      if (nonFinite.length > 0) {
        failures.push(...nonFinite);
        continue;
      }

      const d = envelope.data;
      if (!d.has_box_score || !d.box_score || !d.efficiency_factors) continue;

      for (const side of ['away', 'home'] as const) {
        const totals = d.box_score[`${side}_totals`];
        const players = d.box_score[`${side}_players`];

        assertShootingDenomNulls(totals, `${gameId}.${side}_totals`, failures, false);

        for (const rateKey of ['ortg', 'drtg', 'pace', 'possessions_est'] as const) {
          const val = totals[rateKey];
          if (val !== null && val <= 0) {
            failures.push(`${gameId}.${side}_totals.${rateKey}=${val} must be > 0`);
          }
        }

        for (const p of players) {
          assertShootingDenomNulls(
            p,
            `${gameId}.${side}_players[${p.playerName}]`,
            failures,
            true,
          );
        }
      }

      for (const ef of d.efficiency_factors) {
        for (const side of ['away_value', 'home_value'] as const) {
          const val = ef[side];
          if (val === null) continue;
          if (ef.key === 'tov_pct' || ef.key === 'oreb_pct') {
            if (val < 0 || val > 100) failures.push(`${gameId}.${ef.key}.${side}=${val} outside [0, 100]`);
          } else if (ef.key === 'efg_pct' || ef.key === 'ts_pct') {
            if (val <= 0 || val > 150) failures.push(`${gameId}.${ef.key}.${side}=${val} outside (0, 150]`);
          } else if (ef.key === 'ortg' || ef.key === 'drtg' || ef.key === 'pace') {
            if (val <= 0) failures.push(`${gameId}.${ef.key}.${side}=${val} must be > 0`);
          } else if (ef.key === 'fta_rate') {
            if (val < 0) failures.push(`${gameId}.${ef.key}.${side}=${val} must be >= 0`);
          }
        }
      }
    }

    expect(failures, failures.slice(0, 10).join('\n')).toEqual([]);
  });

  it('5. exact counting-stat conservation: sum(active_players) === team_totals (and points === team.score)', () => {
    const mismatches: string[] = [];

    for (const { gameId, envelope } of loadedGames) {
      const d = envelope.data;
      if (!d.has_box_score || !d.box_score) continue;

      for (const side of ['away', 'home'] as const) {
        const team = d[`${side}_team`];
        const totals = d.box_score[`${side}_totals`];
        const players = d.box_score[`${side}_players`];
        const inactive = d.box_score[`${side}_inactive`];

        if (totals.points !== team.score) {
          mismatches.push(`${gameId}.${side}: totals.points=${totals.points} vs team.score=${team.score}`);
        }

        for (const stat of EXACT_COUNTING_STATS) {
          const playerSum = sumStat(players, stat);
          if (playerSum !== totals[stat]) {
            mismatches.push(
              `${gameId}.${side}.${stat}: sum(active_players)=${playerSum} vs totals=${totals[stat]}`,
            );
          }
        }

        // Active players list must be disjoint from inactive list and exclude 0-min/0-all rows.
        const inactiveIds = new Set(inactive.map((p) => p.playerId));
        for (const p of players) {
          if (inactiveIds.has(p.playerId)) {
            mismatches.push(`${gameId}.${side}: playerId ${p.playerId} appears in both active and inactive`);
          }
          const zeroCounting =
            p.points === 0 &&
            p.reb === 0 &&
            p.oreb === 0 &&
            p.dreb === 0 &&
            p.ast === 0 &&
            p.stl === 0 &&
            p.blk === 0 &&
            p.tov === 0 &&
            p.pf === 0 &&
            p.fgm === 0 &&
            p.fga === 0 &&
            p.fg3m === 0 &&
            p.fg3a === 0 &&
            p.ftm === 0 &&
            p.fta === 0;
          if (p.minutes === 0 && zeroCounting) {
            mismatches.push(`${gameId}.${side}: inactive 0-min/0-stat row ${p.playerName} in active list`);
          }
        }

        const benchSplit = d.context_splits?.find((s) => s.key === 'bench_points');
        if (benchSplit) {
          const benchSum = players.filter((p) => !p.starter).reduce((acc, p) => acc + p.points, 0);
          const expectedBench = side === 'away' ? benchSplit.away_value : benchSplit.home_value;
          if (benchSum !== expectedBench) {
            mismatches.push(`${gameId}.${side}: bench_points=${expectedBench} vs sum(!starter)=${benchSum}`);
          }
        }
      }
    }

    expect(mismatches, mismatches.slice(0, 10).join('\n')).toEqual([]);
  });

  it('6. rebound feed tolerance (±1 with diagnostic output): |sum(active_players) - team_totals| <= 1 for oreb, dreb, reb', () => {
    const outOfTolerance: string[] = [];
    const diffs: string[] = [];

    for (const { gameId, envelope } of loadedGames) {
      const d = envelope.data;
      if (!d.has_box_score || !d.box_score) continue;

      for (const side of ['away', 'home'] as const) {
        const totals = d.box_score[`${side}_totals`];
        const players = d.box_score[`${side}_players`];

        for (const stat of REBOUND_STATS) {
          const playerSum = sumStat(players, stat);
          const diff = playerSum - totals[stat];
          if (diff !== 0) {
            const msg = `${gameId} (${side} ${d[`${side}_team`].teamAbbr}) ${stat}: players=${playerSum} vs team=${totals[stat]} (diff=${diff > 0 ? `+${diff}` : diff})`;
            diffs.push(msg);
            if (Math.abs(diff) > 1) {
              outOfTolerance.push(msg);
            }
          }
        }
      }
    }

    if (diffs.length > 0) {
      console.warn(
        `[game_detail.contract] Observed ${diffs.length} rebound feed ±1 discrepancy(ies) across ${loadedGames.length} games:\n  - ${diffs.join('\n  - ')}`,
      );
    }

    expect(outOfTolerance, outOfTolerance.join('\n')).toEqual([]);
  });

  it('7. orthogonal efficiency symmetry: away_totals.drtg === home_totals.ortg and home_totals.drtg === away_totals.ortg, matching efficiency_factors', () => {
    const failures: string[] = [];

    for (const { gameId, envelope } of loadedGames) {
      const d = envelope.data;
      if (!d.has_box_score || !d.box_score || !d.efficiency_factors) continue;

      const { away_totals: away, home_totals: home } = d.box_score;
      if (away.drtg !== home.ortg) {
        failures.push(`${gameId}: away_totals.drtg=${away.drtg} !== home_totals.ortg=${home.ortg}`);
      }
      if (home.drtg !== away.ortg) {
        failures.push(`${gameId}: home_totals.drtg=${home.drtg} !== away_totals.ortg=${away.ortg}`);
      }

      const factorByKey = new Map(d.efficiency_factors.map((f) => [f.key, f]));
      for (const key of ['efg_pct', 'ts_pct', 'ortg', 'drtg', 'pace'] as const) {
        const item = factorByKey.get(key);
        if (!item) {
          failures.push(`${gameId}: efficiency_factors missing ${key}`);
          continue;
        }
        if (item.away_value !== away[key]) {
          failures.push(`${gameId}: efficiency_factors.${key}.away_value=${item.away_value} !== away_totals.${key}=${away[key]}`);
        }
        if (item.home_value !== home[key]) {
          failures.push(`${gameId}: efficiency_factors.${key}.home_value=${item.home_value} !== home_totals.${key}=${home[key]}`);
        }
      }
      const paceFactor = factorByKey.get('pace');
      if (paceFactor && paceFactor.away_value !== paceFactor.home_value) {
        failures.push(`${gameId}: pace away (${paceFactor.away_value}) !== home (${paceFactor.home_value})`);
      }
    }

    expect(failures, failures.slice(0, 10).join('\n')).toEqual([]);
  });

  it('8. zero-betting compliance: no forbidden betting terms appear in games/*.json, explainability/*.json or matchups_slates.json', () => {
    const hits: string[] = [];
    for (const { gameId, raw } of loadedGames) {
      const betMatch = raw.match(FORBIDDEN_BETTING_RE);
      if (betMatch) {
        hits.push(`${gameId}: matched forbidden betting term "${betMatch[0]}"`);
      }
    }
    for (const { gameId, raw } of loadedExpl) {
      const betMatch = raw.match(FORBIDDEN_BETTING_RE);
      if (betMatch) {
        hits.push(`explainability/${gameId}.json: matched forbidden betting term "${betMatch[0]}"`);
      }
    }
    const slatesBetMatch = rawSlates.match(FORBIDDEN_BETTING_RE);
    if (slatesBetMatch) {
      hits.push(`matchups_slates.json: matched forbidden betting term "${slatesBetMatch[0]}"`);
    }
    expect(hits, hits.slice(0, 10).join('\n')).toEqual([]);
  });

  it('9. Phase 2 presence & single attribution source (P2-c): every projected game has exactly one attribution source (games/<id>.json or explainability/<id>.json), it passes the schema, and the row scalars match it', () => {
    // Issue #147: attribution is no longer inline in matchups_slates.json. Each game's
    // attribution lives in exactly one file, so the old "inline deep-equals file" parity
    // check is replaced by "one source per game, never both, never neither".
    const isPreliminary = (env: GameDetailEnvelope | undefined): boolean =>
      typeof env?.source === 'string' && env.source.endsWith('_preliminary');

    const failures: string[] = [];
    let detailExplCount = 0;
    let preliminaryCount = 0;
    let projectedSourceCount = 0;

    for (const { gameId, envelope } of loadedGames) {
      const ex = envelope.data.explainability;
      if (ex === null) {
        if (isPreliminary(envelope)) {
          preliminaryCount++;
          continue;
        }
        failures.push(`games/${gameId}.json: expected non-null explainability`);
        continue;
      }
      detailExplCount++;
    }

    for (const g of matchups.matchups) {
      if ('explainability' in g) {
        failures.push(`matchups[${g.game_id}]: row still carries inline explainability`);
      }
      if (!g.has_projection) continue;

      const detailEnv = detailById.get(g.game_id);
      const inDetail = g.has_game_detail === true && detailEnv !== undefined;
      const inDetailWithExpl = inDetail && detailEnv.data.explainability !== null;
      const inExpl = explById.has(g.game_id);
      if (inDetailWithExpl && inExpl) {
        failures.push(
          `matchups[${g.game_id}]: attribution in both games/${g.game_id}.json and explainability/${g.game_id}.json`,
        );
        continue;
      }
      if (!inDetailWithExpl && !inExpl) {
        if (inDetail && isPreliminary(detailEnv)) {
          // Nightly close-out (#372) may skip attribution when pregame inputs are not committed.
          projectedSourceCount++;
          continue;
        }
        failures.push(
          `matchups[${g.game_id}]: projected game has no attribution source (has_game_detail=${String(g.has_game_detail)}, has_explainability=${String(g.has_explainability)})`,
        );
        continue;
      }

      const label = inDetailWithExpl ? `games/${g.game_id}.json` : `explainability/${g.game_id}.json`;
      const ex = inDetailWithExpl ? detailEnv!.data.explainability : explById.get(g.game_id)!.data;
      if (ex === null || ex === undefined) {
        failures.push(`${label}: projected game has null explainability`);
        continue;
      }
      const parsed = GameExplainabilityPayloadSchema.safeParse(ex);
      if (!parsed.success) {
        failures.push(`${label} explainability:\n${formatIssues(parsed.error.issues)}`);
        continue;
      }
      projectedSourceCount++;

      if (g.projection_basis !== 'team_rating_differential') {
        if (ex.projection_basis !== g.projection_basis) {
          failures.push(`matchups[${g.game_id}]: ${label} projection_basis=${String(ex.projection_basis)} !== ${String(g.projection_basis)}`);
        }
        if (ex.predicted_margin !== g.predicted_margin) {
          failures.push(`matchups[${g.game_id}]: ${label} predicted_margin=${String(ex.predicted_margin)} !== ${String(g.predicted_margin)}`);
        }
        if (ex.predicted_home_win_prob !== g.predicted_home_win_prob) {
          failures.push(`matchups[${g.game_id}]: ${label} predicted_home_win_prob=${String(ex.predicted_home_win_prob)} !== ${String(g.predicted_home_win_prob)}`);
        }
      }
    }

    // Every mismatch is reported, not only the first (2026-11-16: five games disagreed
    // and the log named one).
    expect(failures, `${failures.length} failure(s):\n${failures.join('\n')}`).toEqual([]);
    expect(detailExplCount + preliminaryCount).toBe(loadedGames.length);
    expect(projectedSourceCount).toBe(matchups.games_with_projection);
  });

  it('10. waterfall veracity & Normal CDF invariants across games/*.json and each row\'s attribution source', () => {
    const isPreliminary = (env: GameDetailEnvelope | undefined): boolean =>
      typeof env?.source === 'string' && env.source.endsWith('_preliminary');
    const failures: string[] = [];
    let primaryEnsembleCount = 0;
    let waterfallCount = 0;
    let legacyLoggedCount = 0;

    for (const { gameId, envelope } of loadedGames) {
      const d = envelope.data;
      if (!d.explainability) {
        if (isPreliminary(envelope)) continue;
        failures.push(`games/${gameId}.json: null explainability`);
        continue;
      }
      const slateGame = gameById.get(gameId);
      assertWaterfallAndVeracity(
        `games/${gameId}.json`,
        d.explainability,
        slateGame?.log_source ?? null,
        d.is_completed && !isPreliminary(envelope),
        failures,
      );
    }

    for (const g of matchups.matchups) {
      const detailEnv = detailById.get(g.game_id);
      const src = attributionFor(g);
      if (!src || !src.ex) {
        if (isPreliminary(detailEnv)) continue;
        failures.push(`matchups[${g.game_id}]: no attribution source with non-null explainability`);
        continue;
      }
      const stats = assertWaterfallAndVeracity(
        `matchups[${g.game_id}] via ${src.label}`,
        src.ex,
        g.log_source ?? null,
        // Graded = completed AND morning-finalized box score in. A row the
        // live-results refresh completed (no box score yet, or nightly preliminary)
        // is graded by prediction_accuracy_logger.R in the morning run.
        g.is_completed && g.has_box_score === true && !isPreliminary(detailEnv),
        failures,
      );
      if (stats.isPrimaryEnsemble) primaryEnsembleCount++;
      if (stats.hasWaterfall) waterfallCount++;
      if (stats.isLegacyLogged) legacyLoggedCount++;
    }

    expect(failures, `${failures.length} failure(s):\n${failures.join('\n')}`).toEqual([]);
    expect(primaryEnsembleCount).toBeGreaterThan(0);
    expect(waterfallCount).toBeGreaterThan(0);
    expect(legacyLoggedCount).toBeGreaterThanOrEqual(219);
  });

  it('11. secondary diagnostic xgboost_shap invariants & 0-prior-history null guard', () => {
    const failures: string[] = [];
    let detailShapScoredCount = 0;
    let detailShapNullCount = 0;
    let slateShapScoredCount = 0;
    let slateShapNullCount = 0;

    // Index completed game dates per team so we can enforce that 0-prior-history
    // games strictly have xgboost_shap === null (no causal leakage / synthetic backfill).
    const completedDatesByTeam = new Map<string, string[]>();
    for (const g of matchups.matchups) {
      if (!g.is_completed) continue;
      for (const team of [g.away_team, g.home_team]) {
        const dates = completedDatesByTeam.get(team);
        if (dates) dates.push(g.game_date);
        else completedDatesByTeam.set(team, [g.game_date]);
      }
    }

    for (const { gameId, envelope } of loadedGames) {
      const shap = envelope.data.explainability?.xgboost_shap ?? null;
      if (shap === null) {
        detailShapNullCount++;
      } else {
        detailShapScoredCount++;
        assertXgboostShap(`games/${gameId}.json`, shap, failures);
      }
    }

    for (const g of matchups.matchups) {
      const awayPrior = (completedDatesByTeam.get(g.away_team) ?? []).filter((d) => d < g.game_date).length;
      const homePrior = (completedDatesByTeam.get(g.home_team) ?? []).filter((d) => d < g.game_date).length;
      const hasZeroPrior = awayPrior === 0 || homePrior === 0;
      const src = attributionFor(g);
      const shap = src?.ex?.xgboost_shap ?? null;
      const label = `matchups[${g.game_id}] via ${src?.label ?? '<no source>'}`;

      if (shap === null) {
        slateShapNullCount++;
      } else {
        slateShapScoredCount++;
        if (hasZeroPrior) {
          failures.push(
            `${label} (${g.game_date} ${g.away_team}@${g.home_team}): 0-prior-history game (away=${awayPrior}, home=${homePrior}) must have xgboost_shap=null`,
          );
        }
        assertXgboostShap(label, shap, failures);
      }
    }

    expect(failures, `${failures.length} failure(s):\n${failures.join('\n')}`).toEqual([]);
    expect(detailShapNullCount).toBeGreaterThanOrEqual(1);
    expect(detailShapScoredCount).toBeGreaterThan(0);
    expect(slateShapNullCount).toBeGreaterThanOrEqual(1);
    expect(slateShapScoredCount).toBeGreaterThan(0);
    // Counts are derived from the data: the schedule grows in-season as the
    // league fills in dates, so every game is either scored or null, never lost.
    expect(detailShapScoredCount + detailShapNullCount).toBe(loadedGames.length);
    expect(slateShapScoredCount + slateShapNullCount).toBe(matchups.matchups.length);
    expect(matchups.matchups).toHaveLength(matchups.total_games);
  });

  it('12. entering_baselines pooled factor invariants across games/*.json and each row\'s attribution source', () => {
    const failures: string[] = [];
    let detailEbCount = 0;
    let slateEbCount = 0;

    for (const { gameId, envelope } of loadedGames) {
      const d = envelope.data;
      const hasEb = assertEnteringBaselines(
        `games/${gameId}.json`,
        d.explainability?.entering_baselines ?? null,
        d.is_completed,
        d.away_team.teamAbbr,
        d.home_team.teamAbbr,
        d.efficiency_factors,
        failures,
      );
      if (hasEb) detailEbCount++;
    }

    for (const g of matchups.matchups) {
      const src = attributionFor(g);
      const hasEb = assertEnteringBaselines(
        `matchups[${g.game_id}] via ${src?.label ?? '<no source>'}`,
        src?.ex?.entering_baselines ?? null,
        g.is_completed,
        g.away_team,
        g.home_team,
        null,
        failures,
      );
      if (hasEb) slateEbCount++;
    }

    expect(failures, `${failures.length} failure(s):\n${failures.join('\n')}`).toEqual([]);
    expect(detailEbCount).toBeGreaterThanOrEqual(172);
    expect(slateEbCount).toBeGreaterThanOrEqual(172);
  });

  it('13. attribution file bijection (issue #147): has_explainability === true iff explainability/<game_id>.json exists, never alongside a detail file, no orphans, every file passes GameExplainabilityEnvelope', () => {
    const failures: string[] = [];
    const flaggedIds = new Set(
      matchups.matchups.filter((g) => g.has_explainability === true).map((g) => g.game_id),
    );
    const diskIds = new Set(explIds);

    expect(fs.existsSync(EXPLAINABILITY_DIR), `Missing explainability directory: ${EXPLAINABILITY_DIR}`).toBe(true);

    for (const id of flaggedIds) {
      if (!diskIds.has(id)) failures.push(`matchups[${id}]: has_explainability=true but explainability/${id}.json is missing`);
    }
    for (const id of diskIds) {
      if (!flaggedIds.has(id)) failures.push(`explainability/${id}.json: orphan (no row with has_explainability=true)`);
      if (!gameById.has(id)) failures.push(`explainability/${id}.json: game_id not in matchups_slates.json`);
    }
    for (const g of matchups.matchups) {
      if (typeof g.has_explainability !== 'boolean') {
        failures.push(`matchups[${g.game_id}]: has_explainability must be a boolean, got ${String(g.has_explainability)}`);
      }
      if (g.has_explainability && g.has_game_detail) {
        failures.push(`matchups[${g.game_id}]: has_explainability and has_game_detail are both true`);
      }
      if (g.has_game_detail && diskIds.has(g.game_id)) {
        failures.push(`explainability/${g.game_id}.json: must be removed once games/${g.game_id}.json exists`);
      }
    }

    for (const { gameId, raw, envelope } of loadedExpl) {
      if (/:\s*NaN\b/.test(raw) || /:\s*-?Infinity\b/.test(raw) || /:\s*"NA"/.test(raw)) {
        failures.push(`explainability/${gameId}.json: contains NaN, Infinity or "NA"`);
      }
      const parsed = GameExplainabilityEnvelopeSchema.safeParse(envelope);
      if (!parsed.success) {
        failures.push(`explainability/${gameId}.json:\n${formatIssues(parsed.error.issues)}`);
        continue;
      }
      if (envelope.game_id !== gameId) {
        failures.push(`explainability/${gameId}.json: game_id=${envelope.game_id} disagrees with filename`);
      }
    }

    expect(failures, `${failures.length} failure(s):\n${failures.join('\n')}`).toEqual([]);
    expect(diskIds.size).toBe(flaggedIds.size);
  });
});

describe('game_flow shape (play-by-play score timeline)', () => {
  // Real output of build_game_flow() for game 401909299 (ATL 117 at CHI 125, one OT).
  const fixture = JSON.parse(
    fs.readFileSync(path.join(__dirname, '..', 'fixtures', 'game_flow_401909299.json'), 'utf-8'),
  ) as GameFlowPayload;

  it('accepts null and a filled game_flow', () => {
    expect(GameFlowPayloadSchema.nullable().safeParse(null).success).toBe(true);
    const parsed = GameFlowPayloadSchema.safeParse(fixture);
    expect(parsed.success, parsed.success ? '' : formatIssues(parsed.error.issues)).toBe(true);
    expect(gameFlowInvariantFailures(fixture, 125, 117)).toEqual([]);
  });

  it('rejects malformed game_flow payloads', () => {
    expect(GameFlowPayloadSchema.safeParse({ ...fixture, timeline: [{ ...fixture.timeline[0], extra: 1 }] }).success).toBe(false);
    expect(GameFlowPayloadSchema.safeParse({ ...fixture, lead_changes: -1 }).success).toBe(false);
    expect(gameFlowInvariantFailures(fixture, 127, 117).length).toBeGreaterThan(0);
    const badMargin = { ...fixture, timeline: fixture.timeline.map((p, i) => (i === 3 ? { ...p, margin: p.margin + 1 } : p)) };
    expect(gameFlowInvariantFailures(badMargin, 125, 117).length).toBeGreaterThan(0);
  });
});
