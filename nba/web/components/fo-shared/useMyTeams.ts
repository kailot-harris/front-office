'use client';

/**
 * useMyTeams(): the visitor's followed teams (front-office#312, MT-1).
 *
 * Reads and writes the `fo-teams` value through ./myTeams, and re-renders when it
 * changes in this tab (any other component calling the hook) or another tab (the
 * `storage` event). The server render and the first client render see no teams, so the
 * static export hydrates without a mismatch; the stored list appears right after.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import { useCallback, useMemo, useSyncExternalStore } from 'react';
import {
  isFollowed as listHas,
  moveTeam,
  parseMyTeams,
  readMyTeams,
  readMyTeamsRaw,
  subscribeMyTeams,
  withTeam,
  withoutTeam,
  writeMyTeams,
  type FollowedTeam,
  type FoSport,
} from './myTeams';

export interface UseMyTeams {
  /** Followed teams, in the visitor's order. */
  teams: FollowedTeam[];
  isFollowed: (sport: string, team: string) => boolean;
  follow: (sport: FoSport, team: string) => void;
  unfollow: (sport: string, team: string) => void;
  /** Follow if not followed, otherwise unfollow. */
  toggle: (sport: FoSport, team: string) => void;
  /** Move the team at index `from` to index `to`. */
  move: (from: number, to: number) => void;
  /** Replace the whole list (e.g. from the team picker). */
  setTeams: (teams: readonly FollowedTeam[]) => void;
}

const getServerSnapshot = (): string | null => null;
const getSnapshot = (): string | null => readMyTeamsRaw();

export function useMyTeams(): UseMyTeams {
  // The snapshot is the raw string, so React compares a primitive and never loops.
  const raw = useSyncExternalStore(subscribeMyTeams, getSnapshot, getServerSnapshot);
  const teams = useMemo(() => parseMyTeams(raw), [raw]);

  // Each change starts from the stored list, not this render's copy, so two quick
  // clicks (or another tab's change) are never lost.
  const update = useCallback((fn: (current: FollowedTeam[]) => FollowedTeam[]) => {
    writeMyTeams(fn(readMyTeams()));
  }, []);

  const isFollowed = useCallback((sport: string, team: string) => listHas(teams, sport, team), [teams]);
  const follow = useCallback((sport: FoSport, team: string) => update((c) => withTeam(c, sport, team)), [update]);
  const unfollow = useCallback((sport: string, team: string) => update((c) => withoutTeam(c, sport, team)), [update]);
  const toggle = useCallback(
    (sport: FoSport, team: string) =>
      update((c) => (listHas(c, sport, team) ? withoutTeam(c, sport, team) : withTeam(c, sport, team))),
    [update],
  );
  const move = useCallback((from: number, to: number) => update((c) => moveTeam(c, from, to)), [update]);
  const setTeams = useCallback((next: readonly FollowedTeam[]) => update(() => next.slice()), [update]);

  return { teams, isFollowed, follow, unfollow, toggle, move, setTeams };
}

export default useMyTeams;
