/**
 * Data for the per-team pages at /teams/<TEAM>/ (front-office#286, E2-5).
 *
 * Built only from payloads the site already publishes, read at build time:
 *   - team list, names, division:  team_epa_profiles.json (32 teams)
 *   - standing and projection:     standings_projections.json, playoff_picture.json,
 *                                  record from completed games in matchups_current_week.json
 *   - schedule and results:        matchups_current_week.json (every regular-season game)
 *   - players:                     live_qb_rosters.json (quarterbacks),
 *                                  player_dna_profiles.json (QB/RB/WR/TE profiles),
 *                                  player_leaders.json (top-10 league-leader rows)
 *   - cap:                         salary_cap_profiles.json
 *   - coach:                       coaching_profiles.json
 * NFL publishes no full roster and has no rotations route, so the roster section shows
 * only what those three player payloads hold, and there is never a rotations section.
 * A section with nothing for the team is null and the page leaves it out.
 */
import { pickFromMargin } from '@/lib/live/cardState';
import {
  getCoachingProfiles,
  getLiveQbRosters,
  getMatchupsData,
  getPlayerDnaProfiles,
  getPlayerLeaders,
  getPlayoffPicture,
  getSalaryCapData,
  getStandingsData,
  getTeamEpaProfiles,
} from './data';
import { deriveActualTeamRecords } from './standingsRecords';
import type {
  CoachProfile,
  MatchupGame,
  NflActualTeamRecord,
  PlayerDnaProfile,
  PlayoffDataset,
  TeamCapProfile,
  TeamEpaProfile,
  TeamStanding,
} from './types';
import type { LeaderCard, LeaderFormat } from './playerLeadersTypes';
import type { LiveQbRosters } from './live/qbChange';

export interface TeamScheduleGame {
  /** game_id from matchups_current_week.json, e.g. "2026_01_NE_SEA", for the ?game= query. */
  game_id: string;
  week: number;
  gameday: string;
  home: boolean;
  opponent: string;
  opponent_name: string;
  is_completed: boolean;
  team_score: number | null;
  opponent_score: number | null;
  result: 'W' | 'L' | 'T' | null;
  /** This team's model win probability before the game. */
  win_prob: number | null;
  /** Committed pick from the committed projected_margin, graded on screen once ESPN has the final (front-office#351). */
  predicted_winner: string | null;
}

export interface TeamPlayoffSeed {
  conference: 'AFC' | 'NFC';
  seed: number;
  role: string;
}

export interface TeamStandingData {
  standing: TeamStanding;
  epa: TeamEpaProfile | null;
  divisionRank: number;
  divisionSize: number;
  /** Regular-season record from completed games, or null when none. */
  record: NflActualTeamRecord | null;
  /** Current playoff seed in playoff_picture.json, or null when outside the seeds. */
  seed: TeamPlayoffSeed | null;
}

export interface TeamQb {
  player_id: string;
  name: string;
  starter: boolean;
}

export interface TeamLeaderEntry {
  player_id: string;
  player: string;
  position: string | null;
  card: string;
  /** The card's published `source` (credited under the table). */
  source: string;
  rank: number;
  value: number;
  format: LeaderFormat;
}

export interface TeamRoster {
  qbs: TeamQb[];
  dna: PlayerDnaProfile[];
  leaders: TeamLeaderEntry[];
}

export interface TeamCapData {
  profile: TeamCapProfile;
  capCeiling: number;
  season: number;
  source: string;
}

export interface TeamPageData {
  team: string;
  teamName: string;
  division: string | null;
  standing: TeamStandingData | null;
  schedule: TeamScheduleGame[] | null;
  roster: TeamRoster | null;
  cap: TeamCapData | null;
  coach: CoachProfile | null;
}

export interface TeamPageSources {
  epa: TeamEpaProfile[];
  standings: TeamStanding[];
  playoff: Pick<PlayoffDataset, 'afc_seeds' | 'nfc_seeds'> | null;
  matchups: MatchupGame[];
  qbRosters: LiveQbRosters | null;
  dna: PlayerDnaProfile[];
  leaderCards: LeaderCard[];
  cap: { season: number; cap_ceiling: number; source: string; teams: TeamCapProfile[] } | null;
  coaches: CoachProfile[];
}

const winPct = (r: NflActualTeamRecord | undefined): number => {
  if (!r) return 0;
  const g = r.wins + r.losses + r.ties;
  return g > 0 ? (r.wins + r.ties / 2) / g : 0;
};

export function buildTeamSchedule(team: string, matchups: MatchupGame[]): TeamScheduleGame[] {
  return matchups
    .filter((m) => m.home_team === team || m.away_team === team)
    .sort((a, b) => a.week - b.week || a.gameday.localeCompare(b.gameday))
    .map((m) => {
      const home = m.home_team === team;
      const teamScore = home ? m.home_score : m.away_score;
      const oppScore = home ? m.away_score : m.home_score;
      const scored =
        m.is_completed === true && typeof teamScore === 'number' && typeof oppScore === 'number';
      const prob = home ? m.home_win_prob : m.away_win_prob;
      return {
        game_id: m.game_id,
        week: m.week,
        gameday: m.gameday,
        home,
        opponent: home ? m.away_team : m.home_team,
        opponent_name: home ? m.away_team_name : m.home_team_name,
        is_completed: m.is_completed === true,
        predicted_winner: pickFromMargin(m.projected_margin, m.home_team, m.away_team),
        team_score: scored ? (teamScore as number) : null,
        opponent_score: scored ? (oppScore as number) : null,
        result: scored
          ? (teamScore as number) > (oppScore as number)
            ? 'W'
            : (teamScore as number) < (oppScore as number)
              ? 'L'
              : 'T'
          : null,
        win_prob: typeof prob === 'number' && Number.isFinite(prob) ? prob : null,
      };
    });
}

/** Pure builder: every section is null when the payloads have nothing for the team. */
export function buildTeamPageData(team: string, src: TeamPageSources): TeamPageData {
  const epa = src.epa.find((t) => t.team === team) ?? null;
  const row = src.standings.find((t) => t.team === team) ?? null;
  const records = deriveActualTeamRecords({ matchups: src.matchups });

  let standing: TeamStandingData | null = null;
  if (row) {
    // Division order as the standings table shows it: actual win %, then power rating.
    const division = src.standings
      .filter((t) => t.division === row.division)
      .sort(
        (a, b) => winPct(records[b.team]) - winPct(records[a.team]) || b.power_rating - a.power_rating,
      );
    const rec = records[team];
    let seed: TeamPlayoffSeed | null = null;
    for (const [conference, seeds] of [
      ['AFC', src.playoff?.afc_seeds ?? []],
      ['NFC', src.playoff?.nfc_seeds ?? []],
    ] as const) {
      const s = seeds.find((x) => x.team === team);
      if (s) seed = { conference, seed: s.seed, role: s.role };
    }
    standing = {
      standing: row,
      epa,
      divisionRank: division.findIndex((t) => t.team === team) + 1,
      divisionSize: division.length,
      record: rec && rec.wins + rec.losses + rec.ties > 0 ? rec : null,
      seed,
    };
  }

  const games = buildTeamSchedule(team, src.matchups);

  const qbEntry = src.qbRosters?.teams[team];
  const qbs: TeamQb[] = qbEntry
    ? qbEntry.qbs.map((q) => ({ player_id: q.gsis_id, name: q.name, starter: q.short === qbEntry.starter }))
    : [];
  const posOrder = ['QB', 'RB', 'WR', 'TE'];
  const dna = src.dna
    .filter((p) => p.team === team)
    .sort(
      (a, b) =>
        posOrder.indexOf(a.position) - posOrder.indexOf(b.position) ||
        (b.overallRating ?? -Infinity) - (a.overallRating ?? -Infinity),
    );
  const leaders: TeamLeaderEntry[] = [];
  for (const card of src.leaderCards) {
    if (card.status !== 'ok') continue;
    for (const l of card.leaders) {
      if (l.team !== team) continue;
      leaders.push({
        player_id: l.player_id,
        player: l.player,
        position: l.position,
        card: card.label,
        source: card.source,
        rank: l.rank,
        value: l.value,
        format: card.format,
      });
    }
  }
  const hasRoster = qbs.length > 0 || dna.length > 0 || leaders.length > 0;

  const capProfile = src.cap?.teams.find((t) => t.team === team) ?? null;

  return {
    team,
    teamName: epa?.team_name ?? row?.team_name ?? team,
    division: epa?.division ?? row?.division ?? null,
    standing,
    schedule: games.length > 0 ? games : null,
    roster: hasRoster ? { qbs, dna, leaders } : null,
    cap:
      capProfile && src.cap
        ? { profile: capProfile, capCeiling: src.cap.cap_ceiling, season: src.cap.season, source: src.cap.source }
        : null,
    coach: src.coaches.find((c) => c.team === team) ?? null,
  };
}

/** Team codes for generateStaticParams: every `team` in team_epa_profiles.json, case kept. */
export function getTeamCodes(): string[] {
  return getTeamEpaProfiles().map((t) => t.team);
}

export interface TeamPageBundle {
  data: TeamPageData;
  standingGeneratedAt: string | undefined;
  scheduleGeneratedAt: string | undefined;
  rosterGeneratedAt: string | undefined;
  capGeneratedAt: string | undefined;
  coachGeneratedAt: string | undefined;
}

function safe<T>(read: () => T): T | null {
  try {
    return read();
  } catch {
    return null;
  }
}

/** Reads the published payloads (build time only) and builds one team's page data. */
export function getTeamPageData(team: string): TeamPageBundle {
  const standings = getStandingsData();
  const matchups = getMatchupsData();
  const playoff = safe(getPlayoffPicture);
  const qbRosters = getLiveQbRosters();
  const dna = safe(getPlayerDnaProfiles);
  const leaders = getPlayerLeaders();
  const cap = safe(getSalaryCapData);
  const coaching = safe(getCoachingProfiles);
  const data = buildTeamPageData(team, {
    epa: getTeamEpaProfiles(),
    standings: standings.teams,
    playoff,
    matchups: matchups.matchups,
    qbRosters,
    dna: dna?.profiles ?? [],
    leaderCards: leaders?.cards ?? [],
    cap,
    coaches: coaching?.teams ?? [],
  });
  const latest = (...isos: (string | undefined | null)[]): string | undefined =>
    isos.filter((s): s is string => !!s).sort().at(-1);
  return {
    data,
    standingGeneratedAt: standings.generated_at,
    scheduleGeneratedAt: matchups.generated_at,
    rosterGeneratedAt: latest(qbRosters?.generated_at, dna?.generatedAt, leaders?.generated_at),
    capGeneratedAt: cap?.generated_at,
    coachGeneratedAt: coaching?.generated_at,
  };
}
