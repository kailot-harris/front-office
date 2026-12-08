import React from 'react';
import { formatUpdated } from '@/lib/dataStamp';

/**
 * "Updated 2026-12-08 05:12 UTC · Source: nflverse" (front-office#267, D4).
 * Placed directly under a page's h1. Renders nothing when the payload has no
 * `generated_at`, rather than a guessed time.
 */
export function DataStamp({ generatedAt, source }: { generatedAt: string | null | undefined; source: string }) {
  const when = formatUpdated(generatedAt);
  if (!when) return null;
  return (
    <p data-testid="data-stamp" className="mt-1 text-xs font-mono text-slate-400">
      Updated <time dateTime={generatedAt!}>{when}</time> · Source: {source}
    </p>
  );
}
