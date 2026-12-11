/**
 * Types for web/public/data/matchups_slates.json, produced by
 * build_matchups_dataset.R at the repo root.
 *
 * SEASON SCOPE: the dataset covers EXACTLY ONE NBA season — the one named by
 * `season_label` (e.g. '2026-2027'). `season` is that season in hoopR's end-year
 * numbering (2027 === the 2026-2027 season), which is NOT config.R's
 * CURRENT_SEASON convention and is NOT the accuracy log's `season` column (the
 * log labels two different seasons 2026, so it cannot scope anything). The
 * spine is `schedule_source` — the full hoopR schedule for that one season —
 * so week indices are contiguous from 1 and no game from any other season can
 * appear. See the SEASON SCOPE block in build_matchups_dataset.R.
 *
 * GRADING STATE: a game is graded only once the accuracy log has RESOLVED it
 * and a real box score exists. Early in a season that legitimately means zero
 * graded games, recorded explicitly as `graded_games_available: false` /
 * `grading_state: 'no_games_graded_yet'`, with `accuracy_pct: null` on every
 * week. Consumers must render a "not yet graded" state from this, never 0/0,
 * NaN% or a misleading 0%.
 *
 * DESIGN DECISION 1 - SLATE GRANULARITY: week-of-season buckets, not per-day
 * slates. `slate` is a 1-based index of fixed 7-day windows measured from the
 * season's first game date (see build_matchups_dataset.R). The NBA plays daily,
 * so per-day slates would mean ~170 ribbon entries and an ~8-game sample behind
 * each "X / Y correct (Z%)" accuracy figure; week buckets keep the ribbon
 * navigable and the accuracy stat stable, and match issue #16's week language.
 * This is the only granularity in the dataset or the UI.
 *
 * DESIGN DECISION 2 - TWO PROJECTION BASES, NEVER MIXED. Projections on this
 * page come from TWO DIFFERENT MODELS, and `projection_basis` always says
 * which. They are not interchangeable: do not average them, do not rank or
 * aggregate across them, and never render one as if it were the other (NBA
 * issue #14 is open against exactly that class of defect).
 *
 *  - LOGGED MODEL ('logged_model_margin', 'margin_from_logged_win_prob') —
 *    the richer model. The daily slate engine's win probability, written per
 *    game into cache/prediction_accuracy_log.rds before tip-off by
 *    prediction_accuracy_logger.R and graded there afterwards. This is the only
 *    basis that is ever graded. Covers a few dozen games, since the logger runs
 *    only a few days ahead. A logged projection is never overwritten.
 *  - PRIMARY ENSEMBLE ('primary_ensemble') — the simpler model, filling every
 *    game the log has not predicted. The 4-model blend's net ratings
 *    (0.35 BPM / 0.25 RAPM / 0.20 shot quality + fatigue / 0.20 embeddings)
 *    differenced, plus 2.40 home-court points, plus the two sides' schedule
 *    drag from fatigue_travel_engine.R (rest, back-to-backs, travel, circadian
 *    shift, altitude), turned into a win probability by pnorm(margin / sigma).
 *    Sigma is per game: MARGIN_SIGMA widened in quadrature by how far apart the
 *    four models put each team, so an uncertain matchup prices nearer a coin
 *    flip. Nothing simulated per game, and no injury adjustment.
 *  - TEAM RATING DIFFERENTIAL ('team_rating_differential') — RETIRED. The
 *    single-model predecessor of the above, a bare Net_Rating differential
 *    plus home court. build_matchups_dataset.R stops rather than emit it, so no
 *    current dataset carries it; the value stays in the union only so an
 *    archived dataset still parses and still labels its own games honestly.
 *
 * A game with neither has `has_projection: false` and null in every projection
 * field, never a placeholder number.
 */

/**
 * Which model produced a game's projection. The first two values are the same
 * logged model (the second just derives the margin from its probability); the
 * third is the separate, simpler ensemble computation. The fourth is retired
 * and appears only in archived datasets.
 */
export type ProjectionBasis =
  | 'logged_model_margin'
  | 'margin_from_logged_win_prob'
  | 'primary_ensemble'
  | 'team_rating_differential';

/** Accuracy-log row provenance kind when a matchup's projection comes from the log. */
export type MatchupLogSource =
  | 'LOGGED_PREGAME'
  | 'BACKTEST_PREWEEK'
  | 'BACKTEST_SEEDED';

export interface MatchupGame {
  /** ESPN game id, from the schedule spine. */
  game_id: string;
  /** Week-of-season bucket index (see DESIGN DECISION 1 above). */
  slate: number;
  game_date: string;
  weekday: string;
  /** hoopR end-year season number; identical for every game in the dataset. */
  season: number;
  /** Canonical NBA abbreviation, as keyed in lib/teams.ts. */
  home_team: string;
  away_team: string;
  home_team_name: string;
  away_team_name: string;
  is_completed: boolean;
  /** True when the game carries a projection from either basis. */
  has_projection: boolean;
  projection_basis: ProjectionBasis | null;
  predicted_margin: number | null;
  predicted_home_win_prob: number | null;
  predicted_away_win_prob: number | null;
  predicted_winner: string | null;
  /** Result fields are populated for completed games only; null while pending. */
  home_score: number | null;
  away_score: number | null;
  actual_margin: number | null;
  actual_winner: string | null;
  /** Copied verbatim from the accuracy log's `correct` column, never regraded. */
  prediction_correct: boolean | null;
  /** True when the game is completed and present in both team and player box feeds. */
  has_box_score?: boolean;
  /** True when a per-game detail file exists under public/data/games/. */
  has_game_detail?: boolean;
  /** Accuracy-log provenance kind for logged projections; null/omitted otherwise. */
  log_source?: MatchupLogSource | null;
  /**
   * True when this game's attribution lives in public/data/explainability/<game_id>.json
   * (games without a detail file). A game with `has_game_detail` carries its
   * attribution in games/<game_id>.json instead, and this flag is false. The
   * payload itself is never inline in matchups_slates.json (issue #147).
   */
  has_explainability?: boolean;
  /**
   * True only for a game at a neutral site; no home-court term is applied. Absent or null
   * on an ordinary game (the results refresh writes null, see tests/contracts/schemas.ts).
   */
  neutral_site?: boolean | null;
  /** False only for a game that does not count in the standings (the NBA Cup championship); absent or null otherwise. */
  counts_in_standings?: boolean | null;
  /** ESPN's name for a game that is not an ordinary one, e.g. "NBA Cup Championship"; absent or null otherwise. */
  game_note?: string | null;
}

export type SlateStatus = 'past' | 'active' | 'future';

export interface MatchupSlate {
  slate: number;
  label: string;
  start_date: string;
  end_date: string;
  status: SlateStatus;
  games_total: number;
  /** Games in the slate projected by the logged model (either logged basis). */
  logged_projection_total: number;
  /**
   * Games in the slate projected from the ratings side rather than the logged
   * model. Equal to ensemble_projection_total now that the differential is
   * retired; kept as the umbrella count for archived datasets.
   */
  ratings_projection_total: number;
  /** Games in the slate projected from primary 4-model ensemble. */
  ensemble_projection_total?: number;
  /** Completed, graded games in the slate — the denominator of accuracy_pct. */
  graded_total: number;
  correct_total: number;
  /** Null — not 0 — when nothing in the week is graded yet. */
  accuracy_pct: number | null;
}

/** Whether anything in the season has been graded yet. */
export type GradingState = 'graded' | 'no_games_graded_yet';

export interface MatchupsDataset {
  /** hoopR end-year season number (2027 === the 2026-2027 season). */
  season: number;
  /** Human-facing span, e.g. '2026-2027'. */
  season_label: string;
  generated_at: string;
  slate_granularity: 'week_of_season';
  season_start_date: string;
  season_end_date: string;
  /** The hoopR call that produced the single-season schedule spine. */
  schedule_source: string;
  active_slate: number;
  available_slates: number[];
  total_games: number;
  completed_games: number;
  pending_games: number;
  games_with_projection: number;
  games_without_projection: number;
  /** Games projected by the logged model — counted separately, never summed. */
  games_logged_basis: number;
  /**
   * Season-wide count of ratings-side projections. Equal to
   * games_ensemble_basis now that the differential is retired; kept as the
   * umbrella count for archived datasets. Prefer games_ensemble_basis when
   * naming the model in UI copy.
   */
  games_ratings_basis: number;
  /** Games projected from primary 4-model ensemble. */
  games_ensemble_basis?: number;
  /** Human-readable description of the ratings-derived computation. */
  ratings_source: string;
  /** Share of scheduled games whose two teams were both found in the ratings table. */
  rating_match_rate_pct: number;
  /** Measured join rate of the accuracy log onto the schedule, never assumed. */
  logged_predictions_in_season: number;
  logged_predictions_matched: number;
  join_match_rate_pct: number;
  graded_games_available: boolean;
  grading_state: GradingState;
  slates: MatchupSlate[];
  matchups: MatchupGame[];
}
