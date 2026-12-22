/**
 * ESPN NFL summary -> game-flow archive file (see archiveSchema.ts).
 *
 * Plays come from the live adapter (`adaptSummary`), so the archive and the
 * live view read the same plays in the same (feed) order. The few raw fields
 * the adapter does not keep (play id, down, distance, yard line) are looked up
 * per play by ESPN sequenceNumber, which is used only as a join key. The site
 * summary has no play participants; those come from ESPN's core API plays
 * feed, joined on play id (loadCoreParticipants).
 */
import { z } from 'zod';
import { adaptSummary } from '@/lib/live/espnAdapter';
import { playHomeWps } from '@/lib/live/playWp';
import { pregameMargin } from '@/components/fo-shared/live/wp/nflLiveWp';
import type { LiveWpModel } from '@/components/fo-shared/live/wp/nflSituationWp';
import {
  PlayFieldError,
  buildPlayFields,
  emptyPlayFieldStats,
  gameClauseSides,
  gameNameIndex,
  structuredFromSummaryPlay,
  type PlayFieldStats,
  type RosterIndex,
  type StructuredPlay,
} from '@/lib/flow/nflPlayFields';
import { FLOW_SCHEMA_VERSION, FlowArchiveSchema, type FlowArchive, type FlowPlay, type NflParticipant } from '@/lib/flow/archiveSchema';

const HeaderSchema = z.object({
  id: z.string().min(1),
  season: z.object({ year: z.number().int() }),
  competitions: z
    .array(
      z.object({
        date: z.string().min(1),
        status: z.object({ type: z.object({ completed: z.boolean(), state: z.string().optional() }) }),
        competitors: z
          .array(
            z.object({
              homeAway: z.enum(['home', 'away']),
              score: z.union([z.string(), z.number()]).optional(),
              team: z.object({ id: z.string().min(1), abbreviation: z.string().min(1), displayName: z.string().optional() }),
            }),
          )
          .length(2),
      }),
    )
    .min(1),
});

/** ET calendar date (YYYY-MM-DD) of an instant: the date the scoreboard files the game under. */
export function etDate(iso: string): string {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'America/New_York' }).format(new Date(iso));
}

const intOrNull = (v: unknown): number | null => (typeof v === 'number' && Number.isInteger(v) ? v : null);

interface RawExtras {
  /** ESPN play id (the join key to the core API plays feed), when given. */
  id: string | null;
  down: number | null;
  distance: number | null;
  yardLine: number | null;
  yardsToEndzone: number | null;
  /** The play's structured penalty and review objects (NFL_analytics#463). */
  structured: StructuredPlay;
}

/** ESPN core API plays feed for one game: every play with its participants and their roles, in one page. */
export const CORE_API_BASE = 'https://sports.core.api.espn.com';
export const corePlaysUrl = (eventId: string, base: string = CORE_API_BASE) =>
  `${base}/v2/sports/football/leagues/nfl/events/${encodeURIComponent(eventId)}/competitions/${encodeURIComponent(eventId)}/plays?limit=1000`;

/** A player on a play as the core API plays feed gives them: an athlete id and a role. */
export type CoreParticipant = Pick<NflParticipant, 'athleteId' | 'role'>;

/** Players per ESPN play id, from the core API plays feed. */
export type ParticipantsByPlay = ReadonlyMap<string, CoreParticipant[]>;

const CorePlaysSchema = z.object({
  count: z.number().int().nonnegative(),
  items: z.array(
    z.object({
      id: z.string().min(1),
      participants: z
        .array(z.object({ type: z.string().optional(), athlete: z.object({ $ref: z.string().optional() }).optional() }))
        .optional(),
    }),
  ),
});

/** Athlete id from a core API athlete `$ref`: the path segment after `/athletes/`, before any `?`. */
export function athleteIdFromRef(ref: string): string | null {
  const m = /\/athletes\/([^/?#]+)/.exec(ref);
  return m ? m[1] : null;
}

/**
 * Parse the core API plays feed into players per play id. A participant
 * without an athlete id or a type is left out. Errors when the feed fails its
 * shape or is a partial page (fewer items than `count`).
 */
export function parseCorePlays(raw: unknown): { ok: true; byPlay: ParticipantsByPlay } | { ok: false; error: string } {
  const p = CorePlaysSchema.safeParse(raw);
  if (!p.success) return { ok: false, error: `core plays feed failed the schema: ${p.error.issues[0]?.path.join('.')} ${p.error.issues[0]?.message}` };
  if (p.data.items.length < p.data.count) return { ok: false, error: `core plays feed is partial: ${p.data.items.length} of ${p.data.count} items` };
  const byPlay = new Map<string, CoreParticipant[]>();
  for (const it of p.data.items) {
    if (byPlay.has(it.id)) continue;
    const list: CoreParticipant[] = [];
    for (const x of it.participants ?? []) {
      const athleteId = x.athlete?.$ref ? athleteIdFromRef(x.athlete.$ref) : null;
      if (athleteId && x.type) list.push({ athleteId, role: x.type });
    }
    byPlay.set(it.id, list);
  }
  return { ok: true, byPlay };
}

/**
 * Fetch and parse one game's core API plays feed. Never throws: a failed fetch
 * or a bad feed gives `{ byPlay: null, error }` so the caller can still write
 * the archive with empty participants.
 */
export async function loadCoreParticipants(
  eventId: string,
  fetchJson: (url: string) => Promise<unknown>,
): Promise<{ byPlay: ParticipantsByPlay; error: null } | { byPlay: null; error: string }> {
  try {
    const r = parseCorePlays(await fetchJson(corePlaysUrl(eventId)));
    return r.ok ? { byPlay: r.byPlay, error: null } : { byPlay: null, error: r.error };
  } catch (e) {
    return { byPlay: null, error: String((e as Error)?.message ?? e) };
  }
}

/**
 * One athlete as the summary's box score lists them: the team they played for
 * and their display name.
 */
export interface AthleteTeam {
  teamId: string;
  name: string;
}

const BoxPlayersSchema = z.object({
  players: z
    .array(
      z.object({
        team: z.object({ id: z.string().min(1) }),
        statistics: z
          .array(
            z.object({
              athletes: z
                .array(z.object({ athlete: z.object({ id: z.string().min(1), displayName: z.string().min(1) }).optional() }).passthrough())
                .optional(),
            }).passthrough(),
          )
          .optional(),
      }).passthrough(),
    )
    .optional(),
});

/**
 * Every athlete the summary's box score lists, with their team and name
 * (`boxscore.players[].statistics[].athletes[].athlete`). This is the archive's
 * authority on which team a player plays for: it comes from the same summary
 * payload as the plays, so no extra feed and no published file is involved.
 *
 * It covers every player who recorded a statistic, which in a full game checked
 * against the core plays feed was every participant credited on a play except
 * long snappers and players flagged for a penalty. An athlete listed under both
 * teams (ESPN has shown this for a mid-season signing) is left out rather than
 * assigned one, as is an athlete with no display name.
 */
export function athleteTeams(raw: unknown): Map<string, AthleteTeam> {
  const parsed = BoxPlayersSchema.safeParse((raw as { boxscore?: unknown } | null)?.boxscore);
  const out = new Map<string, AthleteTeam>();
  if (!parsed.success) return out;
  const conflicted = new Set<string>();
  for (const team of parsed.data.players ?? []) {
    for (const cat of team.statistics ?? []) {
      for (const row of cat.athletes ?? []) {
        const a = row.athlete;
        if (!a) continue;
        const seen = out.get(a.id);
        if (seen && seen.teamId !== team.team.id) conflicted.add(a.id);
        if (!seen) out.set(a.id, { teamId: team.team.id, name: a.displayName });
      }
    }
  }
  for (const id of conflicted) out.delete(id);
  return out;
}

/** Raw per-play fields the adapter drops, keyed by sequenceNumber (first occurrence wins, as in the adapter). */
function rawExtras(raw: unknown): Map<number, RawExtras> {
  const out = new Map<number, RawExtras>();
  const drives = (raw as { drives?: { previous?: unknown[]; current?: unknown } }).drives;
  if (!drives) return out;
  const list = [...(Array.isArray(drives.previous) ? drives.previous : []), ...(drives.current !== undefined ? [drives.current] : [])];
  for (const d of list) {
    const plays = (d as { plays?: unknown }).plays;
    if (!Array.isArray(plays)) continue;
    for (const p of plays) {
      const seq = Number((p as { sequenceNumber?: unknown }).sequenceNumber);
      if (!Number.isFinite(seq) || out.has(seq)) continue;
      const start = (p as { start?: Record<string, unknown> }).start ?? {};
      const id = (p as { id?: unknown }).id;
      out.set(seq, {
        id: typeof id === 'string' && id.length > 0 ? id : null,
        down: intOrNull(start.down),
        distance: intOrNull(start.distance),
        yardLine: intOrNull(start.yardLine),
        yardsToEndzone: intOrNull(start.yardsToEndzone),
        structured: structuredFromSummaryPlay(p),
      });
    }
  }
  return out;
}

/**
 * Pre-game inputs for the stored win probability, as the live companion reads
 * them: margin = pregameMargin(game's logged prediction, sigma).margin,
 * sigma = live_params.json, model = live_wp_model.json (used per play when shipped).
 */
export interface ArchiveWpInputs {
  margin: number;
  sigma: number;
  model: LiveWpModel | null;
}

/** The published files the pre-game inputs come from (web/public/data). */
export interface WpSources {
  /** live_params.json win_probability.margin_sigma; null when missing or not a positive number. */
  sigma: number | null;
  /** live_wp_model.json when it passes its contract; null otherwise (score-and-clock for every play, as live). */
  model: LiveWpModel | null;
  /** nfl_team_crosswalk.json games: nflverse game_id -> ESPN event id. */
  crosswalk: readonly { game_id?: unknown; espn_event_id?: unknown }[];
  /** matchups_current_week.json matchups: the logged pre-game prediction per game_id. */
  matchups: readonly { game_id?: unknown; projected_margin?: unknown; home_win_prob?: unknown }[];
  /**
   * flow/_predictions.json predictions (tools/export_flow_predictions.R): the prediction log's
   * pre-game margin per ESPN event id. Fallback only, for a game the current slate gives no margin.
   */
  loggedPredictions?: readonly { espn_event_id?: unknown; predicted_home_margin?: unknown }[];
}

const finiteOrNull = (v: unknown): number | null => (typeof v === 'number' && Number.isFinite(v) ? v : null);

/**
 * Pre-game inputs for one ESPN event, the way the live companion derives them, or null when any is missing.
 * The current slate (matchups_current_week.json via the crosswalk) wins; flow/_predictions.json is the fallback.
 */
export function wpInputsForEvent(eventId: string, src: WpSources): ArchiveWpInputs | null {
  if (src.sigma == null || !(src.sigma > 0)) return null;
  const xw = src.crosswalk.find((g) => g.espn_event_id != null && String(g.espn_event_id) === eventId);
  const m = xw && typeof xw.game_id === 'string' ? src.matchups.find((g) => g.game_id === xw.game_id) : undefined;
  const pm = m ? pregameMargin({ predicted_margin: finiteOrNull(m.projected_margin), predicted_home_win_prob: finiteOrNull(m.home_win_prob) }, src.sigma) : null;
  if (pm) return { margin: pm.margin, sigma: src.sigma, model: src.model };
  // Fallback (NFL_analytics#297): the current slate gives this game no margin, so use the
  // prediction log's pre-game margin for it, exported by event id.
  const logged = src.loggedPredictions?.find((p) => p.espn_event_id != null && String(p.espn_event_id) === eventId);
  const margin = finiteOrNull(logged?.predicted_home_margin);
  return margin == null ? null : { margin, sigma: src.sigma, model: src.model };
}

export type ArchiveResult =
  | { ok: true; archive: FlowArchive; fieldStats: PlayFieldStats }
  | { ok: false; error: string; final: boolean };

/**
 * Build the archive file for a finished game, or say why not (`final: false` when ESPN does not mark it final yet).
 * `participants` (core API plays feed, see loadCoreParticipants) fills each play's `athleteIds` and
 * `nfl.participants`, joined on ESPN play id; without it, or for a play with no match, both are empty.
 *
 * Each play also gets the structured fields of NFL_analytics#463 (lib/flow/nflPlayFields.ts): the
 * provider's structured penalty and review objects first, the stored sentence only for what they lack.
 * `roster` (player_names.json through nfl_team_crosswalk.json) is the last fallback for a penalized
 * player's id and fills a participant name the box score lacks; without it both are skipped.
 * A play whose facts fall outside the field tables fails the whole game (`ok: false, final: true`):
 * nothing is written, so no out-of-table value can reach a published file.
 */
export function summaryToArchive(
  raw: unknown,
  generatedAt: Date,
  wp: ArchiveWpInputs | null = null,
  participants: ParticipantsByPlay | null = null,
  roster: RosterIndex | null = null,
): ArchiveResult {
  const h = HeaderSchema.safeParse((raw as { header?: unknown } | null)?.header);
  if (!h.success) return { ok: false, error: `summary header failed the schema: ${h.error.issues[0]?.message ?? ''}`, final: false };
  const comp = h.data.competitions[0];
  if (!comp.status.type.completed) return { ok: false, error: 'game is not final', final: false };
  const s = adaptSummary(raw);
  if (!s.ok) return { ok: false, error: s.error, final: true };
  if (s.plays.length === 0) return { ok: false, error: 'final game has no plays in the summary', final: true };

  const teamOf = (side: 'home' | 'away') => {
    const c = comp.competitors.find((x) => x.homeAway === side)!;
    const score = Number(c.score);
    return { id: c.team.id, abbr: c.team.abbreviation, name: c.team.displayName ?? c.team.abbreviation, score: Number.isInteger(score) && score >= 0 ? score : NaN };
  };
  const home = teamOf('home');
  const away = teamOf('away');
  if (!Number.isInteger(home.score) || !Number.isInteger(away.score)) return { ok: false, error: 'final score is not a whole number', final: true };

  // Home WP after each play with the live companion's function (playWp.ts); null without pre-game inputs.
  const wpByOrder = new Map<number, number | null>();
  if (wp) {
    const sorted = [...s.plays].sort((x, y) => x.order - y.order);
    const wps = playHomeWps(s.plays, {
      homeId: home.id,
      awayId: away.id,
      homeAbbr: home.abbr,
      awayAbbr: away.abbr,
      margin: wp.margin,
      sigma: wp.sigma,
      model: wp.model,
      current: null,
    });
    sorted.forEach((p, i) => wpByOrder.set(p.order, wps[i]));
  }

  const extras = rawExtras(raw);
  const byAthlete = athleteTeams(raw);
  const driveIndex = new Map(s.drives.map((d, i) => [d.id, i]));
  const driveById = new Map(s.drives.map((d) => [d.id, d]));
  const sideOf = (teamId: string | null) => (teamId == null ? null : teamId === home.id ? 'home' : teamId === away.id ? 'away' : null);

  const plays: FlowPlay[] = [];
  for (const p of s.plays) {
    const di = p.driveId == null ? undefined : driveIndex.get(p.driveId);
    const d = p.driveId == null ? undefined : driveById.get(p.driveId);
    if (di == null || d == null) return { ok: false, error: `play ${p.seq} has no drive`, final: true };
    const x = extras.get(p.seq);
    const who = (x?.id != null ? participants?.get(x.id) : undefined) ?? [];
    plays.push({
      order: plays.length,
      period: p.period,
      clockSec: p.clockSec,
      wallclock: p.wallclock && !Number.isNaN(Date.parse(p.wallclock)) ? p.wallclock : null,
      homeScore: p.homeScore,
      awayScore: p.awayScore,
      side: sideOf(p.teamId),
      type: p.type,
      text: p.text,
      scoring: p.scoring,
      athleteIds: [...new Set(who.map((w) => w.athleteId))],
      homeWp: wp ? (wpByOrder.get(p.order) ?? null) : null,
      nfl: {
        seq: p.seq,
        driveIndex: di,
        driveId: d.id,
        teamId: p.teamId,
        down: x?.down ?? null,
        distance: x?.distance ?? null,
        yardLine: x?.yardLine ?? null,
        yardsToEndzone: x?.yardsToEndzone ?? null,
        downDistance: p.downDistance,
        ballOn: p.ballOn,
        yards: p.yards,
        turnover: p.turnover,
        penalty: p.penalty,
        driveTeamId: d.teamId,
        driveResult: d.result,
        driveIsScore: d.isScore,
        driveStartText: d.startText,
        driveYards: d.yards,
        driveOffensivePlays: d.plays,
        driveTime: d.time,
        participants: who.map((w) => {
          const known = byAthlete.get(w.athleteId);
          return { athleteId: w.athleteId, role: w.role, name: known?.name ?? null, side: sideOf(known?.teamId ?? null) };
        }),
      },
    });
  }
  // Structured fields (#463), then names the box score lacks, from the roster.
  const fieldStats = emptyPlayFieldStats();
  const gameNames = gameNameIndex(plays.map((p) => ({ participants: p.nfl!.participants })));
  const clauseSides = gameClauseSides(plays.map((p) => ({ text: p.text, participants: p.nfl!.participants })), home.abbr, away.abbr);
  for (const play of plays) {
    const nfl = play.nfl!;
    const x = extras.get(nfl.seq);
    try {
      Object.assign(
        nfl,
        buildPlayFields(
          {
            type: play.type,
            text: play.text,
            penaltyFlag: nfl.penalty,
            structured: x?.structured ?? null,
            participants: nfl.participants,
            gameNames,
            homeAbbr: home.abbr,
            awayAbbr: away.abbr,
            clauseSides,
            roster,
            // NFL_analytics#470: an out-of-table penalty or kick fact is left out and marked, not fatal.
            omitOutOfTable: true,
          },
          fieldStats,
        ),
      );
    } catch (e) {
      if (e instanceof PlayFieldError) return { ok: false, error: `play ${play.order}: ${e.message}`, final: true };
      throw e;
    }
    if (roster) {
      for (const who of nfl.participants) {
        if (who.name != null) continue;
        const name = roster.nameByEspn.get(who.athleteId);
        if (name) {
          who.name = name;
          fieldStats.namesFilled += 1;
        }
      }
    }
  }

  const archive: FlowArchive = {
    schemaVersion: FLOW_SCHEMA_VERSION,
    sport: 'nfl',
    gameId: h.data.id,
    season: h.data.season.year,
    date: etDate(comp.date),
    generatedAt: generatedAt.toISOString(),
    status: 'final',
    home,
    away,
    periods: Math.max(...plays.map((p) => p.period)),
    wpInputs: wp ? { margin: wp.margin, sigma: wp.sigma } : { margin: null, sigma: null },
    plays,
  };
  const v = FlowArchiveSchema.safeParse(archive);
  if (!v.success) return { ok: false, error: `archive failed the contract: ${v.error.issues[0]?.path.join('.')} ${v.error.issues[0]?.message}`, final: true };
  return { ok: true, archive: v.data, fieldStats };
}
