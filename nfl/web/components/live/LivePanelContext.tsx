'use client';

/**
 * One detail panel for every game on /matchups (front-office#283, spec decision 6).
 *
 * The page has two openers that live in separate client trees: the matchup cards
 * (MatchupsClient) and the "Live today" tiles (LiveToday). useDetailQuery() keeps its
 * state per call, so two calls would disagree about which game is open. This provider
 * owns the single useDetailQuery() for the page and shares it, together with the live
 * view of the open game, which only LiveToday can build (it owns the ESPN scoreboard feed):
 *
 * - LiveToday reads `detail` to know which game is open and opens games from its tiles.
 * - LiveToday publishes `liveDetail`: the props for the live GameDetail when the open
 *   game is on today's slate in the feed, has a pre-game projection, and has kicked off
 *   (in progress, or finished today). Otherwise it publishes null.
 * - MatchupsClient renders the panel and shows the live tabs whenever `liveDetail` is for
 *   the open game; otherwise the archived game detail.
 */
import React, { createContext, useContext, useEffect, useMemo, useState, type ReactNode } from 'react';
import { useDetailQuery } from '@/components/fo-shared/DetailPanel';
import { LIVE_PARAM, liveParamId } from '@/lib/live/liveDeepLink';
import type { GameDetailProps } from './GameDetail';

export type DetailQuery = ReturnType<typeof useDetailQuery>;

export interface MatchupsDetailContextValue {
  detail: DetailQuery;
  /** Live GameDetail props for the open game, or null when the open game is not live. */
  liveDetail: GameDetailProps | null;
  setLiveDetail: (next: GameDetailProps | null) => void;
}

const MatchupsDetailContext = createContext<MatchupsDetailContextValue | null>(null);

/** The shared panel state on /matchups, or null outside the provider. */
export function useMatchupsDetail(): MatchupsDetailContextValue | null {
  return useContext(MatchupsDetailContext);
}

/**
 * `?live=<game_id>` (the landing page's "Game flow" link, and the live wall's tiles)
 * becomes `?game=<game_id>`, which opens the game in the panel; the live tabs show there
 * when the game is live. An existing `?game=` wins. Replaces the history entry, so Back
 * and close behave as for any deep link. Browser only; returns the id it moved, if any.
 */
export function normaliseLiveParam(): string | null {
  if (typeof window === 'undefined') return null;
  const id = liveParamId(window.location.href);
  const url = new URL(window.location.href);
  if (!url.searchParams.has(LIVE_PARAM)) return null;
  url.searchParams.delete(LIVE_PARAM);
  if (id && !url.searchParams.get('game')) url.searchParams.set('game', id);
  window.history.replaceState(window.history.state, '', url.toString());
  return id;
}

/** Call before useDetailQuery() in the same component: effects run in order, so the query is read after the rewrite. */
export function useNormaliseLiveParam(): void {
  useEffect(() => {
    normaliseLiveParam();
  }, []);
}

export function MatchupsDetailProvider({ children }: { children: ReactNode }) {
  useNormaliseLiveParam();
  const { target, open, close } = useDetailQuery();
  const detail = useMemo(() => ({ target, open, close }), [target, open, close]);
  const [liveDetail, setLiveDetail] = useState<GameDetailProps | null>(null);
  const value = useMemo(() => ({ detail, liveDetail, setLiveDetail }), [detail, liveDetail]);
  return <MatchupsDetailContext.Provider value={value}>{children}</MatchupsDetailContext.Provider>;
}
