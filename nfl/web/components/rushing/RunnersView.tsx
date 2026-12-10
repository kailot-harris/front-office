'use client';

/**
 * "Run direction by rusher" view on /passing (front-office#340, NF-2): pick a rusher, see his
 * carries and efficiency in each of seven lanes against the league. Not a sidebar item or a
 * page: a view of the existing passing charts page, beside the quarterback and defence views.
 */
import React, { useState } from 'react';
import { RusherLanePanel } from './RusherLanePanel';
import { useRusherFile } from './useRusherFile';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { formatUpdated } from '@/lib/dataStamp';
import type { RushIndex } from '@/lib/rusherLanes';

export function RunnersView({ index }: { index: RushIndex | null }) {
  const rushers = index?.rushers ?? [];
  const top = rushers.length ? rushers.reduce((a, b) => (b.carries > a.carries ? b : a)) : null;
  const [id, setId] = useState<string | null>(top?.player_id ?? null);
  const { file, loading, error } = useRusherFile(index ? id : null);
  if (!index || !rushers.length) {
    return (
      <p className="text-sm text-slate-400" data-testid="runners-unavailable">
        The run direction view is unavailable: its data file has not been published yet.
      </p>
    );
  }
  const entry = rushers.find((r) => r.player_id === id) ?? top;
  const when = formatUpdated(index.generated_at);
  const withMinimum = index.minimums.filter((m) => m.min_carries_early_read !== null).length;
  return (
    <div className="space-y-4" data-testid="runners-view">
      <div>
        <h2 className="text-xl font-bold text-white font-space">Run direction by rusher</h2>
        <p className="mt-1 text-sm text-slate-300">
          Where a rusher carried the ball, in seven lanes from left end to right end, and how those carries went: yards per carry,
          success rate and EPA per carry, each against the league figure for the same lane.
        </p>
        <p className="mt-1 text-sm text-slate-300" data-testid="runners-limit">
          Lanes are the run direction and gap recorded in play-by-play, not field coordinates.
        </p>
        {withMinimum === 0 ? (
          <p className="mt-1 text-xs text-slate-400" data-testid="runners-no-minimum">
            This season no lane or overall figure reaches the reliability bar in the split-half check, so every rusher&apos;s lane
            efficiency is grayed and withheld; carries and the league figures are shown.
          </p>
        ) : null}
        {when ? (
          <p className="mt-1 text-xs font-mono text-slate-400" data-testid="runners-freshness">
            Updated <time dateTime={index.generated_at}>{when}</time> · Source: nflverse play-by-play
          </p>
        ) : null}
      </div>
      <div className="flex flex-wrap items-center gap-3">
        <label className="flex items-center gap-2 text-sm text-slate-300">
          Rusher
          <select
            value={entry?.player_id ?? ''}
            onChange={(e) => setId(e.target.value)}
            data-testid="runners-select"
            className="max-w-[18rem] rounded-md border border-slate-700 bg-surface px-2 py-1 text-sm text-slate-100"
          >
            {rushers.map((r) => (
              <option key={r.player_id} value={r.player_id}>
                {r.team} · {r.player_name} ({r.carries} car.)
              </option>
            ))}
          </select>
        </label>
        {entry ? (
          <span className="text-sm text-slate-300">
            <PlayerName id={entry.player_id} name={entry.player_name} className="font-semibold text-accent-400" />
            {entry.position ? ` · ${entry.position}` : ''} · {entry.team}
          </span>
        ) : null}
      </div>
      {loading ? <p className="text-sm text-slate-400">Loading rusher…</p> : null}
      {error ? (
        <p className="text-sm text-slate-400" data-testid="runners-file-error">
          This rusher&apos;s run direction file could not be loaded.
        </p>
      ) : null}
      {file ? <RusherLanePanel key={file.player_id} file={file} /> : null}
    </div>
  );
}

export default RunnersView;
