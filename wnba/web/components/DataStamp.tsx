import React from 'react';
import { DataFreshness } from '@/components/fo-shared/DataFreshness';
import { formatUpdatedStamp } from '@/components/fo-shared/freshness';
import { SEASON_STATE } from '@/lib/seasonState';

// Freshness and source line shown under each data page's h1 (front-office#267, D4).
// `generatedAt` must come from the page's own payload `generated_at`, never the build
// time. When it is missing or unreadable the line is left out rather than guessed.
// The line is the shared component (components/fo-shared/DataFreshness.tsx, synced from
// front-office/shared-ui); in season it adds "· 2 days old, a daily update was missed"
// past 26 hours. This wrapper passes WNBA's season state and keeps WNBA's classes.

/** '2026-11-06T19:49:32Z' -> '2026-11-06' (UTC date); a bare date stays a date; else null. */
export function formatGeneratedAt(value: unknown): string | null {
  return typeof value === 'string' ? formatUpdatedStamp(value) : null;
}

export interface DataStampProps {
  /** The payload's own `generated_at`. */
  generatedAt?: string | null;
  /** Where the data actually comes from, e.g. 'ESPN via wehoop'. */
  source: string;
}

export function DataStamp({ generatedAt, source }: DataStampProps) {
  return (
    <DataFreshness
      generatedAt={generatedAt}
      source={source}
      seasonState={SEASON_STATE}
      className="text-xs text-slate-400 mt-1"
      testId="data-stamp"
    />
  );
}
