'use client';
/**
 * "Updated <time> · Source: <source>" line for data pages (front-office#267, humanity rubric D4).
 * Place it directly under the page's h1, in the main area (the audit does not read the sidebar).
 *
 *   <DataFreshness generatedAt={payloadGeneratedAt(payload)} source="nflverse" seasonState="regular" />
 *
 * - The time is the payload's own generated_at, never the build time. A missing or unparseable
 *   generated_at renders nothing at all rather than a guessed time.
 * - Always renders "Updated <date> · Source: <source>" in every state (owner decision
 *   2026-12-11, front-office#449): no visitor-facing age note and no amber/late-date
 *   tinting. Late data alerts the owner via scheduled checks, not the visitor.
 * - Colours: the line takes the sport's own muted text class (className, default
 *   "text-xs text-slate-400", what the sports used before).
 *
 * Pure helpers (formatting, payloadGeneratedAt, internal age checks) are in freshness.js.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import { formatUpdatedStamp } from './freshness';

export interface DataFreshnessProps {
  /** The payload's generated_at (ISO 8601). Nothing renders when it is missing or unparseable. */
  generatedAt?: string | null;
  /**
   * Where the data comes from, e.g. 'ESPN via hoopR'. Named the same way on every page of a
   * sport. Leave it out only when the source is genuinely unknown: the line then shows the time alone.
   */
  source?: string | null;
  /** The sport's landing_digest.json season_state; 'offseason' is never flagged stale. */
  seasonState?: string | null;
  /** Override the stale limit in hours (default STALE_AFTER_HOURS, 26). */
  maxAgeHours?: number;
  /** Classes for the line itself (text size and muted colour). */
  className?: string;
  testId?: string;
  /** Test hook: the clock to measure age against. Defaults to Date.now() in the browser. */
  nowMs?: number;
}

export function DataFreshness({
  generatedAt,
  source,
  className = 'text-xs text-slate-400',
  testId = 'data-freshness',
}: DataFreshnessProps) {
  const stamp = formatUpdatedStamp(generatedAt);

  if (!stamp) return null;
  return (
    <p className={className} data-testid={testId}>
      Updated <time dateTime={(generatedAt as string).trim()}>{stamp}</time>
      {source ? ` · Source: ${source}` : null}
    </p>
  );
}
