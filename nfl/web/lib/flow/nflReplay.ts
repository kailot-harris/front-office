/**
 * NFL replay over an archived game: bursts (one per drive), the live-module
 * inputs rebuilt from archived plays, and the stat lines at a play index.
 *
 * The replay's only state is a play index `i` (-1 = before kickoff). Score,
 * chart points and stat lines are all computed from plays[0..i].
 */
import type { LiveDrive, LivePlay } from '@/lib/live/espnAdapter';
import type { FlowArchive } from '@/lib/flow/archiveSchema';
import type { Burst } from '@/lib/flow/replay';

/** One burst per drive (OT drives too): contiguous runs of plays with the same drive index. */
export function nflBursts(a: Pick<FlowArchive, 'plays'>): Burst[] {
  const out: Burst[] = [];
  a.plays.forEach((p, i) => {
    const key = p.nfl?.driveIndex ?? -1;
    const last = out[out.length - 1];
    if (last && last.key === key) last.end = i;
    else out.push({ key, start: i, end: i });
  });
  return out;
}

/** Archived plays as the live adapter's LivePlay (feed order kept in `order`). */
export function archivePlaysToLive(a: Pick<FlowArchive, 'plays'>): LivePlay[] {
  return a.plays.map((p) => ({
    seq: p.nfl?.seq ?? p.order,
    order: p.order,
    period: p.period,
    clockSec: p.clockSec,
    homeScore: p.homeScore,
    awayScore: p.awayScore,
    text: p.text,
    scoring: p.scoring,
    type: p.type,
    teamId: p.nfl?.teamId ?? null,
    driveId: p.nfl?.driveId ?? null,
    downDistance: p.nfl?.downDistance ?? null,
    ballOn: p.nfl?.ballOn ?? null,
    yards: p.nfl?.yards ?? null,
    turnover: p.nfl?.turnover ?? false,
    penalty: p.nfl?.penalty ?? false,
    wallclock: p.wallclock,
  }));
}

/**
 * Drives (as the live adapter's LiveDrive) whose first play is at or before
 * `upTo`; the drive holding play `upTo` is marked in progress unless `upTo` is
 * its last play. `upTo` defaults to the whole game.
 */
export function archiveDrivesToLive(a: Pick<FlowArchive, 'plays' | 'home' | 'away'>, upTo = a.plays.length - 1): LiveDrive[] {
  const abbrOf = (id: string | null) => (id === a.home.id ? a.home.abbr : id === a.away.id ? a.away.abbr : '');
  const out: LiveDrive[] = [];
  for (const b of nflBursts(a)) {
    if (b.start > upTo) break;
    const first = a.plays[b.start];
    const n = first.nfl;
    const id = n?.driveId ?? `drive-${b.key}`;
    const teamId = n?.driveTeamId ?? null;
    out.push({
      id,
      teamId,
      abbr: abbrOf(teamId),
      period: first.period,
      startClock: formatMmSs(first.clockSec),
      startText: n?.driveStartText ?? '',
      endText: '',
      plays: n?.driveOffensivePlays ?? null,
      yards: n?.driveYards ?? null,
      time: n?.driveTime ?? '',
      result: n?.driveResult ?? '',
      isScore: n?.driveIsScore ?? false,
      inProgress: upTo < b.end,
    });
  }
  return out;
}

const formatMmSs = (sec: number) => `${Math.floor(sec / 60)}:${String(Math.floor(sec % 60)).padStart(2, '0')}`;

/** Play types counted as plays from scrimmage for the yards line (ESPN type text). */
const SCRIMMAGE_TYPES = new Set(['Rush', 'Rushing Touchdown', 'Pass Reception', 'Pass Incompletion', 'Passing Touchdown', 'Sack']);

export interface NflSideLine {
  score: number;
  drives: number;
  scoringDrives: number;
  /** Rushes, passes and sacks with a down, by this offense (penalties that wiped the play out are not counted). */
  scrimmagePlays: number;
  /** Yards on those plays as ESPN gives them on each play (net of sacks). */
  scrimmageYards: number;
  turnovers: number;
}
export interface NflStatLines {
  home: NflSideLine;
  away: NflSideLine;
}

/** Stat lines from plays[0..i] (i = -1: before kickoff, all zero). */
export function nflStatLinesAt(a: Pick<FlowArchive, 'plays' | 'home' | 'away'>, i: number): NflStatLines {
  const zero = (): NflSideLine => ({ score: 0, drives: 0, scoringDrives: 0, scrimmagePlays: 0, scrimmageYards: 0, turnovers: 0 });
  const out: NflStatLines = { home: zero(), away: zero() };
  const last = Math.min(i, a.plays.length - 1);
  if (last < 0) return out;
  const seenDrive = new Set<number>();
  const scoredDrive = new Set<number>();
  for (let k = 0; k <= last; k++) {
    const p = a.plays[k];
    const n = p.nfl;
    if (n) {
      const driveSide = n.driveTeamId === a.home.id ? 'home' : n.driveTeamId === a.away.id ? 'away' : null;
      if (driveSide && !seenDrive.has(n.driveIndex)) {
        seenDrive.add(n.driveIndex);
        out[driveSide].drives += 1;
      }
      // A drive counts as scoring once its scoring play has been reached in the replay.
      if (driveSide && n.driveIsScore && p.scoring && !scoredDrive.has(n.driveIndex)) {
        scoredDrive.add(n.driveIndex);
        out[driveSide].scoringDrives += 1;
      }
      if (p.side && n.down != null && !n.penalty && SCRIMMAGE_TYPES.has(p.type)) {
        out[p.side].scrimmagePlays += 1;
        out[p.side].scrimmageYards += n.yards ?? 0;
      }
      if (p.side && n.turnover) out[p.side].turnovers += 1;
    }
  }
  out.home.score = a.plays[last].homeScore;
  out.away.score = a.plays[last].awayScore;
  return out;
}
