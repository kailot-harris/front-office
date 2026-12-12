'use client';

/**
 * MLB "Game flow" for a finished game (front-office#434): the shared GameFlowTab and
 * GameFlowReplay (components/fo-shared/live/flow/, epic #419) with MLB's position on the
 * chart (outs played, three per half-inning) and one replay step per half-inning.
 * The curve is the stored homeWp from public/data/flow/<game_pk>.json, never recomputed.
 */
import React, { useMemo } from 'react';
import { BASE_PATH } from '@/lib/basePath';
import { GameFlowTab } from '@/components/fo-shared/live/flow/GameFlowTab';
import { GameFlowReplay } from '@/components/fo-shared/live/flow/GameFlowReplay';
import { burstEnds, flowPoints } from '@/components/fo-shared/live/flow/replay.js';
import type { FlowArchive, FlowPlay } from '@/components/fo-shared/live/flow/archive.js';
import { REGULATION_INNINGS, burstOf, gameSec } from '@/lib/flow/mlbFlow.js';

const ORD = (n: number) => {
  const s = n % 100 >= 11 && n % 100 <= 13 ? 'th' : ({ 1: 'st', 2: 'nd', 3: 'rd' } as Record<number, string>)[n % 10] ?? 'th';
  return `${n}${s}`;
};
const BASE_NAMES: [number, string][] = [[1, '1st'], [2, '2nd'], [4, '3rd']];

/** "Top 7th, 2 out, runners on 1st and 3rd": the state after the play. */
export function mlbPlayLabel(p: FlowPlay): string {
  const m = (p.mlb ?? {}) as { half?: string; outs?: number; bases?: number };
  const half = m.half === 'bottom' ? 'Bottom' : 'Top';
  const parts = [`${half} ${ORD(p.period)}`];
  if (typeof m.outs === 'number') parts.push(`${m.outs} out`);
  const on = BASE_NAMES.filter(([bit]) => ((m.bases ?? 0) & bit) !== 0).map(([, name]) => name);
  if (on.length === 3) parts.push('bases loaded');
  else if (on.length > 0) parts.push(`${on.length === 1 ? 'runner' : 'runners'} on ${on.join(' and ')}`);
  return parts.join(', ');
}

export function MlbGameFlowReplay({ archive }: { archive: FlowArchive }) {
  const innings = Math.max(REGULATION_INNINGS, archive.periods);
  const ends = useMemo(() => burstEnds(archive.plays.map((p) => burstOf(p)), innings * 2), [archive, innings]);
  const points = useMemo(() => flowPoints(archive.plays, (p) => gameSec(p)), [archive]);
  const periods = useMemo(() => Array.from({ length: innings }, (_, i) => ({ start: i * 6, label: String(i + 1) })), [innings]);
  return (
    <GameFlowReplay
      archive={archive}
      ends={ends}
      points={points}
      totalX={innings * 6}
      periods={periods}
      playLabel={mlbPlayLabel}
    />
  );
}

export function MlbGameFlow({ gamePk }: { gamePk: number }) {
  return <GameFlowTab gameId={String(gamePk)} basePath={BASE_PATH} renderArchive={(a) => <MlbGameFlowReplay archive={a} />} />;
}
