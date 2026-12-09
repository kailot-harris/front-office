import React from 'react';
import { formatUpdated } from '@/lib/dataStamp';

/**
 * Freshness line for the team pages (front-office#267 wording, #286 pages).
 *
 * The site's DataStamp is checked to sit right after a page's own `</h1>` in source
 * (tests/components/DataStamp.test.tsx). On a team page the h1 is rendered by the shared
 * TeamPageLayout, so the header line arrives through its `subtitle` prop (rendered directly
 * under that h1), and each section carries the stamp of the payload it was built from.
 * Same text and markup as DataStamp; nothing is shown when the payload has no `generated_at`.
 */
export function TeamFreshness({
  generatedAt,
  source,
  testId = 'team-freshness',
}: {
  generatedAt: string | null | undefined;
  source: string;
  testId?: string;
}) {
  const when = formatUpdated(generatedAt);
  if (!when) return null;
  return (
    <p data-testid={testId} className="mt-1 text-xs font-mono text-slate-400">
      Updated <time dateTime={generatedAt!}>{when}</time> · Source: {source}
    </p>
  );
}

export default TeamFreshness;
