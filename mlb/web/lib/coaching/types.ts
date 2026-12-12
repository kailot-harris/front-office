/**
 * coaching_staffs.json (front-office#291, PA-5), written by build_coaching_dataset.R
 * from the MLB Stats API. Read by /coaches and the Coaching section of /teams/[team].
 */

/** A per-game rate; `value` is null below the game minimum (`min_n`). */
export interface CoachingRate {
  value: number | null;
  n: number;
  min_n: number;
}

export interface CoachingTendencies {
  season: number;
  games: number;
  /** Clubs the games were managed for (usually one). */
  teams?: string[];
  pinch_hitters_per_game: CoachingRate;
  pitchers_per_game: CoachingRate;
  intentional_walks_per_game: CoachingRate;
  sac_bunts_per_game: CoachingRate;
  stolen_base_attempts_per_game: CoachingRate;
}

export type TendencyKey = Exclude<keyof CoachingTendencies, 'season' | 'games' | 'teams'>;

/** Regular-season record from games credited to the manager. */
export interface CoachingRecord {
  wins: number;
  losses: number;
  games: number;
  win_pct: number | null;
  first_season: number;
  last_season: number;
  seasons: number;
  /** Career only: number of clubs. */
  clubs?: number;
  /** Career only: true when the first credited season is the history start (may have managed earlier). */
  possibly_truncated?: boolean;
}

export interface CoachingManager {
  person_id: number;
  name: string;
  title: string;
  interim: boolean;
  club_stint_first_season: number | null;
  club_record: CoachingRecord | null;
  career_record: CoachingRecord | null;
  tendencies: CoachingTendencies | null;
}

export interface CoachingStaffMember {
  person_id: number;
  name: string;
  job: string;
  title: string;
}

export interface CoachingSeasonManager {
  person_id: number;
  name: string | null;
  first_game: string;
  last_game: string;
  wins: number;
  losses: number;
  games: number;
  tendencies: CoachingTendencies | null;
}

export interface CoachingTeam {
  team: string;
  team_name: string;
  manager: CoachingManager | null;
  staff: CoachingStaffMember[];
  season_managers: CoachingSeasonManager[];
}

export interface CoachingDataset {
  generated_at: string;
  season: number;
  staff_as_of: string;
  history_start_season: number;
  through_date: string | null;
  min_games: number;
  source: string;
  league_tendencies: CoachingTendencies;
  teams: CoachingTeam[];
}
