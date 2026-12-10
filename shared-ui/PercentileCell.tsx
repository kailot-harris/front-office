/**
 * Percentile cell (ZS-2.1, front-office#382; convention docs/zscore-convention.md 4.1,
 * 4.4, owner decisions 2 and 9).
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 *
 * - ranked: the raw value and the whole-number ordinal ("27.4  92nd"), "projected" after the
 *   ordinal when basis is projection, and the OutlierMarker when |round(z, 2)| >= the
 *   threshold. The peer group is not repeated in the cell: it belongs in the column header
 *   (percentileHeaderLabel) and the tooltip. The percentile is the published one, never
 *   flipped; lower-is-better is said in words in the tooltip.
 * - early_read: the value in the muted text token, the words "early read" and the sample
 *   count; no percentile, z or marker. The tooltip says why.
 * - hidden, pending_335, no status, or no published percentile: the value only.
 *
 * The ranked and early-read cells are one StandardScoreTooltip button (hover, focus, tap).
 * Styles use only the --fo-* design tokens, in a scoped <style> block (front-office#370).
 */
import React from 'react';
import { FO_OUTLIER_CSS, OutlierMarker } from './OutlierMarker';
import { StandardScoreTooltip } from './StandardScoreTooltip';
import {
  formatCount,
  formatStatValue,
  percentileOrdinal,
  showsOutlierMarker,
  standardScoreDisplay,
  type StandardScoreData,
} from './standardScores';

export interface PercentileCellProps extends StandardScoreData {
  /** Glyph-only outlier marker for tight cells (the words stay in its accessible name). */
  compactMarker?: boolean;
  /** data-testid prefix. Default "percentile-cell". */
  testId?: string;
}

export const FO_PERCENTILE_CELL_CSS = `
.fo-ss-cell{display:inline-flex;align-items:baseline;gap:var(--fo-space-2);white-space:nowrap;font-variant-numeric:tabular-nums}
.fo-ss-value{color:var(--fo-text)}
.fo-ss-ordinal{font-size:var(--fo-text-xs);color:var(--fo-text-muted)}
.fo-ss-projected{font-size:var(--fo-text-xs);font-style:italic;color:var(--fo-text-muted)}
.fo-ss-cell[data-state="early_read"] .fo-ss-value{color:var(--fo-text-muted)}
.fo-ss-early{font-size:var(--fo-text-xs);color:var(--fo-text-muted)}
`;

export function PercentileCell({ compactMarker = false, testId = 'percentile-cell', ...data }: PercentileCellProps) {
  const state = standardScoreDisplay(data);
  const value = formatStatValue(data.value, data.digits);
  // Style blocks sit beside the cell, not inside it, so they never enter its text or a button's name.
  const style = <style dangerouslySetInnerHTML={{ __html: FO_PERCENTILE_CELL_CSS + FO_OUTLIER_CSS }} />;

  if (state === 'value') {
    return (
      <>
        {style}
        <span className="fo-ss-cell" data-state="value" data-testid={testId}>
          <span className="fo-ss-value">{value}</span>
        </span>
      </>
    );
  }

  if (state === 'early_read') {
    const sample = typeof data.sample === 'number' && Number.isFinite(data.sample)
      ? `${formatCount(data.sample)}${data.sampleUnit ? ` ${data.sampleUnit}` : ''}`
      : null;
    return (
      <>
        {style}
        <span className="fo-ss-cell" data-state="early_read" data-testid={testId}>
          <StandardScoreTooltip {...data} testId={testId}>
            <span className="fo-ss-value">{value}</span>
            {' '}
            <span className="fo-ss-early" data-testid={`${testId}-early`}>
              early read{sample ? ` (${sample})` : ''}
            </span>
          </StandardScoreTooltip>
        </span>
      </>
    );
  }

  const projected = data.basis === 'projection';
  return (
    <>
      {style}
      <span className="fo-ss-cell" data-state="ranked" data-testid={testId}>
        <StandardScoreTooltip {...data} testId={testId}>
          <span className="fo-ss-value">{value}</span>
          {' '}
          <span className="fo-ss-ordinal" data-testid={`${testId}-ordinal`}>
            {percentileOrdinal(data.percentile)}
            {' '}
            <span className="fo-ss-sr">percentile</span>
          </span>
          {projected ? <>{' '}<span className="fo-ss-projected">projected</span></> : null}
          {showsOutlierMarker(data) ? (
            <>
              {' '}
              <OutlierMarker z={data.z} peerLabel={data.peerLabel} outlierAbsZ={data.outlierAbsZ} compact={compactMarker} withStyles={false} />
            </>
          ) : null}
        </StandardScoreTooltip>
      </span>
    </>
  );
}
