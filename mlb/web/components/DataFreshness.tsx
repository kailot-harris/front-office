import React from 'react';
import { DataFreshness as SharedDataFreshness } from '@/components/fo-shared/DataFreshness';
import { SEASON_STATE } from '@/lib/seasonState';

/**
 * One line under a page's h1 saying when its data was built and where it comes
 * from: "Updated 2026-12-04 · Source: MLB Stats API" (front-office#267, D4).
 *
 * `generatedAt` is the page payload's own `generated_at`, never the build time.
 * When a payload has none, nothing renders: no guessed date. `source` names the
 * real upstream data (see lib/dataSources.ts); when it is unknown the line shows
 * the date only.
 *
 * The line is the shared component (components/fo-shared/DataFreshness.tsx, synced from
 * front-office/shared-ui): the same "YYYY-MM-DD" (UTC date) stamp as the other sports, and
 * in season "· 2 days old, a daily update was missed" past 26 hours. This wrapper passes
 * MLB's season state and keeps MLB's classes.
 */
/** The payload's own `generated_at`, or undefined (arrays, null, missing field). */
export function payloadGeneratedAt(payload: unknown): string | undefined {
  if (!payload || typeof payload !== 'object' || Array.isArray(payload)) return undefined;
  const v = (payload as { generated_at?: unknown }).generated_at;
  return typeof v === 'string' ? v : undefined;
}

export function freshnessDate(generatedAt: string | null | undefined): string | null {
  if (typeof generatedAt !== 'string') return null;
  const m = /^(\d{4}-\d{2}-\d{2})/.exec(generatedAt.trim());
  return m ? m[1] : null;
}

export function DataFreshness({
  generatedAt,
  source,
}: {
  generatedAt: string | null | undefined;
  source?: string | null;
}) {
  if (!freshnessDate(generatedAt)) return null;
  return (
    <SharedDataFreshness
      generatedAt={generatedAt}
      source={source}
      seasonState={SEASON_STATE}
      className="mt-1 text-xs text-slate-400"
      testId="data-freshness"
    />
  );
}
