'use client';

/**
 * A player's name that opens the shared player panel (front-office#285).
 *
 * - Inside a PlayerDetailHost: a button that opens the panel in place.
 * - Elsewhere: a link to the Players page with ?player=<id>, which opens it there.
 * - No id (player not matched to the roster cache): plain text.
 *
 * Never put it inside another button or link; where a whole row or list item is the
 * picker, make that the opener instead.
 */
import React, { type MouseEvent, type ReactNode } from 'react';
import Link from 'next/link';
import { usePlayerDetail } from '@/components/playerDetail/PlayerDetailContext';

/**
 * WCAG 2.5.8 target size: every name is at least 24x24 CSS px without moving the text.
 * `py-1 -my-1` grows an inline-block name from a 16 px line to 24 px tall and gives the
 * 8 px back with negative margins, so the line height and wrapping are unchanged.
 * `min-w-6` covers very short names. A caller that sizes the name itself (its own padding,
 * margin, min-height or display) keeps its layout and only gets the minimum width.
 * Same rule as the NFL repo's PlayerName (NBA_analytics#536).
 */
const TARGET_SIZE = 'inline-block py-1 -my-1';
const SIZED_BY_CALLER = /(?:^|\s)-?(?:p[ytb]?|m[ytb]?|min-h)-\S|(?:^|\s)(?:block|flex|inline-flex|grid)(?:\s|$)/;

export function playerNameClass(className?: string): string {
  const own = className ?? '';
  const size = SIZED_BY_CALLER.test(own) ? '' : TARGET_SIZE;
  return `text-left min-w-6 ${size} hover:underline underline-offset-2 focus:outline-none focus-visible:ring-2 focus-visible:ring-accent-400 rounded-sm ${own}`
    .replace(/\s+/g, ' ')
    .trim();
}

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
  const cls = playerNameClass(className);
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
