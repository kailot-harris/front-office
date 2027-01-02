'use client';

/**
 * The Raw / Percentile / z-score switcher for the Clutch and Defense pages, with one line
 * that says which of the page's stats are ranked (front-office#383).
 *
 * Raw (the default) shows the pages as before. In the other two views the note names the
 * stats that carry a percentile and z-score, and the ones that do not yet, with the reason
 * from the published standard_scores block (no minimum from the reliability study yet, an
 * early read, or below 0.5 split-half agreement). Nothing here is computed: the statuses
 * are the published ones.
 *
 * It also renders the one page-level copy of the cell and tooltip CSS that the static
 * score text in the page's list rows uses.
 */
import React from 'react';
import { FO_PERCENTILE_CELL_CSS, FO_SS_TOOLTIP_CSS, type StandardScoresBlock } from '@/components/fo-shared';
import { ScoreViewSwitcher } from '@/components/fo-shared/ScoreViewSwitcher';
import { useScoreView } from '@/components/fo-shared/ScoreViewContext';
import { pageStatusGroups, type PageScoreStat } from '@/lib/standardScoreDisplay';

function names(stats: PageScoreStat[]): string {
  const labels = stats.map((s) => s.label);
  if (labels.length <= 1) return labels.join('');
  return `${labels.slice(0, -1).join(', ')} and ${labels[labels.length - 1]}`;
}

export function PageScoreControls({
  stats,
  block,
  testId,
  methodologyHref,
}: {
  stats: PageScoreStat[];
  block: StandardScoresBlock | null;
  testId: string;
  methodologyHref?: string;
}) {
  const { view } = useScoreView();
  const groups = pageStatusGroups(stats, block);
  const parts: string[] = [];
  if (groups.ranked.length > 0) {
    parts.push(`Ranked against players at the same position: ${names(groups.ranked)}.`);
  } else {
    parts.push('No stat on this page is ranked yet, so every view shows the raw values.');
  }
  if (groups.earlyRead.length > 0) parts.push(`Early read (greyed, no percentile): ${names(groups.earlyRead)}.`);
  if (groups.pending.length > 0) {
    parts.push(`Not ranked yet, waiting for a minimum sample or for player sample counts: ${names(groups.pending)}.`);
  }
  if (groups.hidden.length > 0) {
    parts.push(`Not ranked, below 0.5 split-half agreement: ${names(groups.hidden)}.`);
  }

  return (
    <div className="flex flex-col gap-2" data-testid={testId}>
      <style dangerouslySetInnerHTML={{ __html: FO_PERCENTILE_CELL_CSS + FO_SS_TOOLTIP_CSS }} />
      <ScoreViewSwitcher />
      {view !== 'raw' && (
        <p className="text-xs text-fo-muted max-w-3xl" data-testid={`${testId}-note`}>
          {parts.join(' ')}{' '}
          {methodologyHref ? (
            <a href={methodologyHref} className="underline underline-offset-2 hover:text-fo-text">
              How these are set
            </a>
          ) : null}
        </p>
      )}
    </div>
  );
}

export default PageScoreControls;
