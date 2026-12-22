/**
 * Game-flow archive file contract (`web/public/data/flow/<espn_game_id>.json`)
 * and the archiver's state file (`web/public/data/flow/_state.json`).
 *
 * The top-level shape is shared byte-for-byte with the NBA repo
 * (kailot-harris/NBA_analytics#371); anything sport-specific lives only in a
 * play's optional `nba` / `nfl` block. Plays are stored in ESPN feed order
 * (game order) and `order` is the index in `plays` (never ESPN's
 * sequenceNumber, which is log order).
 *
 * `homeWp` (per play) and `wpInputs` (per game) are the home team's win
 * probability after each play, computed once when the file is written, and the
 * pre-game inputs it used. They are stored, not recomputed in the browser, so
 * values derived from them do not move when the live model is refit. When the
 * pre-game inputs are not available both `wpInputs` fields and every `homeWp`
 * are null; no substitute value is stored.
 */
import { z } from 'zod';
import { NflPlayFieldsShape } from '@/lib/flow/nflPlayFields';

export const FLOW_SCHEMA_VERSION = 1;

const isoDateTime = z.string().refine((s) => !Number.isNaN(Date.parse(s)), { message: 'not an ISO-8601 date-time' });

/**
 * One player on an NFL play, from ESPN's core API plays feed: the athlete id
 * and ESPN's participant `type` verbatim as the role (e.g. passer, receiver,
 * rusher, tackler, assistedBy, punter, returner, other).
 *
 * `name` and `side` are the player's display name and the team they play for,
 * resolved at archive time from the summary feed's own box score rather than
 * inferred from the role (NFL_analytics#290). Both are null for a player the
 * box score does not list, which in practice means a player who recorded no
 * statistic at all -- a long snapper, or a lineman flagged for a penalty.
 *
 * Storing the side is what lets a reader place a player on a kickoff, a punt or
 * a turnover return, where the role alone is misleading: after a change of
 * possession the tacklers are the team that just had the ball. Storing the name
 * is what lets a past game show who an award belongs to, since nothing else
 * published maps an ESPN athlete id to a person.
 */
export const NflParticipantSchema = z
  .object({
    athleteId: z.string().min(1),
    role: z.string().min(1),
    name: z.string().min(1).nullable(),
    side: z.enum(['home', 'away']).nullable(),
  })
  .strict();
export type NflParticipant = z.infer<typeof NflParticipantSchema>;

/** NFL-only fields per play. Everything the replay, the win-probability curve and the drive heat need. */
export const NflPlayBlockSchema = z
  .object({
    /** ESPN sequenceNumber (log order; kept as an id only, never sorted on). */
    seq: z.number().finite(),
    /** 0-based index of the drive in ESPN's drive list; one replay burst per drive. */
    driveIndex: z.number().int().nonnegative(),
    driveId: z.string().nullable(),
    /** ESPN team id with the ball at the snap, when given. */
    teamId: z.string().nullable(),
    down: z.number().int().nullable(),
    distance: z.number().int().nullable(),
    /** ESPN `start.yardLine` as sent (yards from the home goal line; see espnAdapter.yardline100From). */
    yardLine: z.number().int().nullable(),
    /** ESPN `start.yardsToEndzone` as sent, when given. */
    yardsToEndzone: z.number().int().nullable(),
    /** "3rd & 4" style text at the snap. */
    downDistance: z.string().nullable(),
    /** "KC 29" style ball position at the snap. */
    ballOn: z.string().nullable(),
    yards: z.number().int().nullable(),
    turnover: z.boolean(),
    penalty: z.boolean(),
    /** Drive summary fields, repeated on every play of the drive (the shared contract has no drive list). */
    driveTeamId: z.string().nullable(),
    driveResult: z.string(),
    driveIsScore: z.boolean(),
    driveStartText: z.string(),
    driveYards: z.number().int().nullable(),
    driveOffensivePlays: z.number().int().nullable(),
    driveTime: z.string(),
    /**
     * Players on the play with their roles, in ESPN's listed order (core API
     * plays feed joined on play id). Empty when the play has no core match or
     * the core feed could not be read. The play's `athleteIds` are the unique
     * ids from this list, in the same order.
     */
    participants: z.array(NflParticipantSchema),
    /**
     * Structured play facts (NFL_analytics#463): penalties[], noPlay, passDepth,
     * passSide, runGap, kickYards, kickResult and the true-only flags. All
     * optional: archives written before #463 have none, and each is written only
     * when it has a value. Allowed values: lib/flow/nflPlayFields.ts.
     */
    ...NflPlayFieldsShape,
  })
  .strict();
export type NflPlayBlock = z.infer<typeof NflPlayBlockSchema>;

export const FlowPlaySchema = z
  .object({
    order: z.number().int().nonnegative(),
    period: z.number().int().positive(),
    clockSec: z.number().finite().nonnegative(),
    wallclock: isoDateTime.nullable(),
    homeScore: z.number().int().nonnegative(),
    awayScore: z.number().int().nonnegative(),
    side: z.enum(['home', 'away']).nullable(),
    type: z.string(),
    text: z.string(),
    scoring: z.boolean(),
    athleteIds: z.array(z.string()),
    /** Home win probability after this play (0..1), null when the game has no pre-game inputs. */
    homeWp: z.number().min(0).max(1).nullable(),
    nba: z.record(z.string(), z.unknown()).optional(),
    nfl: NflPlayBlockSchema.optional(),
  })
  .strict();
export type FlowPlay = z.infer<typeof FlowPlaySchema>;

export const FlowTeamSchema = z
  .object({ id: z.string().min(1), abbr: z.string().min(1), name: z.string(), score: z.number().int().nonnegative() })
  .strict();
export type FlowTeam = z.infer<typeof FlowTeamSchema>;

export const FlowWpInputsSchema = z
  .object({ margin: z.number().finite().nullable(), sigma: z.number().positive().finite().nullable() })
  .strict();
export type FlowWpInputs = z.infer<typeof FlowWpInputsSchema>;

export const FlowArchiveSchema = z
  .object({
    schemaVersion: z.literal(FLOW_SCHEMA_VERSION),
    sport: z.enum(['nba', 'nfl']),
    gameId: z.string().min(1),
    /** NFL: the season's starting year (nflverse / ESPN `season.year`), e.g. 2026 for the 2026-27 season. */
    season: z.number().int(),
    date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    generatedAt: isoDateTime,
    status: z.literal('final'),
    home: FlowTeamSchema,
    away: FlowTeamSchema,
    periods: z.number().int().positive(),
    /** Pre-game inputs behind homeWp: projected home margin and margin sigma; both null when not available. */
    wpInputs: FlowWpInputsSchema,
    plays: z.array(FlowPlaySchema),
  })
  .strict()
  .superRefine((f, ctx) => {
    const hasInputs = f.wpInputs.margin != null && f.wpInputs.sigma != null;
    if ((f.wpInputs.margin == null) !== (f.wpInputs.sigma == null)) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, path: ['wpInputs'], message: 'margin and sigma are both set or both null' });
    }
    f.plays.forEach((p, i) => {
      if ((p.homeWp != null) !== hasInputs) {
        ctx.addIssue({ code: z.ZodIssueCode.custom, path: ['plays', i, 'homeWp'], message: hasInputs ? 'homeWp missing' : 'homeWp without pre-game inputs' });
      }
    });
    f.plays.forEach((p, i) => {
      if (p.order !== i) ctx.addIssue({ code: z.ZodIssueCode.custom, path: ['plays', i, 'order'], message: `order ${p.order} at index ${i}` });
    });
  });
export type FlowArchive = z.infer<typeof FlowArchiveSchema>;

export const FlowStateGameSchema = z
  .object({
    start: isoDateTime,
    expectedEnd: isoDateTime.nullable(),
    nextCheck: isoDateTime,
    step: z.number().int().nonnegative(),
    status: z.enum(['pending', 'archived']),
    // Set while an archived file has no players on any play (the core plays feed
    // failed when it was written): how many re-fetches have also failed. Removed
    // once a re-fetch fills the players in. See lib/flow/gate.ts playersRetry.
    playersRetries: z.number().int().nonnegative().optional(),
  })
  .strict();
export type FlowStateGame = z.infer<typeof FlowStateGameSchema>;

export const FlowMediansSchema = z
  .object({
    regulationSec: z.number().finite().positive().nullable(),
    regulationN: z.number().int().nonnegative(),
    perOtSec: z.number().finite().positive().nullable(),
    perOtN: z.number().int().nonnegative(),
  })
  .strict();
export type FlowMedians = z.infer<typeof FlowMediansSchema>;

export const FlowStateSchema = z
  .object({
    schemaVersion: z.literal(FLOW_SCHEMA_VERSION),
    medians: FlowMediansSchema,
    games: z.record(z.string(), FlowStateGameSchema),
  })
  .strict();
export type FlowState = z.infer<typeof FlowStateSchema>;

export const emptyFlowState = (): FlowState => ({
  schemaVersion: FLOW_SCHEMA_VERSION,
  medians: { regulationSec: null, regulationN: 0, perOtSec: null, perOtN: 0 },
  games: {},
});
