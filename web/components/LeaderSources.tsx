import React from 'react';
import { uniqueSourceParts } from '@/lib/dataStamp';

/**
 * "Sources: ..." under a list of league-leader rows taken from several cards (team pages, the
 * player panel): each card's published `source` as a reader-facing credit, each credit once
 * (NFL_analytics#450). Renders nothing when there are no rows.
 */
export function LeaderSources({ sources, className = 'text-[11px] text-slate-500' }: { sources: ReadonlyArray<string | null | undefined>; className?: string }) {
  const parts = uniqueSourceParts(sources);
  if (parts.length === 0) return null;
  return (
    <p data-testid="leader-sources" className={className}>
      {parts.length === 1 ? 'Source' : 'Sources'}: {parts.join('; ')}
    </p>
  );
}

export default LeaderSources;
