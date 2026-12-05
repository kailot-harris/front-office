'use client';

/**
 * Season points-per-minute lines for the past-game Hot & cold view. Fetches
 * player_leaders.json only when `enabled` (the Hot & cold sub-tab is open), once per page.
 */
import { useEffect, useState } from 'react';
import { BASE_PATH } from '@/lib/basePath';
import { seasonLinesFromLeaders, type SeasonLine } from '@/lib/live/hotCold';

export type SeasonLinesState =
  | { status: 'loading' }
  | { status: 'error' }
  | { status: 'ready'; lines: Readonly<Record<string, SeasonLine>> };

export const seasonLinesUrl = () => `${BASE_PATH}/data/player_leaders.json`;

let cache: Promise<Readonly<Record<string, SeasonLine>>> | null = null;

/** Test hook: forget the cached fetch. */
export function resetSeasonLinesCache() {
  cache = null;
}

export function useSeasonLines(enabled: boolean): SeasonLinesState {
  const [state, setState] = useState<SeasonLinesState>({ status: 'loading' });
  useEffect(() => {
    if (!enabled) return;
    let cancelled = false;
    cache ??= fetch(seasonLinesUrl()).then(async (res) => {
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      return seasonLinesFromLeaders(await res.json());
    });
    const p = cache;
    p.then(
      (lines) => !cancelled && setState({ status: 'ready', lines }),
      () => {
        if (cache === p) cache = null;
        if (!cancelled) setState({ status: 'error' });
      },
    );
    return () => {
      cancelled = true;
    };
  }, [enabled]);
  return state;
}
