/**
 * player_leaders.json contract (MLB-Analytics#163; leaders panel on /players).
 *
 * Written by build_player_leaders.R and patched by tools/refresh_live_results.R.
 * Verifies schema, 17 MLB stats across batting & pitching, config.R minimums,
 * scaled qualifying rule (minimum * team_games_played / 162), ranking order,
 * top-10 cap, through dates, and zero betting vocabulary.
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import { z } from 'zod';
import { DATA_DIR } from '../helpers/datasets';
import { StandardScoresBlockSchema, ssPercentile, ssZ } from './schemas';
import { LEADER_VIEW_ROW_FIELDS, type LeaderCard, type PlayerLeadersPayload } from '../../lib/playerLeadersTypes';

const FILE = path.join(DATA_DIR, 'player_leaders.json');
const RAW = fs.readFileSync(FILE, 'utf-8');
const DATA = JSON.parse(RAW);
const CONFIG_R = fs.readFileSync(path.join(process.cwd(), '..', 'config.R'), 'utf-8');

const FORBIDDEN_BETTING_RE =
  /\b(odds|lines?|spreads?|picks?|props?|wagers?|edges?|bets?|betting|sportsbook|moneyline|parlay|vig|juice|handicap)\b/i;
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const POSITIONS = ['all', 'IF', 'OF', 'C_DH', 'SP', 'RP'] as const;

const EXPECTED_CARDS: Record<string, string> = {
  avg: 'batting',
  obp: 'batting',
  slg: 'batting',
  ops: 'batting',
  hr: 'batting',
  sb: 'batting',
  woba: 'batting',
  k_pct: 'batting',
  bb_pct: 'batting',
  barrel_pct: 'batting',
  era: 'pitching',
  fip: 'pitching',
  whip: 'pitching',
  p_k_pct: 'pitching',
  p_bb_pct: 'pitching',
  ip: 'pitching',
  saves: 'pitching',
};
const LOWER = new Set(['k_pct', 'era', 'fip', 'whip', 'p_bb_pct']);

function configConstant(name: string): number {
  const m = CONFIG_R.match(new RegExp(`^${name}\\s*<-\\s*(\\d+)L?\\s*$`, 'm'));
  if (!m) throw new Error(`config.R has no ${name}`);
  return Number(m[1]);
}
const BASE = configConstant('LEADERS_FULL_SEASON_GAMES');

const RowSchema = z
  .object({
    rank: z.number().int().positive(),
    player_id: z.string().min(1),
    player: z.string().min(1),
    team: z.string().min(2),
    position: z.string().nullable().optional(),
    position_group: z.enum(['IF', 'OF', 'C_DH', 'SP', 'RP']).nullable().optional(),
    value: z.number().finite(),
    sample: z.number().nonnegative(),
    required: z.number().nonnegative(),
    team_games_played: z.number().int().positive(),
    key: z.string().min(1).optional(),
    percentile_league: ssPercentile.optional(),
    z_league: ssZ.optional(),
    percentile_position: ssPercentile.optional(),
    z_position: ssZ.optional(),
  })
  .strict();

// Every qualified player of a ranked card (MLB-Analytics#329), in LEADER_VIEW_ROW_FIELDS order.
const ViewRowSchema = z.tuple([
  z.number().int().min(0),
  z.number().int().min(1),
  z.number().finite(),
  z.number().nonnegative(),
  z.number().nonnegative(),
  ssPercentile,
  ssZ,
  ssPercentile,
  ssZ,
]);
const ViewsSchema = z
  .object({ 'all.all.all': z.object({ count: z.number().int().min(0), rows: z.array(ViewRowSchema) }).strict() })
  .strict();
// One row per player and group: a player who bats and pitches has two, on the same MLBAM id.
const PlayerTableSchema = z
  .object({
    fields: z.tuple([
      z.literal('player_id'),
      z.literal('player'),
      z.literal('team'),
      z.literal('position'),
      z.literal('position_group'),
    ]),
    rows: z.array(
      z.tuple([
        z.string().regex(/^\d+$/),
        z.string().min(1),
        z.string().min(2),
        z.string().nullable(),
        z.enum(['IF', 'OF', 'C_DH', 'SP', 'RP']).nullable(),
      ]),
    ),
  })
  .strict();

const CardSchema = z
  .object({
    key: z.string(),
    label: z.string().min(1),
    group: z.enum(['batting', 'pitching']),
    kind: z.enum(['rate', 'counting', 'statcast']),
    format: z.enum(['avg', 'era', 'ip', 'pct', 'int']),
    lower_is_better: z.boolean(),
    unit: z.enum(['pa', 'bf', 'app', 'relief_app']),
    unit_label: z.string().min(1),
    minimum_full_season: z.number().positive(),
    minimum_constant: z.string().regex(/^LEADERS_MIN_/),
    through_date: z.string().regex(DATE_RE).nullable(),
    through_date_null_reason: z.string().min(1).nullable().optional(),
    noise_note: z.boolean(),
    noise_note_text: z.string().min(1).nullable().optional(),
    status: z.enum(['ok', 'not_enough_games']),
    status_text: z.string().nullable().optional(),
    null_reason: z.string().min(1).nullable().optional(),
    candidates: z.number().int().nonnegative(),
    qualified_count: z
      .object({
        all: z.number().int(),
        IF: z.number().int(),
        OF: z.number().int(),
        C_DH: z.number().int(),
        SP: z.number().int(),
        RP: z.number().int(),
      })
      .strict(),
    leaders: z
      .object({
        all: z.array(RowSchema),
        IF: z.array(RowSchema),
        OF: z.array(RowSchema),
        C_DH: z.array(RowSchema),
        SP: z.array(RowSchema),
        RP: z.array(RowSchema),
      })
      .strict(),
    views: ViewsSchema.optional(),
  })
  .strict();

const PayloadSchema = z
  .object({
    schema_version: z.literal(1),
    generated_at: z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/),
    season: z.string().regex(/^\d{4}$/),
    through_date: z.string().regex(DATE_RE).nullable(),
    position_filters: z.array(z.object({ key: z.enum(POSITIONS), label: z.string() }).strict()).length(6),
    groups: z.array(z.object({ key: z.enum(['batting', 'pitching']), label: z.string() }).strict()).length(2),
    cards: z.array(CardSchema),
    methods: z
      .object({
        scaling_rule: z.string(),
        scaling_text: z.string(),
        traded_players: z.string().min(1),
        position_note: z.string().min(1),
        study_source_commit: z.string().regex(/^[0-9a-f]{40}$/),
        base_games: z.number().int(),
        qualified_rows: z.string().min(1),
        minimums: z.array(
          z.object({ key: z.string(), minimum_full_season: z.number(), constant: z.string() }).passthrough(),
        ),
      })
      .passthrough(),
    sources: z.record(z.string()),
    season_totals: z
      .object({
        description: z.string(),
        game_ids: z.array(z.string()),
        guts: z.record(z.number()),
        team_games: z
          .object({ team_id: z.array(z.string()), team: z.array(z.string()), games: z.array(z.number()) })
          .strict(),
        batters: z.record(z.array(z.union([z.string(), z.number(), z.null()]))),
        pitchers: z.record(z.array(z.union([z.string(), z.number(), z.null()]))),
      })
      .strict(),
    players: PlayerTableSchema,
    standard_scores: StandardScoresBlockSchema.optional(),
  })
  .strict();

describe('player_leaders.json', () => {
  it('matches the schema', () => {
    const r = PayloadSchema.safeParse(DATA);
    expect(r.success, r.success ? '' : JSON.stringify(r.error.issues.slice(0, 5), null, 2)).toBe(true);
  });

  it('has all 17 MLB cards in batting and pitching groups', () => {
    expect(DATA.cards).toHaveLength(17);
    const byKey = Object.fromEntries(DATA.cards.map((c: { key: string; group: string }) => [c.key, c.group]));
    expect(byKey).toEqual(EXPECTED_CARDS);
  });

  it('matches config.R minimums and scaling rule', () => {
    expect(BASE).toBe(162);
    expect(DATA.methods.base_games).toBe(162);
    for (const c of DATA.cards) {
      expect(c.minimum_full_season).toBe(configConstant(c.minimum_constant));
      expect(c.lower_is_better).toBe(LOWER.has(c.key));
      for (const pos of POSITIONS) {
        const rows = c.leaders[pos];
        expect(rows.length).toBeLessThanOrEqual(10);
        for (let i = 0; i < rows.length; i++) {
          const row = rows[i];
          expect(row.sample).toBeGreaterThanOrEqual(row.required - 0.05);
          expect(row.required).toBeCloseTo((c.minimum_full_season * row.team_games_played) / BASE, 1);
          if (i > 0) {
            const prev = rows[i - 1];
            if (c.lower_is_better) expect(row.value).toBeGreaterThanOrEqual(prev.value - 1e-9);
            else expect(row.value).toBeLessThanOrEqual(prev.value + 1e-9);
          }
        }
      }
    }
  });

  it('contains zero betting vocabulary', () => {
    expect(FORBIDDEN_BETTING_RE.test(RAW)).toBe(false);
  });
});

describe('every qualified player of a ranked card (MLB-Analytics#329)', () => {
  const data = DATA as PlayerLeadersPayload;
  const stats = data.standard_scores!.stats;
  const ranked = data.cards.filter((c) => stats[c.key].status === 'ranked');
  const table = data.players?.rows ?? [];
  const rowsOf = (c: LeaderCard) => c.views?.['all.all.all'].rows ?? [];
  const col = (name: (typeof LEADER_VIEW_ROW_FIELDS)[number]) => LEADER_VIEW_ROW_FIELDS.indexOf(name);

  it('ranked cards have one row per qualified player, overall and per position; no other card has rows', () => {
    expect(ranked.length).toBeGreaterThan(0);
    for (const c of ranked) {
      const rows = rowsOf(c);
      expect(c.views?.['all.all.all'].count, c.key).toBe(c.qualified_count.all);
      expect(new Set(rows.map((r) => r[0])).size, c.key).toBe(rows.length);
      const count = (g: string) => rows.filter((r) => table[r[0]]?.[4] === g).length;
      const counts = Object.fromEntries(POSITIONS.map((p) => [p, p === 'all' ? rows.length : count(p)]));
      expect(counts, c.key).toEqual(c.qualified_count);
    }
    for (const c of data.cards) if (!ranked.includes(c)) expect(c.views, c.key).toBeUndefined();
  });

  it('the first ten rows, overall and per position, are the top 10 the card already shows', () => {
    for (const c of ranked) {
      for (const p of POSITIONS) {
        const inList = rowsOf(c).filter((r) => p === 'all' || table[r[0]]?.[4] === p);
        // Ranks inside a position list start again at 1, so they are compared in `all` only.
        const fields = LEADER_VIEW_ROW_FIELDS.slice(p === 'all' ? 1 : 2);
        const first = inList.slice(0, 10).map((r) => {
          const [player_id, player, team, position, position_group] = table[r[0]] ?? [];
          return { player_id, player, team, position: position ?? null, position_group: position_group ?? null, ...Object.fromEntries(fields.map((f) => [f, r[col(f)]])) };
        });
        const shown = c.leaders[p].map((r) => {
          const { team_games_played, key, rank, ...rest } = r;
          void team_games_played;
          void key;
          const row = { ...rest, position: rest.position ?? null, position_group: rest.position_group ?? null };
          return p === 'all' ? { ...row, rank } : row;
        });
        expect(first, `${c.key}/${p}`).toEqual(shown);
      }
    }
  });

  it('a position figure is there exactly when the group has 10 or more', () => {
    for (const c of ranked) {
      const sizes = stats[c.key].peer_groups.position as Record<string, number>;
      expect(rowsOf(c).length, c.key).toBeGreaterThan(0);
      for (const r of rowsOf(c)) {
        const [, name, , , group] = table[r[0]] ?? [];
        const big = group != null && (sizes[group] ?? 0) >= 10;
        expect(r[col('percentile_position')] !== null, `${c.key} ${name}`).toBe(big);
        expect(r[col('z_position')] !== null, `${c.key} ${name}`).toBe(big);
        expect(r[col('percentile_league')], `${c.key} ${name}`).not.toBeNull();
      }
    }
  });

  it('the player table has each player and group once, sorted by id, and nobody without a row', () => {
    const ids = table.map((r) => r[0]);
    expect(ids.length).toBeGreaterThan(0);
    expect(ids).toEqual([...ids].sort());
    expect(new Set(table.map((r) => `${r[0]}|${r[4]}`)).size).toBe(table.length);
    const used = new Set(ranked.flatMap((c) => rowsOf(c).map((r) => r[0])));
    expect(used.size).toBe(table.length);
  });

  it('every row joins to the season totals on the MLBAM id, in the role the card is about', () => {
    const totals = { batting: data.season_totals.batters, pitching: data.season_totals.pitchers };
    for (const c of ranked) {
      const known = new Set(totals[c.group].player_id);
      expect(rowsOf(c).length, c.key).toBeGreaterThan(0);
      expect(rowsOf(c).filter((r) => !known.has(table[r[0]]?.[0])), c.key).toEqual([]);
      for (const r of rowsOf(c)) {
        const pitcher = ['SP', 'RP'].includes(table[r[0]]?.[4] ?? '');
        expect(pitcher, `${c.key} ${table[r[0]]?.[1]}`).toBe(c.group === 'pitching');
      }
    }
  });
});
