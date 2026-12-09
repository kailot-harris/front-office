'use client';

/**
 * One player panel per page (front-office#285).
 *
 * useDetailQuery() keeps its own state per call, so a page must call it once. A page
 * that has no game panel wraps its content in <PlayerDetailProvider>, which calls it
 * once; a page that already owns a useDetailQuery() for its game panel (Matchups) wraps
 * its content in <PlayerDetailHost detail={...}> with that same instance. Either way the
 * host mounts the player panel and shares openPlayer() through context, so
 * <PlayerName> anywhere below it opens the panel in place. Without a host, <PlayerName>
 * links to the Players page with ?player=<id> instead.
 */
import React, { createContext, useCallback, useContext, useMemo, type ReactNode } from 'react';
import { useDetailQuery, type DetailTarget } from '@/components/fo-shared/DetailPanel';
import { PlayerDetailPanel } from '@/components/playerDetail/PlayerPanel';

export interface PlayerDetailApi {
  /** Opens (or switches) the panel to this ESPN athlete id. */
  openPlayer: (id: string) => void;
  /** The id of the open player, or null. */
  activeId: string | null;
}

const PlayerDetailContext = createContext<PlayerDetailApi | null>(null);

/** The page's player panel, or null when the page mounts none. */
export function usePlayerDetail(): PlayerDetailApi | null {
  return useContext(PlayerDetailContext);
}

export interface DetailQuery {
  target: DetailTarget | null;
  open: (next: DetailTarget) => void;
  close: () => void;
}

export function PlayerDetailHost({ detail, children }: { detail: DetailQuery; children?: ReactNode }) {
  const { target, open, close } = detail;
  const openPlayer = useCallback((id: string) => open({ kind: 'player', id }), [open]);
  const activeId = target?.kind === 'player' ? target.id : null;
  const api = useMemo(() => ({ openPlayer, activeId }), [openPlayer, activeId]);
  return (
    <PlayerDetailContext.Provider value={api}>
      {children}
      {/* display:contents keeps the fixed panel out of any parent space-y-* margin. */}
      <div className="contents">
        <PlayerDetailPanel playerId={activeId} onClose={close} onOpenPlayer={openPlayer} />
      </div>
    </PlayerDetailContext.Provider>
  );
}

/** Owns the page's useDetailQuery() and mounts the player panel. */
export function PlayerDetailProvider({ children }: { children?: ReactNode }) {
  const detail = useDetailQuery();
  return <PlayerDetailHost detail={detail}>{children}</PlayerDetailHost>;
}

export default PlayerDetailProvider;
