/**
 * Outlier marker (ZS-2.1, front-office#382; convention docs/zscore-convention.md 4.3,
 * owner decisions 9 and 13).
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 *
 * A diamond outline, a direction arrow and the visible word "Outlier"; `compact` drops the
 * word for tight cells. Both carry the words in the accessible name ("Outlier: 2.3 standard
 * deviations above other guards"). Shape and text, never colour alone: the outline and
 * arrow follow currentColor, so the marker reads the same in greyscale, in print and in
 * forced-colours mode. Colour comes only from --fo-* tokens.
 *
 * Renders nothing unless |round(z, 2)| >= outlierAbsZ (2.00 by default). Callers show it
 * only for ranked stats (PercentileCell does that check).
 */
import React from 'react';
import { isStandardScoreOutlier, outlierLabel } from './standardScores';

export interface OutlierMarkerProps {
  /** The published z in the headline peer group. */
  z: number | null | undefined;
  /** Plural peer noun, e.g. "guards". */
  peerLabel?: string | null;
  /** Threshold on |z| (the block's outlier_abs_z). Default 2. */
  outlierAbsZ?: number | null;
  /** Glyph and arrow only, for tight cells; the words stay in the accessible name. */
  compact?: boolean;
  /** Render the marker's scoped <style> block. PercentileCell passes false and renders it outside its button. */
  withStyles?: boolean;
}

export const FO_OUTLIER_CSS = `
.fo-outlier{display:inline-flex;align-items:center;gap:2px;white-space:nowrap;line-height:1;
  font-family:var(--fo-font-sans);font-size:var(--fo-text-xs);font-weight:var(--fo-weight-bold,700);
  color:var(--fo-accent-text, var(--fo-text))}
.fo-outlier svg{width:0.9em;height:0.9em;flex:none;overflow:visible}
.fo-outlier-arrow{font-size:var(--fo-text-xs)}
.fo-outlier-word{margin-left:2px}
@media print{.fo-outlier{color:inherit}}
@media (forced-colors: active){.fo-outlier{color:CanvasText;forced-color-adjust:auto}}
`;

export function OutlierMarker({ z, peerLabel, outlierAbsZ, compact = false, withStyles = true }: OutlierMarkerProps) {
  if (typeof z !== 'number' || !isStandardScoreOutlier(z, outlierAbsZ)) return null;
  const up = z > 0;
  return (
    <>
      {withStyles ? <style dangerouslySetInnerHTML={{ __html: FO_OUTLIER_CSS }} /> : null}
      <span
        className="fo-outlier"
        role="img"
        aria-label={outlierLabel(z, peerLabel)}
        data-testid="outlier-marker"
        data-direction={up ? 'above' : 'below'}
        data-compact={compact ? 'true' : 'false'}
      >
        <svg viewBox="0 0 12 12" aria-hidden="true" focusable="false">
          <path d="M6 0.8 L11.2 6 L6 11.2 L0.8 6 Z" fill="none" stroke="currentColor" strokeWidth="1.6" />
        </svg>
        <span className="fo-outlier-arrow" aria-hidden="true">{up ? '↑' : '↓'}</span>
        {compact ? null : <span className="fo-outlier-word" aria-hidden="true">Outlier</span>}
      </span>
    </>
  );
}
