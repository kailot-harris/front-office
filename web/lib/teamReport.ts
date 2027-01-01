/**
 * The printable team report (NBA_analytics#710): nine published figures and the
 * ones that stand out. Nothing is computed here beyond point difference and the
 * order of the two approved figures. No percentile and no z.
 */
import fs from 'fs';
import path from 'path';
import type { MatchupGame } from '@/lib/matchupTypes';
import type { MomentumPayload } from '@/lib/momentumTypes';
import { getTeamPageData, type TeamScheduleGame, type TeamStanding } from '@/lib/teamPageData';
import { STANDOUT_DEPTH, STANDOUT_FIGURES, STANDOUT_MAX } from '@/lib/teamReportConfig';
import { readAllTeamShotDefence, readTeamShotDefenceIndex } from '@/lib/teamShotDefenceData';
import { signedPoints, tierLabel, type TeamShotDefenceFile, type TsdZoneKey } from '@/lib/teamShotDefenceTypes';

export type ReportFigureKey =
  | 'ortg'
  | 'drtg'
  | 'net'
  | 'point_diff'
  | 'clutch_record'
  | 'clutch_games'
  | 'corner3_share'
  | 'above_break3_share'
  | 'mid_range_share';

export interface ReportPosition {
  position: number;
  of: number;
}

export interface ReportFigure {
  key: ReportFigureKey;
  label: string;
  value: string | null;
  sample: string;
  position: ReportPosition | null;
  note: string | null;
}

export interface ReportStandout {
  key: ReportFigureKey;
  label: string;
  value: string;
  sample: string;
  position: number;
  of: number;
  end: 'highest' | 'lowest';
}

export interface TeamReport {
  team: string;
  record: { wins: number; losses: number } | null;
  /** Why there is no record; null when there is one. */
  recordNote: string | null;
  /** True when the ratings file reaches a game the record leaves out. */
  uncountedGameNote: boolean;
  figures: ReportFigure[];
  standouts: ReportStandout[];
  dates: { label: string; date: string }[];
}

export interface ReportSources {
  team: string;
  standing: TeamStanding | null;
  schedule: TeamScheduleGame[] | null;
  momentum: MomentumPayload | null;
  defence: Record<string, TeamShotDefenceFile>;
  /** Dates of this team's games that the standings do not count. */
  uncountedDates?: readonly string[];
}

/** position 1 is the highest of `of`. */
export interface StandoutCandidate {
  key: ReportFigureKey;
  label: string;
  value: string;
  sample: string;
  position: number;
  of: number;
}

export function rankStandouts(candidates: readonly StandoutCandidate[]): ReportStandout[] {
  const fromNearEnd = (c: StandoutCandidate) => Math.min(c.position, c.of - c.position + 1);
  return (
    candidates
      // With fewer than two groups of three, "highest" and "lowest" would overlap.
      .filter((c) => c.of >= 2 * STANDOUT_DEPTH && fromNearEnd(c) <= STANDOUT_DEPTH)
      .sort((a, b) => fromNearEnd(a) - fromNearEnd(b))
      .slice(0, STANDOUT_MAX)
      .map((c) => ({
        ...c,
        position: fromNearEnd(c),
        end: fromNearEnd(c) === c.position ? 'highest' : 'lowest',
      }))
  );
}

const RATINGS = [
  ['ortg', 'Offensive rating (points per 100 possessions)'],
  ['drtg', 'Defensive rating (points allowed per 100 possessions)'],
  ['net', 'Net rating (points per 100 possessions)'],
] as const;

const SHARES: readonly (readonly [ReportFigureKey, TsdZoneKey, string])[] = [
  ['corner3_share', 'corner_3', 'Opponent shots from the corner three, points from league share'],
  ['above_break3_share', 'above_break_3', 'Opponent shots from above the break, points from league share'],
  ['mid_range_share', 'mid_range', 'Opponent shots from mid-range, points from league share'],
];

const NOT_RANKED = 'Early read, not ranked';
const NOT_PUBLISHED = 'Not published';
/** The window the momentum board ranks by default. */
const WINDOW = '18';

const signed = (v: number, digits: number): string => {
  const text = Math.abs(v).toFixed(digits);
  if (Number(text) === 0) return text;
  return `${v < 0 ? '−' : '+'}${text}`;
};

const figureOf = (
  key: ReportFigureKey,
  label: string,
  value: string | null,
  sample: string,
  note: string | null = null,
  position: ReportPosition | null = null,
): ReportFigure => ({ key, label, value, sample, position, note });

function ratingFigures(team: string, momentum: MomentumPayload | null): ReportFigure[] {
  const board = momentum?.boards?.[WINDOW];
  const row = board?.rows.find((r) => r.team === team);
  return RATINGS.map(([key, label]) => {
    if (!board || !row) return figureOf(key, label, null, '', NOT_PUBLISHED);
    const rating = row.ratings?.[key];
    // One empty value must not stop the build for every team.
    if (!Number.isFinite(rating?.value)) return figureOf(key, label, null, '', NOT_PUBLISHED);
    const value = key === 'net' ? signed(rating.value, 1) : rating.value.toFixed(1);
    const sample = `last ${row.games_in_window} games`;
    if (key !== 'ortg') return figureOf(key, label, value, sample, NOT_RANKED);
    const ordered = row.ranked && row.games_in_window >= Number(WINDOW) && rating.rank !== null;
    return ordered
      ? figureOf(key, label, value, sample, null, { position: rating.rank as number, of: board.ranked_count })
      : figureOf(key, label, value, sample, NOT_RANKED);
  });
}

const clutchRowOf = (team: string, momentum: MomentumPayload | null) =>
  momentum?.team_clutch?.by_window.season?.rows.find((r) => r.team === team);

/** "No games played yet" only when the record files are there and no file shows a game. */
function recordNoteOf({ team, standing, schedule, momentum }: ReportSources): string | null {
  if (standing?.record) return null;
  const unplayed = !!standing && !!schedule && !schedule.some((g) => g.is_completed);
  return unplayed && !clutchRowOf(team, momentum)?.games_played ? 'No games played yet' : NOT_PUBLISHED;
}

function pointDifference(standing: TeamStanding | null, recordNote: string | null): ReportFigure {
  const label = 'Point difference';
  const record = standing?.record;
  if (!record) return figureOf('point_diff', label, null, '', recordNote);
  return figureOf(
    'point_diff',
    label,
    signed(record.pointsFor - record.pointsAgainst, 0),
    `${record.wins + record.losses} games`,
  );
}

function clutchFigures(team: string, momentum: MomentumPayload | null): ReportFigure[] {
  const row = clutchRowOf(team, momentum);
  const recordLabel = 'Record in clutch games';
  const gamesLabel = 'Games that reached the clutch';
  if (!row || row.clutch_games === null) {
    return [
      figureOf('clutch_record', recordLabel, null, '', NOT_PUBLISHED),
      figureOf('clutch_games', gamesLabel, null, '', NOT_PUBLISHED),
    ];
  }
  const record =
    row.clutch_games > 0
      ? figureOf('clutch_record', recordLabel, `${row.clutch_wins}-${row.clutch_losses}`, `${row.clutch_games} clutch games`)
      : figureOf('clutch_record', recordLabel, null, '', 'No clutch games yet');
  return [
    record,
    figureOf('clutch_games', gamesLabel, `${row.clutch_games} of ${row.games_played}`, 'games this season'),
  ];
}

const shareOf = (file: TeamShotDefenceFile | undefined, zone: TsdZoneKey) =>
  file?.zones.find((z) => z.zone === zone)?.share;

/** Place among the defences whose corner-three share is published as ranked. */
function cornerPosition(team: string, defence: Record<string, TeamShotDefenceFile>): ReportPosition | null {
  const ranked = Object.entries(defence).flatMap(([code, file]) => {
    const share = shareOf(file, 'corner_3');
    return share && share.tier === 'ranked' && share.value !== null && !share.hold ? [[code, share.value] as const] : [];
  });
  const own = ranked.find(([code]) => code === team);
  if (!own) return null;
  return { position: 1 + ranked.filter(([, value]) => value > own[1]).length, of: ranked.length };
}

function shareFigures(team: string, defence: Record<string, TeamShotDefenceFile>): ReportFigure[] {
  return SHARES.map(([key, zone, label]) => {
    const share = shareOf(defence[team], zone);
    if (!share) return figureOf(key, label, null, '', NOT_PUBLISHED);
    const sample = `${share.attempts.toLocaleString('en-US')} opponent shots`;
    if (share.value === null) return figureOf(key, label, null, sample, tierLabel(share));
    const note = share.tier === 'early_read' ? NOT_RANKED : null;
    const position = key === 'corner3_share' ? cornerPosition(team, defence) : null;
    return figureOf(key, label, signedPoints(share.value), sample, note, position);
  });
}

function standoutsOf(figures: readonly ReportFigure[]): ReportStandout[] {
  const candidates = STANDOUT_FIGURES.flatMap(({ key }) => {
    const f = figures.find((x) => x.key === key);
    return f?.value && f.position
      ? [{ key: f.key, label: f.label, value: f.value, sample: f.sample, ...f.position }]
      : [];
  });
  return rankStandouts(candidates);
}

/**
 * A game the standings leave out, dated within the ratings file. Game counts are
 * not compared: the two files can be updated at different times.
 */
function includesUncountedGame({ team, standing, momentum, uncountedDates }: ReportSources): boolean {
  if (!standing?.record || !momentum || !clutchRowOf(team, momentum)) return false;
  return !!uncountedDates?.some((d) => d <= momentum.through_date);
}

function dataDates({ team, schedule, momentum, defence }: ReportSources): TeamReport['dates'] {
  const lastGame = schedule?.filter((g) => g.is_completed).at(-1)?.game_date;
  const inMomentum = momentum?.boards?.[WINDOW]?.rows.some((r) => r.team === team);
  const shots = defence[team]?.through_date;
  return [
    ...(lastGame ? [{ label: 'Record and point difference', date: lastGame }] : []),
    ...(momentum && inMomentum ? [{ label: 'Ratings and clutch games', date: momentum.through_date }] : []),
    ...(shots ? [{ label: 'Opponent shots', date: shots }] : []),
  ];
}

export function buildTeamReport(src: ReportSources): TeamReport {
  const { team, standing, momentum, defence } = src;
  const recordNote = recordNoteOf(src);
  const figures = [
    ...ratingFigures(team, momentum),
    pointDifference(standing, recordNote),
    ...clutchFigures(team, momentum),
    ...shareFigures(team, defence),
  ];
  const record = standing?.record;
  return {
    team,
    record: record ? { wins: record.wins, losses: record.losses } : null,
    recordNote,
    uncountedGameNote: includesUncountedGame(src),
    figures,
    standouts: standoutsOf(figures),
    dates: dataDates(src),
  };
}

function readMomentum(): MomentumPayload | null {
  const file = path.join(process.cwd(), 'public', 'data', 'momentum_board.json');
  try {
    return JSON.parse(fs.readFileSync(file, 'utf-8')) as MomentumPayload;
  } catch {
    return null;
  }
}

function readUncountedDates(team: string): string[] {
  const file = path.join(process.cwd(), 'public', 'data', 'matchups_slates.json');
  try {
    const { matchups } = JSON.parse(fs.readFileSync(file, 'utf-8')) as { matchups?: MatchupGame[] };
    return (matchups ?? [])
      .filter((g) => g.counts_in_standings === false && (g.home_team === team || g.away_team === team))
      .map((g) => g.game_date);
  } catch {
    return [];
  }
}

export function readTeamReport(team: string): TeamReport {
  const { standing, schedule } = getTeamPageData(team, []);
  return buildTeamReport({
    team,
    standing,
    schedule,
    momentum: readMomentum(),
    defence: readAllTeamShotDefence(readTeamShotDefenceIndex()),
    uncountedDates: readUncountedDates(team),
  });
}
