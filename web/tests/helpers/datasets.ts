/**
 * Shared dataset loaders + NBA structural constants for the test suites.
 *
 * Every loader reads the RAW JSON from public/data (never via lib/data.ts) so
 * the contract layers test what the R pipeline actually exported, not what a
 * TypeScript cast claims it exported.
 *
 * League constants mirror config.R and the NBA domain (30 teams, 82 games).
 */
import fs from 'fs';
import path from 'path';
import type {
  TeamProjection,
  PlayerProjection,
  ModelMetadata,
  ModelDiagnostics,
  VariantComparison,
} from '@/lib/types';
import type { CbaLeagueOverview } from '@/lib/cbaTypes';
import type { ClutchProfile } from '@/lib/clutchTypes';
import type { CoachingStaffMetric } from '@/lib/coachingTypes';
import type { DefensiveProfile } from '@/lib/defenseTypes';
import type { PlayerDnaProfile } from '@/lib/playerDnaTypes';
import type { RapmSeasonWindow, SeasonWindow, SeasonWindowPayload } from '@/lib/seasonWindow';
import type {
  OffseasonTransaction,
  TeamOffseasonProfile,
  RookieDraftProfile,
} from '@/lib/offseasonTypes';
import type { PlayoffMatchupsCatalog } from '@/lib/playoffTypes';
import type { PlayerCatalogEntry, PlayerShotData, ShotsMetadata } from '@/lib/shotTypes';
import type { MatchupsDataset } from '@/lib/matchupTypes';
import type { GameDetailEnvelope } from '@/lib/gameDetailTypes';

export const WEB_ROOT = path.resolve(__dirname, '../..');
export const PUBLIC_DIR = path.join(WEB_ROOT, 'public');
export const DATA_DIR = path.join(PUBLIC_DIR, 'data');
export const SHOTS_DIR = path.join(DATA_DIR, 'shots');
export const GAMES_DIR = path.join(DATA_DIR, 'games');

export const NBA_TEAMS = [
  'ATL', 'BOS', 'BKN', 'CHA', 'CHI', 'CLE', 'DAL', 'DEN', 'DET', 'GSW',
  'HOU', 'IND', 'LAC', 'LAL', 'MEM', 'MIA', 'MIL', 'MIN', 'NOP', 'NYK',
  'OKC', 'ORL', 'PHI', 'PHX', 'POR', 'SAC', 'SAS', 'TOR', 'UTA', 'WAS',
] as const;
export type NbaTeamAbbr = (typeof NBA_TEAMS)[number];

export const NBA_CONFERENCES = ['East', 'West'] as const;
export const NBA_DIVISIONS = [
  'Atlantic', 'Central', 'Southeast', 'Northwest', 'Pacific', 'Southwest',
] as const;
/** Positions used by the projection / clutch / defense / play style / series datasets. */
export const NBA_POSITIONS = ['G', 'F', 'C'] as const;

/** League structural constants (config.R + NBA rules). */
export const LEAGUE = {
  TEAM_COUNT: 30,
  TEAMS_PER_CONFERENCE: 15,
  TEAMS_PER_DIVISION: 5,
  SEASON_GAMES: 82,
  GAMES_PER_SEASON: 1230, // 30 * 82 / 2
  GAME_MINUTES: 48,
  TEAM_GAME_MINUTES: 240, // 48 * 5
  PLAYOFF_ROTATION_SIZE: 8,
  PLAYERS_PER_TEAM: 11,
  ACTIVE_PLAYER_POOL: 330, // 11 * 30
  PLAYOFF_FIELD: 16,
  MARGIN_SIGMA: 11.8, // config.R MARGIN_SIGMA
  HCA: 2.4,
  SHOT_ZONES_COUNT: 14,
  DRAFT_PICKS: 60,
  CBA_2026: {
    SALARY_CAP: 165.0,
    LUXURY_TAX: 200.4,
    FIRST_APRON: 209.0,
    SECOND_APRON: 221.7,
  },
} as const;

export const EXPECTED_SHOT_ZONES = [
  'Restricted Area',
  'Paint (Low / Floater)',
  'Paint (High / FT)',
  'Left Baseline Mid',
  'Right Baseline Mid',
  'Left Wing Mid',
  'Center Mid',
  'Right Wing Mid',
  'Left Corner 3',
  'Right Corner 3',
  'Left Wing 3',
  'Center 3',
  'Right Wing 3',
  'Deep / Logo 3',
] as const;

export const EXPECTED_DATA_FILES = [
  'projections_season_teams.json',
  'projections_season_players.json',
  'projections_season_players.standard_scores.json',
  'projections_models_metadata.json',
  'projections_diagnostics.json',
  'cba_cap_sheet.json',
  'clutch_leverage_metrics.json',
  'coaching_metrics.json',
  'defensive_metrics.json',
  'player_dna_profiles.json',
  'offseason_draft.json',
  'offseason_teams.json',
  'offseason_transactions.json',
  'trade_catalog.json',
  'playoff_series_matchups.json',
  'matchups_slates.json',
  'shots_index.json',
  'shots_metadata.json',
  // Consumed by the front-office landing page (front-office#200), not a route here.
  'landing_digest.json',
  // Read by the Gallery page at build time and the landing slideshow (front-office#210).
  'visual_media_index.json',
  // Momentum Board data layer (NBA_analytics#237); the /momentum page is #238.
  'momentum_board.json',
  // Frozen momentum measures study results behind /momentum/methodology
  // (tools/publish_momentum_methodology.R; static in data_manifest.json).
  'momentum_methodology.json',
  // League leaders panel on /players (NBA_analytics#254; build_player_leaders.R).
  'player_leaders.json',
  // Leader reliability study + config.R minimums behind /players/leaders/methodology
  // (NBA_analytics#258; tools/build_leader_methodology.R; static in data_manifest.json).
  'leader_methodology.json',
  // In-game companion inputs (NBA_analytics#350; tools/export_live_params.R):
  // model constants and the ESPN <-> pipeline team crosswalk, read in the browser.
  'live_params.json',
  'team_crosswalk.json',
  // My Teams index (front-office#313; tools/export_teams_index.R), read by the shared team picker.
  'teams_index.json',
  'variant_comparison.json',
  // Season win probability added on /players and in the player panel
  // (front-office#343; build_wpa_dataset.R; per-game files in wpa_games/).
  'player_wpa.json',
  'wpa_methodology.json',
  // Halftime comeback study behind the /methodology section (front-office#380;
  // tools/build_halftime_comebacks.R; static in data_manifest.json).
  'halftime_comebacks.json',
  // Change board (build_change_board.R): players whose level (per 36 minutes, or a
  // percentage) changed by more than chance usually explains, the last 5, 9 or 18 games against their own
  // earlier games (schema 2; only the views the owner decided to show).
  'change_board.json',
  // Append-only forecast ledger (tools/build_forecast_ledger.R): every game's
  // pre-game probability, genuine vs backtest, with two baselines and results.
  'forecast_ledger.json',
  // Real play-in and playoff bracket on /postseason (front-office#288; export_postseason.R).
  'postseason.json',
] as const;
export type DataFileName = (typeof EXPECTED_DATA_FILES)[number];

/**
 * Sidecar freshness manifest (front-office#102), written by
 * tools/write_data_manifest.R. Not a page dataset: it describes the others and
 * is validated by tests/contracts/dataManifest.test.ts.
 */
export const DATA_MANIFEST_FILE = 'data_manifest.json';

/** Every top-level public/data/*.json except the manifest itself. */
export function listTopLevelDataFiles(): string[] {
  return fs
    .readdirSync(DATA_DIR)
    .filter((f) => f.endsWith('.json') && f !== DATA_MANIFEST_FILE)
    .sort();
}

/**
 * Subdirectory datasets the manifest writer also stamps (NBA_analytics#305).
 * Mirrors DM_SUBDIR_SPEC in tools/write_data_manifest.R: each listed
 * subdirectory is scanned for files matching `pattern`, keyed
 * "<subdir>/<file>". These entries are not lag-checked (the R writer sets
 * lag_checked = FALSE, so max_lag_days is null): a failed rotation stage keeps
 * the last good files and the publish gate must not block on that.
 */
export const MANIFEST_SUBDIR_SPEC: Readonly<Record<string, RegExp>> = {
  rotations: /^([a-z]{3}_(stints_[0-9]{4}-[0-9]{2}|cards|estimates|map)|index|league_estimates)\.json$/,
};

/** True when a manifest key is a non-lag-checked subdirectory dataset. */
export function isSubdirManifestKey(key: string): boolean {
  const slash = key.indexOf('/');
  if (slash < 0) return false;
  const pattern = MANIFEST_SUBDIR_SPEC[key.slice(0, slash)];
  return pattern !== undefined && pattern.test(key.slice(slash + 1));
}

/**
 * Every file the manifest writer covers: top-level public/data/*.json (minus
 * the manifest) plus "<subdir>/<file>" for MANIFEST_SUBDIR_SPEC matches.
 */
export function listManifestDataFiles(dataDir: string = DATA_DIR): string[] {
  const top = fs
    .readdirSync(dataDir)
    .filter((f) => f.endsWith('.json') && f !== DATA_MANIFEST_FILE);
  const sub: string[] = [];
  for (const [dir, pattern] of Object.entries(MANIFEST_SUBDIR_SPEC)) {
    const full = path.join(dataDir, dir);
    if (!fs.existsSync(full) || !fs.statSync(full).isDirectory()) continue;
    for (const f of fs.readdirSync(full)) {
      if (pattern.test(f)) sub.push(`${dir}/${f}`);
    }
  }
  return [...top, ...sub].sort();
}

export function readDataManifest(): unknown {
  return JSON.parse(fs.readFileSync(path.join(DATA_DIR, DATA_MANIFEST_FILE), 'utf-8'));
}

const cache = new Map<string, unknown>();

export function readJsonFile<T = unknown>(fileName: DataFileName): T {
  if (cache.has(fileName)) return cache.get(fileName) as T;
  const parsed = JSON.parse(fs.readFileSync(path.join(DATA_DIR, fileName), 'utf-8')) as T;
  cache.set(fileName, parsed);
  return parsed;
}

export function readPlayerShotFile(playerId: string): PlayerShotData {
  const key = `shots/${playerId}.json`;
  if (cache.has(key)) return cache.get(key) as PlayerShotData;
  const parsed = JSON.parse(
    fs.readFileSync(path.join(SHOTS_DIR, `${playerId}.json`), 'utf-8'),
  ) as PlayerShotData;
  cache.set(key, parsed);
  return parsed;
}

export function listGameDetailIds(): string[] {
  if (!fs.existsSync(GAMES_DIR)) return [];
  return fs
    .readdirSync(GAMES_DIR)
    .filter((f) => f.endsWith('.json'))
    .map((f) => f.replace(/\.json$/, ''))
    .sort();
}

export function readGameDetailFile(gameId: string): GameDetailEnvelope {
  const key = `games/${gameId}.json`;
  if (cache.has(key)) return cache.get(key) as GameDetailEnvelope;
  const parsed = JSON.parse(
    fs.readFileSync(path.join(GAMES_DIR, `${gameId}.json`), 'utf-8'),
  ) as GameDetailEnvelope;
  cache.set(key, parsed);
  return parsed;
}

/** Splits a season-window envelope (clutch / defense / play style) into profiles + window. */
function readSeasonPayload<T, W extends SeasonWindow = SeasonWindow>(file: DataFileName): { profiles: T[]; window: W } {
  const { profiles, ...window } = readJsonFile<SeasonWindowPayload<T> & W>(file);
  return { profiles, window: window as unknown as W };
}

export function loadAllDatasets() {
  const clutchPayload = readSeasonPayload<ClutchProfile>('clutch_leverage_metrics.json');
  const defensePayload = readSeasonPayload<DefensiveProfile, RapmSeasonWindow>('defensive_metrics.json');
  const playerDnaPayload = readSeasonPayload<PlayerDnaProfile, RapmSeasonWindow>('player_dna_profiles.json');
  return {
    clutchWindow: clutchPayload.window,
    defenseWindow: defensePayload.window,
    playerDnaWindow: playerDnaPayload.window,
    teams: readJsonFile<TeamProjection[]>('projections_season_teams.json'),
    players: readJsonFile<PlayerProjection[]>('projections_season_players.json'),
    metadata: readJsonFile<ModelMetadata>('projections_models_metadata.json'),
    diagnostics: readJsonFile<ModelDiagnostics>('projections_diagnostics.json'),
    variantComparison: readJsonFile<VariantComparison>('variant_comparison.json'),
    cbaCapSheet: readJsonFile<CbaLeagueOverview>('cba_cap_sheet.json'),
    clutch: clutchPayload.profiles,
    coaches: readJsonFile<CoachingStaffMetric[]>('coaching_metrics.json'),
    defense: defensePayload.profiles,
    playerDna: playerDnaPayload.profiles,
    offseasonDraft: readJsonFile<RookieDraftProfile[]>('offseason_draft.json'),
    offseasonTeams: readJsonFile<TeamOffseasonProfile[]>('offseason_teams.json'),
    offseasonTransactions: readJsonFile<OffseasonTransaction[]>('offseason_transactions.json'),
    playoffSeries: readJsonFile<PlayoffMatchupsCatalog>('playoff_series_matchups.json'),
    shotsIndex: readJsonFile<PlayerCatalogEntry[]>('shots_index.json'),
    shotsMetadata: readJsonFile<ShotsMetadata>('shots_metadata.json'),
    matchups: readJsonFile<MatchupsDataset>('matchups_slates.json'),
  };
}
