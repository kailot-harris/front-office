'use client';

/**
 * A player's name that opens the shared player panel (front-office#285).
 *
 * - Inside a PlayerDetailHost: a button that opens the panel in place.
 * - Elsewhere: a link to the Players page with ?player=<id>, which opens it there.
 * - No id, or an id outside the panel's scheme (for example the DEPTH_<team> placeholder
 *   rows of the payroll sheet): plain text.
 *
 * Payloads keyed by MLBAM id pass `mlbamId` and `playerType` instead of `id`; the name
 * stays plain text until projections_season_players.json maps it, and for good when it
 * does not.
 *
 * Never put it inside another button or link; where a whole row or list item is the
 * picker, make that the opener instead.
 */
import React, { type MouseEvent, type ReactNode } from 'react';
import Link from 'next/link';
import { usePlayerDetail } from '@/components/playerDetail/PlayerDetailContext';
import { isPlayerId, useMlbamPlayerId } from '@/components/playerDetail/playerDetailData';
import type { DnaPlayerType } from '@/lib/playerDnaTypes';

/** App-relative link that opens a player's panel on the Players page. */
export function playerPanelHref(id: string): string {
  return `/players/?player=${encodeURIComponent(id)}`;
}

export const PLAYER_NAME_CLASS =
  'text-left hover:underline underline-offset-2 focus:outline-none focus-visible:ring-2 focus-visible:ring-accent-400 rounded-sm';

export interface PlayerNameProps {
  id?: string | null;
  /** MLBAM id, for payloads that carry no panel id; needs playerType. */
  mlbamId?: string | number | null;
  playerType?: DnaPlayerType;
  name: string;
  className?: string;
  children?: ReactNode;
}

export function PlayerName({ id, mlbamId, playerType, name, className, children }: PlayerNameProps) {
  const panel = usePlayerDetail();
  const resolved = useMlbamPlayerId(id ? null : mlbamId, playerType ?? 'Batter');
  const key = isPlayerId(id) ? id : !id && isPlayerId(resolved) ? resolved : null;
  const label = children ?? name;
  if (!key) return <span className={className}>{label}</span>;
  const cls = `${PLAYER_NAME_CLASS} ${className ?? ''}`.trim();
  if (panel) {
    return (
      <button
        type="button"
        className={cls}
        data-player-open={key}
        aria-haspopup="dialog"
        onClick={(e: MouseEvent) => {
          e.stopPropagation();
          panel.openPlayer(key);
        }}
      >
        {label}
      </button>
    );
  }
  return (
    <Link
      href={playerPanelHref(key)}
      className={cls}
      data-player-open={key}
      onClick={(e: MouseEvent) => e.stopPropagation()}
    >
      {label}
    </Link>
  );
}

export default PlayerName;
