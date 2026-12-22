/**
 * NBA replay pieces for the archived game flow (NBA_analytics#371).
 *
 * Slice rule: one burst = 2 game-minutes. A 12-minute quarter is 6 bursts (24 in
 * regulation); a 5-minute overtime is 3 bursts (2 + 2 + 1 minutes, rounded up to whole
 * bursts). Game time comes from the live clock helpers (lib/live/liveClock.ts).
 *
 * Stat lines are counted from plays[0..index] (ESPN box score columns rebuilt from the
 * play-by-play), so they progress with the replay; team ratings reuse lib/live/boxStats.
 */
import type { BoxPlayer, BoxTeam, LivePlay } from '@/lib/live/espnAdapter';
import { gameSecondsAt, periodLengthSec, periodStartGameSec } from '@/lib/live/liveClock';
import { REGULATION_PERIODS } from '@/lib/gameClock';
import type { FlowArchive, FlowPlay } from '@/lib/flow/nbaFlow';
import { isBlockPlay, isStealPlay } from '@/lib/live/defensiveFields';
import { burstEnds } from '@/components/fo-shared/live/flow/replay';

/** Game seconds per replay burst (issue #371: 2 game-minutes). */
export const NBA_BURST_GAME_SEC = 120;

export const burstsInPeriod = (period: number) => Math.ceil(periodLengthSec(period) / NBA_BURST_GAME_SEC);

/** Bursts before the start of `period`. */
export function burstsBefore(period: number): number {
  let n = 0;
  for (let p = 1; p < period; p++) n += burstsInPeriod(p);
  return n;
}

export const totalBursts = (periods: number) => burstsBefore(Math.max(REGULATION_PERIODS, periods) + 1);

export const nbaGameSec = (p: Pick<FlowPlay, 'period' | 'clockSec'>) => gameSecondsAt(p.period, p.clockSec);

/**
 * Burst a play falls in. A play exactly on a burst boundary closes the earlier burst
 * (a 10:00 Q1 play ends burst 0), and every play of a period stays in that period's
 * bursts (a 12:00 Q2 play is Q2's first burst, not Q1's last).
 */
export function nbaBurstOf(p: Pick<FlowPlay, 'period' | 'clockSec'>): number {
  const elapsed = Math.max(0, nbaGameSec(p) - periodStartGameSec(p.period));
  const inPeriod = Math.min(burstsInPeriod(p.period) - 1, Math.max(0, Math.ceil(elapsed / NBA_BURST_GAME_SEC) - 1));
  return burstsBefore(p.period) + inPeriod;
}

/** Last play index of each burst for an archived NBA game. */
export function nbaBurstEnds(a: Pick<FlowArchive, 'plays' | 'periods'>): number[] {
  return burstEnds(a.plays.map(nbaBurstOf), totalBursts(a.periods));
}

/** Archived plays as live-adapter plays, so the live modules can read them. */
export function toLivePlays(a: Pick<FlowArchive, 'plays' | 'home' | 'away'>): LivePlay[] {
  return a.plays.map((p) => ({
    seq: p.order,
    order: p.order,
    period: p.period,
    clockSec: p.clockSec,
    homeScore: p.homeScore,
    awayScore: p.awayScore,
    text: p.text,
    scoring: p.scoring,
    shooting: p.nba?.shooting ?? false,
    points: p.nba?.points ?? 0,
    type: p.type,
    teamId: p.side === 'home' ? a.home.id : p.side === 'away' ? a.away.id : null,
    athletes: p.athleteIds,
    wallclock: p.wallclock,
  }));
}

/** Fall-back only, for a play without its second athlete id (removed in NBA_analytics#593). */
const STEAL_RE = /steals\)/;
const BLOCK_RE = / blocks /;
const isFreeThrow = (type: string) => type.startsWith('Free Throw');
/** A missed end-of-period heave is not a field goal attempt in the official box score (ESPN types it "Heave Jump Shot"). */
const isHeave = (type: string) => /heave/i.test(type);
/** Turnover play types (the separate "Offensive Foul" play is the foul; its turnover is logged on its own). */
const isTurnoverType = (type: string) => /turnover/i.test(type) || type === 'Traveling';
const isPersonalFoulType = (type: string) => /foul/i.test(type) && !/turnover|technical/i.test(type);

const blank = (id: string, name: string): BoxPlayer => ({
  id, name, position: '', starter: false, dnp: false,
  min: 0, pts: 0, fgm: 0, fga: 0, tpm: 0, tpa: 0, ftm: 0, fta: 0, oreb: 0, dreb: 0, reb: 0, ast: 0, tov: 0, stl: 0, blk: 0, pf: 0, pm: 0,
});

/**
 * Player counting stats after play `index`, per team (away first). Minutes and +/- are
 * not counted here (min stays 0). Team rebounds and team turnovers, which name no
 * player, are not in any player's line.
 */
export function nbaStatLinesAt(a: Pick<FlowArchive, 'plays' | 'home' | 'away'>, index: number): BoxTeam[] {
  const lines = { home: new Map<string, BoxPlayer>(), away: new Map<string, BoxPlayer>() };
  const get = (p: FlowPlay, k: number): BoxPlayer | null => {
    const id = p.athleteIds[k];
    const side = p.nba?.athleteSides[k] ?? null;
    if (!id || !side) return null;
    const m = lines[side];
    if (!m.has(id)) m.set(id, blank(id, p.nba?.athleteNames[k] || id));
    return m.get(id)!;
  };
  const last = Math.min(index, a.plays.length - 1);
  for (let i = 0; i <= last; i++) {
    const p = a.plays[i];
    const nba = p.nba;
    if (!nba) continue;
    if (p.type === 'Substitution') {
      get(p, 0);
      get(p, 1);
      continue;
    }
    if (nba.shooting) {
      const shooter = get(p, 0);
      if (!shooter) continue;
      if (isFreeThrow(p.type)) {
        shooter.fta += 1;
        if (p.scoring) {
          shooter.ftm += 1;
          shooter.pts += nba.points;
        }
        continue;
      }
      if (!p.scoring && isHeave(p.type)) continue;
      const three = nba.pointsAttempted === 3 || (p.scoring && nba.points === 3);
      shooter.fga += 1;
      if (three) shooter.tpa += 1;
      if (p.scoring) {
        shooter.fgm += 1;
        if (three) shooter.tpm += 1;
        shooter.pts += nba.points;
        const assister = get(p, 1);
        if (assister) assister.ast += 1;
      } else if (isBlockPlay({ type: p.type, text: p.text, athleteIds: p.athleteIds, shooting: nba.shooting, scoring: p.scoring }, BLOCK_RE)) {
        const blocker = get(p, 1);
        if (blocker) blocker.blk += 1;
      }
      continue;
    }
    if (p.type === 'Offensive Rebound' || p.type === 'Defensive Rebound') {
      const r = get(p, 0);
      if (r) {
        if (p.type === 'Offensive Rebound') r.oreb += 1;
        else r.dreb += 1;
        r.reb += 1;
      }
      continue;
    }
    if (isTurnoverType(p.type)) {
      const t = get(p, 0);
      if (t) t.tov += 1;
      if (isStealPlay({ type: p.type, text: p.text, athleteIds: p.athleteIds }, STEAL_RE)) {
        const s = get(p, 1);
        if (s) s.stl += 1;
      }
      continue;
    }
    if (isPersonalFoulType(p.type)) {
      const f = get(p, 0);
      if (f) f.pf += 1;
    }
  }
  const team = (side: 'home' | 'away'): BoxTeam => ({
    teamId: a[side].id,
    abbr: a[side].abbr,
    players: [...lines[side].values()].sort((x, y) => y.pts - x.pts || y.reb - x.reb || x.name.localeCompare(y.name)),
  });
  return [team('away'), team('home')];
}
