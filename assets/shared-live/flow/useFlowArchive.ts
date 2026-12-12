'use client';

/**
 * Fetch-on-open for one archived game (<basePath>/data/flow/<gameId>.json; front-office#434,
 * from NBA_analytics#371). Nothing is fetched until `enabled` is true (the Game flow tab is
 * open). A 404 is the normal "not archived" case (`missing`), not an error. The file is
 * checked with the shared archive check (archive.js parseArchive), or with the sport's own
 * `parse` when it narrows the format (e.g. NBA: sport 'nba' and string play text).
 *
 * SYNCED FILE: source front-office/shared-ui/live/flow/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import { useEffect, useState } from 'react';
import { parseArchive, type FlowArchive } from './archive.js';

export type FlowArchiveState<A extends FlowArchive = FlowArchive> =
  | { status: 'idle' }
  | { status: 'loading' }
  | { status: 'missing' }
  | { status: 'error'; message: string }
  | { status: 'ready'; archive: A };

/** Checks a fetched file; the shared parseArchive by default. */
export type FlowArchiveParser<A extends FlowArchive = FlowArchive> = (raw: unknown) => { ok: true; archive: A } | { ok: false; error: string };
const sharedParse = parseArchive as FlowArchiveParser<never>;

/** basePath is the sport app's own base path (e.g. '/front-office/mlb'), '' at the root. */
export const flowArchiveUrl = (basePath: string, gameId: string) => `${basePath}/data/flow/${encodeURIComponent(gameId)}.json`;

export async function loadFlowArchive<A extends FlowArchive = FlowArchive>(
  basePath: string,
  gameId: string,
  fetchFn: typeof fetch = fetch,
  parse: FlowArchiveParser<A> = sharedParse,
): Promise<FlowArchiveState<A>> {
  try {
    const res = await fetchFn(flowArchiveUrl(basePath, gameId));
    if (res.status === 404) return { status: 'missing' };
    if (!res.ok) return { status: 'error', message: `HTTP ${res.status}` };
    const parsed = parse(await res.json());
    if (!parsed.ok) return { status: 'error', message: 'Replay file is malformed.' };
    if (parsed.archive.gameId !== gameId) return { status: 'error', message: `Replay file is for game ${parsed.archive.gameId}.` };
    return { status: 'ready', archive: parsed.archive };
  } catch (e: unknown) {
    return { status: 'error', message: e instanceof Error ? e.message : 'Replay could not be loaded.' };
  }
}

export function useFlowArchive<A extends FlowArchive = FlowArchive>(
  gameId: string | null,
  enabled: boolean,
  basePath: string,
  parse: FlowArchiveParser<A> = sharedParse,
): FlowArchiveState<A> {
  const [state, setState] = useState<{ key: string | null; value: FlowArchiveState<A> }>({ key: null, value: { status: 'idle' } });

  useEffect(() => {
    if (!enabled || !gameId) return;
    let cancelled = false;
    setState({ key: gameId, value: { status: 'loading' } });
    loadFlowArchive(basePath, gameId, fetch, parse).then((value) => {
      if (!cancelled) setState({ key: gameId, value });
    });
    return () => {
      cancelled = true;
    };
    // `parse` should be a stable (module-level) function; it is not a dependency on purpose.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [gameId, enabled, basePath]);

  if (!enabled || !gameId) return { status: 'idle' };
  // A previous game's result never shows under the next game.
  if (state.key !== gameId) return { status: 'loading' };
  return state.value;
}
