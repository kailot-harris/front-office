/**
 * Live wall ranking (NFL_analytics#305).
 *
 * A pure function of a game's CURRENT live state, so the first paint of the
 * wall is already ranked correctly from the first scoreboard response, before
 * any win-probability history exists.
 *
 * Primary terms, all from current state:
 *   closeness        1 - 2 * |homeWp - 0.5|, so a coin-flip scores 1 and a
 *                    settled game scores 0
 *   time pressure    the share of regulation already played; overtime is 1
 *   clutch           `isClutch` from the shared nflLiveWp: a one-score game in the last
 *                    five minutes of the fourth quarter, or any overtime
 *   scoring threat   the offense is near the opponent's goal line
 *                    (`situation.yardline100` low), ramped so the 1-yard line
 *                    scores the full bonus and SCORING_THREAT_YARDS scores none
 *   trailing ball    the team that is behind has the ball, within one score
 *
 * Secondary term, tiebreak only: the excitement index of the WP trajectory held
 * in memory since the page opened. Its weight is deliberately two orders of
 * magnitude below the primary terms, so it can only separate games the current
 * state ranks equal, and it is null-safe for a cold open.
 *
 * Nothing here reads the clock, the network or the DOM: the same input always
 * gives the same score.
 */
import { elapsedFraction, isClutch, ONE_SCORE, type GamePhase } from '@/components/fo-shared/live/wp/nflLiveWp';

/** How often the wall's DOM order is allowed to change, however often rank is recomputed. */
export const WALL_RESORT_MS = 30_000;

/** Live-game count at which the wall is promoted on /matchups and in the nav. */
export const WALL_PROMOTION_MIN = 3;

export const CLOSENESS_WEIGHT = 1;
export const TIME_PRESSURE_WEIGHT = 0.6;
export const CLUTCH_BONUS = 0.5;
export const SCORING_THREAT_BONUS = 0.25;
/** Inside this many yards of the opponent's goal line the offense is a scoring threat. */
export const SCORING_THREAT_YARDS = 25;
export const TRAILING_POSSESSION_BONUS = 0.2;
/** Full-strength excitement (10/10) is worth this much: a tiebreak, never a mover. */
export const EXCITEMENT_TIEBREAK_WEIGHT = 0.01;

export interface WallRankInput {
  state: GamePhase;
  /** Live home win probability, 0-1. */
  homeWp: number;
  period: number;
  clockSec: number;
  /** Home score minus away score. */
  lead: number;
  /** Which side has the ball, or null when the scoreboard does not say. */
  possSide: 'home' | 'away' | null;
  /** Yards from the offense to the opponent's end zone (1-99), or null. */
  yardline100: number | null;
  /** Excitement score 0-10, or null before the trajectory has two points. */
  excitement: number | null;
}

export interface WallRankScore {
  /** The number the wall sorts on, descending. */
  score: number;
  closeness: number;
  timePressure: number;
  clutch: number;
  scoringThreat: number;
  trailingPossession: number;
  excitement: number;
}

const clamp01 = (x: number) => (Number.isFinite(x) ? Math.min(1, Math.max(0, x)) : 0);

const ZERO: WallRankScore = {
  score: 0,
  closeness: 0,
  timePressure: 0,
  clutch: 0,
  scoringThreat: 0,
  trailingPossession: 0,
  excitement: 0,
};

/** 0 at SCORING_THREAT_YARDS out, 1 at the goal line; 0 when the ball position is unknown. */
export function scoringThreatRamp(possSide: 'home' | 'away' | null, yardline100: number | null): number {
  if (possSide == null || yardline100 == null || !Number.isFinite(yardline100)) return 0;
  return clamp01((SCORING_THREAT_YARDS - yardline100) / SCORING_THREAT_YARDS);
}

/** Does the trailing team have the ball, in a game still within one score? */
export function trailingTeamHasBall(lead: number, possSide: 'home' | 'away' | null): boolean {
  if (possSide == null || lead === 0 || Math.abs(lead) > ONE_SCORE) return false;
  return possSide === (lead < 0 ? 'home' : 'away');
}

/** The wall's score for one game, from its current state alone. */
export function wallRank(input: WallRankInput): WallRankScore {
  if (input.state !== 'in' || !Number.isFinite(input.homeWp)) return ZERO;
  const closeness = CLOSENESS_WEIGHT * clamp01(1 - 2 * Math.abs(input.homeWp - 0.5));
  const timePressure = TIME_PRESSURE_WEIGHT * clamp01(elapsedFraction(input.period, input.clockSec));
  const clutch = isClutch(input.state, input.period, input.clockSec, input.lead) ? CLUTCH_BONUS : 0;
  const scoringThreat = SCORING_THREAT_BONUS * scoringThreatRamp(input.possSide, input.yardline100);
  const trailingPossession = trailingTeamHasBall(input.lead, input.possSide) ? TRAILING_POSSESSION_BONUS : 0;
  const excitement =
    input.excitement != null && Number.isFinite(input.excitement)
      ? EXCITEMENT_TIEBREAK_WEIGHT * clamp01(input.excitement / 10)
      : 0;
  return {
    score: closeness + timePressure + clutch + scoringThreat + trailingPossession + excitement,
    closeness,
    timePressure,
    clutch,
    scoringThreat,
    trailingPossession,
    excitement,
  };
}

/** The primary score on its own: everything except the excitement tiebreak. */
export const primaryScore = (s: WallRankScore) => s.score - s.excitement;

export interface RankedEntry {
  /** Stable identity used to keep the order deterministic when scores tie exactly. */
  id: string;
  rank: WallRankScore;
}

/**
 * Best game first. Ties on the full score fall back to the id, so the same
 * slate always produces the same order (no input-order dependence).
 */
export function sortByWallRank<T extends RankedEntry>(entries: readonly T[]): T[] {
  return [...entries].sort((a, b) => b.rank.score - a.rank.score || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
}

/** Just the ids, best game first. */
export const wallOrder = (entries: readonly RankedEntry[]): string[] => sortByWallRank(entries).map((e) => e.id);
