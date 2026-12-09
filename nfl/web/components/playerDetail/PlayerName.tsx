'use client';

/**
 * A player's name that opens the shared player panel (front-office#285).
 *
 * - Inside a PlayerDetailHost: a button that opens the panel in place.
 * - Elsewhere: a link to the Players page with ?player=<id>, which opens it there.
 * - No id (for example an injury row with no GSIS id): plain text.
 *
 * Never put it inside another button or link; where a whole row or list item is the
 * picker, make that the opener instead.
 */
import React, { type MouseEvent, type ReactNode } from 'react';
import Link from 'next/link';
import { usePlayerDetail } from '@/components/playerDetail/PlayerDetailContext';

/** App-relative link that opens a player's panel on the Players page. */
export function playerPanelHref(id: string): string {
  return `/players/?player=${encodeURIComponent(id)}`;
}

export interface PlayerNameProps {
  id: string | number | null | undefined;
  name: string;
  className?: string;
  children?: ReactNode;
}

export function PlayerName({ id, name, className, children }: PlayerNameProps) {
  const panel = usePlayerDetail();
  const key = id === null || id === undefined || id === '' ? null : String(id);
  const label = children ?? name;
  if (!key) return <span className={className}>{label}</span>;
  const cls = `text-left hover:underline underline-offset-2 focus:outline-none focus-visible:ring-2 focus-visible:ring-accent-400 rounded-sm ${className ?? ''}`.trim();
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
