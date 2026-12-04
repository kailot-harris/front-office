/**
 * Key moments for the NFL live companion, derived from the play-by-play score
 * columns (which side scored is read from the score change, so a play with a
 * missing team id is still counted correctly).
 *
 * - Biggest swings: the plays that moved the home win probability most.
 * - Lead changes and ties (0-0 at kickoff is not a tie).
 * - Largest lead for each side.
 * - Unanswered points: points by one side while the other scored none. The
 *   current streak and the biggest streak are reported once they reach RUN_MIN.
 * - Turnovers: plays ESPN flags as a turnover, in game order.
 */
import type { LivePlay } from '@/lib/live/espnAdapter';
import { liveHomeWp } from '@/lib/live/liveWp';
import { REGULATION_PERIOD_SEC } from '@/lib/live/liveClock';

export const SWING_COUNT = 5;
/** Two unanswered touchdowns. */
export const RUN_MIN = 14;

export type Side = 'home' | 'away';

export interface Swing {
  seq: number;
  period: number;
  clockSec: number;
  text: string;
  /** Change in home win probability on this play (positive = toward home). */
  delta: number;
  wpAfter: number;
  homeScore: number;
  awayScore: number;
}

export interface LeadMark {
  lead: number;
  period: number;
  clockSec: number;
}

export interface Run {
  side: Side;
  points: number;
  fromPeriod: number;
  fromClockSec: number;
  toPeriod: number;
  toClockSec: number;
}

export interface Turnover {
  seq: number;
  period: number;
  clockSec: number;
  text: string;
  /** ESPN team id that had the ball (and gave it up), when given. */
  teamId: string | null;
}

export interface KeyMoments {
  swings: Swing[];
  leadChanges: number;
  ties: number;
  largestLead: Record<Side, LeadMark | null>;
  currentRun: Run | null;
  biggestRun: Run | null;
  turnovers: Turnover[];
}

export function keyMoments(plays: readonly LivePlay[], margin: number, sigma: number, swingCount = SWING_COUNT): KeyMoments {
  const sorted = [...plays].sort((a, b) => a.seq - b.seq);
  const swings: Swing[] = [];
  let prevWp = liveHomeWp({ state: 'in', lead: 0, period: 1, clockSec: REGULATION_PERIOD_SEC, margin, sigma });
  let prevHome = 0;
  let prevAway = 0;
  let leader: Side | null = null;
  let lastLeader: Side | null = null;
  let leadChanges = 0;
  let ties = 0;
  const largestLead: Record<Side, LeadMark | null> = { home: null, away: null };
  let run: Run | null = null;
  let biggestRun: Run | null = null;
  const turnovers: Turnover[] = [];

  for (const p of sorted) {
    const lead = p.homeScore - p.awayScore;
    const wp = liveHomeWp({ state: 'in', lead, period: p.period, clockSec: p.clockSec, margin, sigma });
    const dHome = p.homeScore - prevHome;
    const dAway = p.awayScore - prevAway;
    if (p.turnover) turnovers.push({ seq: p.seq, period: p.period, clockSec: p.clockSec, text: p.text, teamId: p.teamId });

    if (dHome !== 0 || dAway !== 0) {
      swings.push({ seq: p.seq, period: p.period, clockSec: p.clockSec, text: p.text, delta: wp - prevWp, wpAfter: wp, homeScore: p.homeScore, awayScore: p.awayScore });

      const nowLeader: Side | null = lead > 0 ? 'home' : lead < 0 ? 'away' : null;
      if (nowLeader === null) {
        if (leader !== null) ties += 1;
      } else {
        if (lastLeader !== null && nowLeader !== lastLeader) leadChanges += 1;
        lastLeader = nowLeader;
        const best = largestLead[nowLeader];
        if (!best || Math.abs(lead) > best.lead) largestLead[nowLeader] = { lead: Math.abs(lead), period: p.period, clockSec: p.clockSec };
      }
      leader = nowLeader;

      for (const [side, d] of [['home', dHome], ['away', dAway]] as [Side, number][]) {
        if (d <= 0) continue;
        const prev: Run | null = run;
        const next: Run =
          prev && prev.side === side
            ? { ...prev, points: prev.points + d, toPeriod: p.period, toClockSec: p.clockSec }
            : { side, points: d, fromPeriod: p.period, fromClockSec: p.clockSec, toPeriod: p.period, toClockSec: p.clockSec };
        run = next;
        if (!biggestRun || next.points > biggestRun.points) biggestRun = next;
      }
      prevHome = p.homeScore;
      prevAway = p.awayScore;
    }
    prevWp = wp;
  }

  return {
    swings: swings.sort((a, b) => Math.abs(b.delta) - Math.abs(a.delta)).slice(0, swingCount),
    leadChanges,
    ties,
    largestLead,
    currentRun: run && run.points >= RUN_MIN ? run : null,
    biggestRun: biggestRun && biggestRun.points >= RUN_MIN ? biggestRun : null,
    turnovers,
  };
}
