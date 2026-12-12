/**
 * Whole-game views for an archived NBA game (NBA_analytics#371 follow-up): the live
 * companion's Advanced, Key moments, Rotation and Hot & cold tabs, rebuilt from the
 * archive file alone.
 *
 * - Box score: counting stats from every play (nbaStatLinesAt), plus minutes and +/-
 *   from the rotation, which the play-by-play only gives through substitutions.
 * - Starters: the archive has no box score, so the starters are the five each team had on
 *   the floor at the opening tip, inferred the same way the rotation infers every other
 *   period's opening five (lib/live/rotation.ts). A starter who logs no play before being
 *   subbed out is still found (leaving on a substitution counts); one who logs no play
 *   at all in the first quarter is not.
 * - Key moments: from the stored homeWp values, so the swings are the ones measured when
 *   the game was archived, not recomputed with today's model. A game archived without
 *   win-probability inputs gets the score-based moments (leads, ties, runs) and no swings.
 */
import type { BoxTeam, LivePlay } from '@/lib/live/espnAdapter';
import type { FlowArchive } from '@/lib/flow/nbaFlow';
import { nbaStatLinesAt, toLivePlays } from '@/lib/flow/nbaReplay';
import { buildRotation, type TeamRotation } from '@/lib/live/rotation';
import { keyMomentsFromWps, keyMomentsWithoutWp, SWING_COUNT, type KeyMoments } from '@/lib/live/keyMoments';
import { liveHomeWp } from '@/components/fo-shared/live/wp/nbaLiveWp';
import { livePossessionStates } from '@/lib/live/possession';
import { periodEndGameSec } from '@/lib/live/liveClock';
import { REGULATION_PERIODS } from '@/lib/gameClock';

export interface ArchiveViews {
  /** Away team first, as on the live panel. */
  teams: BoxTeam[];
  rotation: TeamRotation[];
  /** Game seconds at the final buzzer. */
  endSec: number;
  /** Last period played (4, or more with overtime). */
  lastPeriod: number;
  moments: KeyMoments;
  /** True when the stored win probability was available for the key moments. */
  hasWp: boolean;
}

const secToMin = (sec: number) => Math.round(sec / 60);

export function archiveViews(a: FlowArchive): ArchiveViews {
  const lastPeriod = Math.max(REGULATION_PERIODS, a.periods);
  const endSec = periodEndGameSec(lastPeriod);
  const plays: LivePlay[] = toLivePlays(a);
  const lines = nbaStatLinesAt(a, a.plays.length - 1);

  // Pass 1 finds the opening five; pass 2 marks them as starters, which orders the rows.
  const first = buildRotation(plays, { teams: lines }, endSec, a.home.id);
  const starters = new Set(first.flatMap((t) => t.players.filter((p) => p.stints.some((s) => s.start === 0)).map((p) => p.id)));
  const marked: BoxTeam[] = lines.map((t) => ({ ...t, players: t.players.map((p) => ({ ...p, starter: starters.has(p.id) })) }));
  const rotation = buildRotation(plays, { teams: marked }, endSec, a.home.id);

  const byId = new Map(rotation.flatMap((t) => t.players.map((p) => [p.id, p] as const)));
  const teams: BoxTeam[] = marked.map((t) => ({
    ...t,
    players: t.players
      .map((p) => {
        const r = byId.get(p.id);
        const sec = r ? r.stints.reduce((n, s) => n + (s.end - s.start), 0) : 0;
        const pm = r ? r.stints.reduce((n, s) => n + s.plusMinus, 0) : 0;
        return { ...p, min: secToMin(sec), pm, dnp: sec === 0 };
      })
      .sort((x, y) => Number(y.starter) - Number(x.starter) || y.min - x.min || y.pts - x.pts),
  }));

  // The stored series, plus the shared model's tip-off value; no figure is filled in for a
  // game archived without win-probability inputs (score-only moments instead).
  const tip = liveHomeWp({ state: 'in', lead: 0, period: 1, clockSec: 720, margin: a.wpInputs.margin ?? null, sigma: a.wpInputs.sigma ?? null });
  const stored = a.plays.map((p) => p.homeWp);
  const hasWp = tip != null && stored.every((wp): wp is number => wp != null);
  let moments: KeyMoments;
  if (hasWp) {
    const wps = stored as number[];
    const before = wps.map((_, i) => (i === 0 ? tip : wps[i - 1]));
    const states = livePossessionStates(plays, a.home.id, a.away.id);
    moments = keyMomentsFromWps(plays, { states, wps, before }, SWING_COUNT, { homeId: a.home.id, awayId: a.away.id });
  } else {
    moments = keyMomentsWithoutWp(plays, SWING_COUNT);
  }

  return { teams, rotation, endSec, lastPeriod, moments, hasWp };
}
