/**
 * momentum_board.json contract (NBA_analytics#237; consumed by the /momentum
 * page, #238).
 *
 * Written by build_momentum_dataset.R. Checks the shape the page relies on
 * (one board per window, 30 rows each, every value the page shows already
 * computed) and the rules from the issue: the unranked rule, the residual
 * minimum, eleven flags with value / statistic / significant, nulls carry a
 * reason (rank changes included), changes are measured against the games before
 * the window, the default window follows the 80% rule, the methods block
 * documents the weights and Elo rules, and no betting
 * vocabulary anywhere in the file.
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import { z } from 'zod';
import { DATA_DIR, NBA_TEAMS } from '../helpers/datasets';
import { shotQualityBlankProblems } from '../helpers/shotQualityBlanks';
import type { TeamShotQualityBlock } from '@/lib/momentumTypes';

const FILE = path.join(DATA_DIR, 'momentum_board.json');
const RAW = fs.readFileSync(FILE, 'utf-8');
const DATA = JSON.parse(RAW);

const WINDOWS = [5, 10, 18] as const;
const RESIDUAL_MIN_SHARE = 0.6;
const FORBIDDEN_BETTING_RE =
  /\b(odds|spread|spreads|bet|bets|betting|wager|wagers|parlay|sportsbook|moneyline|over_under|vig|juice|handicap)\b/i;

const num = z.number().finite();
const nnum = num.nullable();
const nint = z.number().int().nullable();

const FlagSchema = z
  .object({
    id: z.number().int().min(1).max(11),
    key: z.string().min(1),
    group: z.enum(['luck', 'context', 'availability']),
    value: nnum,
    statistic: nnum,
    significant: z.boolean(),
    n: nint.optional(),
    value_shrunk: nnum.optional(),
    null_reason: z.string().min(1).optional(),
    detail: z.unknown().optional(),
  })
  .strict();

const BASELINE_MIN_GAMES = 5;
const BASELINE_NULL_REASON = 'too few games before this window';
const DEFAULT_WINDOW_MIN_SHARE = 0.8;
const reason = z.string().min(1).nullable();

const RatingSchema = z
  .object({
    value: num,
    rank: nint,
    season: num,
    before_window: nnum,
    games_before_window: z.number().int().nonnegative(),
    change: nnum,
    change_null_reason: reason,
  })
  .passthrough();

const RowSchema = z
  .object({
    team: z.enum(NBA_TEAMS),
    team_name: z.string().min(1),
    games_played: z.number().int().positive(),
    record: z.object({ wins: z.number().int(), losses: z.number().int() }),
    window: z.number().int(),
    games_in_window: z.number().int().positive(),
    ranked: z.boolean(),
    rank: nint,
    rank_7d_ago: nint,
    rank_7d_ago_null_reason: reason,
    rank_change_7d: nint,
    rank_change_7d_null_reason: reason,
    combined_score: z.object({
      value: nnum,
      rank: nint,
      components: z.object({ form_z: nnum, trend_z: nnum, residual_z: nnum, elo_z: nnum }),
      null_reason: z.string().nullable(),
    }),
    ratings: z.object({ ortg: RatingSchema, drtg: RatingSchema, net: RatingSchema }),
    model_residual: z.object({
      value: nnum,
      residual_games_in_window: z.number().int().nonnegative(),
      ranked: z.boolean(),
      rank: nint,
      basis: z.literal('logged_pregame_model'),
      null_reason: z.string().nullable(),
    }),
    residual_games_in_window: z.number().int().nonnegative(),
    opponent_adjusted_form: z.object({ value: nnum, games: z.number().int(), rank: nint }),
    drivers: z.record(z.unknown()),
    elo: z.object({
      current: num,
      rank: z.number().int(),
      change_7d: num,
      change_14d: num,
      rank_change_7d: z.number().int(),
      rank_change_14d: z.number().int(),
      change_in_window: num,
    }),
    schedule_strength: z.object({
      faced_window: num,
      faced_season: num,
      faced_season_rank: z.number().int(),
      next_week: z.object({
        games: z.number().int().nonnegative(),
        opponent_win_pct: nnum,
        rank: nint,
        null_reason: z.string().nullable(),
        opponents: z.array(
          z.object({ date: z.string(), opponent: z.enum(NBA_TEAMS), home: z.boolean(), opponent_win_pct: num }),
        ),
      }),
    }),
    clutch: z.object({ window: z.record(z.unknown()), season: z.record(z.unknown()) }),
    flags: z.array(FlagSchema).length(11),
    sparkline: z.array(z.object({ date: z.string(), net_rating: num })),
    sort_keys: z.object({
      combined_score: nnum,
      model_residual: nnum,
      net_rating_change: nnum,
      elo_change_7d: nnum,
      elo_change_14d: nnum,
      schedule_strength: nnum,
    }),
    rank_history: z.array(
      z.object({
        week_start: z.string(),
        as_of: z.string(),
        rank: z.number().int(),
        combined_score: num,
        reconstruction: z.boolean(),
      }),
    ),
  })
  .strict();

// Team clutch exposure (front-office#326, MB-2).
const TC_WINDOWS = ['5', '10', '18', 'season'] as const;
const TeamClutchRowSchema = z
  .object({
    team: z.enum(NBA_TEAMS),
    team_name: z.string().min(1),
    games_played: z.number().int().nonnegative(),
    ranked: z.boolean(),
    clutch_games: nint,
    clutch_exposure_rate: nnum,
    clutch_exposure_rank: nint,
    clutch_wins: nint,
    clutch_losses: nint,
    clutch_win_pct: nnum,
    clutch_record_rank: nint,
    clutch_points_for: nnum,
    clutch_points_against: nnum,
    clutch_possessions_for: nnum,
    clutch_possessions_against: nnum,
    clutch_possessions: nnum,
    clutch_net_rtg: nnum,
    clutch_net_rtg_low: nnum,
    clutch_net_rtg_high: nnum,
    clutch_net_rtg_interval_includes_zero: z.boolean().nullable(),
    clutch_net_rtg_reading: z.string().nullable(),
    null_reasons: z.record(z.string().min(1)).nullable(),
    clutch_win_pct_last_season: nnum.optional(),
    clutch_games_last_season: nint.optional(),
    clutch_win_pct_yoy_delta: nnum.optional(),
    clutch_win_pct_yoy_delta_null_reason: reason.optional(),
  })
  .strict();
const TeamClutchSchema = z
  .object({
    windows: z.array(z.string()),
    default_window: z.string(),
    league: z
      .object({
        by_window: z.record(
          z.object({ clutch_exposure_rate: nnum, clutch_games: nint, team_games: nint, clutch_win_pct: nnum }).strict(),
        ),
        clutch_win_pct_this_season: nnum,
        clutch_win_pct_last_season: nnum,
        this_season: z.string(),
        last_season: z.string(),
        last_season_scope: z.string(),
        clutch_margin_sd_per_possession: nnum,
        clutch_team_games_for_sd: z.number().int().nonnegative(),
      })
      .strict(),
    by_window: z.record(
      z
        .object({
          window: z.string(),
          label: z.string(),
          ranked_count: z.number().int(),
          team_count: z.number().int(),
          rows: z.array(TeamClutchRowSchema),
        })
        .strict(),
    ),
  })
  .strict();

/* ---- Rolling shot quality, both ends (front-office#327, MB-3) ---- */
const SQEndSchema = z
  .object({
    attempts: nint,
    xefg: nnum,
    xefg_raw: nnum,
    xefg_rank: nint,
    actual_efg: nnum,
    gap: nnum,
    gap_raw: nnum,
    gap_low: nnum,
    gap_high: nnum,
    gap_se: nnum,
    gap_interval_includes_zero: z.boolean().nullable(),
    gap_rank: nint,
    gap_reading: z.string().nullable(),
    shrinkage: z
      .object({
        xefg_target: nnum,
        gap_target: nnum,
        gap_target_rule: z.enum(['zero', "team's own season offensive gap"]),
        prior_weight_attempts: z.number().positive(),
      })
      .strict()
      .nullable(),
    null_reasons: z.record(z.string()).nullable(),
  })
  .strict();

const TeamShotQualitySchema = z
  .object({
    windows: z.array(z.string()),
    default_window: z.string(),
    league: z
      .object({
        by_window: z.record(z.object({ attempts: nint, xefg: nnum, actual_efg: nnum }).strict()),
        total_attempts: nint,
        cells: z.array(
          z
            .object({
              zone: z.string(),
              shot_type: z.string(),
              attempts: z.number().int().positive(),
              made: z.number().int().nonnegative(),
              zone_rate: nnum,
              rate: nnum,
            })
            .strict(),
        ),
      })
      .strict(),
    by_window: z.record(
      z
        .object({
          window: z.string(),
          label: z.string(),
          shrunk: z.boolean(),
          ranked_count: z.number().int(),
          team_count: z.number().int(),
          rows: z.array(
            z
              .object({
                team: z.string(),
                team_name: z.string(),
                games_played: z.number().int().positive(),
                ranked: z.boolean(),
                complete: z.boolean(),
                first_game: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
                last_game: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
                offence: SQEndSchema,
                defence: SQEndSchema,
              })
              .strict(),
          ),
        })
        .strict(),
    ),
  })
  .strict();

/* ---- Look-ahead schedule difficulty (front-office#328, MB-4) ---- */
const SD_WINDOWS = ['next_slate', 'month', 'rest_of_season'] as const;
const SD_TERMS = ['opponent_quality_pts', 'home_court_pts', 'travel_rest_pts', 'own_rating_pts'] as const;
const cnt = z.number().int().nonnegative();
const ScheduleDifficultyRowSchema = z
  .object({
    team: z.string(),
    team_name: z.string(),
    window_label: z.string().min(1),
    month: z.string().regex(/^\d{4}-\d{2}$/).nullable().optional(),
    month_fallback: z.boolean().nullable().optional(),
    first_game: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).nullable().optional(),
    last_game: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).nullable().optional(),
    scheduled_games_counted: cnt,
    home_games: cnt,
    road_games: cnt,
    neutral_site_games: cnt,
    provisional_games_excluded: cnt,
    not_standings_games_excluded: cnt,
    travel_context_missing_games: cnt,
    opponent_quality_pts: nnum,
    home_court_pts: nnum,
    travel_rest_pts: nnum,
    own_rating_pts: nnum,
    schedule_drag_pts: nnum,
    expected_margin_pts: nnum,
    model_margin_pts: nnum,
    expected_wins: nnum,
    season_projected_wins: nnum.optional(),
    null_reason: z.string().min(1).nullable().optional(),
  })
  .strict();
const ScheduleDifficultySchema = z
  .object({
    schema: z.literal('fo.schedule_difficulty.v1'),
    sport: z.literal('nba'),
    units: z.string(),
    as_of: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).nullable(),
    windows: z.array(z.enum(SD_WINDOWS)),
    default_window: z.enum(SD_WINDOWS),
    terms: z.array(z.string()),
    counts: z
      .object({ counted_games: cnt, completed_games: cnt, provisional_games_excluded: cnt, not_standings_games_excluded: cnt })
      .strict(),
    by_window: z.record(
      z
        .object({
          window: z.enum(SD_WINDOWS),
          label: z.string().min(1),
          rule: z.string().min(1),
          slate: z.number().int().optional(),
          start: z.string().optional(),
          end: z.string().optional(),
          games_already_played: cnt.optional(),
          current_month: z.string().optional(),
          next_month: z.string().optional(),
          min_games: z.number().int().optional(),
          teams_on_next_month: cnt.optional(),
          team_count: cnt,
          teams_with_games: cnt,
          league_mean: z.object({ opponent_quality_pts: nnum, schedule_drag_pts: nnum }).strict(),
          provisional_games_excluded: cnt,
          not_standings_games_excluded: cnt,
          rows: z.array(ScheduleDifficultyRowSchema),
        })
        .strict(),
    ),
  })
  .strict();

const PayloadSchema = z
  .object({
    schema_version: z.literal(1),
    generated_at: z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/),
    season: z.string().regex(/^\d{4}-\d{2}$/),
    through_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    windows: z.array(z.number().int()),
    default_window: z.number().int(),
    ranked_counts: z.record(z.number().int().nonnegative()),
    sort_options: z.array(z.object({ key: z.string(), label: z.string(), descending: z.boolean() })),
    boards: z.record(
      z.object({
        window: z.number().int(),
        ranked_count: z.number().int(),
        team_count: z.number().int(),
        note: z.string().nullable().optional(),
        rows: z.array(RowSchema),
      }),
    ),
    methods: z.record(z.unknown()),
    team_clutch: TeamClutchSchema.optional(),
    team_shot_quality: TeamShotQualitySchema.optional(),
    schedule_difficulty: ScheduleDifficultySchema.optional(),
    standard_scores: z.unknown().optional(),
  })
  .strict();

const boards = () => WINDOWS.map((w) => DATA.boards[String(w)]);

describe('momentum_board.json contract', () => {
  it('matches the payload schema', () => {
    const r = PayloadSchema.safeParse(DATA);
    const msg = r.success
      ? ''
      : r.error.issues.slice(0, 8).map((i) => `[${i.path.join('.')}] ${i.message}`).join('\n');
    expect(r.success, msg).toBe(true);
  });

  it('has one board per window (5, 10, 18) with all 30 teams once', () => {
    expect(DATA.windows).toEqual([...WINDOWS]);
    for (const b of boards()) {
      expect(b.rows).toHaveLength(30);
      expect(new Set(b.rows.map((r: { team: string }) => r.team)).size).toBe(30);
      for (const r of b.rows) expect(r.window).toBe(b.window);
    }
  });

  it('applies the unranked rule: fewer games than the window means ranked=false and no rank', () => {
    for (const b of boards()) {
      let ranked = 0;
      for (const r of b.rows) {
        expect(r.ranked).toBe(r.games_in_window >= b.window);
        expect(r.games_in_window).toBeLessThanOrEqual(b.window);
        if (!r.ranked) {
          expect(r.rank).toBeNull();
          expect(r.ratings.net.rank).toBeNull();
          expect(r.model_residual.rank).toBeNull();
          for (const v of Object.values(r.sort_keys)) expect(v).toBeNull();
        } else {
          ranked += 1;
        }
      }
      expect(b.ranked_count).toBe(ranked);
      expect(DATA.ranked_counts[String(b.window)]).toBe(ranked);
    }
  });

  it('default window is the longest window in which at least 80% of teams are ranked', () => {
    const teams = boards()[0].rows.length;
    const need = Math.ceil(DEFAULT_WINDOW_MIN_SHARE * teams - 1e-9);
    const ok = WINDOWS.filter((w) => DATA.ranked_counts[String(w)] >= need);
    const expected = ok.length ? Math.max(...ok) : Math.min(...WINDOWS);
    expect(DATA.default_window).toBe(expected);
    expect(DATA.methods.windows.default).toBe(DATA.default_window);
    expect(DATA.methods.windows.default_rule).toMatch(/80%/);
  });

  it('changes are measured against the games before the window; too few earlier games means null with a reason', () => {
    for (const b of boards()) {
      for (const r of b.rows) {
        const before = r.games_played - r.games_in_window;
        for (const k of ['ortg', 'drtg', 'net'] as const) {
          const rt = r.ratings[k];
          expect(rt.games_before_window).toBe(before);
          if (before < BASELINE_MIN_GAMES) {
            expect(rt.change).toBeNull();
            expect(rt.change_null_reason).toBe(BASELINE_NULL_REASON);
          } else {
            expect(rt.change).not.toBeNull();
            expect(rt.change_null_reason).toBeNull();
            expect(rt.change).toBeCloseTo(rt.value - rt.before_window, 1);
          }
        }
        const d = r.drivers as Record<string, unknown>;
        expect(d.games_before_window).toBe(before);
        if (before < BASELINE_MIN_GAMES) {
          expect(d.null_reason).toBe(BASELINE_NULL_REASON);
          for (const key of ['efg_offense', 'efg_defense', 'tov_offense', 'unexplained']) expect(d[key]).toBeNull();
          // The trend component is unavailable, so the combined score is null (never imputed).
          expect(r.combined_score.components.trend_z).toBeNull();
          expect(r.combined_score.value).toBeNull();
          expect(r.rank).toBeNull();
          expect(typeof r.combined_score.null_reason).toBe('string');
        } else {
          expect(d.null_reason).toBeUndefined();
          expect(typeof d.efg_offense).toBe('number');
        }
      }
    }
  });

  it('every null rank-change field carries a null_reason', () => {
    for (const b of boards()) {
      for (const r of b.rows) {
        if (r.rank_7d_ago === null) expect(typeof r.rank_7d_ago_null_reason).toBe('string');
        else expect(r.rank_7d_ago_null_reason).toBeNull();
        if (r.rank_change_7d === null) expect(typeof r.rank_change_7d_null_reason).toBe('string');
        else expect(r.rank_change_7d_null_reason).toBeNull();
        if (r.rank === null) expect(typeof r.combined_score.null_reason).toBe('string');
        if (r.ratings.net.change_rank === null && r.ranked && r.ratings.net.change === null) {
          expect(r.ratings.net.change_null_reason).toBe(BASELINE_NULL_REASON);
        }
      }
    }
  });

  it('combined ranks are 1..k over ranked teams and follow the score', () => {
    for (const b of boards()) {
      const rows = b.rows.filter((r: { rank: number | null }) => r.rank !== null);
      const ranks = rows.map((r: { rank: number }) => r.rank).sort((a: number, c: number) => a - c);
      if (ranks.length) expect(ranks[0]).toBe(1);
      for (const r of rows) {
        const ahead = rows.filter(
          (o: { combined_score: { value: number } }) => o.combined_score.value > r.combined_score.value,
        ).length;
        // Scores are published rounded to 3 decimals, so two teams can show the same
        // value while the unrounded scores (which set the rank) differ.
        const tied = rows.filter(
          (o: { team: string; combined_score: { value: number } }) =>
            o.team !== r.team && o.combined_score.value === r.combined_score.value,
        ).length;
        expect(r.rank).toBeGreaterThanOrEqual(ahead + 1);
        expect(r.rank).toBeLessThanOrEqual(ahead + 1 + tied);
      }
    }
  });

  it('model residual counts only logged games and respects the residual minimum', () => {
    for (const b of boards()) {
      const min = Math.ceil(RESIDUAL_MIN_SHARE * b.window);
      for (const r of b.rows) {
        expect(r.residual_games_in_window).toBe(r.model_residual.residual_games_in_window);
        expect(r.residual_games_in_window).toBeLessThanOrEqual(r.games_in_window);
        if (r.model_residual.ranked) {
          expect(r.ranked).toBe(true);
          expect(r.residual_games_in_window).toBeGreaterThanOrEqual(min);
        } else {
          expect(r.model_residual.rank).toBeNull();
          expect(r.sort_keys.model_residual).toBeNull();
        }
        if (r.residual_games_in_window === 0) expect(r.model_residual.value).toBeNull();
      }
    }
  });

  it('carries all 11 flags; a flag without a statistic is not significant and says why', () => {
    for (const b of boards()) {
      for (const r of b.rows) {
        expect(r.flags.map((f: { id: number }) => f.id)).toEqual([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
        for (const f of r.flags) {
          if (f.value === null || f.statistic === null) {
            expect(f.significant).toBe(false);
            expect(typeof f.null_reason).toBe('string');
          }
        }
      }
    }
  });

  it('documents flags, weights, validation and Elo rules in methods', () => {
    const m = DATA.methods;
    expect(m.flags.definitions).toHaveLength(11);
    const weights = m.combined_score.weights as Record<string, number>;
    expect(Object.keys(weights).sort()).toEqual(['elo', 'form', 'residual', 'trend']);
    expect(Object.values(weights).reduce((a, c) => a + c, 0)).toBeCloseTo(1, 6);
    expect(typeof m.combined_score.source).toBe('string');
    expect(m.combined_score.source.length).toBeGreaterThan(0);
    expect(m.combined_score.validation.previous_season.length + m.combined_score.validation.current_season.length).toBeGreaterThan(0);
    expect(m.elo.k).toBeGreaterThan(0);
    expect(typeof m.elo.home_advantage_elo).toBe('number');
    expect(typeof m.elo.margin_multiplier).toBe('string');
    expect(m.rank_history.reconstruction).toBe(false);
    expect(m.flags.availability_source).toMatch(/player box/i);
  });

  it('rank history entries are never labelled reconstructions without saying so', () => {
    for (const b of boards()) {
      for (const r of b.rows) for (const h of r.rank_history) expect(h.reconstruction).toBe(false);
    }
  });

  it('contains no betting vocabulary and no NaN/Infinity/"NA" values', () => {
    expect(RAW).not.toMatch(FORBIDDEN_BETTING_RE);
    expect(RAW).not.toMatch(/:\s*NaN\b/);
    expect(RAW).not.toMatch(/:\s*-?Infinity\b/);
    expect(RAW).not.toMatch(/:\s*"NA"/);
  });

  describe('team clutch exposure (front-office#326)', () => {
    const tc = DATA.team_clutch;
    const rowsOf = (k: string) => tc.by_window[k].rows as Record<string, unknown>[];

    it('has every team in all four windows with exposure, record, possessions and an interval', () => {
      expect(tc.windows).toEqual([...TC_WINDOWS]);
      for (const k of TC_WINDOWS) {
        const rows = rowsOf(k);
        expect(rows).toHaveLength(30);
        expect(new Set(rows.map((r) => r.team)).size).toBe(30);
        for (const r of rows) {
          if (r.null_reasons && (r.null_reasons as Record<string, string>).row) continue;
          for (const key of ['clutch_games', 'clutch_exposure_rate', 'clutch_wins', 'clutch_losses',
            'clutch_possessions_for', 'clutch_possessions_against']) {
            expect(typeof r[key], `${k} ${r.team} ${key}`).toBe('number');
          }
          expect((r.clutch_wins as number) + (r.clutch_losses as number)).toBe(r.clutch_games);
          if (r.clutch_net_rtg !== null) {
            expect(r.clutch_net_rtg_low as number).toBeLessThanOrEqual(r.clutch_net_rtg as number);
            expect(r.clutch_net_rtg_high as number).toBeGreaterThanOrEqual(r.clutch_net_rtg as number);
            const zero = (r.clutch_net_rtg_low as number) <= 0 && (r.clutch_net_rtg_high as number) >= 0;
            expect(r.clutch_net_rtg_interval_includes_zero).toBe(zero);
            if (zero) expect(r.clutch_net_rtg_reading).toBe('not distinguishable from even');
          } else {
            expect(r.null_reasons).not.toBeNull();
          }
        }
      }
    });

    it('carries the year-over-year delta in the season window only', () => {
      for (const r of rowsOf('season')) expect('clutch_win_pct_yoy_delta' in r).toBe(true);
      for (const k of ['5', '10', '18']) for (const r of rowsOf(k)) expect('clutch_win_pct_yoy_delta' in r).toBe(false);
    });

    it('rebases the delta to league values computed from the data and published', () => {
      const lg = tc.league;
      expect(typeof lg.clutch_win_pct_this_season).toBe('number');
      expect(typeof lg.clutch_win_pct_last_season).toBe('number');
      for (const r of rowsOf('season')) {
        if (r.clutch_win_pct_yoy_delta === null) continue;
        const expected = ((r.clutch_win_pct as number) - lg.clutch_win_pct_this_season) -
          ((r.clutch_win_pct_last_season as number) - lg.clutch_win_pct_last_season);
        expect(r.clutch_win_pct_yoy_delta as number).toBeCloseTo(expected, 3);
      }
    });

    it('ranks only exposure rate and record; clutch net rating never has a rank', () => {
      const rankKeys = new Set<string>();
      const walk = (o: unknown) => {
        if (o && typeof o === 'object') {
          for (const [k, v] of Object.entries(o)) {
            if (/rank$/.test(k)) rankKeys.add(k);
            walk(v);
          }
        }
      };
      walk(tc);
      expect([...rankKeys].sort()).toEqual(['clutch_exposure_rank', 'clutch_record_rank']);
      for (const k of TC_WINDOWS) {
        for (const r of rowsOf(k)) if (!r.ranked) expect(r.clutch_exposure_rank).toBeNull();
      }
    });

    it('documents the interval method and level and the rebasing rule', () => {
      const m = DATA.methods.team_clutch;
      expect(m.interval.level).toBe(0.95);
      expect(m.interval.method).toMatch(/1\.96/);
      expect(m.yoy_rebasing).toMatch(/league/);
      expect(m.ranks).toMatch(/never/);
    });
  });

  describe('rolling shot quality, both ends (front-office#327)', () => {
    const sq = DATA.team_shot_quality;
    const ENDS = ['offence', 'defence'] as const;
    type End = {
      xefg: number | null; xefg_raw: number | null; actual_efg: number | null; gap: number | null; gap_raw: number | null;
      gap_low: number | null; gap_high: number | null; gap_se: number | null; gap_interval_includes_zero: boolean | null;
      gap_rank: number | null; gap_reading: string | null;
      shrinkage: { xefg_target: number | null; gap_target: number | null; prior_weight_attempts: number } | null;
    };
    type Row = { team: string; ranked: boolean; complete: boolean; offence: End; defence: End };
    const allRowsOf = (k: string) => sq.by_window[k].rows as Row[];
    // Rows with numbers. A row blank for a game with no play-by-play is checked by shotQualityBlankProblems().
    const rowsOf = (k: string) => allRowsOf(k).filter((r) => r.complete);

    it('leaves a row blank only for a game with no play-by-play, with the reason, for a few teams at most', () => {
      expect(shotQualityBlankProblems(sq as unknown as TeamShotQualityBlock)).toEqual([]);
    });

    it('has every team in all four windows, each complete row with xefg, actual_efg and the gap with an interval on both ends', () => {
      expect(sq.windows).toEqual([...TC_WINDOWS]);
      for (const k of TC_WINDOWS) {
        expect(allRowsOf(k)).toHaveLength(30);
        expect(new Set(allRowsOf(k).map((r) => r.team)).size).toBe(30);
        for (const r of rowsOf(k)) {
          for (const e of ENDS) {
            for (const f of ['xefg', 'actual_efg', 'gap', 'gap_low', 'gap_high'] as const) {
              expect(typeof r[e][f], `${k} ${r.team} ${e} ${f}`).toBe('number');
            }
            expect(r[e].gap_low!).toBeLessThanOrEqual(r[e].gap!);
            expect(r[e].gap_high!).toBeGreaterThanOrEqual(r[e].gap!);
          }
        }
      }
    });

    it('gives no gap rank when the interval includes zero, and says so in words', () => {
      for (const k of TC_WINDOWS) {
        for (const r of rowsOf(k)) {
          for (const e of ENDS) {
            const zero = r[e].gap_low! <= 0 && r[e].gap_high! >= 0;
            expect(r[e].gap_interval_includes_zero).toBe(zero);
            if (zero) {
              expect(r[e].gap_rank).toBeNull();
              expect(r[e].gap_reading).toBe('not distinguishable from expected');
            } else if (r.ranked) {
              expect(typeof r[e].gap_rank).toBe('number');
            }
          }
        }
      }
    });

    it('shrinks only the 5- and 10-game windows: defensive gap toward zero, offensive gap and xefg toward the season', () => {
      expect(sq.by_window['5'].shrunk).toBe(true);
      expect(sq.by_window['10'].shrunk).toBe(true);
      expect(sq.by_window['18'].shrunk).toBe(false);
      expect(sq.by_window.season.shrunk).toBe(false);
      const season = new Map(rowsOf('season').map((r) => [r.team, r]));
      for (const k of ['5', '10']) {
        for (const r of rowsOf(k)) {
          const s = season.get(r.team)!;
          expect(r.defence.shrinkage!.gap_target).toBe(0);
          expect(r.offence.shrinkage!.gap_target).toBeCloseTo(s.offence.gap!, 4);
          for (const e of ENDS) expect(r[e].shrinkage!.xefg_target).toBeCloseTo(s[e].xefg!, 4);
          // Shrunk values sit between the measured value and the target.
          const between = (v: number, a: number, b: number) => v >= Math.min(a, b) - 1e-4 && v <= Math.max(a, b) + 1e-4;
          expect(between(r.defence.gap!, r.defence.gap_raw!, 0)).toBe(true);
          expect(between(r.offence.gap!, r.offence.gap_raw!, s.offence.gap!)).toBe(true);
          // The interval keeps the unshrunk width.
          for (const e of ENDS) expect(r[e].gap_high! - r[e].gap_low!).toBeCloseTo(2 * 1.96 * r[e].gap_se!, 3);
        }
      }
      for (const k of ['18', 'season']) {
        for (const r of rowsOf(k)) for (const e of ENDS) {
          expect(r[e].shrinkage).toBeNull();
          expect(r[e].gap).toBe(r[e].gap_raw);
          expect(r[e].xefg).toBe(r[e].xefg_raw);
        }
      }
    });

    it('documents the three shrinkage rules, the interval method and level', () => {
      const m = DATA.methods.team_shot_quality;
      expect(m.interval.level).toBe(0.95);
      expect(m.interval.method).toMatch(/1\.96/);
      expect(m.shrinkage.defensive_gap).toMatch(/toward zero/);
      expect(m.shrinkage.offensive_gap).toMatch(/season offensive gap/);
      expect(m.shrinkage.xefg).toMatch(/season expected eFG/);
    });
  });
  describe('look-ahead schedule difficulty (front-office#328)', () => {
    const sd = DATA.schedule_difficulty;
    type Row = z.infer<typeof ScheduleDifficultyRowSchema>;
    const rowsOf = (k: string) => sd.by_window[k].rows as Row[];

    it('has every team in all three windows with the four terms, expected margin and wins, and game counts', () => {
      expect(sd.windows).toEqual([...SD_WINDOWS]);
      for (const k of SD_WINDOWS) {
        const rows = rowsOf(k);
        expect(rows).toHaveLength(30);
        expect(new Set(rows.map((r) => r.team))).toEqual(new Set(NBA_TEAMS));
        for (const r of rows) {
          expect(typeof r.scheduled_games_counted).toBe('number');
          expect(r.home_games + r.road_games).toBe(r.scheduled_games_counted);
          if (r.scheduled_games_counted === 0) {
            expect(r.expected_margin_pts).toBeNull();
            expect(r.null_reason).toBeTruthy();
            continue;
          }
          for (const t of SD_TERMS) expect(typeof r[t], `${k} ${r.team} ${t}`).toBe('number');
          expect(typeof r.expected_margin_pts).toBe('number');
          expect(typeof r.expected_wins).toBe('number');
          expect(r.expected_wins!).toBeGreaterThanOrEqual(0);
          expect(r.expected_wins!).toBeLessThanOrEqual(r.scheduled_games_counted);
        }
      }
    });

    it('sum test: the four terms add up to the model expected margin for the same games, to rounding', () => {
      for (const k of SD_WINDOWS) {
        for (const r of rowsOf(k)) {
          if (r.expected_margin_pts === null) continue;
          const sum = SD_TERMS.reduce((a, t) => a + (r[t] as number), 0);
          expect(Math.abs(sum - r.expected_margin_pts), `${k} ${r.team}`).toBeLessThanOrEqual(0.021);
          expect(Math.abs(r.expected_margin_pts - r.model_margin_pts!), `${k} ${r.team}`).toBeLessThanOrEqual(0.021);
          expect(Math.abs(r.schedule_drag_pts! - r.home_court_pts! - r.travel_rest_pts!)).toBeLessThanOrEqual(0.011);
          // Home court = HCA x (home - road) / games.
          expect(r.home_court_pts!).toBeCloseTo((2.4 * (r.home_games - r.road_games)) / r.scheduled_games_counted, 1);
        }
      }
    });

    it('month window: fewer than 4 games left falls back to the next calendar month, labelled', () => {
      const w = sd.by_window.month;
      expect(w.min_games).toBe(4);
      for (const r of rowsOf('month')) {
        expect(r.month).toBe(r.month_fallback ? w.next_month : w.current_month);
        if (r.month_fallback) expect(r.window_label).toMatch(/fewer than 4 games left/);
      }
    });

    it('rest of season is at least the month and the next slate, and shows the season projection beside it', () => {
      const by = (k: string) => new Map(rowsOf(k).map((r) => [r.team, r]));
      const ros = by('rest_of_season');
      const ns = by('next_slate');
      for (const [team, r] of ros) {
        expect(r.scheduled_games_counted).toBeGreaterThanOrEqual(ns.get(team)!.scheduled_games_counted);
        expect(typeof r.season_projected_wins).toBe('number');
      }
    });

    it('documents the terms, the separate expected wins figure and the excluded provisional games', () => {
      const m = DATA.methods.schedule_difficulty;
      expect(m.expected_wins).toMatch(/not\s+linear in margin/);
      expect(m.counted_games).toMatch(/Provisional games/);
      expect(m.counted_games).toMatch(/number of games counted is always shown/);
      expect(m.terms.home_court_pts).toMatch(/home games minus road games/);
    });
  });
});
