/**
 * Shared dataset loaders for the vitest suites.
 *
 * Reads the exact same JSON files that `lib/data.ts` serves to the Next.js
 * pages, but without going through `lib/data.ts` itself, so a contract test
 * failure points at the data (produced by `tools/export_web_datasets.R`)
 * rather than at the reader.
 */
import fs from 'fs';
import path from 'path';
import type {
  StandingsDataset,
  MatchupsDataset,
  TeamEpaProfile,
  PlayoffDataset,
  QbProfile,
  DiagnosticsDataset,
  VisualMediaItem,
  CoachProfile,
  CoachingDataset,
  SalaryCapDataset,
  PassingCatalogEntry,
  PassingChartData,
  PassingMetadata,
  PlayerDnaProfile,
  PlayerDnaDataset,
  ClutchProfile,
  VariantComparison,
} from '../../lib/types';

export const REPO_WEB_ROOT = path.resolve(__dirname, '..', '..');
export const DATA_DIR = path.join(REPO_WEB_ROOT, 'public', 'data');
export const ANIMATIONS_DIR = path.join(REPO_WEB_ROOT, 'public', 'animations');
export const PASSING_DIR = path.join(REPO_WEB_ROOT, 'public', 'data', 'passing');

/** Every dataset file the site reads, keyed by the `lib/data.ts` getter name. */
export const DATASET_FILES = {
  getStandingsData: 'standings_projections.json',
  getMatchupsData: 'matchups_current_week.json',
  getTeamEpaProfiles: 'team_epa_profiles.json',
  getPlayoffPicture: 'playoff_picture.json',
  getQbProfiles: 'player_qb_profiles.json',
  getDiagnosticsData: 'model_diagnostics.json',
  getVisualMediaIndex: 'visual_media_index.json',
  getCoachingProfiles: 'coaching_profiles.json',
  getSalaryCapData: 'salary_cap_profiles.json',
  getPassingIndex: 'passing_index.json',
  getPassingMetadata: 'passing_metadata.json',
  getPlayerDnaProfiles: 'player_dna_profiles.json',
  getClutchData: 'clutch_leverage_metrics.json',
  getPlayerLeaders: 'player_leaders.json',
  getPlayerWpa: 'player_wpa.json',
  getMomentumBoard: 'momentum_board.json',
  getMomentumMethodology: 'momentum_methodology.json',
  getVariantComparison: 'variant_comparison.json',
  getPostseason: 'postseason.json',
  getPostseasonProjectedField: 'postseason_projected_field.json',
  getOffseason: 'offseason.json',
} as const;

/**
 * Sidecar manifest (front-office#102) written by tools/write_data_manifest.R.
 * Not read by the app; it describes every other top-level dataset file.
 */
export const DATA_MANIFEST_FILE = 'data_manifest.json';

/**
 * Landing digest (NFL_analytics#182, front-office#200) written by
 * tools/build_landing_digest.R. Not read by this app; the front-office landing
 * page fetches it. Its contract is landingDigest.test.ts.
 */
export const LANDING_DIGEST_FILE = 'landing_digest.json';

/**
 * In-game companion inputs (NFL_analytics#268) written by export_live_params.R
 * (Stage 14.0b). Not read by this app yet; the browser live layer will read them.
 * Their contract is live_params.contract.test.ts.
 */
export const LIVE_PARAMS_FILE = 'live_params.json';
export const TEAM_CROSSWALK_FILE = 'nfl_team_crosswalk.json';
export const LIVE_QB_ROSTERS_FILE = 'live_qb_rosters.json';
export const LIVE_ACCOUNTABILITY_FILE = 'live_accountability.json';
/**
 * Forecast ledger (NFL_analytics#338, front-office#297) written by
 * export_forecast_ledger.R (Stage 14.0e). Not read by this app; the front-office
 * scoreboard reads it. Its contract is forecast_ledger.contract.test.ts.
 */
export const FORECAST_LEDGER_FILE = 'forecast_ledger.json';
/**
 * Season Win Probability Added (front-office#400) written by build_wpa_dataset.R
 * (Stage 14.4h), with one file per game in wpa_games/. Read by /players (getPlayerWpa);
 * the deploy's gate 6 checks it, and its contract is player_wpa.contract.test.ts.
 */
export const PLAYER_WPA_FILE = DATASET_FILES.getPlayerWpa;
/**
 * Percentile and z-score sidecars (front-office#386): the standard_scores block of a file
 * whose top level is an array. Read by getStandardScoresBlock (QB table, methodology);
 * shape in schemas.ts, rules in the deploy's gate 7.
 */
export const STANDARD_SCORES_SIDECARS = [
  'player_qb_profiles.standard_scores.json',
  'team_epa_profiles.standard_scores.json',
  'passing_index.standard_scores.json',
  'clutch_leverage_metrics.standard_scores.json',
] as const;
export const WPA_GAMES_DIR = 'wpa_games';
/**
 * Season totals per offensive player, keyed by ESPN athlete id (NFL_analytics#307 phase 1),
 * written by export_live_season_lines.R (Stage 14.4d). The season norm the companion's
 * Hot & cold tab compares tonight's box score with; contract is
 * live_season_lines.contract.test.ts.
 */
export const LIVE_SEASON_LINES_FILE = 'live_season_lines.json';

/** One full name per player, by GSIS id (NFL_analytics#433); read by usePlayerNames and checked by player_names.contract.test.ts. */
export const PLAYER_NAMES_FILE = 'player_names.json';
/**
 * My Teams team list (front-office#314) written by tools/build_teams_index.R
 * (Stage 14.0b2) from nfl_team_crosswalk.json. Read in the browser by the shared
 * TeamPicker (loadTeamsIndex); its contract is teamsIndex.contract.test.ts.
 */
export const TEAMS_INDEX_FILE = 'teams_index.json';
/** Situation-aware live WP model (NFL_analytics#281), read by getLiveWpModel and checked by situationWpParity.test.ts. */
export const LIVE_WP_MODEL_FILE = 'live_wp_model.json';

/**
 * Momentum Board (NFL_analytics#226) written by build_momentum_board.R and read
 * by /momentum (getMomentumBoard). Its contract is momentum_board.contract.test.ts.
 */
export const MOMENTUM_BOARD_FILE = DATASET_FILES.getMomentumBoard;

/**
 * Momentum Board methodology (NFL_analytics#226) written by
 * tools/publish_momentum_methodology.R and read by /momentum/methodology
 * (getMomentumMethodology). Static in data_manifest.json. Its contract is
 * momentum_methodology.contract.test.ts.
 */
export const MOMENTUM_METHODOLOGY_FILE = DATASET_FILES.getMomentumMethodology;

export function loadRaw(filename: string): unknown {
  const p = path.join(DATA_DIR, filename);
  if (!fs.existsSync(p)) {
    throw new Error(`Dataset missing: ${p}. Run tools/export_web_datasets.R.`);
  }
  return JSON.parse(fs.readFileSync(p, 'utf-8'));
}

export const standings = () => loadRaw(DATASET_FILES.getStandingsData) as StandingsDataset;
export const matchups = () => loadRaw(DATASET_FILES.getMatchupsData) as MatchupsDataset;
export const teamEpa = () => loadRaw(DATASET_FILES.getTeamEpaProfiles) as TeamEpaProfile[];
export const playoffs = () => loadRaw(DATASET_FILES.getPlayoffPicture) as PlayoffDataset;
export const qbs = () => loadRaw(DATASET_FILES.getQbProfiles) as QbProfile[];
export const diagnostics = () => loadRaw(DATASET_FILES.getDiagnosticsData) as DiagnosticsDataset;
export const media = () => loadRaw(DATASET_FILES.getVisualMediaIndex) as VisualMediaItem[];
export const coachingDataset = () => loadRaw(DATASET_FILES.getCoachingProfiles) as CoachingDataset;
export const coaching = (): CoachProfile[] => coachingDataset().teams;
export const salaryCap = () => loadRaw(DATASET_FILES.getSalaryCapData) as SalaryCapDataset;
export const passingIndex = () => loadRaw(DATASET_FILES.getPassingIndex) as PassingCatalogEntry[];
export const passingMetadata = () => loadRaw(DATASET_FILES.getPassingMetadata) as PassingMetadata;

export function readQbPassingFile(qbId: string): PassingChartData {
  const filePath = path.join(PASSING_DIR, `${qbId}.json`);
  if (!fs.existsSync(filePath)) {
    throw new Error(`Passing file missing: ${filePath}`);
  }
  return JSON.parse(fs.readFileSync(filePath, 'utf-8')) as PassingChartData;
}

export const dnaDataset = () => loadRaw(DATASET_FILES.getPlayerDnaProfiles) as PlayerDnaDataset;
export const dnaProfiles = (): PlayerDnaProfile[] => dnaDataset().profiles;


export const clutch = () => loadRaw(DATASET_FILES.getClutchData) as ClutchProfile[];
export const variantComparison = () => loadRaw(DATASET_FILES.getVariantComparison) as VariantComparison;


/** Sum helper that keeps float noise out of the assertion messages. */
export const sumBy = <T,>(rows: readonly T[], f: (row: T) => number): number =>
  rows.reduce((acc, row) => acc + f(row), 0);

/** Group rows by a string key. */
export function groupBy<T>(rows: readonly T[], key: (row: T) => string): Record<string, T[]> {
  const out: Record<string, T[]> = {};
  for (const row of rows) {
    const k = key(row);
    (out[k] ||= []).push(row);
  }
  return out;
}

/**
 * Structural league facts. Mirrors the repo-root `config.R` constants
 * (NFL_TEAM_COUNT, NFL_SEASON_GAMES, NFL_PLAYOFF_FIELD). Re-verify against
 * config.R at the start of each season rather than trusting these blindly.
 */
export const LEAGUE = {
  TEAM_COUNT: 32,
  CONFERENCES: ['AFC', 'NFC'] as const,
  DIVISION_COUNT: 8,
  TEAMS_PER_DIVISION: 4,
  SEASON_GAMES: 17,
  REGULAR_SEASON_WEEKS: 18,
  GAMES_PER_SEASON: 272,
  PLAYOFF_FIELD: 14,
  SEEDS_PER_CONFERENCE: 7,
  BYES_PER_CONFERENCE: 1,
} as const;
