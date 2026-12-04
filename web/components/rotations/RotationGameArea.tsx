'use client';

/**
 * Rotation map plus the game panel (NBA_analytics#294, Part 2). Holds the
 * page's ?game=<id>&tab=<tab> state (written with history.replaceState from
 * window.location.pathname so the deployed basePath survives, other params and
 * the hash kept) and the shared game clock that links map columns to the game
 * flow chart. Choosing a game opens the panel beside the map (below it on
 * narrow screens); the season view closes it.
 */
import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { useSearchParams } from 'next/navigation';
import type { RotationMapFile } from '@/lib/types';
import { RotationMap, SEASON_VIEW } from '@/components/rotations/RotationMap';
import { RotationGamePanel } from '@/components/rotations/RotationGamePanel';
import { parseGamePanelState, writeGamePanelState, type GamePanelState, type GamePanelTab } from '@/lib/rotationGameUrl';
import { minuteToSec, secToMinute } from '@/lib/gameClock';

export interface RotationGameAreaProps {
  map: RotationMapFile | null;
}

export function RotationGameArea({ map }: RotationGameAreaProps) {
  const searchParams = useSearchParams();
  const paramsKey = searchParams?.toString() ?? '';
  const gameIds = useMemo(() => (map?.games ?? []).map((g) => g.game_id), [map]);
  const [state, setState] = useState<GamePanelState>(() => parseGamePanelState(searchParams, gameIds));
  const [markerSec, setMarkerSec] = useState<number | null>(null);
  const [highlight, setHighlight] = useState<string | null>(null);
  const [flowAvailable, setFlowAvailable] = useState(false);

  // URL -> state (a pasted link, back/forward).
  useEffect(() => {
    const next = parseGamePanelState(new URLSearchParams(paramsKey), gameIds);
    setState((cur) => (cur.game === next.game && cur.tab === next.tab ? cur : next));
  }, [paramsKey, gameIds]);

  const update = useCallback((next: GamePanelState) => {
    setState(next);
    writeGamePanelState(next);
  }, []);

  const game = state.game ? map?.games.find((g) => g.game_id === state.game) ?? null : null;

  // A new game starts with no marker or highlight.
  useEffect(() => {
    setMarkerSec(null);
    setHighlight(null);
    setFlowAvailable(false);
  }, [state.game]);

  const onViewChange = (v: string) => update({ game: v === SEASON_VIEW ? null : v, tab: state.tab });
  const onTabChange = (tab: GamePanelTab) => update({ game: state.game, tab });
  const onMinuteHover = useCallback((m: number | null) => setMarkerSec(m === null ? null : minuteToSec(m)), []);

  const linked = Boolean(game && flowAvailable);
  const markerMinute = linked && game && markerSec !== null ? secToMinute(markerSec, game.margin.length) : null;

  return (
    <div className={game ? 'flex flex-col gap-4 lg:flex-row lg:items-start' : ''} data-testid="rotation-game-area" data-panel={game ? 'open' : 'closed'}>
      <div className={game ? 'min-w-0 lg:w-1/2' : ''}>
        <RotationMap
          map={map}
          view={game ? game.game_id : SEASON_VIEW}
          onViewChange={onViewChange}
          markerMinute={markerMinute}
          onMinuteHover={linked ? onMinuteHover : undefined}
          highlightPlayerId={game ? highlight : null}
        />
      </div>
      {game && map && (
        <div className="min-w-0 lg:w-1/2">
          <RotationGamePanel
            key={game.game_id}
            team={map.team}
            game={game}
            mapGeneratedAt={map.generated_at}
            tab={state.tab}
            onTabChange={onTabChange}
            markerSec={linked ? markerSec : null}
            onMarkerChange={setMarkerSec}
            onPlayerHover={setHighlight}
            onFlowAvailable={setFlowAvailable}
          />
        </div>
      )}
    </div>
  );
}
