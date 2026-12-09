'use client';

/**
 * NBA side of My Teams (front-office#313, MT-2): thin helpers over the shared
 * components/fo-shared My Teams code (useMyTeams, followedRowProps, followedPoint,
 * FollowedMark). Not synced; the shared folder is never edited here.
 *
 * Every helper is a no-op for a visitor who follows no teams: the server render and
 * the first client render see no teams (useMyTeams' server snapshot), so the static
 * export hydrates unchanged and any highlight or reordering appears right after.
 */
import { useCallback, useEffect, useState } from 'react';
import { useMyTeams } from '@/components/fo-shared/useMyTeams';
import { FollowedStyles } from '@/components/fo-shared/FollowedHighlight';
import { FollowButton } from '@/components/fo-shared/FollowButton';

export const MY_TEAMS_SPORT = 'nba' as const;

/** `(team) => boolean` for this sport's followed teams. */
export function useFollowedNba(): (team: string | null | undefined) => boolean {
  const { isFollowed } = useMyTeams();
  return useCallback((team) => (team ? isFollowed(MY_TEAMS_SPORT, team) : false), [isFollowed]);
}

/**
 * Followed teams first, everything else after, each group in its original order
 * (a stable partition). Returns the input array itself when nothing is followed, so
 * a visitor who follows no teams gets exactly the list they had before.
 */
export function followedFirst<T>(items: readonly T[], teamOf: (item: T) => string, isFollowed: (team: string) => boolean): T[] {
  const followed: T[] = [];
  const rest: T[] = [];
  for (const item of items) (isFollowed(teamOf(item)) ? followed : rest).push(item);
  return followed.length === 0 ? (items as T[]) : [...followed, ...rest];
}

/**
 * The shared highlight styles, rendered only while this sport has a followed team, so a
 * visitor who follows none gets byte-for-byte the markup they had before.
 */
export function NbaFollowedStyles(): JSX.Element | null {
  const { teams } = useMyTeams();
  // Inside a `hidden` wrapper: <style> still applies, and the wrapper takes no part in
  // the parent's space-y / gap spacing, so nothing around it moves.
  return teams.some((t) => t.sport === MY_TEAMS_SPORT) ? (
    <div hidden data-testid="nba-followed-styles">
      <FollowedStyles />
    </div>
  ) : null;
}

/**
 * The shared FollowButton for an NBA team, mounted after hydration.
 *
 * Why not in the static HTML: the shared button's scoped <style> contains
 * `[aria-pressed="true"]`, and React's server render escapes those quotes to `&quot;`
 * inside <style>, so hydrating it fails (React errors #418/#425) and the selector does
 * not match in the static HTML. Until the shared copy is fixed (front-office shared-ui),
 * the server and first paint get an empty box of the button's height (no layout shift)
 * and the button appears, unfollowed or followed, right after hydration.
 */
export function NbaFollowButton({ team, teamName }: { team: string; teamName: string }): JSX.Element {
  const [mounted, setMounted] = useState(false);
  useEffect(() => setMounted(true), []);
  if (!mounted) return <span aria-hidden="true" data-testid="follow-button-slot" style={{ display: 'inline-block', minHeight: 44 }} />;
  return <FollowButton sport={MY_TEAMS_SPORT} team={team} teamName={teamName} />;
}
