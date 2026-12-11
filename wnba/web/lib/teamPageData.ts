/**
 * Data for /teams/[team]/ (front-office#286, spec 2026-12-08 decisions 5 and 8).
 *
 * Built only from payloads the site already publishes, read at build time:
 *   - standing and projection: projections_season_teams.json
 *   - schedule and results:    matchups_slates.json
 *   - roster:                  projections_season_players.json
 *   - cap:                     cba_cap_sheet.json (cap rules and real roster count only;
 *                              per-team payroll is not published, see lib/cbaTypes.ts)
 *   - coach:                   coaching_metrics.json
 * WNBA has no rotations route, so there is no rotations section.
 *
 * Every section is null when the team has no data for it, so the page leaves it out.
 * The `build*` functions are pure so they can be unit tested without the file system.
 */
import fs from 'fs';
import path from 'path';
import type { ActualTeamRecord, PlayerProjection, TeamProjection } from './types';
import type { Matchup, MatchupsPayload } from './matchupTypes';
import type { WnbaCbaLeagueOverview } from './cbaTypes';
import type { CoachingStaffMetric } from './coachingTypes';
import { deriveActualTeamRecords } from './data';
import { committedPick } from './live/cardState';

export interface TeamStanding {
  projection: TeamProjection;
  /** 1-based rank inside the conference by projected wins. */
  conferenceRank: number;
  conferenceSize: number;
  /** Regular-season record from completed games, or null when none were played. */
  record: ActualTeamRecord | null;
}

export interface TeamScheduleGame {
  game_id: string;
  game_date: string;
  season_type: string;
  home: boolean;
  opponent: string;
  opponent_name: string;
  is_completed: boolean;
  team_score: number | null;
  opponent_score: number | null;
  result: 'W' | 'L' | null;
  /** The model's win chance for this team, when the payload has one. */
  win_prob: number | null;
  /** The committed pick refresh_live_results.R would grade (null = none), for the live strip (front-office#351). */
  predicted_winner: string | null;
}

export interface TeamCap {
  hardSalaryCap: number;
  capFloor: number;
  rosterCount: number;
  /** null when the payload says "Unassigned". */
  corePlayer: string | null;
}

export interface TeamPageData {
  standing: TeamStanding | null;
  standingGeneratedAt: string | null;
  schedule: TeamScheduleGame[] | null;
  scheduleGeneratedAt: string | null;
  roster: PlayerProjection[] | null;
  cap: TeamCap | null;
  capGeneratedAt: string | null;
  coach: CoachingStaffMetric | null;
}

const DATA_DIR = (): string => path.join(process.cwd(), 'public', 'data');

function readJson<T>(file: string): T | null {
  try {
    const p = path.join(DATA_DIR(), file);
    if (!fs.existsSync(p)) return null;
    return JSON.parse(fs.readFileSync(p, 'utf-8')) as T;
  } catch {
    return null;
  }
}

/** Team codes for generateStaticParams: every `team` in projections_season_teams.json. */
export function readTeamCodes(): string[] {
  const teams = readJson<TeamProjection[]>('projections_season_teams.json');
  if (!Array.isArray(teams)) return [];
  return Array.from(new Set(teams.map((t) => t.team).filter((t): t is string => typeof t === 'string' && t.length > 0)));
}

export function buildStanding(
  team: string,
  teams: TeamProjection[],
  records: Record<string, ActualTeamRecord>,
): TeamStanding | null {
  const projection = teams.find((t) => t.team === team);
  if (!projection) return null;
  const conf = teams
    .filter((t) => t.conference === projection.conference)
    .sort((a, b) => b.ensemble_mean_wins - a.ensemble_mean_wins);
  const rec = records[team];
  return {
    projection,
    conferenceRank: conf.findIndex((t) => t.team === team) + 1,
    conferenceSize: conf.length,
    record: rec && rec.wins + rec.losses > 0 ? rec : null,
  };
}

export function buildSchedule(team: string, matchups: readonly Matchup[]): TeamScheduleGame[] | null {
  const games = matchups
    .filter((g) => g.home_team === team || g.away_team === team)
    .map((g): TeamScheduleGame => {
      const home = g.home_team === team;
      const teamScore = home ? g.home_score : g.away_score;
      const oppScore = home ? g.away_score : g.home_score;
      const scored = g.is_completed && Number.isFinite(teamScore) && Number.isFinite(oppScore);
      const winProb = typeof g.home_win_prob === 'number' ? (home ? g.home_win_prob : 1 - g.home_win_prob) : null;
      return {
        game_id: g.game_id,
        game_date: g.game_date,
        season_type: g.season_type,
        home,
        opponent: home ? g.away_team : g.home_team,
        opponent_name: home ? g.away_team_name : g.home_team_name,
        is_completed: g.is_completed,
        team_score: scored ? (teamScore as number) : null,
        opponent_score: scored ? (oppScore as number) : null,
        result: scored ? ((teamScore as number) > (oppScore as number) ? 'W' : 'L') : null,
        win_prob: winProb,
        predicted_winner: committedPick(g),
      };
    })
    .sort((a, b) => a.game_date.localeCompare(b.game_date) || a.game_id.localeCompare(b.game_id));
  return games.length > 0 ? games : null;
}

export function buildRoster(team: string, players: readonly PlayerProjection[]): PlayerProjection[] | null {
  const roster = players.filter((p) => p.team === team).sort((a, b) => b.proj_mpg - a.proj_mpg);
  return roster.length > 0 ? roster : null;
}

export function buildCap(team: string, sheet: WnbaCbaLeagueOverview | null): TeamCap | null {
  const t = sheet?.teams?.find((x) => x.teamAbbr === team);
  if (!t) return null;
  return {
    hardSalaryCap: t.hardSalaryCap,
    capFloor: t.capFloor,
    rosterCount: t.rosterCount,
    corePlayer: t.corePlayer && t.corePlayer !== 'Unassigned' ? t.corePlayer : null,
  };
}

export function buildCoach(team: string, coaches: readonly CoachingStaffMetric[] | null): CoachingStaffMetric | null {
  return coaches?.find((c) => c.teamAbbr === team) ?? null;
}

const stamp = (x: unknown): string | null =>
  x && typeof x === 'object' && !Array.isArray(x) && typeof (x as { generated_at?: unknown }).generated_at === 'string'
    ? (x as { generated_at: string }).generated_at
    : null;

/** Everything the team page shows, read from public/data at build time. */
export function getTeamPageData(team: string): TeamPageData {
  const teams = readJson<TeamProjection[]>('projections_season_teams.json') ?? [];
  const matchups = readJson<MatchupsPayload>('matchups_slates.json');
  const players = readJson<PlayerProjection[]>('projections_season_players.json') ?? [];
  const cap = readJson<WnbaCbaLeagueOverview>('cba_cap_sheet.json');
  const coaches = readJson<CoachingStaffMetric[]>('coaching_metrics.json');
  const metadata = readJson<unknown>('projections_models_metadata.json');
  const games = Array.isArray(matchups?.matchups) ? matchups!.matchups : [];

  return {
    standing: buildStanding(team, Array.isArray(teams) ? teams : [], deriveActualTeamRecords(games)),
    standingGeneratedAt: stamp(metadata),
    schedule: buildSchedule(team, games),
    scheduleGeneratedAt: stamp(matchups),
    roster: buildRoster(team, Array.isArray(players) ? players : []),
    cap: buildCap(team, cap),
    capGeneratedAt: stamp(cap),
    coach: buildCoach(team, Array.isArray(coaches) ? coaches : null),
  };
}
