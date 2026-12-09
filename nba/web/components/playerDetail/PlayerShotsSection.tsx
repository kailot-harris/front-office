'use client';

/**
 * Shot chart section of the player panel. Moved from the Players page's inline
 * expanded row (InlinePlayerShotCard, removed in front-office#285): same files
 * (shots/<id>.json and shots_metadata.json), same loading and error states, same
 * PlayerShotChart with the last 100 shots selected.
 */
import React, { useEffect, useState } from 'react';
import { AlertCircle, Crosshair, Loader2 } from 'lucide-react';
import type { PlayerShotData, ShotsMetadata } from '@/lib/shotTypes';
import { PlayerShotChart } from '@/components/PlayerShotChart';
import { BASE_PATH } from '@/lib/basePath';

export interface PlayerShotsSectionProps {
  playerId: string;
  playerName: string;
}

export const PlayerShotsSection: React.FC<PlayerShotsSectionProps> = ({ playerId, playerName }) => {
  const [loading, setLoading] = useState<boolean>(true);
  const [shotData, setShotData] = useState<PlayerShotData | null>(null);
  const [metadata, setMetadata] = useState<ShotsMetadata | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let isMounted = true;
    setLoading(true);
    setError(null);
    setShotData(null);

    const loadData = async () => {
      try {
        const [shotsRes, metaRes] = await Promise.all([
          fetch(`${BASE_PATH}/data/shots/${playerId}.json`),
          fetch(`${BASE_PATH}/data/shots_metadata.json`),
        ]);
        if (!shotsRes.ok) {
          throw new Error(`Shot telemetry not found for ${playerName} (ID: ${playerId})`);
        }
        if (!metaRes.ok) {
          throw new Error('League shot metadata unavailable');
        }
        const shotsJson: PlayerShotData = await shotsRes.json();
        const metaJson: ShotsMetadata = await metaRes.json();
        if (isMounted) {
          setShotData(shotsJson);
          setMetadata(metaJson);
          setLoading(false);
        }
      } catch (err: unknown) {
        if (isMounted) {
          setError(err instanceof Error ? err.message : 'Failed to load shot data');
          setLoading(false);
        }
      }
    };

    void loadData();
    return () => {
      isMounted = false;
    };
  }, [playerId, playerName]);

  return (
    <div className="space-y-3" data-testid="player-shots">
      <p className="text-xs text-slate-400 flex items-center gap-1.5">
        <Crosshair className="w-3.5 h-3.5 text-indigo-400" />
        <span>Spatial Shot Chart &amp; Rolling Hot/Cold Zones</span>
        <span className="ml-auto font-mono text-slate-500">ID: {playerId}</span>
      </p>
      <div className="sr-only" aria-live="polite">
        {loading ? 'Loading shot chart.' : error ? 'The shot chart failed to load.' : 'Shot chart loaded.'}
      </div>
      {loading && (
        <div className="h-48 flex flex-col items-center justify-center gap-3 text-slate-400">
          <Loader2 className="w-7 h-7 animate-spin text-indigo-500" />
          <p className="text-xs font-medium">Loading player shot coordinates &amp; calculating zones...</p>
        </div>
      )}
      {error && (
        <div className="h-40 flex flex-col items-center justify-center gap-2 text-slate-400">
          <AlertCircle className="w-8 h-8 text-rose-500" />
          <div className="text-center">
            <p className="text-sm font-semibold text-white">{error}</p>
            <p className="text-xs text-slate-500 mt-0.5">No recent field goal attempts recorded in the sampled catalog.</p>
          </div>
        </div>
      )}
      {!loading && !error && shotData && metadata && (
        <PlayerShotChart playerData={shotData} metadata={metadata} initialN={100} />
      )}
    </div>
  );
};

export default PlayerShotsSection;
