/**
 * Game-flow archive contract (NBA_analytics#371, shared with NFL_analytics#288).
 *
 * One file per finished game at web/public/data/flow/<espn_game_id>.json, written only by
 * the archive job (web/scripts/archive-flow.mjs). The header and play fields below are
 * identical across sports; anything sport-specific lives only in the optional per-play
 * `nba` / `nfl` block. Plays are stored in ESPN feed order (game order), never in
 * sequenceNumber order, and `order` is the play's index in the stored array.
 *
 * Win probability is stored, not recomputed: each play carries `homeWp`, the home team's
 * win probability after the play, computed when the archive is written with the live
 * companion's function and inputs, and `wpInputs` records the pre-game margin and sigma
 * used. A game without pre-game inputs stores null for both and for every `homeWp`
 * (never a substitute). Stored values do not move when the model is refit.
 *
 * The state file (flow/_state.json) drives the producer's gate; see lib/flow/gate.ts.
 */
import { z } from 'zod';

export const FLOW_SCHEMA_VERSION = 1;

const IsoUtc = z.string().refine((s) => Number.isFinite(Date.parse(s)), 'not an ISO-8601 timestamp');

export const FlowTeamSchema = z.object({
  id: z.string().min(1),
  abbr: z.string().min(1),
  name: z.string(),
  score: z.number().int().nonnegative(),
});
export type FlowTeam = z.infer<typeof FlowTeamSchema>;

/** NBA-only play detail: what the box-stat modules need that the shared fields lack. */
export const NbaPlayBlockSchema = z.object({
  /** Points on the play (ESPN scoreValue; 0 when not scoring). */
  points: z.number().int().nonnegative(),
  /** ESPN shootingPlay: a field goal or free throw attempt. */
  shooting: z.boolean(),
  /** ESPN pointsAttempted (3 = three-point attempt), when given. */
  pointsAttempted: z.number().int().nonnegative().nullable(),
  /** Display names, parallel to athleteIds ('' when ESPN's box score has no name). */
  athleteNames: z.array(z.string()),
  /** Team side of each athlete, parallel to athleteIds, from ESPN's box score roster. */
  athleteSides: z.array(z.enum(['home', 'away']).nullable()),
});
export type NbaPlayBlock = z.infer<typeof NbaPlayBlockSchema>;

/** NFL block: owned by the NFL repo; accepted here as an opaque object so the shared schema stays one shape. */
const NflPlayBlockSchema = z.record(z.unknown());

export const FlowPlaySchema = z.object({
  order: z.number().int().nonnegative(),
  period: z.number().int().positive(),
  /** Game clock left in the period, in seconds. */
  clockSec: z.number().nonnegative(),
  wallclock: IsoUtc.nullable(),
  homeScore: z.number().int().nonnegative(),
  awayScore: z.number().int().nonnegative(),
  side: z.enum(['home', 'away']).nullable(),
  type: z.string(),
  text: z.string(),
  scoring: z.boolean(),
  athleteIds: z.array(z.string()),
  /** Home team's win probability after this play (0..1), fixed at archive time; null without pre-game inputs. */
  homeWp: z.number().min(0).max(1).nullable(),
  nba: NbaPlayBlockSchema.optional(),
  nfl: NflPlayBlockSchema.optional(),
});
export type FlowPlay = z.infer<typeof FlowPlaySchema>;

/** The win-probability inputs used for `homeWp` (null when the game had none). */
export const FlowWpInputsSchema = z.object({
  /** Pre-game expected home margin, in points. */
  margin: z.number().finite().nullable(),
  /** Margin standard deviation (live_params.json margin_sigma at archive time). */
  sigma: z.number().positive().nullable(),
});
export type FlowWpInputs = z.infer<typeof FlowWpInputsSchema>;

export const FlowArchiveSchema = z
  .object({
    schemaVersion: z.literal(FLOW_SCHEMA_VERSION),
    sport: z.enum(['nba', 'nfl']),
    gameId: z.string().min(1),
    /** Repo season convention: the season's end year (2026-27 -> 2027), as in games/<id>.json. */
    season: z.number().int(),
    date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    generatedAt: IsoUtc,
    status: z.literal('final'),
    home: FlowTeamSchema,
    away: FlowTeamSchema,
    periods: z.number().int().positive(),
    wpInputs: FlowWpInputsSchema,
    plays: z.array(FlowPlaySchema),
  })
  .superRefine((a, ctx) => {
    const hasInputs = a.wpInputs.margin != null && a.wpInputs.sigma != null;
    a.plays.forEach((p, i) => {
      if (p.order !== i) ctx.addIssue({ code: z.ZodIssueCode.custom, path: ['plays', i, 'order'], message: `order ${p.order} at index ${i}` });
      if ((p.homeWp != null) !== hasInputs) {
        ctx.addIssue({ code: z.ZodIssueCode.custom, path: ['plays', i, 'homeWp'], message: hasInputs ? 'homeWp missing although wpInputs are set' : 'homeWp set without wpInputs' });
      }
    });
  });
export type FlowArchive = z.infer<typeof FlowArchiveSchema>;

export const FlowGameStateSchema = z.object({
  start: IsoUtc,
  expectedEnd: IsoUtc.nullable(),
  nextCheck: IsoUtc,
  step: z.number().int().nonnegative(),
  status: z.enum(['pending', 'archived']),
});
export type FlowGameState = z.infer<typeof FlowGameStateSchema>;

export const FlowMediansSchema = z.object({
  regulationSec: z.number().positive().nullable(),
  regulationN: z.number().int().nonnegative(),
  perOtSec: z.number().positive().nullable(),
  perOtN: z.number().int().nonnegative(),
});
export type FlowMedians = z.infer<typeof FlowMediansSchema>;

export const FlowStateSchema = z.object({
  schemaVersion: z.literal(FLOW_SCHEMA_VERSION),
  medians: FlowMediansSchema,
  games: z.record(FlowGameStateSchema),
});
export type FlowState = z.infer<typeof FlowStateSchema>;

export const EMPTY_FLOW_STATE: FlowState = {
  schemaVersion: FLOW_SCHEMA_VERSION,
  medians: { regulationSec: null, regulationN: 0, perOtSec: null, perOtN: 0 },
  games: {},
};
