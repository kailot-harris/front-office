'use client';

/**
 * How many tracked games are in progress right now (NBA_analytics#395).
 *
 * Drives the count badge on the permanent "Live wall" nav entry. The nav is on every page,
 * so this reads the scoreboard and nothing else — one request covering the whole slate, at
 * the shared live cadence, and none at all when nothing is on today's list (out of season
 * the tracked list is empty and `useLiveScoreboard` never fires).
 */
import { useEffect, useMemo, useState } from 'react';
import { scoreboardDates } from '@/lib/live/espnAdapter';
import { useLiveScoreboard } from './useLiveFeed';

/** The minimum a tracked game must carry for the nav count: its id and its date. */
export interface LiveWallCountGame {
  game_id: string;
  game_date: string;
}

const NO_GAMES: readonly LiveWallCountGame[] = [];

export function useLiveWallCount(games: readonly LiveWallCountGame[] = NO_GAMES): number {
  // Decided after mount: the nav is prerendered on the build date, so picking "today"
  // during render would mismatch on hydration whenever the reader's date differs.
  const [clientNow, setClientNow] = useState<Date | null>(null);
  useEffect(() => setClientNow(new Date()), []);

  const ids = useMemo(() => {
    if (!clientNow) return [];
    const dates = new Set(
      scoreboardDates(clientNow).map((d) => `${d.slice(0, 4)}-${d.slice(4, 6)}-${d.slice(6)}`),
    );
    return games.filter((g) => dates.has(g.game_date)).map((g) => g.game_id);
  }, [games, clientNow]);

  const feed = useLiveScoreboard(ids);
  return Object.values(feed.games).filter((g) => g.state === 'in').length;
}
