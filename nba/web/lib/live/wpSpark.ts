/**
 * The live cards' win probability and its browser-collected history (front-office#352, #353).
 *
 * - `cardHomeWp` is the one place a card, a Live wall tile or a sparkline point gets its
 *   number: the shared model (components/fo-shared/live/wp/nbaLiveWp) on the scoreboard state,
 *   score only (the cards have no play-by-play). Null when an input is missing; the caller then
 *   shows no figure and records no point.
 * - History lives in the shared store (components/fo-shared/live/wpHistory, sessionStorage,
 *   the last 10 minutes): one point per poll result, recorded from the scoreboard poll
 *   (useLiveScoreboard's onResult), never from a render, and dropped once the published data
 *   has the game as final (cardState phase "published").
 */
import { liveHomeWp, pregameMargin, type PregameInput } from '@/components/fo-shared/live/wp/nbaLiveWp';
import { appendPoint, dropGame, readHistory, type WpPoint } from '@/components/fo-shared/live/wpHistory';
import type { LiveGame } from './espnAdapter';
import { cardState, type CommittedGame } from './cardState';

/** The sport key in the shared history store. */
export const WP_SPORT = 'nba';

/** Live home win probability for a card, or null when an input is missing (no figure). */
export function cardHomeWp(tracked: PregameInput, live: LiveGame, sigma: number | null): number | null {
  const pm = pregameMargin(tracked, sigma);
  return liveHomeWp({
    state: live.state,
    lead: live.home.score - live.away.score,
    period: live.period,
    clockSec: live.clockSec,
    margin: pm ? pm.margin : null,
    sigma,
  });
}

/** One poll's point for one game in progress; a null probability records nothing. */
export function recordPoll(gameId: string, wp: number | null, t: number): void {
  if (wp == null) return;
  appendPoint(WP_SPORT, gameId, { t, wp });
}

/** The collected points for one game (oldest first; [] without sessionStorage). */
export const wpHistoryFor = (gameId: string): WpPoint[] => readHistory(WP_SPORT, gameId);

/** The history as the excitement index reads it (home win probability per poll). */
export const excitementInput = (points: readonly WpPoint[]): { y: number }[] => points.map((p) => ({ y: p.wp }));

export interface PublishedGame extends CommittedGame {
  game_id: string;
}

/** Drops the history of every game the published data has as final. */
export function dropPublishedFinals(games: readonly PublishedGame[], live: Readonly<Record<string, LiveGame>> = {}): void {
  for (const g of games) {
    if (cardState(g, live[g.game_id]).phase === 'published') dropGame(WP_SPORT, g.game_id);
  }
}
