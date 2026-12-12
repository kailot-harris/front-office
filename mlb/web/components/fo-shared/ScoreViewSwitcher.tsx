'use client';

/**
 * Raw / Percentile / z-score switcher (front-office#383; ported to WNBA #384, MLB #385 and
 * NFL #386, then moved here so the four sports share one copy).
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 * Import it by path, '@/components/fo-shared/ScoreViewSwitcher'.
 *
 * A native radio group (fieldset, legend "Show", three labelled radios), drawn as a
 * segmented control: arrow keys move between the options, Tab leaves the group, and the
 * checked option is announced by the browser. Each option has a visible focus outline, a
 * label and at least a 24 x 24 target (WCAG 2.5.8). Colours are --fo-* tokens only,
 * written as Tailwind arbitrary values so the class names work in every sport's Tailwind
 * config (their token names differ), plus bg-accent-600, which all four define.
 *
 * The view lives in ScoreViewContext (one provider on the page), which keeps it in
 * localStorage under `fo:score-view`. Before the launch date (SCORE_VIEW_LAUNCH) it
 * renders nothing.
 */
import React, { useId } from 'react';
import { SCORE_VIEWS, useScoreView } from './ScoreViewContext';

export function ScoreViewSwitcher({ className = '' }: { className?: string }) {
  const { view, setView, enabled } = useScoreView();
  const name = `score-view-${useId().replace(/:/g, '')}`;
  // Not shown before the launch date (ScoreViewContext SCORE_VIEW_LAUNCH).
  if (!enabled) return null;
  return (
    <fieldset data-testid="score-view-switcher" className={`flex flex-wrap items-center gap-2 ${className}`}>
      <legend className="float-left mr-1 text-xs font-semibold text-[color:var(--fo-text-muted)]">Show</legend>
      <div className="inline-flex rounded-lg border border-[color:var(--fo-border)] bg-[color:var(--fo-surface)] p-0.5">
        {SCORE_VIEWS.map((opt) => (
          <label key={opt.value} className="relative cursor-pointer" data-testid={`score-view-${opt.value}`}>
            <input
              type="radio"
              name={name}
              value={opt.value}
              checked={view === opt.value}
              onChange={() => setView(opt.value)}
              className="peer sr-only"
            />
            <span
              className={[
                'flex min-h-[24px] min-w-[24px] items-center justify-center rounded-md px-3 py-1 text-xs font-semibold',
                'text-[color:var(--fo-text-muted)] hover:text-[color:var(--fo-text)]',
                'peer-checked:bg-accent-600 peer-checked:text-[color:var(--fo-on-accent)]',
                'peer-focus-visible:outline peer-focus-visible:outline-2 peer-focus-visible:outline-offset-1',
                'peer-focus-visible:outline-[color:var(--fo-focus,var(--fo-accent))]',
              ].join(' ')}
            >
              {opt.label}
            </span>
          </label>
        ))}
      </div>
    </fieldset>
  );
}

export default ScoreViewSwitcher;
