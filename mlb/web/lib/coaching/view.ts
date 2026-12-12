/**
 * Pure display helpers for the Coaching page (front-office#291). Every figure they
 * format comes from coaching_staffs.json; nothing here computes a new statistic.
 */
import type { CoachingRate, CoachingRecord, CoachingTeam, CoachingTendencies, TendencyKey } from './types';

export interface TendencySpec {
  key: TendencyKey;
  label: string;
  short: string;
  definition: string;
}

/** The measured tendencies, in table order. */
export const TENDENCIES: TendencySpec[] = [
  {
    key: 'pitchers_per_game',
    label: 'Pitchers used per game',
    short: 'Pitchers / G',
    definition: 'Pitchers who appeared for the club, per game (the starter plus every reliever brought in).',
  },
  {
    key: 'pinch_hitters_per_game',
    label: 'Pinch hitters per game',
    short: 'PH / G',
    definition: 'Players who came in as a pinch hitter at least once in the game, per game.',
  },
  {
    key: 'intentional_walks_per_game',
    label: 'Intentional walks issued per game',
    short: 'IBB / G',
    definition: 'Intentional walks the club’s pitchers issued, per game.',
  },
  {
    key: 'sac_bunts_per_game',
    label: 'Sacrifice bunts per game',
    short: 'Sac bunts / G',
    definition: 'Sacrifice bunts by the club’s hitters, per game.',
  },
  {
    key: 'stolen_base_attempts_per_game',
    label: 'Stolen-base attempts per game',
    short: 'SB att / G',
    definition: 'Stolen bases plus times caught stealing by the club’s runners, per game.',
  },
];

/** "92-70" for a record, or an em dash. */
export function recordText(r: CoachingRecord | null | undefined): string {
  return r ? `${r.wins}-${r.losses}` : '—';
}

/** ".568" style winning percentage, or an em dash. */
export function winPctText(r: CoachingRecord | null | undefined): string {
  if (!r || r.win_pct === null) return '—';
  return r.win_pct.toFixed(3).replace(/^0/, '');
}

/** Two decimals, or the sample note when the value is withheld. */
export function rateText(rate: CoachingRate | null | undefined): string {
  if (!rate) return '—';
  if (rate.value === null) return `insufficient sample (n = ${rate.n}, needs ${rate.min_n})`;
  return rate.value.toFixed(2);
}

/** Difference from the league rate in the same season, signed, or null when either is missing. */
export function diffFromLeague(rate: CoachingRate | null | undefined, league: CoachingRate | null | undefined): number | null {
  if (!rate || !league || rate.value === null || league.value === null) return null;
  return Math.round((rate.value - league.value) * 100) / 100;
}

export function diffText(d: number | null): string {
  if (d === null) return '';
  if (d === 0) return 'league rate';
  return `${d > 0 ? '+' : '−'}${Math.abs(d).toFixed(2)} vs league`;
}

/** "Since 2018 (9 seasons)" style tenure line for the manager's current run with the club. */
export function tenureText(team: CoachingTeam, season: number): string {
  const m = team.manager;
  if (!m) return '';
  if (m.club_stint_first_season === null) return `No ${season} regular-season games with this club`;
  const seasons = season - m.club_stint_first_season + 1;
  return `With the club since ${m.club_stint_first_season} (${seasons} season${seasons === 1 ? '' : 's'} through ${season})`;
}

/**
 * Tendencies to show on a club card: the current manager's own season, else the
 * season of whoever managed most of the club's games, with whose they are.
 */
export function cardTendencies(team: CoachingTeam): { who: string; tendencies: CoachingTendencies } | null {
  if (team.manager?.tendencies) return { who: team.manager.name, tendencies: team.manager.tendencies };
  const most = [...team.season_managers].sort((a, b) => b.games - a.games)[0];
  if (most?.tendencies) return { who: most.name ?? 'Season manager', tendencies: most.tendencies };
  return null;
}

/** Sort the club cards: by team code, or by a tendency (nulls last). */
export function sortTeams(teams: CoachingTeam[], key: TendencyKey | 'team', desc = true): CoachingTeam[] {
  if (key === 'team') return [...teams].sort((a, b) => a.team.localeCompare(b.team));
  const v = (t: CoachingTeam) => cardTendencies(t)?.tendencies[key].value ?? null;
  return [...teams].sort((a, b) => {
    const x = v(a);
    const y = v(b);
    if (x === null && y === null) return a.team.localeCompare(b.team);
    if (x === null) return 1;
    if (y === null) return -1;
    return desc ? y - x : x - y;
  });
}

/** Anchor id of a club on /coaches (the team page links to /coaches#<TEAM>). */
export function coachAnchor(team: string): string {
  return team.toUpperCase();
}
