/**
 * Ranking for the live wall (NBA_analytics#395): which games in progress are worth
 * watching right now, best first.
 *
 * A pure function of current state, so the order is correct on the first paint after the
 * scoreboard responds — no history, no requests, no clock of its own.
 *
 *   primary = W_CLOSENESS * closeness + W_TIME * timePressure + (clutch ? CLUTCH_BONUS : 0)
 *
 *   closeness     = 1 - 2 * |homeWp - 0.5|, so a coin flip scores 1 and a decided game 0
 *   timePressure  = share of the game already played, so it rises as time runs out
 *   clutch        = isClutch() from the shared nbaLiveWp (last 5 min of Q4/OT within 5 points)
 *
 * The excitement index (excitement.ts) is a TIEBREAK only: it needs a win-probability
 * trajectory, which does not exist until the page has been open for a while, so it must
 * never be able to decide the order on a cold open. It is null until then, and a null
 * excitement is simply the bottom of its tie group.
 *
 * The caller recomputes this every poll; the wall re-sorts the DOM only every
 * WALL_RESORT_MS, so a tile never moves out from under a reader's hand mid-tap.
 */
import { isClutch, remainingFraction, type GamePhase } from '@/components/fo-shared/live/wp/nbaLiveWp';

/** How often the wall re-sorts its tiles. Rank is recomputed every poll; the DOM is not. */
export const WALL_RESORT_MS = 30_000;

/**
 * Games in progress at which the wall is promoted: a banner on /matchups and a count badge
 * on the nav entry. Promotion only — the wall itself always renders whatever is live.
 */
export const WALL_PROMOTION_MIN = 3;

/** Weight on closeness (how near the live win probability is to a coin flip). */
export const WALL_W_CLOSENESS = 1;
/** Weight on time pressure (how much of the game is already gone). */
export const WALL_W_TIME = 0.6;
/** Flat bonus while a game is in clutch time. */
export const WALL_CLUTCH_BONUS = 0.25;
/**
 * Two primary scores this close count as tied, and the excitement index breaks the tie.
 * Wide enough that games a reader would call equally good share a tie group, narrow enough
 * that a clearly better game is never demoted by a livelier but one-sided one.
 */
export const WALL_TIE_EPSILON = 0.02;

/** Current state of one live game, as the wall already has it from the scoreboard. */
export interface WallRankInput {
  gameId: string;
  state: GamePhase;
  period: number;
  clockSec: number;
  /** Live probability the home team wins, 0..1; null when the shared model gives no figure
   *  (then closeness counts as 0: the game ranks on time and clutch only, nothing is assumed). */
  homeWp: number | null;
  /** Home score minus away score. */
  lead: number;
  /** Excitement score 0..10, or null before there is enough win-probability history. */
  excitement: number | null;
}

export interface WallRankScore {
  gameId: string;
  /** The primary score the order is built from. */
  score: number;
  closeness: number;
  timePressure: number;
  clutch: boolean;
  /** The tiebreak value carried through for display and testing; null when unavailable. */
  excitement: number | null;
}

const clamp01 = (x: number): number => (Number.isFinite(x) ? Math.min(1, Math.max(0, x)) : 0);

/** 1 for a coin flip, 0 for a decided game. */
export function closeness(homeWp: number | null): number {
  if (homeWp == null || !Number.isFinite(homeWp)) return 0;
  return clamp01(1 - 2 * Math.abs(clamp01(homeWp) - 0.5));
}

/** Share of the game already played: 0 at tip, approaching 1 as the clock runs out. */
export function timePressure(period: number, clockSec: number): number {
  if (!Number.isFinite(period) || !Number.isFinite(clockSec)) return 0;
  return clamp01(1 - remainingFraction(period, clockSec));
}

/** Score one game from its current state alone. */
export function scoreWallGame(input: WallRankInput): WallRankScore {
  const close = closeness(input.homeWp);
  const pressure = timePressure(input.period, input.clockSec);
  const clutch = isClutch(input.state, input.period, input.clockSec, input.lead);
  const score =
    WALL_W_CLOSENESS * close + WALL_W_TIME * pressure + (clutch ? WALL_CLUTCH_BONUS : 0);
  const excitement =
    input.excitement != null && Number.isFinite(input.excitement) ? input.excitement : null;
  return { gameId: input.gameId, score, closeness: close, timePressure: pressure, clutch, excitement };
}

/**
 * Compare two scored games, best first. Primary score decides unless the two are within
 * WALL_TIE_EPSILON, in which case the excitement index does; a game with no excitement
 * yet loses that tie. Game id breaks a full tie so the order is stable and deterministic.
 */
export function compareWallScores(a: WallRankScore, b: WallRankScore): number {
  if (Math.abs(a.score - b.score) > WALL_TIE_EPSILON) return b.score - a.score;
  const ax = a.excitement;
  const bx = b.excitement;
  if (ax != null && bx != null && ax !== bx) return bx - ax;
  if (ax != null && bx == null) return -1;
  if (ax == null && bx != null) return 1;
  if (a.score !== b.score) return b.score - a.score;
  return a.gameId < b.gameId ? -1 : a.gameId > b.gameId ? 1 : 0;
}

/** Every game scored and sorted, best first. Pure: same input, same output. */
export function rankWallGames(inputs: readonly WallRankInput[]): WallRankScore[] {
  return inputs.map(scoreWallGame).sort(compareWallScores);
}

/** Just the game ids, best first. */
export function wallOrder(inputs: readonly WallRankInput[]): string[] {
  return rankWallGames(inputs).map((s) => s.gameId);
}
