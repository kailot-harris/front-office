/**
 * ESPN summary -> game-flow archive rows (NBA's adapter, front-office#430). Plays come from
 * the live adapter (adaptSummary), so the archive and the live view read plays the same way
 * and in the same order: ESPN feed order, never sequenceNumber. Plays the adapter skips as
 * malformed are left out. The shared layer (components/fo-shared/live/flow) numbers the
 * plays, adds homeWp from the NBA model and the model version, and validates the archive.
 */
import { z } from 'zod';
import { adaptSummary, type LivePlay } from '@/lib/live/espnAdapter';
import { assembleArchive } from '@/components/fo-shared/live/flow/producer';
import type { ArchiveRows } from '@/components/fo-shared/live/flow/contracts';
import { nbaFlowAdapter, nbaModelVersion, nbaWpModel, type FlowArchive } from '@/lib/flow/nbaFlow';
import { nbaBurstOf, nbaGameSec } from '@/lib/flow/nbaReplay';
import type { GameWpInputs } from '@/lib/flow/wpInputs';

const HeaderSchema = z.object({
  id: z.string().min(1),
  season: z.object({ year: z.number().int() }),
  competitions: z
    .array(
      z.object({
        date: z.string().min(1),
        status: z.object({ type: z.object({ state: z.string(), completed: z.boolean().optional(), name: z.string().optional() }) }).optional(),
        competitors: z
          .array(
            z.object({
              homeAway: z.enum(['home', 'away']),
              score: z.string().optional(),
              team: z.object({ id: z.string().min(1), abbreviation: z.string().min(1), displayName: z.string().optional() }),
            }),
          )
          .length(2),
      }),
    )
    .min(1),
});

const RawPlayExtraSchema = z.object({ pointsAttempted: z.number().int().nonnegative().optional() });

/** Calendar date (America/New_York, the NBA's schedule date) of an ISO timestamp. */
export function etDate(iso: string): string {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'America/New_York' }).format(new Date(iso));
}

/** Whether an ESPN summary header says the game is final. */
export function summaryIsFinal(raw: unknown): boolean {
  const h = HeaderSchema.safeParse((raw as { header?: unknown } | null)?.header);
  if (!h.success) return false;
  const t = h.data.competitions[0].status?.type;
  return t?.state === 'post' && t.completed === true;
}

export type RowsResult = { ok: true; rows: ArchiveRows } | { ok: false; error: string };
export type BuildResult = { ok: true; archive: FlowArchive } | { ok: false; error: string };

/** Archive rows (header and plays, no homeWp) for one finished game from its ESPN summary payload. */
export function buildNbaArchiveRows(raw: unknown, generatedAt: string): RowsResult {
  const header = HeaderSchema.safeParse((raw as { header?: unknown } | null)?.header);
  if (!header.success) return { ok: false, error: 'summary header failed the schema' };
  if (!summaryIsFinal(raw)) return { ok: false, error: 'game is not final' };
  const comp = header.data.competitions[0];
  const homeC = comp.competitors.find((c) => c.homeAway === 'home');
  const awayC = comp.competitors.find((c) => c.homeAway === 'away');
  if (!homeC || !awayC) return { ok: false, error: 'missing home or away competitor' };
  const summary = adaptSummary(raw);
  if (!summary.ok) return { ok: false, error: summary.error };
  if (summary.plays.length === 0) return { ok: false, error: 'summary has no plays' };

  const rawPlays = (raw as { plays: unknown[] }).plays;
  const names = new Map<string, { name: string; side: 'home' | 'away' }>();
  for (const t of summary.box?.teams ?? []) {
    const side = t.teamId === homeC.team.id ? 'home' : t.teamId === awayC.team.id ? 'away' : null;
    if (side) for (const p of t.players) names.set(p.id, { name: p.name, side });
  }
  const sideOf = (teamId: string | null): 'home' | 'away' | null => (teamId === homeC.team.id ? 'home' : teamId === awayC.team.id ? 'away' : null);

  const plays = summary.plays.map((p: LivePlay) => {
    const extra = RawPlayExtraSchema.safeParse(rawPlays[p.order]);
    return {
      period: p.period,
      clockSec: p.clockSec,
      wallclock: p.wallclock && Number.isFinite(Date.parse(p.wallclock)) ? new Date(Date.parse(p.wallclock)).toISOString() : null,
      homeScore: p.homeScore,
      awayScore: p.awayScore,
      side: sideOf(p.teamId),
      type: p.type,
      text: p.text,
      scoring: p.scoring,
      athleteIds: p.athletes,
      nba: {
        points: p.points,
        shooting: p.shooting,
        pointsAttempted: extra.success ? (extra.data.pointsAttempted ?? null) : null,
        athleteNames: p.athletes.map((id) => names.get(id)?.name ?? ''),
        athleteSides: p.athletes.map((id) => names.get(id)?.side ?? null),
      },
    };
  });

  const last = plays[plays.length - 1];
  const score = (c: { score?: string }, fallback: number) => {
    const n = Number(c.score);
    return c.score != null && Number.isInteger(n) && n >= 0 ? n : fallback;
  };
  return {
    ok: true,
    rows: {
      gameId: header.data.id,
      season: header.data.season.year,
      date: etDate(comp.date),
      generatedAt,
      home: { id: homeC.team.id, abbr: homeC.team.abbreviation, name: homeC.team.displayName ?? homeC.team.abbreviation, score: score(homeC, last.homeScore) },
      away: { id: awayC.team.id, abbr: awayC.team.abbreviation, name: awayC.team.displayName ?? awayC.team.abbreviation, score: score(awayC, last.awayScore) },
      plays,
    },
  };
}

/** An adapter that only assembles (no feed access): what buildNbaArchive needs from the layer. */
const assemblyAdapter = (wp: GameWpInputs | null) =>
  nbaFlowAdapter({
    scheduleDate: etDate,
    listGames: async () => ({ ok: false, error: 'not used' }),
    buildArchive: async () => ({ ok: false, error: 'not used' }),
    wpInputsFor: () => null,
    possession: wp?.possession ?? null,
    gameSec: nbaGameSec,
    burstOf: nbaBurstOf,
  });

/**
 * Build and validate the archive for one finished game from its ESPN summary payload, through
 * the shared layer: rows from buildNbaArchiveRows, homeWp from the NBA model on the
 * possession-aware inputs (all null without `wp`), and the model version.
 */
export function buildNbaArchive(raw: unknown, generatedAt: string, wp: GameWpInputs | null = null, modelVersion: string = nbaModelVersion(null)): BuildResult {
  const rows = buildNbaArchiveRows(raw, generatedAt);
  if (!rows.ok) return rows;
  const built = assembleArchive(rows.rows, wp ? { margin: wp.margin, sigma: wp.sigma } : null, assemblyAdapter(wp), nbaWpModel(modelVersion));
  return built.ok ? { ok: true, archive: built.archive as FlowArchive } : built;
}
