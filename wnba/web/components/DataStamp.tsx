import React from 'react';

// Freshness and source line shown under each data page's h1 (front-office#267, D4).
// `generatedAt` must come from the page's own payload `generated_at`, never the build
// time. When it is missing or unreadable the line is left out rather than guessed.

/** '2026-11-06T19:49:32Z' -> '2026-11-06 19:49 UTC'; a bare date stays a date; else null. */
export function formatGeneratedAt(value: unknown): string | null {
  if (typeof value !== 'string') return null;
  const s = value.trim();
  const m = s.match(/^(\d{4}-\d{2}-\d{2})(?:[T ](\d{2}):(\d{2}))?/);
  if (!m) return null;
  if (!m[2]) return m[1];
  const d = new Date(s);
  if (Number.isNaN(d.getTime())) return `${m[1]} ${m[2]}:${m[3]}`;
  const iso = d.toISOString();
  return `${iso.slice(0, 10)} ${iso.slice(11, 16)} UTC`;
}

export interface DataStampProps {
  /** The payload's own `generated_at`. */
  generatedAt?: string | null;
  /** Where the data actually comes from, e.g. 'ESPN via wehoop'. */
  source: string;
}

export function DataStamp({ generatedAt, source }: DataStampProps) {
  const when = formatGeneratedAt(generatedAt);
  if (!when) return null;
  return (
    <p data-testid="data-stamp" className="text-xs text-slate-400 mt-1">
      Updated <time dateTime={generatedAt ?? undefined}>{when}</time> · Source: {source}
    </p>
  );
}
