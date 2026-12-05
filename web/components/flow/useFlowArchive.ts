'use client';

/**
 * Fetch-on-open for one archived game flow (flow/<espn_game_id>.json, NBA_analytics#371).
 * Nothing is fetched until `enabled` is true (the Game flow tab is open). A 404 is the
 * normal "not archived" case (`missing`), not an error.
 */
import { useEffect, useState } from 'react';
import { BASE_PATH } from '@/lib/basePath';
import { FlowArchiveSchema, type FlowArchive } from '@/lib/flow/archiveSchema';

export type FlowArchiveState =
  | { status: 'idle' }
  | { status: 'loading' }
  | { status: 'missing' }
  | { status: 'error'; message: string }
  | { status: 'ready'; archive: FlowArchive };

export const flowArchiveUrl = (gameId: string) => `${BASE_PATH}/data/flow/${encodeURIComponent(gameId)}.json`;

export function useFlowArchive(gameId: string | null, enabled: boolean): FlowArchiveState {
  const [state, setState] = useState<{ key: string | null; value: FlowArchiveState }>({ key: null, value: { status: 'idle' } });

  useEffect(() => {
    if (!enabled || !gameId) return;
    let cancelled = false;
    setState({ key: gameId, value: { status: 'loading' } });
    fetch(flowArchiveUrl(gameId))
      .then(async (res) => {
        if (res.status === 404) return { status: 'missing' } as const;
        if (!res.ok) return { status: 'error', message: `HTTP ${res.status}` } as const;
        const parsed = FlowArchiveSchema.safeParse(await res.json());
        if (!parsed.success) return { status: 'error', message: 'Replay file is malformed.' } as const;
        if (parsed.data.gameId !== gameId) return { status: 'error', message: `Replay file is for game ${parsed.data.gameId}.` } as const;
        return { status: 'ready', archive: parsed.data } as const;
      })
      .catch((e: unknown) => ({ status: 'error', message: e instanceof Error ? e.message : 'Replay could not be loaded.' }) as const)
      .then((value) => {
        if (!cancelled) setState({ key: gameId, value });
      });
    return () => {
      cancelled = true;
    };
  }, [gameId, enabled]);

  if (!enabled || !gameId) return { status: 'idle' };
  // A previous game's result never shows under the next game.
  if (state.key !== gameId) return { status: 'loading' };
  return state.value;
}
