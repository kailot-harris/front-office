/**
 * Highlight for followed teams in tables and charts (front-office#312, MT-1).
 *
 * Never colour alone. A followed row gets three cues:
 *   1. a 3px bar on its first cell in --fo-accent (a graphic token: 3:1 or better on
 *      --fo-surface, -raised and -raised-2 in all 7 themes, light and dark, and with each
 *      sport's data-site accent; tools/test_fo_my_teams.mjs checks it),
 *   2. a star marker with the text "Followed" for screen readers (<FollowedMark/>),
 *   3. bold team text.
 * A followed chart point is larger and gets a ring in --fo-text (7:1 text token), so it
 * reads by size and shape as well as colour. No background tint, so the row's text keeps
 * the contrast it already had. Windows high-contrast mode swaps the bar for a system colour.
 *
 * Usage:
 *   <FollowedStyles />   once per page (or per table)
 *   <tr {...followedRowProps(isFollowed('nba', row.team))}>
 *     <td>{row.name} {isFollowed('nba', row.team) ? <FollowedMark /> : null}</td>
 *   <circle r={r * followedPoint(f).radiusScale} stroke={followedPoint(f).stroke} ... />
 *
 * Styles use only the --fo-* design tokens, in a scoped <style> block, like DetailPanel.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */

export const FO_FOLLOWED_CLASS = 'fo-followed';

export const FO_FOLLOWED_CSS = `
.fo-followed>:first-child{box-shadow:inset 3px 0 0 var(--fo-accent)}
.fo-followed{font-weight:var(--fo-weight-bold,700)}
.fo-followed-mark{display:inline-flex;align-items:center;margin-left:var(--fo-space-1);
  color:var(--fo-accent-text);font-weight:var(--fo-weight-bold,700);line-height:1}
.fo-followed-mark .fo-followed-sr{position:absolute;width:1px;height:1px;padding:0;margin:-1px;
  overflow:hidden;clip:rect(0,0,0,0);white-space:nowrap;border:0}
@media (forced-colors:active){
  .fo-followed>:first-child{box-shadow:none;border-left:3px solid CanvasText}
  .fo-followed-mark{color:CanvasText}
}
`;

/** The highlight styles. Render once on any page that marks followed teams. */
export function FollowedStyles(): JSX.Element {
  return <style dangerouslySetInnerHTML={{ __html: FO_FOLLOWED_CSS }} />;
}

/** Star marker plus "Followed" for screen readers. Put it next to the team name. */
export function FollowedMark({ label = 'Followed' }: { label?: string }): JSX.Element {
  return (
    <span className="fo-followed-mark" data-testid="followed-mark">
      <span aria-hidden="true">{'★'}</span>
      <span className="fo-followed-sr">{label}</span>
    </span>
  );
}

/** Props for a table row (or any row-like element) of a team. */
export function followedRowProps(followed: boolean): { className?: string; 'data-followed'?: 'true' } {
  return followed ? { className: FO_FOLLOWED_CLASS, 'data-followed': 'true' } : {};
}

export interface FollowedPointStyle {
  /** Multiply the point's normal radius by this. */
  radiusScale: number;
  /** Ring colour, or undefined for the chart's normal point. */
  stroke?: string;
  strokeWidth?: number;
}

/** Chart point style: bigger, with a ring in the text colour, when followed. */
export function followedPoint(followed: boolean): FollowedPointStyle {
  return followed ? { radiusScale: 1.6, stroke: 'var(--fo-text)', strokeWidth: 2 } : { radiusScale: 1 };
}
