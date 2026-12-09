'use client';

/**
 * Follow button for a team (front-office#312, MT-1). Goes on team pages and can sit in
 * team rows (`compact`).
 *
 * - A toggle: aria-pressed is "true" while followed.
 * - Accessible name, as the issue asks: "Follow Boston Celtics" when not followed,
 *   "Following" when followed. Visible text matches ("Follow" / "Following"); the star
 *   fills when followed, so the state never rests on colour alone.
 * - The static export renders "Follow" first; the stored state applies after hydration.
 *
 * Styles use only the --fo-* design tokens, in a scoped <style> block. No filled
 * background: pressed text is --fo-accent-text on the page surface (7:1 in every theme)
 * and the 2px border is --fo-accent (3:1), so it holds with every sport's accent too.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import type { FoSport } from './myTeams';
import { useMyTeams } from './useMyTeams';

export interface FollowButtonProps {
  sport: FoSport;
  /** The sport's own team abbreviation, e.g. "BOS". */
  team: string;
  /** Full team name for the accessible name, e.g. "Boston Celtics". */
  teamName: string;
  /** Smaller version for table rows: star only, the name stays accessible. */
  compact?: boolean;
  className?: string;
}

/** Accessible name for the button (exported so tests and the plain-JS twin agree). */
export function followButtonLabel(followed: boolean, teamName: string): string {
  return followed ? 'Following' : `Follow ${teamName}`;
}

const BUTTON_CSS = `
.fo-follow{display:inline-flex;align-items:center;gap:var(--fo-space-2);min-height:44px;
  padding:0 var(--fo-space-3);border-radius:var(--fo-radius);cursor:pointer;
  font-family:var(--fo-font-sans);font-size:var(--fo-text-sm);font-weight:var(--fo-weight-bold,700);
  border:1px solid var(--fo-border-strong);background:transparent;color:var(--fo-text)}
.fo-follow[aria-pressed="true"]{border-color:var(--fo-accent);box-shadow:inset 0 0 0 1px var(--fo-accent);color:var(--fo-accent-text)}
.fo-follow:focus-visible{outline:var(--fo-focus-width,2px) solid var(--fo-focus);outline-offset:2px}
.fo-follow-compact{min-width:44px;justify-content:center;padding:0}
.fo-follow-star{line-height:1}
@media (forced-colors:active){.fo-follow[aria-pressed="true"]{border-width:3px}}
`;

export function FollowButton({ sport, team, teamName, compact = false, className }: FollowButtonProps): JSX.Element {
  const { isFollowed, toggle } = useMyTeams();
  const followed = isFollowed(sport, team);
  const label = followButtonLabel(followed, teamName);
  return (
    <>
      <style dangerouslySetInnerHTML={{ __html: BUTTON_CSS }} />
      <button
        type="button"
        className={`fo-follow${compact ? ' fo-follow-compact' : ''}${className ? ` ${className}` : ''}`}
        aria-pressed={followed}
        aria-label={label}
        title={compact ? label : undefined}
        data-testid="follow-button"
        data-sport={sport}
        data-team={team}
        onClick={() => toggle(sport, team)}
      >
        <span className="fo-follow-star" aria-hidden="true">
          {followed ? '★' : '☆'}
        </span>
        {compact ? null : <span aria-hidden="true">{followed ? 'Following' : 'Follow'}</span>}
      </button>
    </>
  );
}

export default FollowButton;
