/**
 * Data for the per-team pages at /teams/<TEAM>/ (front-office#286, E2-5).
 *
 * Built only from payloads the site already publishes, read at build time:
 *   - standing and projection: projections_season_teams.json (+ results from matchups)
 *   - schedule and results:    matchups_index.json + matchups/week-NN.json
 *   - roster:                  projections_season_players.json
 *   - payroll:                 cbt_payroll_sheet.json
 * MLB publishes no coaching payload and has no rotations route, so those
 * sections never appear. A section with no rows for the team is null and the
 * page leaves it out.
 */
import {
  getCbtPayrollOverview,
  getMatchupsIndex,
  getMatchupsWeek,
  getMetadata,
  getPlayersData,
  getTeamsData,
} from './data';
import { deriveActualTeamRecords } from './standings';
import type { ActualTeamRecord, PlayerProjection, TeamProjection } from './types';
import type { Matchup } from './matchupTypes';
import type { FranchiseCbtProfile } from './cbtTypes';
import { committedPick } from './live/cardState';

export interface TeamScheduleGame {
  /** game_pk from the matchups payload, as a string for the ?game= query. */
  game_id: string;
  game_date: string;
  game_type: string;
  series_description: string;
  status_detail: string;
  home: boolean;
  opponent: string;
  opponent_name: string;
  is_completed: boolean;
  team_score: number | null;
  opponent_score: number | null;
  result: 'W' | 'L' | null;
  /** This team's model win probability before the game. */
  win_prob: number | null;
  /** The committed pick refresh_live_results.R would grade (null = none), for the live strip (front-office#351). */
  predicted_winner: string | null;
}

export interface TeamStanding {
  projection: TeamProjection;
  divisionRank: number;
  divisionSize: number;
  leagueRank: number;
  leagueSize: number;
  /** Regular-season record from completed matchups, or null when none. */
  record: ActualTeamRecord | null;
}

export interface TeamPageData {
  team: string;
  standing: TeamStanding | null;
  schedule: TeamScheduleGame[] | null;
  roster: { batters: PlayerProjection[]; pitchers: PlayerProjection[] } | null;
  cap: FranchiseCbtProfile | null;
}

export interface TeamPageSources {
  teams: TeamProjection[];
  matchups: Matchup[];
  players: PlayerProjection[];
  capTeams: FranchiseCbtProfile[];
}

const rankBy = (rows: TeamProjection[], team: string): number =>
  [...rows]
    .sort((a, b) => b.ensemble_mean_wins - a.ensemble_mean_wins)
    .findIndex((r) => r.team === team) + 1;

export function buildTeamSchedule(team: string, matchups: Matchup[]): TeamScheduleGame[] {
  return matchups
    .filter((m) => m.home_team === team || m.away_team === team)
    .sort((a, b) => a.game_date.localeCompare(b.game_date) || a.game_pk - b.game_pk)
    .map((m) => {
      const home = m.home_team === team;
      const teamScore = home ? m.home_score : m.away_score;
      const oppScore = home ? m.away_score : m.home_score;
      const scored = m.is_completed && teamScore !== null && oppScore !== null;
      const prob = home ? m.home_win_prob : m.away_win_prob;
      return {
        game_id: String(m.game_pk),
        game_date: m.game_date,
        game_type: m.game_type,
        series_description: m.series_description,
        status_detail: m.status_detail,
        home,
        opponent: home ? m.away_team : m.home_team,
        opponent_name: home ? m.away_team_name : m.home_team_name,
        is_completed: m.is_completed,
        team_score: scored ? teamScore : null,
        opponent_score: scored ? oppScore : null,
        result: scored ? ((teamScore as number) > (oppScore as number) ? 'W' : 'L') : null,
        win_prob: typeof prob === 'number' && Number.isFinite(prob) ? prob : null,
        predicted_winner: committedPick(m),
      };
    });
}

/** Pure builder: every section is null when the payload has nothing for the team. */
export function buildTeamPageData(team: string, src: TeamPageSources): TeamPageData {
  const projection = src.teams.find((t) => t.team === team) ?? null;
  let standing: TeamStanding | null = null;
  if (projection) {
    const division = src.teams.filter((t) => t.division === projection.division);
    const league = src.teams.filter((t) => t.league === projection.league);
    const records = deriveActualTeamRecords(src.matchups);
    const rec = records[team];
    standing = {
      projection,
      divisionRank: rankBy(division, team),
      divisionSize: division.length,
      leagueRank: rankBy(league, team),
      leagueSize: league.length,
      record: rec && rec.wins + rec.losses > 0 ? rec : null,
    };
  }

  const games = buildTeamSchedule(team, src.matchups);

  const mine = src.players.filter((p) => p.team === team);
  const batters = mine
    .filter((p) => p.player_type === 'Batter')
    .sort((a, b) => b.proj_workload - a.proj_workload);
  const pitchers = mine
    .filter((p) => p.player_type === 'Pitcher')
    .sort((a, b) => (a.position === b.position ? b.proj_workload - a.proj_workload : a.position === 'SP' ? -1 : 1));

  const cap = src.capTeams.find((t) => t.teamAbbr === team) ?? null;

  return {
    team,
    standing,
    schedule: games.length > 0 ? games : null,
    roster: mine.length > 0 ? { batters, pitchers } : null,
    cap,
  };
}

/** Team codes for generateStaticParams: every `team` in projections_season_teams.json. */
export function getTeamCodes(): string[] {
  return getTeamsData().map((t) => t.team);
}

let cachedMatchups: Matchup[] | null = null;
function getAllMatchups(): Matchup[] {
  if (cachedMatchups) return cachedMatchups;
  const index = getMatchupsIndex();
  const all: Matchup[] = [];
  for (const slate of index.available_weeks) all.push(...getMatchupsWeek(slate.week));
  cachedMatchups = all;
  return all;
}

export interface TeamPageBundle {
  data: TeamPageData;
  standingGeneratedAt: string | undefined;
  scheduleGeneratedAt: string | undefined;
  capGeneratedAt: string | undefined;
}

/** Reads the published payloads (build time only) and builds one team's page data. */
export function getTeamPageData(team: string): TeamPageBundle {
  const cap = getCbtPayrollOverview();
  const data = buildTeamPageData(team, {
    teams: getTeamsData(),
    matchups: getAllMatchups(),
    players: getPlayersData(),
    capTeams: cap.teams,
  });
  return {
    data,
    standingGeneratedAt: getMetadata().generated_at,
    scheduleGeneratedAt: getMatchupsIndex().generated_at,
    capGeneratedAt: cap.teams.length > 0 ? cap.generated_at : undefined,
  };
}
