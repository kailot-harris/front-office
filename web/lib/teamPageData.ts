/**
 * Build-time data for the team pages at /teams/[team]/ (front-office#286, E2-5;
 * spec 2026-12-08 decision 8).
 *
 * Every section is cut from a payload the site already publishes; nothing here
 * computes a new number beyond counting a team's own results. A section whose
 * payload has no row for the team comes back null, and the page leaves it out.
 */
import fs from 'fs';
import path from 'path';
import type { PlayerProjection, TeamProjection } from '@/lib/types';
import type { MatchupGame } from '@/lib/matchupTypes';
import type { CbaLeagueOverview, FranchiseCbaProfile } from '@/lib/cbaTypes';
import type { CoachingStaffMetric } from '@/lib/coachingTypes';

const dataDir = (): string => path.join(process.cwd(), 'public', 'data');

function readJsonOrNull<T>(file: string): T | null {
  const p = path.join(dataDir(), file);
  if (!fs.existsSync(p)) return null;
  try {
    return JSON.parse(fs.readFileSync(p, 'utf-8')) as T;
  } catch {
    return null;
  }
}

export interface CrosswalkTeam {
  team: string;
  espn_id?: string;
  espn_abbr?: string;
  short_display_name?: string;
}

/** Team codes from team_crosswalk.json, the list every team page is built from. */
export function readCrosswalkTeams(): CrosswalkTeam[] {
  const cw = readJsonOrNull<{ teams?: CrosswalkTeam[] }>('team_crosswalk.json');
  return (cw?.teams ?? []).filter((t) => typeof t.team === 'string' && t.team.length > 0);
}

export interface TeamStanding {
  projection: TeamProjection;
  /** Rank by projected wins within the team's conference (1 = most). */
  conferenceRank: number;
  conferenceSize: number;
  /** Results counted from completed games in matchups_slates.json; null before any are played. */
  record: { wins: number; losses: number; pointsFor: number; pointsAgainst: number } | null;
}

export interface TeamScheduleGame {
  game_id: string;
  game_date: string;
  home: boolean;
  opponent: string;
  opponent_name: string;
  is_completed: boolean;
  team_score: number | null;
  opponent_score: number | null;
  /** 'W' / 'L' for completed games with scores, else null. */
  result: 'W' | 'L' | null;
  /** The model's pregame win chance for this team, when the game carries one. */
  win_prob: number | null;
  /** Committed pick, graded on screen once ESPN has the final (front-office#351). */
  predicted_winner: string | null;
}

export interface TeamRosterPlayer {
  player_id: string | null;
  player_name: string;
  position: string | null;
  proj_games: number;
  proj_mpg: number;
  proj_pts: number;
  proj_reb: number;
  proj_ast: number;
}

export interface TeamPageData {
  team: string;
  standing: TeamStanding | null;
  standingGeneratedAt: string | null;
  schedule: TeamScheduleGame[] | null;
  scheduleGeneratedAt: string | null;
  roster: TeamRosterPlayer[] | null;
  cap: FranchiseCbaProfile | null;
  capGeneratedAt: string | null;
  coach: CoachingStaffMetric | null;
  /** Lower-case rotations slug when /rotations/<slug> is built for this team. */
  rotationsSlug: string | null;
}

/** Pure: the standing block for one team from the season projections and the results. */
export function buildStanding(
  team: string,
  projections: readonly TeamProjection[],
  games: readonly MatchupGame[],
): TeamStanding | null {
  const projection = projections.find((p) => p.team === team);
  if (!projection) return null;
  const conf = projections
    .filter((p) => p.conference === projection.conference)
    .sort((a, b) => b.ensemble_mean_wins - a.ensemble_mean_wins);
  let record: TeamStanding['record'] = null;
  for (const g of games) {
    if (!g.is_completed || (g.home_team !== team && g.away_team !== team)) continue;
    // The NBA Cup championship is played but not counted in the standings.
    if (g.counts_in_standings === false) continue;
    if (typeof g.home_score !== 'number' || typeof g.away_score !== 'number') continue;
    if (!Number.isFinite(g.home_score) || !Number.isFinite(g.away_score)) continue;
    const home = g.home_team === team;
    const us = home ? g.home_score : g.away_score;
    const them = home ? g.away_score : g.home_score;
    record ??= { wins: 0, losses: 0, pointsFor: 0, pointsAgainst: 0 };
    record.pointsFor += us;
    record.pointsAgainst += them;
    if (us > them) record.wins += 1;
    else if (them > us) record.losses += 1;
  }
  return {
    projection,
    conferenceRank: conf.findIndex((p) => p.team === team) + 1,
    conferenceSize: conf.length,
    record,
  };
}

/** Pure: this team's games, in date order, seen from the team's side. */
export function buildSchedule(team: string, games: readonly MatchupGame[]): TeamScheduleGame[] | null {
  const rows = games
    .filter((g) => g.home_team === team || g.away_team === team)
    .map((g): TeamScheduleGame => {
      const home = g.home_team === team;
      const teamScore = home ? g.home_score : g.away_score;
      const oppScore = home ? g.away_score : g.home_score;
      const scored =
        g.is_completed && typeof teamScore === 'number' && typeof oppScore === 'number' && teamScore !== oppScore;
      const prob = home ? g.predicted_home_win_prob : g.predicted_away_win_prob;
      return {
        game_id: g.game_id,
        game_date: g.game_date,
        home,
        opponent: home ? g.away_team : g.home_team,
        opponent_name: home ? g.away_team_name : g.home_team_name,
        is_completed: g.is_completed,
        team_score: teamScore,
        opponent_score: oppScore,
        result: scored ? ((teamScore as number) > (oppScore as number) ? 'W' : 'L') : null,
        win_prob: typeof prob === 'number' && Number.isFinite(prob) ? prob : null,
        predicted_winner: g.predicted_winner ?? null,
      };
    })
    .sort((a, b) => a.game_date.localeCompare(b.game_date) || a.game_id.localeCompare(b.game_id));
  return rows.length > 0 ? rows : null;
}

/** Pure: this team's players from the season projections, most minutes first. */
export function buildRoster(team: string, players: readonly PlayerProjection[]): TeamRosterPlayer[] | null {
  const rows = players
    .filter((p) => p.team === team)
    .sort((a, b) => b.proj_mpg - a.proj_mpg)
    .map((p) => ({
      player_id: p.player_id,
      player_name: p.player_name,
      position: p.position,
      proj_games: p.proj_games,
      proj_mpg: p.proj_mpg,
      proj_pts: p.proj_pts,
      proj_reb: p.proj_reb,
      proj_ast: p.proj_ast,
    }));
  return rows.length > 0 ? rows : null;
}

/** Pure: the cap row for a team, only when it carries a payroll figure. */
export function pickCap(team: string, cap: CbaLeagueOverview | null): FranchiseCbaProfile | null {
  const row = cap?.teams?.find((t) => t.teamAbbr === team);
  return row && typeof row.totalPayroll2026 === 'number' ? row : null;
}

export function pickCoach(team: string, coaches: readonly CoachingStaffMetric[] | null): CoachingStaffMetric | null {
  return coaches?.find((c) => c.teamAbbr === team) ?? null;
}

interface TeamPageSources {
  projections: TeamProjection[];
  projectionsGeneratedAt: string | null;
  games: MatchupGame[];
  gamesGeneratedAt: string | null;
  players: PlayerProjection[];
  cap: CbaLeagueOverview | null;
  coaches: CoachingStaffMetric[] | null;
}

let cached: TeamPageSources | null = null;

/** Reads each payload once per build (30 pages share them). */
function readSources(): TeamPageSources {
  if (cached) return cached;
  const meta = readJsonOrNull<{ generated_at?: string }>('projections_models_metadata.json');
  const matchups = readJsonOrNull<{ generated_at?: string; matchups?: MatchupGame[] }>('matchups_slates.json');
  cached = {
    projections: readJsonOrNull<TeamProjection[]>('projections_season_teams.json') ?? [],
    projectionsGeneratedAt: meta?.generated_at ?? null,
    games: matchups?.matchups ?? [],
    gamesGeneratedAt: matchups?.generated_at ?? null,
    players: readJsonOrNull<PlayerProjection[]>('projections_season_players.json') ?? [],
    cap: readJsonOrNull<CbaLeagueOverview>('cba_cap_sheet.json'),
    coaches: readJsonOrNull<CoachingStaffMetric[]>('coaching_metrics.json'),
  };
  return cached;
}

export function getTeamPageData(team: string, rotationSlugs: readonly string[]): TeamPageData {
  const src = readSources();
  const slug = team.toLowerCase();
  return {
    team,
    standing: buildStanding(team, src.projections, src.games),
    standingGeneratedAt: src.projectionsGeneratedAt,
    schedule: buildSchedule(team, src.games),
    scheduleGeneratedAt: src.gamesGeneratedAt,
    roster: buildRoster(team, src.players),
    cap: pickCap(team, src.cap),
    capGeneratedAt: src.cap?.generated_at ?? null,
    coach: pickCoach(team, src.coaches),
    rotationsSlug: rotationSlugs.includes(slug) ? slug : null,
  };
}
