'use client';

/**
 * WNBA wiring for My Teams (front-office#315, MT-4) on top of the shared code in
 * components/fo-shared (useMyTeams, FollowedStyles, FollowedMark, followedRowProps,
 * followedPoint). Not synced: this file is the WNBA app's own.
 *
 * Rule for every helper here: a visitor who follows no WNBA team gets exactly the
 * markup they got before My Teams (no extra class, attribute, element or <style>).
 * The server render and the first client render always see no teams (useMyTeams
 * uses a null server snapshot), so the static export hydrates without a mismatch
 * and the followed state applies right after.
 */
import { useCallback, type ReactNode } from 'react';
import { useMyTeams } from '@/components/fo-shared/useMyTeams';
import { FollowedMark, FollowedStyles, followedRowProps } from '@/components/fo-shared/FollowedHighlight';

export const MY_TEAMS_SPORT = 'wnba' as const;

/** `isFollowed(team)` for WNBA team codes (case-insensitive; null/undefined is never followed). */
export function useFollowedTeam(): (team: string | null | undefined) => boolean {
  const { isFollowed } = useMyTeams();
  return useCallback(
    (team: string | null | undefined) => !!team && isFollowed(MY_TEAMS_SPORT, team.toUpperCase()),
    [isFollowed],
  );
}

/** True when the visitor follows at least one WNBA team. */
export function useFollowsAnyTeam(): boolean {
  const { teams } = useMyTeams();
  return teams.some((t) => t.sport === MY_TEAMS_SPORT);
}

/**
 * Row props for a team row: the shared highlight class merged into the row's own
 * classes, plus data-followed="true". Unfollowed rows get their own className only.
 */
export function followedRow(
  className: string | undefined,
  followed: boolean,
): { className?: string; 'data-followed'?: 'true' } {
  if (!followed) return { className };
  const p = followedRowProps(true);
  return { className: [className, p.className].filter(Boolean).join(' '), 'data-followed': p['data-followed'] };
}

/** The shared highlight styles, rendered only while a WNBA team is followed. */
export function MyTeamsStyles(): JSX.Element | null {
  return useFollowsAnyTeam() ? <FollowedStyles /> : null;
}

/** Star plus "Followed" for screen readers, next to a followed team's name; nothing otherwise. */
export function FollowedTeamMark({ team }: { team: string | null | undefined }): JSX.Element | null {
  const isFollowed = useFollowedTeam();
  return isFollowed(team) ? <FollowedMark /> : null;
}

/**
 * Followed teams first, each group keeping its existing order. Returns the input
 * array itself when nothing in it is followed.
 */
export function followedFirst<T>(
  items: readonly T[],
  teamOf: (item: T) => string | null | undefined,
  isFollowed: (team: string | null | undefined) => boolean,
): readonly T[] {
  const mine = items.filter((i) => isFollowed(teamOf(i)));
  if (mine.length === 0) return items;
  return [...mine, ...items.filter((i) => !isFollowed(teamOf(i)))];
}

export interface TeamOptionsProps {
  /** Team codes in the picker's normal order (no "All" entry). */
  teams: readonly string[];
  label?: (team: string) => ReactNode;
  disabled?: (team: string) => boolean;
}

/**
 * <option>s for a team <select>. Followed teams come first, in a "Your teams"
 * group (the group label says why they moved, so order is not the only cue). With
 * no followed team in the list the options are exactly the plain list.
 */
export function TeamOptions({ teams, label = (t) => t, disabled }: TeamOptionsProps): JSX.Element {
  const isFollowed = useFollowedTeam();
  const option = (t: string) => (
    <option key={t} value={t} disabled={disabled ? disabled(t) : undefined}>
      {label(t)}
    </option>
  );
  const mine = teams.filter((t) => isFollowed(t));
  if (mine.length === 0) return <>{teams.map(option)}</>;
  return (
    <>
      <optgroup label="Your teams" data-testid="followed-teams-group">
        {mine.map(option)}
      </optgroup>
      {teams.filter((t) => !isFollowed(t)).map(option)}
    </>
  );
}
