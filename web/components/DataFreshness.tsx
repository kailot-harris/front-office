import React from 'react';
import { DataFreshness as SharedDataFreshness } from '@/components/fo-shared/DataFreshness';
import { SEASON_STATE } from '@/lib/seasonState';

export { formatUpdatedStamp } from '@/components/fo-shared/freshness';

/**
 * One line under a page's h1: when the page's data was built and where it comes
 * from (front-office#267, humanity audit D4).
 *
 *   Updated 2026-12-08 · Source: ESPN via hoopR (UTC date)
 *
 * The line itself is the shared component (components/fo-shared/DataFreshness.tsx,
 * synced from front-office/shared-ui). It adds "· 2 days old, a daily update was
 * missed" when in-season data is more than 26 hours old. This wrapper only passes
 * NBA's season state and keeps NBA's text classes. Sources live in lib/dataSources.ts.
 */
export interface DataFreshnessProps {
  /** The payload's generated_at (ISO 8601). Nothing renders when it is missing or unparseable. */
  generatedAt?: string | null;
  /** Where the data comes from, e.g. 'ESPN via hoopR'. */
  source: string;
  className?: string;
  testId?: string;
}

export function DataFreshness({ generatedAt, source, className, testId = 'data-freshness' }: DataFreshnessProps) {
  return (
    <SharedDataFreshness
      generatedAt={generatedAt}
      source={source}
      seasonState={SEASON_STATE}
      className={`text-xs text-slate-400 ${className ?? ''}`.trim()}
      testId={testId}
    />
  );
}
