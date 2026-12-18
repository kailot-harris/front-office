import React from 'react';
import { DataFreshness } from '@/components/fo-shared/DataFreshness';
import { SEASON_STATE } from '@/lib/seasonState';

/**
 * "Updated 2026-12-08 · Source: nflverse" (UTC date) (front-office#267, D4).
 * Placed directly under a page's h1. Renders nothing when the payload has no
 * `generated_at`, rather than a guessed time.
 *
 * The line is the shared component (components/fo-shared/DataFreshness.tsx, synced from
 * front-office/shared-ui). It always shows "Updated <date> · Source: <source>" with no
 * visitor-facing age note or late-date tinting (front-office#449); this wrapper passes
 * NFL's season state and keeps NFL's classes and test id.
 */
export function DataStamp({ generatedAt, source }: { generatedAt: string | null | undefined; source: string }) {
  return (
    <DataFreshness
      generatedAt={generatedAt}
      source={source}
      seasonState={SEASON_STATE}
      className="mt-1 text-xs text-slate-400"
      testId="data-stamp"
    />
  );
}
