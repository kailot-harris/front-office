'use client';

/**
 * Raw / Percentile / z-score switcher for the NFL Players hub (front-office#386; ported
 * from NBA_analytics#475, front-office#383).
 *
 * A native radio group (fieldset, legend "Show", three labelled radios), drawn as a
 * segmented control: arrow keys move between the options, Tab leaves the group, and the
 * browser announces "Show, Raw, radio button, 1 of 3". Each option has a visible text
 * label and at least a 24 x 24 target (WCAG 2.5.8). Colours are design tokens only.
 *
 * The view lives in ScoreViewContext (one provider on the page), which keeps it in
 * localStorage under `fo:score-view`. Before the launch date (SCORE_VIEW_LAUNCH) it
 * renders nothing.
 */
import React, { useId } from 'react';
import { SCORE_VIEWS, useScoreView } from '@/components/ScoreViewContext';

export function ScoreViewSwitcher({ className = '' }: { className?: string }) {
  const { view, setView, enabled } = useScoreView();
  const name = `score-view-${useId().replace(/:/g, '')}`;
  // Not shown before the launch date (ScoreViewContext SCORE_VIEW_LAUNCH).
  if (!enabled) return null;
  return (
    <fieldset data-testid="score-view-switcher" className={`flex flex-wrap items-center gap-2 ${className}`}>
      <legend className="float-left mr-1 text-xs font-semibold text-fo-muted">Show</legend>
      <div className="inline-flex rounded-lg border border-slate-700 bg-surface p-0.5">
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
                'text-fo-muted hover:text-fo-text',
                'peer-checked:bg-accent-600 peer-checked:text-on-accent',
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
