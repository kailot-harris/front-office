'use client';

/**
 * The player panel on /matchups (front-office#285). The page's one useDetailQuery()
 * belongs to MatchupsDetailProvider (game panel), so the player panel reuses that same
 * instance instead of calling it again: ?game= and ?player= share one history model.
 * Outside the provider it renders its children unchanged (names then link to /players/).
 */
import React, { type ReactNode } from 'react';
import { useMatchupsDetail } from '@/components/live/LivePanelContext';
import { PlayerDetailHost } from '@/components/playerDetail/PlayerDetailContext';

export function MatchupsPlayerHost({ children }: { children?: ReactNode }) {
  const shared = useMatchupsDetail();
  if (!shared) return <>{children}</>;
  return <PlayerDetailHost detail={shared.detail}>{children}</PlayerDetailHost>;
}

export default MatchupsPlayerHost;
