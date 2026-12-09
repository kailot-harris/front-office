'use client';

/**
 * NFL wiring of the shared My Teams pieces (front-office#314, MT-3; shared code from #312
 * lives in components/fo-shared and is never edited here).
 *
 * Every helper renders exactly what the page rendered before for a visitor who follows
 * no NFL team: no extra class, attribute, element or <style>. useMyTeams() reads no
 * storage on the server or on the first client render, so the static export and the
 * hydration pass match, and followed teams appear right after.
 */
import React, { useMemo } from 'react';
import { useMyTeams } from '@/components/fo-shared/useMyTeams';
import { FollowedMark, FO_FOLLOWED_CLASS, FO_FOLLOWED_CSS, followedPoint, type FollowedPointStyle } from '@/components/fo-shared/FollowedHighlight';

export const NFL_SPORT = 'nfl' as const;

export interface NflFollowed {
  /** True when the visitor follows this NFL team (route/data abbreviation, e.g. "KC"). */
  isFollowed: (team: string | null | undefined) => boolean;
  /** Followed NFL teams in the visitor's order. */
  teams: string[];
  /** True when at least one NFL team is followed. */
  hasAny: boolean;
}

export function useNflFollowed(): NflFollowed {
  const { teams } = useMyTeams();
  return useMemo(() => {
    const list = teams.filter((t) => t.sport === NFL_SPORT).map((t) => t.team);
    const set = new Set(list);
    return { teams: list, hasAny: list.length > 0, isFollowed: (team) => !!team && set.has(team) };
  }, [teams]);
}

/**
 * Props for a row-like element: the element's own className, plus the shared followed
 * class and data-followed="true" when followed. Not followed = the className unchanged.
 */
export function followedRow(
  followed: boolean,
  className?: string,
): { className?: string; 'data-followed'?: 'true' } {
  if (!followed) return className === undefined ? {} : { className };
  return { className: className ? `${className} ${FO_FOLLOWED_CLASS}` : FO_FOLLOWED_CLASS, 'data-followed': 'true' };
}

/**
 * The shared highlight styles (FO_FOLLOWED_CSS), only once the visitor follows an NFL team.
 * Same CSS as the shared <FollowedStyles/>, on a `hidden` <style> so Tailwind's space-y-*
 * rules (`> :not([hidden]) ~ :not([hidden])`) do not count it as a sibling and shift the
 * spacing of the page it sits in.
 */
export function NflFollowedStyles(): JSX.Element | null {
  const { hasAny } = useNflFollowed();
  return hasAny ? <style hidden data-testid="fo-followed-styles">{FO_FOLLOWED_CSS}</style> : null;
}

/** The shared star mark (with "Followed" for screen readers) next to a followed team's name. */
export function FollowedTeamMark({ team }: { team: string | null | undefined }): JSX.Element | null {
  const { isFollowed } = useNflFollowed();
  return isFollowed(team) ? <FollowedMark /> : null;
}

/**
 * Inline style for an HTML chart point (a logo badge) of a followed team: larger, with a
 * ring in the text colour (shared followedPoint), so it reads by size and shape too.
 * Not followed = undefined (no style attribute at all).
 */
export function followedPointStyle(followed: boolean): React.CSSProperties | undefined {
  if (!followed) return undefined;
  const p: FollowedPointStyle = followedPoint(true);
  return { transform: `scale(${p.radiusScale})`, boxShadow: `0 0 0 ${p.strokeWidth ?? 2}px ${p.stroke}` };
}

/** Followed items first (in the visitor's order), then the rest in their original order. */
export function followedFirst<T>(items: readonly T[], teamOf: (item: T) => string, followedTeams: readonly string[]): T[] {
  if (followedTeams.length === 0) return items.slice();
  const rank = new Map(followedTeams.map((t, i) => [t, i]));
  const followed = items.filter((it) => rank.has(teamOf(it)));
  followed.sort((a, b) => rank.get(teamOf(a))! - rank.get(teamOf(b))!);
  return [...followed, ...items.filter((it) => !rank.has(teamOf(it)))];
}

export interface TeamOptionsProps<T> {
  items: readonly T[];
  /** The item's team abbreviation; items without one (e.g. an "All teams" entry) stay put. */
  teamOf: (item: T) => string | null;
  renderOption: (item: T) => React.ReactNode;
}

/**
 * The <option>s of a team picker with followed teams first, in a "Your teams" group, and
 * the rest in an "All teams" group. With no followed team the options are rendered exactly
 * as before: same order, no groups. Non-team entries (teamOf -> null) are not moved.
 */
export function TeamOptions<T>({ items, teamOf, renderOption }: TeamOptionsProps<T>): JSX.Element {
  const { teams } = useNflFollowed();
  const present = teams.filter((t) => items.some((it) => teamOf(it) === t));
  if (present.length === 0) return <>{items.map(renderOption)}</>;
  const fixed = items.filter((it) => teamOf(it) === null);
  const teamItems = items.filter((it) => teamOf(it) !== null);
  const ordered = followedFirst(teamItems, (it) => teamOf(it)!, present);
  const mine = ordered.slice(0, present.length);
  const rest = ordered.slice(present.length);
  return (
    <>
      {fixed.map(renderOption)}
      <optgroup label="Your teams" data-testid="picker-your-teams">
        {mine.map(renderOption)}
      </optgroup>
      <optgroup label="All teams">{rest.map(renderOption)}</optgroup>
    </>
  );
}
