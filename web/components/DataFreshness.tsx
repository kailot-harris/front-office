import React from 'react';

/**
 * One line under a page's h1: when the page's data was built and where it comes
 * from (front-office#267, humanity audit D4).
 *
 *   Updated 2026-12-08 05:38 UTC · Source: ESPN via hoopR
 *
 * `generatedAt` is the payload's own generated_at, never the build time. When a
 * payload carries no generated_at this renders nothing rather than a guessed
 * time. Sources live in lib/dataSources.ts so every page names them the same way.
 */
export interface DataFreshnessProps {
  /** The payload's generated_at (ISO 8601). Nothing renders when it is missing or unparseable. */
  generatedAt?: string | null;
  /** Where the data comes from, e.g. 'ESPN via hoopR'. */
  source: string;
  className?: string;
  testId?: string;
}

const pad = (n: number) => String(n).padStart(2, '0');

/** 'YYYY-MM-DD HH:MM UTC' from an ISO timestamp, or null when it cannot be parsed. */
export function formatUpdatedStamp(generatedAt: string | null | undefined): string | null {
  if (typeof generatedAt !== 'string' || !generatedAt.trim()) return null;
  const t = Date.parse(generatedAt);
  if (Number.isNaN(t)) return null;
  const d = new Date(t);
  // Date-only payloads ('2026-12-08') carry no time of day; do not invent one.
  if (/^\d{4}-\d{2}-\d{2}$/.test(generatedAt.trim())) {
    return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`;
  }
  return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())} ${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())} UTC`;
}

export function DataFreshness({ generatedAt, source, className, testId = 'data-freshness' }: DataFreshnessProps) {
  const stamp = formatUpdatedStamp(generatedAt);
  if (!stamp) return null;
  return (
    <p className={`text-xs text-slate-400 ${className ?? ''}`.trim()} data-testid={testId}>
      Updated <time dateTime={generatedAt as string}>{stamp}</time> · Source: {source}
    </p>
  );
}
