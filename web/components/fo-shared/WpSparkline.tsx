/**
 * Win-probability sparkline for live cards (front-office#353, epic #354).
 *
 * Draws the points the browser collected itself (live/wpHistory.js: one point per poll, the
 * last 10 minutes, kept in sessionStorage), so the line always uses the same model as the
 * number beside it. Under 3 points it says "collecting…" instead of drawing a line.
 *
 * Accessibility: the line is role="img", labelled by the same text a screen reader can read
 * ("BOS win probability moved from 54% to 71% over the last 10 min", from describe()).
 * Colours: only --fo-* tokens. The line is --fo-accent (a graphic token), the 50% guide
 * --fo-border, and the "collecting…" text --fo-text-muted, which the shared components
 * already use for small text in light and dark themes. Windows high-contrast mode swaps
 * them for system colours.
 *
 * Usage (the card keeps the points from appendPoint() in state):
 *   <WpSparkline points={points} teamLabel="BOS" />
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import { useId } from 'react';
import { COLLECTING_TEXT, describe, MIN_POINTS, type WpPoint } from './live/wpHistory';

export const WP_SPARKLINE_CSS = `
.fo-wp-spark{display:inline-flex;align-items:center;vertical-align:middle;line-height:1}
.fo-wp-spark svg{display:block;overflow:visible}
.fo-wp-spark .fo-wp-spark-line{fill:none;stroke:var(--fo-accent);stroke-width:1.5;stroke-linejoin:round;stroke-linecap:round}
.fo-wp-spark .fo-wp-spark-mid{stroke:var(--fo-border);stroke-width:1;stroke-dasharray:2 2}
.fo-wp-spark-collecting{color:var(--fo-text-muted);font-size:var(--fo-text-xs)}
.fo-wp-spark .fo-wp-spark-sr{position:absolute;width:1px;height:1px;padding:0;margin:-1px;
  overflow:hidden;clip:rect(0,0,0,0);white-space:nowrap;border:0}
@media (forced-colors:active){
  .fo-wp-spark .fo-wp-spark-line{stroke:CanvasText}
  .fo-wp-spark .fo-wp-spark-mid{stroke:GrayText}
  .fo-wp-spark-collecting{color:CanvasText}
}
`;

export interface WpSparklineProps {
  /** Collected points, oldest first; `wp` is the probability for `teamLabel`'s side, in [0, 1]. */
  points: readonly WpPoint[];
  /** The team the probability belongs to, e.g. "BOS". */
  teamLabel: string;
  width?: number;
  height?: number;
}

/** SVG polyline points: time across, probability up (0% at the bottom, 100% at the top). */
export function sparklinePath(points: readonly WpPoint[], width: number, height: number): string {
  const t0 = points[0].t;
  const span = points[points.length - 1].t - t0;
  return points
    .map((p) => {
      const x = span > 0 ? ((p.t - t0) / span) * width : 0;
      const y = (1 - p.wp) * height;
      return `${Number(x.toFixed(2))},${Number(y.toFixed(2))}`;
    })
    .join(' ');
}

export function WpSparkline({ points, teamLabel, width = 96, height = 24 }: WpSparklineProps) {
  const labelId = useId();
  const text = points.length >= MIN_POINTS ? describe(points, teamLabel) : null;
  return (
    <span className="fo-wp-spark" data-testid="wp-sparkline" data-state={text ? 'line' : 'collecting'}>
      <style dangerouslySetInnerHTML={{ __html: WP_SPARKLINE_CSS }} />
      {text ? (
        <>
          <svg role="img" aria-labelledby={labelId} width={width} height={height} viewBox={`0 0 ${width} ${height}`} focusable="false">
            <line className="fo-wp-spark-mid" x1={0} x2={width} y1={height / 2} y2={height / 2} />
            <polyline className="fo-wp-spark-line" points={sparklinePath(points, width, height)} />
          </svg>
          <span id={labelId} className="fo-wp-spark-sr" data-testid="wp-sparkline-text">
            {text}
          </span>
        </>
      ) : (
        <span className="fo-wp-spark-collecting" data-testid="wp-sparkline-collecting">
          <span className="fo-wp-spark-sr">{`${teamLabel} win probability line: `}</span>
          {COLLECTING_TEXT}
        </span>
      )}
    </span>
  );
}
