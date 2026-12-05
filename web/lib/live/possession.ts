/**
 * Who has the ball after each ESPN play (live companion, possession term).
 *
 * Mirror of R/live_possession.R; both are checked against the same cases in
 * tests/fixtures/live/possession_cases.json. The rules are listed there.
 *
 * State after a play, from the home side's view:
 *   'home' / 'away'             that side has the ball
 *   'loose_home' / 'loose_away' that side just missed (rebound pending)
 *   'none'                      unknown (tip-off, between periods)
 */
import type { LivePlay } from '@/lib/live/espnAdapter';

export type Side = 'home' | 'away';
export type PossessionState = Side | 'loose_home' | 'loose_away' | 'none';

export interface PossessionParams {
  /** Points per possession (config.R LIVE_POINTS_PER_POSSESSION via live_params.json). */
  pointsPerPossession: number;
  /** Offensive rebounds / all rebounds after a miss (config.R LIVE_OFFENSIVE_REBOUND_RATE). */
  offensiveReboundRate: number;
}

export interface PossessionPlay {
  type: string;
  side: Side | null;
  shooting: boolean;
  scoring: boolean;
}

const other = (s: Side): Side => (s === 'home' ? 'away' : 'home');

export function isTurnover(type: string): boolean {
  return (type.includes('Turnover') && type !== 'No Turnover') || type === 'Traveling' || type === 'Offensive Foul' || type === 'Offensive Charge';
}

/** One play's effect on the state. */
export function possessionAfter(prev: PossessionState, { type, side, shooting, scoring }: PossessionPlay): PossessionState {
  if (type === 'End Period' || type === 'End Game') return 'none';
  if (type.startsWith('Free Throw')) {
    const m = /(\d+) of (\d+)$/.exec(type);
    if (!m || side == null) return prev;
    const k = Number(m[1]);
    const n = Number(m[2]);
    if (k < n) return side;
    if (/Flagrant|Clear Path/.test(type)) return side;
    return scoring ? other(side) : `loose_${side}`;
  }
  if (side == null) return prev;
  if (shooting) return scoring ? other(side) : `loose_${side}`;
  if (type === 'Offensive Rebound' || type === 'Defensive Rebound') return side;
  if (isTurnover(type)) return other(side);
  if (type === 'Jumpball' || type === 'Jump Ball') return side;
  return prev;
}

/** The side a play is credited to, from its ESPN team id. */
export function playSide(p: Pick<LivePlay, 'teamId'>, homeId: string, awayId: string): Side | null {
  return p.teamId === homeId ? 'home' : p.teamId === awayId ? 'away' : null;
}

/** States after each play, in the order given (sort by seq first). */
export function possessionStates(plays: readonly PossessionPlay[]): PossessionState[] {
  let st: PossessionState = 'none';
  return plays.map((p) => (st = possessionAfter(st, p)));
}

/** Possession term in home points: +V/2 with the ball, -V/2 without; after a miss the shooter's side is worth (2p - 1) * V/2. */
export function possessionPoints(state: PossessionState, { pointsPerPossession, offensiveReboundRate }: PossessionParams): number {
  const half = pointsPerPossession / 2;
  const loose = (2 * offensiveReboundRate - 1) * half;
  switch (state) {
    case 'home':
      return half;
    case 'away':
      return -half;
    case 'loose_home':
      return loose;
    case 'loose_away':
      return -loose;
    default:
      return 0;
  }
}

/** Which side holds (or is chasing a rebound off its own miss), or null. */
export function owner(state: PossessionState): Side | null {
  if (state === 'home' || state === 'loose_home') return 'home';
  if (state === 'away' || state === 'loose_away') return 'away';
  return null;
}

/** Context for reading possession from live plays: the two ESPN team ids and the exported params. */
export interface PossessionContext {
  params: PossessionParams;
  homeId: string;
  awayId: string;
}

/** State after each play of a live game (plays sorted by seq). */
export function livePossessionStates(
  plays: readonly Pick<LivePlay, 'type' | 'teamId' | 'shooting' | 'scoring'>[],
  homeId: string,
  awayId: string,
): PossessionState[] {
  return possessionStates(plays.map((p) => ({ type: p.type, side: playSide(p, homeId, awayId), shooting: p.shooting, scoring: p.scoring })));
}
