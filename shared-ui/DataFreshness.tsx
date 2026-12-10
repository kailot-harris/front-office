'use client';
/**
 * "Updated <time> · Source: <source>" line for data pages (front-office#267, humanity rubric D4).
 * Place it directly under the page's h1, in the main area (the audit does not read the sidebar).
 *
 *   <DataFreshness generatedAt={payloadGeneratedAt(payload)} source="nflverse" seasonState="regular" />
 *
 * - The time is the payload's own generated_at, never the build time. A missing or unparseable
 *   generated_at renders nothing at all rather than a guessed time.
 * - Stale data is flagged visibly: in season, more than STALE_AFTER_HOURS (26 h, the same limit
 *   as the live-site freshness alert, front-office#411) after generated_at, the line gains
 *   "· 2 days old, a daily update was missed" in the warning colours, and data-stale="true".
 *   Off-season (seasonState "offseason") is never stale. The age is worked out in the browser
 *   after hydration, against the visitor's clock: the static HTML is built once and then served
 *   for as long as no new build replaces it, which is exactly when it goes stale. The server
 *   render never shows the note, so server and client HTML agree.
 * - Colours: the line takes the sport's own muted text class (className, default
 *   "text-xs text-slate-400", what the sports used before); the stale note uses --fo-warning on
 *   --fo-warning-bg (4.6:1 light; dark tokens are a light-on-dark pair), with a text word, not
 *   colour alone. Forced-colours mode swaps in system colours.
 *
 * Pure helpers (formatting, payloadGeneratedAt, the stale rule) are in freshness.js.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import { useEffect, useState } from 'react';
import { formatUpdatedStamp, freshnessState, staleNote, STALE_AFTER_HOURS } from './freshness';

export const DATA_FRESHNESS_CSS = `
.fo-freshness-stale{display:inline-block;margin-left:0.25rem;padding:0 0.375rem;border-radius:var(--fo-radius-sm);
  color:var(--fo-warning);background:var(--fo-warning-bg);font-weight:var(--fo-weight-medium)}
@media (forced-colors:active){.fo-freshness-stale{color:CanvasText;background:Canvas;border:1px solid CanvasText}}
`;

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
  seasonState = null,
  maxAgeHours = STALE_AFTER_HOURS,
  className = 'text-xs text-slate-400',
  testId = 'data-freshness',
  nowMs,
}: DataFreshnessProps) {
  const stamp = formatUpdatedStamp(generatedAt);
  const [note, setNote] = useState<string | null>(null);

  useEffect(() => {
    if (!stamp) return;
    const s = freshnessState({ generatedAt, nowMs: nowMs ?? Date.now(), seasonState, maxAgeHours });
    setNote(s.stale ? staleNote(s.ageHours) : null);
  }, [stamp, generatedAt, nowMs, seasonState, maxAgeHours]);

  if (!stamp) return null;
  return (
    <>
      {/* CSS through dangerouslySetInnerHTML, never as text children (hydration, #313), and
          outside the line so its text stays out of the line's textContent. */}
      {note && <style dangerouslySetInnerHTML={{ __html: DATA_FRESHNESS_CSS }} />}
      <p className={className} data-testid={testId} data-stale={note ? 'true' : 'false'}>
        Updated <time dateTime={(generatedAt as string).trim()}>{stamp}</time>
        {source ? ` · Source: ${source}` : null}
        {note && (
          <>
            {' · '}
            <span className="fo-freshness-stale" data-testid={`${testId}-stale`}>
              {note}
            </span>
          </>
        )}
      </p>
    </>
  );
}
