/**
 * player_leaders.json contract (NBA_analytics#254; the leaders panel on /players).
 *
 * Written by build_player_leaders.R (09:00 pipeline) and patched by
 * tools/refresh_live_results.R (evening refreshes). Checks the shape the panel
 * relies on and the rules from the issue: every stat present and grouped, each
 * full-season minimum equal to its config.R constant, every listed player at or
 * above the scaled minimum (minimum x team games played / 82; per-game cards use
 * the NBA 70% rule, games >= 0.70 x team games played), ranking order
 * (lowest leads for turnovers and turnover rate), top 10 per position filter,
 * a through date per card, the noise-note flags, "Not enough games yet" for empty
 * cards with a reason, and no betting vocabulary anywhere in the file.
 *
 * Reliability rule (owner, 2026-12-09; front-office#451): no RAPM card is ranked below
 * split-half agreement of 0.7. From 0.5 to 0.7 its rows are unranked; below 0.5, or with
 * no study figure, it lists no rows. Checked on the file and on the panel's gate
 * (leaderCardReliability / leaderDisplayRank in lib/standardScoreDisplay.ts).
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import { z } from 'zod';
import { DATA_DIR } from '../helpers/datasets';
import { leaderCardReliability, leaderDisplayRank } from '@/lib/standardScoreDisplay';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';

// PLAYER_LEADERS_FILE checks another written file (for example one of the
// shapes tests/test_leaders_windows.R writes with LW_CONTRACT_OUT set).
const FILE = process.env.PLAYER_LEADERS_FILE
  ? path.resolve(process.env.PLAYER_LEADERS_FILE)
  : path.join(DATA_DIR, 'player_leaders.json');
const RAW = fs.readFileSync(FILE, 'utf-8');
const DATA = JSON.parse(RAW);
const CONFIG_R = fs.readFileSync(path.join(process.cwd(), '..', 'config.R'), 'utf-8');

const FORBIDDEN_BETTING_RE =
  /\b(odds|lines?|spreads?|picks?|props?|wagers?|edges?|bets?|betting|sportsbook|moneyline|parlay|vig|juice|handicap)\b/i;
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const POSITIONS = ['all', 'G', 'F', 'C'] as const;
const EXPECTED_CARDS: Record<string, string> = {
  pts: 'scoring', fg3m: 'scoring', usg_pct: 'scoring',
  fg_pct: 'shooting', fg3_pct: 'shooting', ft_pct: 'shooting', efg_pct: 'shooting', ts_pct: 'shooting',
  ast: 'playmaking', ast_pct: 'playmaking', tov: 'playmaking', tov_pct: 'playmaking',
  reb: 'rebounding', oreb: 'rebounding', orb_pct: 'rebounding', drb_pct: 'rebounding',
  stl: 'defense', blk: 'defense',
  orapm: 'impact', drapm: 'impact', total_rapm: 'impact',
};
const NOISE = new Set(['fg3_pct', 'efg_pct', 'ts_pct', 'orapm', 'drapm', 'total_rapm']);
const LOWER = new Set(['tov', 'tov_pct']);

function configConstant(name: string): number {
  const m = CONFIG_R.match(new RegExp(`^${name}\\s*<-\\s*(\\d+)L?\\s*$`, 'm'));
  if (!m) throw new Error(`config.R has no ${name}`);
  return Number(m[1]);
}
const BASE = configConstant('LEADERS_FULL_SEASON_GAMES');
const SHARE_PCT = configConstant('LEADERS_MIN_GAMES_SHARE_PCT');
const PER_GAME_CARDS = new Set(['pts', 'fg3m', 'ast', 'tov', 'reb', 'oreb', 'stl', 'blk']);

const RowSchema = z
  .object({
    // Null on a card below the reliability bar (front-office#451).
    rank: z.number().int().positive().nullable(),
    player_id: z.string().min(1),
    player: z.string().min(1),
    team: z.string().min(2),
    position: z.string().nullable().optional(),
    position_group: z.enum(['G', 'F', 'C']).nullable().optional(),
    value: z.number().finite(),
    sample: z.number().nonnegative(),
    required: z.number().nonnegative(),
    team_games_played: z.number().int().positive(),
    // ZS-1 standard scores (front-office#383): the card key and the row's
    // percentile / z in the league and position peer groups (null when unranked).
    key: z.string().optional(),
    percentile_league: z.number().gt(0).lt(100).nullable().optional(),
    z_league: z.number().finite().nullable().optional(),
    percentile_position: z.number().gt(0).lt(100).nullable().optional(),
    z_position: z.number().finite().nullable().optional(),
  })
  .strict();

const StandardScoreStatSchema = z
  .object({
    z_type: z.enum(['plain', 'log', 'sqrt', 'logit', 'normal_score']),
    lower_is_better: z.boolean(),
    peer_groups: z.object({
      league: z.number().int().nonnegative(),
      position: z.object({ G: z.number().int().nonnegative(), F: z.number().int().nonnegative(), C: z.number().int().nonnegative() }).strict(),
    }).strict(),
    sample_unit: z.string().min(1),
    sample_minimum: z.number().positive().nullable(),
    split_half_agreement: z.number().min(0).max(1).nullable(),
    status: z.enum(['ranked', 'early_read', 'hidden', 'pending_335']),
  })
  .strict();

const CardSchema = z
  .object({
    key: z.string(),
    label: z.string().min(1),
    group: z.enum(['scoring', 'shooting', 'playmaking', 'rebounding', 'defense', 'impact']),
    kind: z.enum(['per_game', 'shooting', 'rate', 'rapm']),
    format: z.enum(['per_game', 'pct', 'rate', 'rapm']),
    lower_is_better: z.boolean(),
    unit: z.enum(['games', 'fga', 'fg3a', 'fta', 'minutes', 'possessions_per_side']),
    unit_label: z.string().min(1),
    minimum_full_season: z.number().positive(),
    minimum_constant: z.string().regex(/^LEADERS_MIN_/),
    minimum_rule: z.enum(['share_of_team_games', 'scaled_full_season']),
    minimum_share_pct: z.number().int().positive().nullable().optional(),
    // Second bar in minutes; only turnovers per game has one (owner decision, 2026-11-25).
    minimum_minutes_full_season: z.number().positive().nullable().optional(),
    minimum_minutes_constant: z.string().regex(/^LEADERS_MIN_MINUTES_/).nullable().optional(),
    through_date: z.string().regex(DATE_RE).nullable(),
    through_date_null_reason: z.string().min(1).nullable().optional(),
    noise_note: z.boolean(),
    noise_note_text: z.string().min(1).nullable().optional(),
    status: z.enum(['ok', 'not_enough_games']),
    status_text: z.string().nullable().optional(),
    null_reason: z.string().min(1).nullable().optional(),
    candidates: z.number().int().nonnegative(),
    qualified_count: z.object({ all: z.number().int(), G: z.number().int(), F: z.number().int(), C: z.number().int() }).strict(),
    // RAPM cards (front-office#451): reliability status and the note citing the study.
    reliability_status: z.enum(['ranked', 'early_read', 'hidden', 'pending_335']).nullable().optional(),
    reliability_note: z.string().min(1).nullable().optional(),
    leaders: z.object({ all: z.array(RowSchema), G: z.array(RowSchema), F: z.array(RowSchema), C: z.array(RowSchema) }).strict(),
    // Schema 2: conference x group x position views (checked in detail below).
    views: z.record(z.object({ count: z.number().int().nonnegative(), rows: z.array(z.array(z.number().nullable())) }).strict()).optional(),
  })
  .strict();

const PayloadSchema = z
  .object({
    schema_version: z.number().int().gte(1),
    generated_at: z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/),
    season: z.string().regex(/^\d{4}-\d{2}$/),
    through_date: z.string().regex(DATE_RE).nullable(),
    position_filters: z.array(z.object({ key: z.enum(POSITIONS), label: z.string() }).strict()).length(4),
    groups: z.array(z.object({ key: z.string(), label: z.string() }).strict()).length(6),
    cards: z.array(CardSchema),
    methods: z.object({
      scaling_rule: z.string(),
      scaling_text: z.string(),
      traded_players: z.string().min(1),
      position_note: z.string().min(1),
      study_source_commit: z.string().regex(/^[0-9a-f]{40}$/),
      base_games: z.number().int(),
      minimums: z.array(z.object({ key: z.string(), minimum_full_season: z.number(), constant: z.string() }).passthrough()),
      windows: z.object({
        games: z.array(z.union([z.literal(5), z.literal(9), z.literal(18)])),
        min_minutes_per_game: z.number().positive(),
        active_days: z.number().int().positive(),
        opens_after_league_games: z.number().int().nonnegative(),
        qualifying_text: z.string().min(1),
        opens_text: z.string().min(1),
        description: z.string().min(1),
        study: z.string().min(1),
        ranked_bar: z.number().optional(),
        early_read_bar: z.number().optional(),
        early_read_text: z.string().min(1).optional(),
      }).strict().optional(),
    }).passthrough(),
    sources: z.record(z.string()),
    season_totals: z.object({
      description: z.string(),
      game_ids: z.array(z.string()),
      team_games: z.object({ team_id: z.array(z.string()), team: z.array(z.string()), games: z.array(z.number()) }).strict(),
      players: z.record(z.array(z.union([z.string(), z.number(), z.null()]))),
    }).strict(),
    standard_scores: z.object({
      convention_version: z.literal(1),
      season: z.string().regex(/^\d{4}-\d{2}$/),
      outlier_abs_z: z.number().positive(),
      stats: z.record(StandardScoreStatSchema),
    }).strict().optional(),
    // Schema 2 (leaders windows); detailed assertions are in the schema-2 block below.
    default_window: z.literal('season').optional(),
    players: z.object({ fields: z.array(z.string()), rows: z.array(z.array(z.union([z.string(), z.boolean(), z.null()]))) }).strict().optional(),
    team_conferences: z.record(z.enum(['East', 'West'])).optional(),
    filters: z.object({
      position: z.array(z.object({ key: z.string(), label: z.string() }).strict()),
      conference: z.array(z.object({ key: z.string(), label: z.string() }).strict()),
      players: z.array(z.object({ key: z.string(), label: z.string() }).strict()),
    }).strict().optional(),
    windows: z.array(z.object({
      games: z.union([z.literal(5), z.literal(9), z.literal(18)]),
      status: z.enum(['open', 'waiting']),
      league_games: z.number().int().nonnegative(),
      opens_after_league_games: z.number().int().nonnegative(),
      through_date: z.string().regex(DATE_RE).nullable(),
      cards: z.record(z.object({
        key: z.string(),
        reliability_status: z.enum(['ranked', 'early_read', 'hidden', 'pending_335']).nullable().optional(),
        reliability: z.number().nullable().optional(),
        note: z.string().nullable().optional(),
        views: z.record(z.object({ count: z.number().int().nonnegative(), rows: z.array(z.array(z.number().nullable())) }).strict()).optional(),
        z_type: z.enum(['plain', 'log', 'sqrt', 'logit', 'normal_score']).nullable().optional(),
      }).strict()).optional(),
    }).strict()).optional(),
    recent_games: z.object({ fields: z.array(z.string()), rows: z.array(z.array(z.union([z.string(), z.number(), z.null()]))) }).strict().optional(),
  })
  .strict();

// Schema-2 checks, as functions so they run on this file and on the shapes
// derived from it below.
type LeaderView = { count: number; rows: (number | null)[][] };
const WINDOW_STATS = ['pts', 'fg3m', 'ast', 'reb', 'stl', 'blk'];
const VIEW_KEYS = ['all', 'East', 'West'].flatMap((c) =>
  ['all', 'rookies'].flatMap((g) => ['all', 'G', 'F', 'C'].map((p) => `${c}.${g}.${p}`)),
);

// eslint-disable-next-line @typescript-eslint/no-explicit-any
function checkCardViews(d: any) {
  const table = d.players.rows;
  for (const c of d.cards) {
    expect(c.views, c.key).toBeDefined();
    expect(Object.keys(c.views).sort(), c.key).toEqual([...VIEW_KEYS].sort());
    for (const pos of POSITIONS) {
      const v: LeaderView = c.views[`all.all.${pos}`];
      expect(v.rows.length, `${c.key}/${pos}`).toBe(c.leaders[pos].length);
      v.rows.forEach((vr, i) => {
        const l = c.leaders[pos][i];
        expect(String(table[vr[0] as number][0]), `${c.key}/${pos}#${i} id`).toBe(l.player_id);
        expect(vr[1], `${c.key}/${pos}#${i} rank`).toBe(l.rank);
        expect(vr[2], `${c.key}/${pos}#${i} value`).toBe(l.value);
      });
    }
  }
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
function checkWindows(d: any) {
  expect(d.default_window).toBe('season');
  expect(d.windows.map((w: { games: number }) => w.games)).toEqual([5, 9, 18]);
  for (const w of d.windows) {
    if (w.status === 'waiting') {
      expect(Object.keys(w.cards ?? {}), `waiting ${w.games}`).toHaveLength(0);
      expect(w.through_date, `waiting ${w.games}`).toBeNull();
    }
    for (const k of Object.keys(w.cards ?? {})) expect(WINDOW_STATS, `window ${w.games} ${k}`).toContain(k);
  }
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
function checkWindowRanks(d: any) {
  for (const w of d.windows) {
    for (const wc of Object.values<{ key: string; reliability_status?: string | null; views?: Record<string, LeaderView> }>(w.cards ?? {})) {
      const views = Object.values(wc.views ?? {});
      // Anything but "ranked" (including no status at all) ranks nobody.
      if (wc.reliability_status !== 'ranked') {
        for (const v of views) for (const r of v.rows) expect(r[1], `window ${w.games} ${wc.key}`).toBeNull();
      }
      if (wc.reliability_status === 'hidden' || wc.reliability_status === 'pending_335') {
        expect(views, `window ${w.games} ${wc.key}`).toHaveLength(0);
      }
    }
  }
}

// Every view row's p (season cards and, when present, window cards) indexes the player table.
// eslint-disable-next-line @typescript-eslint/no-explicit-any
function checkIndices(d: any) {
  const n = d.players.rows.length;
  const all: LeaderView[] = [];
  for (const c of d.cards) for (const v of Object.values<LeaderView>(c.views ?? {})) all.push(v);
  for (const w of d.windows ?? []) {
    for (const wc of Object.values<{ views?: Record<string, LeaderView> }>(w.cards ?? {})) all.push(...Object.values(wc.views ?? {}));
  }
  for (const v of all) {
    expect(v.count).toBeGreaterThanOrEqual(v.rows.length);
    for (const r of v.rows) {
      expect(Number.isInteger(r[0]) && (r[0] as number) >= 0 && (r[0] as number) < n).toBe(true);
    }
  }
}

describe('player_leaders.json', () => {
  it('matches the schema', () => {
    const r = PayloadSchema.safeParse(DATA);
    expect(r.success, r.success ? '' : JSON.stringify(r.error.issues.slice(0, 5), null, 2)).toBe(true);
  });

  it('has every #254 stat once, in its group, with the right ranking direction and noise flag', () => {
    const keys = DATA.cards.map((c: { key: string }) => c.key);
    expect(new Set(keys).size).toBe(keys.length);
    expect([...keys].sort()).toEqual(Object.keys(EXPECTED_CARDS).sort());
    for (const c of DATA.cards) {
      expect(c.group, c.key).toBe(EXPECTED_CARDS[c.key]);
      expect(c.lower_is_better, c.key).toBe(LOWER.has(c.key));
      expect(c.noise_note, c.key).toBe(NOISE.has(c.key));
      if (c.noise_note) expect(c.noise_note_text, c.key).toBeTruthy();
    }
  });

  it('uses the config.R minimums, the 82-game base and the study commit', () => {
    expect(BASE).toBe(82);
    expect(DATA.methods.base_games).toBe(BASE);
    expect(DATA.methods.study_source_commit).toBe(
      CONFIG_R.match(/^LEADERS_STUDY_SOURCE_COMMIT\s*<-\s*"([0-9a-f]{40})"/m)![1],
    );
    expect(SHARE_PCT).toBe(70);
    for (const c of DATA.cards) {
      if (PER_GAME_CARDS.has(c.key)) {
        // NBA 70% rule: share of team games; 58 of 82 over a full season.
        expect(c.minimum_rule, c.key).toBe('share_of_team_games');
        expect(c.minimum_constant, c.key).toBe('LEADERS_MIN_GAMES_SHARE_PCT');
        expect(c.minimum_share_pct, c.key).toBe(SHARE_PCT);
        expect(c.minimum_full_season, c.key).toBe(Math.ceil((SHARE_PCT * BASE) / 100));
      } else {
        expect(c.minimum_rule, c.key).toBe('scaled_full_season');
        expect(c.minimum_full_season, c.key).toBe(configConstant(c.minimum_constant));
      }
      if (c.key === 'tov') {
        expect(c.minimum_minutes_constant).toBe('LEADERS_MIN_MINUTES_TOV_PER_GAME');
        expect(c.minimum_minutes_full_season).toBe(configConstant(c.minimum_minutes_constant));
      } else {
        expect(c.minimum_minutes_full_season ?? null, c.key).toBeNull();
      }
    }
  });

  it('lists only players at or above the scaled minimum, ranked in the card direction, top 10 per filter', () => {
    for (const c of DATA.cards) {
      for (const p of POSITIONS) {
        const rows = c.leaders[p];
        expect(rows.length, `${c.key}/${p}`).toBeLessThanOrEqual(10);
        const listed = !c.reliability_status || ['ranked', 'early_read'].includes(c.reliability_status);
        expect(rows.length, `${c.key}/${p}`).toBe(listed ? Math.min(10, c.qualified_count[p]) : 0);
        const ranked = !c.reliability_status || c.reliability_status === 'ranked';
        for (let i = 0; i < rows.length; i++) {
          const r = rows[i];
          const scaled =
            c.minimum_rule === 'share_of_team_games'
              ? (SHARE_PCT * r.team_games_played) / 100
              : (c.minimum_full_season * r.team_games_played) / BASE;
          expect(Math.abs(r.required - scaled), `${c.key} ${r.player} required`).toBeLessThanOrEqual(0.051);
          expect(r.sample + 0.05, `${c.key} ${r.player} sample`).toBeGreaterThanOrEqual(r.required);
          if (p !== 'all') expect(r.position_group, `${c.key}/${p}`).toBe(p);
          if (i > 0) {
            const prev = rows[i - 1];
            if (c.lower_is_better) expect(r.value).toBeGreaterThanOrEqual(prev.value);
            else expect(r.value).toBeLessThanOrEqual(prev.value);
            if (ranked) {
              expect(r.rank).toBeGreaterThanOrEqual(prev.rank);
              if (r.value === prev.value) expect(r.rank).toBe(prev.rank);
            }
          } else if (ranked) {
            expect(r.rank).toBe(1);
          }
          if (!ranked) expect(r.rank, `${c.key} ${r.player} rank`).toBeNull();
        }
      }
    }
  });

  it('gives every box-score card a through date, and empty cards the panel text and a reason', () => {
    for (const c of DATA.cards) {
      if (c.kind !== 'rapm') expect(c.through_date, c.key).toBe(DATA.through_date);
      else if (c.through_date === null) expect(c.through_date_null_reason, c.key).toBeTruthy();
      // RAPM: the last game in the RAPM input (front-office#450), never after the box scores.
      else expect(c.through_date <= DATA.through_date, c.key).toBe(true);
      const empty = c.qualified_count.all === 0;
      expect(c.status, c.key).toBe(empty ? 'not_enough_games' : 'ok');
      if (empty) {
        expect(c.status_text).toBe('Not enough games yet');
        expect(c.null_reason, c.key).toBeTruthy();
      }
    }
  });

  it('never shows a past-season RAPM fit', () => {
    const season = DATA.season as string;
    for (const c of DATA.cards.filter((x: { kind: string }) => x.kind === 'rapm')) {
      if (c.status === 'ok') expect(DATA.sources.rapm, 'RAPM shown from a different season').toContain(season);
    }
  });

  it('season totals agree with the cards (team games, game ids)', () => {
    const tg = DATA.season_totals.team_games;
    expect(tg.team_id.length).toBe(tg.games.length);
    const maxGames = Math.max(...tg.games);
    for (const c of DATA.cards) for (const r of c.leaders.all) expect(r.team_games_played).toBeLessThanOrEqual(maxGames);
    expect(new Set(DATA.season_totals.game_ids).size).toBe(DATA.season_totals.game_ids.length);
  });

  it('carries the standard scores on every row, the same in all and position lists, null unless ranked', () => {
    const ss = DATA.standard_scores;
    if (!ss) return;
    expect(ss.season).toBe(DATA.season);
    const F = ['percentile_league', 'z_league', 'percentile_position', 'z_position'] as const;
    for (const c of DATA.cards) {
      const meta = ss.stats[c.key];
      expect(meta, c.key).toBeTruthy();
      const byId = new Map<string, Record<string, unknown>>();
      for (const r of c.leaders.all) byId.set(r.player_id, r);
      for (const p of POSITIONS) {
        for (const r of c.leaders[p]) {
          expect(r.key, `${c.key}/${p}`).toBe(c.key);
          for (const f of F) {
            expect(f in r, `${c.key}/${p} ${f}`).toBe(true);
            if (meta.status !== 'ranked') expect(r[f], `${c.key} ${f}`).toBeNull();
          }
          const a = byId.get(r.player_id);
          if (a) for (const f of F) expect(r[f], `${c.key}/${p} ${r.player} ${f}`).toBe(a[f]);
        }
      }
    }
  });

  it('ranks no RAPM card below the reliability bar (split-half 0.7; owner rule, front-office#451)', () => {
    const block: StandardScoresBlock | null = DATA.standard_scores ?? null;
    const rapm = DATA.cards.filter((c: { kind: string }) => c.kind === 'rapm');
    expect(rapm).toHaveLength(3);
    for (const c of rapm) {
      const meta = block?.stats?.[c.key] ?? null;
      const state = leaderCardReliability(c, block);
      // Ranked only when the stat itself is ranked at >= 0.7 split-half agreement.
      if (state === 'ranked') {
        expect(meta?.status, c.key).toBe('ranked');
        expect(meta?.split_half_agreement ?? 0, c.key).toBeGreaterThanOrEqual(0.7);
      }
      for (const p of POSITIONS) {
        for (const r of c.leaders[p]) {
          // The panel never shows a rank below the bar.
          if (state !== 'ranked') expect(leaderDisplayRank(c, r, block), `${c.key}/${p} ${r.player}`).toBeNull();
          // Files written since #451 carry the gate themselves.
          if (c.reliability_status && c.reliability_status !== 'ranked') expect(r.rank, `${c.key}/${p}`).toBeNull();
        }
        if (c.reliability_status === 'hidden' || c.reliability_status === 'pending_335') expect(c.leaders[p], c.key).toHaveLength(0);
      }
      if (c.reliability_status) {
        expect(c.reliability_status, c.key).toBe(meta?.status ?? 'pending_335');
        if (c.reliability_status !== 'ranked') expect(c.reliability_note, c.key).toBeTruthy();
      }
    }
  });

  it('the gate itself: a RAPM card below 0.7 (early read, hidden, no figure) shows no rank', () => {
    const row = { rank: 1 };
    const card = (status: 'ranked' | 'early_read' | 'hidden' | 'pending_335' | null) => ({
      key: 'orapm', kind: 'rapm' as const, reliability_status: status,
    });
    const meta = (status: 'ranked' | 'early_read' | 'hidden' | 'pending_335') =>
      ({ convention_version: 1, season: '2026-27', outlier_abs_z: 2, stats: { orapm: { status } } }) as unknown as StandardScoresBlock;
    expect(leaderDisplayRank(card('ranked'), row, meta('ranked'))).toBe(1);
    expect(leaderDisplayRank(card(null), row, meta('ranked'))).toBe(1);
    for (const s of ['early_read', 'hidden', 'pending_335'] as const) {
      expect(leaderDisplayRank(card(null), row, meta(s)), s).toBeNull();
      expect(leaderDisplayRank(card(s), row, meta('ranked')), s).toBeNull();
    }
    // No figure anywhere: below the bar.
    expect(leaderDisplayRank(card(null), row, null)).toBeNull();
    expect(leaderCardReliability(card(null), null)).toBe('hidden');
    expect(leaderCardReliability(card(null), meta('early_read'))).toBe('early_read');
    // Box-score cards are not gated here.
    expect(leaderDisplayRank({ key: 'pts', kind: 'per_game' as const, reliability_status: null }, row, meta('hidden'))).toBe(1);
  });

  // Gated on content, not on schema_version alone: an evening refresh of a
  // schema-1 file writes no player table, and a game-window failure (ruling R12)
  // writes a schema-2 file without windows or recent_games. Whatever is present
  // is checked in full.
  it('carries schema-2 content only together: windows need the player table and recent_games', () => {
    if (DATA.windows !== undefined) {
      expect(DATA.players, 'windows without a player table').toBeDefined();
      expect(DATA.recent_games, 'windows without recent_games').toBeDefined();
    }
    if (DATA.recent_games !== undefined) expect(DATA.windows, 'recent_games without windows').toBeDefined();
    if (DATA.players !== undefined) expect(DATA.schema_version).toBeGreaterThanOrEqual(2);
  });

  describe.skipIf(DATA.players === undefined)('filtered views (when the file has a player table)', () => {
    it('gives every card 24 views, and all.all.<pos> equals leaders[pos]', () => {
      checkCardViews(DATA);
    });
    it('every season-card p is inside the player table', () => {
      checkIndices(DATA);
    });
  });

  describe.skipIf(DATA.windows === undefined)('game windows (when the file has them)', () => {
    it('has windows 5, 9 and 18, with cards only for the six window stats', () => {
      checkWindows(DATA);
    });
    it('ranks nobody in a window card that is not ranked, and every p is inside the player table', () => {
      checkWindowRanks(DATA);
      checkIndices(DATA);
    });
  });

  it('stays within the size budget (1.5 MiB)', () => {
    expect(Buffer.byteLength(RAW, 'utf-8')).toBeLessThanOrEqual(1_572_864);
  });

  // The shapes the writers can produce from this file pass the same checks.
  describe('file shapes the writers produce', () => {
    const clone = () => JSON.parse(RAW);
    it('without windows and recent_games (a game-window failure, ruling R12)', () => {
      const d = clone();
      delete d.windows;
      delete d.recent_games;
      const r = PayloadSchema.safeParse(d);
      expect(r.success, r.success ? '' : JSON.stringify(r.error.issues.slice(0, 5), null, 2)).toBe(true);
      if (d.players !== undefined) {
        checkCardViews(d);
        checkIndices(d);
      }
    });
    it('schema 1 (an evening refresh of a file without a player table)', () => {
      const d = clone();
      for (const k of ['players', 'team_conferences', 'filters', 'windows', 'recent_games', 'default_window']) delete d[k];
      for (const c of d.cards) delete c.views;
      d.schema_version = 1;
      const r = PayloadSchema.safeParse(d);
      expect(r.success, r.success ? '' : JSON.stringify(r.error.issues.slice(0, 5), null, 2)).toBe(true);
    });
    it('a waiting window has through_date null and no cards', () => {
      // Self-contained: every block a schema-2 writer emits with windows is set
      // here (as R/leaders_filters.R and R/leaders_windows.R write them), so the
      // test does not depend on whether the committed file is schema 1 or 2.
      // Only the season-card blocks come from the file; their views are dropped
      // because the player table here is empty.
      const waitingFile = (windows: unknown[]) => {
        const d = clone();
        for (const c of d.cards) delete c.views;
        return {
          ...d,
          schema_version: 2,
          default_window: 'season',
          players: { fields: ['player_id', 'player', 'team', 'position', 'position_group', 'conference', 'rookie'], rows: [] },
          team_conferences: { BOS: 'East', LAL: 'West' },
          filters: {
            position: POSITIONS.map((k) => ({ key: k, label: k === 'all' ? 'All' : k })),
            conference: [{ key: 'all', label: 'All' }, { key: 'East', label: 'East' }, { key: 'West', label: 'West' }],
            players: [{ key: 'all', label: 'All players' }, { key: 'rookies', label: 'Rookies' }],
          },
          windows,
          recent_games: { fields: ['game_id', 'game_date', 'player_id', 'team', 'opp', 'min', ...WINDOW_STATS], rows: [] },
        };
      };
      const d = waitingFile([5, 9, 18].map((games) => ({ games, status: 'waiting', through_date: null, league_games: 40, opens_after_league_games: 150 })));
      const r = PayloadSchema.safeParse(d);
      expect(r.success, r.success ? '' : JSON.stringify(r.error.issues.slice(0, 5), null, 2)).toBe(true);
      checkWindows(d);
      const noKey = waitingFile([{ games: 5, status: 'waiting', league_games: 40, opens_after_league_games: 150 }]);
      expect(PayloadSchema.safeParse(noKey).success, 'a waiting window without through_date').toBe(false);
    });
  });

  it('carries no betting vocabulary', () => {
    expect(RAW).not.toMatch(FORBIDDEN_BETTING_RE);
  });
});
