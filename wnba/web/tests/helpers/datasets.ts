import fs from 'fs';
import path from 'path';
import type {
  TeamProjection,
  PlayerProjection,
  ModelMetadata,
  ModelDiagnostics,
  VariantComparison,
} from '@/lib/types';
import type { WnbaCbaLeagueOverview } from '@/lib/cbaTypes';
import type { ClutchProfile } from '@/lib/clutchTypes';
import type { CoachingStaffMetric } from '@/lib/coachingTypes';
import type { DefensiveProfile } from '@/lib/defenseTypes';
import type { PlayerDnaProfile } from '@/lib/playerDnaTypes';
import type {
  OffseasonDraftProspect,
  OffseasonTeamProfile,
  OffseasonTransaction,
} from '@/lib/offseasonTypes';
import type {
  PlayoffMatchupsCatalog,
  PlayoffBracketSeason,
  FinalsGamePredictionSet,
  FinalsSeriesBacktestSet,
} from '@/lib/playoffTypes';
import type {
  PlayerCatalogEntry,
  PlayerShotData,
  ShotsMetadata,
} from '@/lib/shotTypes';
import { MatchupsPayload } from '@/lib/matchupTypes';

export const WEB_ROOT = path.resolve(__dirname, '../..');
export const PUBLIC_DIR = path.join(WEB_ROOT, 'public');
export const DATA_DIR = path.join(PUBLIC_DIR, 'data');
export const SHOTS_DIR = path.join(DATA_DIR, 'shots');
export const LOGOS_DIR = path.join(PUBLIC_DIR, 'logos');
/** Generated web media artifacts (issue #96) — written by tools/, served by Next. */
export const MEDIA_DIR = path.join(PUBLIC_DIR, 'media');

export const WNBA_TEAMS = [
  'ATL',
  'CHI',
  'CON',
  'DAL',
  'GS',
  'IND',
  'LA',
  'LV',
  'MIN',
  'NY',
  'PHX',
  'POR',
  'SEA',
  'TOR',
  'WSH',
] as const;

export type WnbaTeamAbbr = (typeof WNBA_TEAMS)[number];

export const WNBA_CONFERENCES = ['East', 'West'] as const;
export const WNBA_DIVISIONS = ['Eastern', 'Western'] as const;
export const WNBA_POSITIONS = ['G', 'F', 'C'] as const;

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
  'playoff_series_matchups.json',
  'playoff_bracket_2026.json',
  'finals_game_predictions_2026.json',
  'finals_series_backtest_2026.json',
  'shots_index.json',
  'shots_metadata.json',
  'matchups_slates.json',
  // Why the model said this: the terms of each matchups_slates.json forecast (forecast_factors.R, front-office#321).
  'forecast_factors.json',
  'offseason_monitor.json',
  'landing_digest.json',
  // Read by the Gallery page at build time and the landing slideshow (front-office#210).
  'visual_media_index.json',
  'player_leaders.json',
  'variant_comparison.json',
  // Append-only forecast record, genuine vs backtest (build_forecast_ledger.R).
  'forecast_ledger.json',
  // Team crosswalk for My Teams (tools/build_teams_index.R, front-office#315).
  'teams_index.json',
  // In-game win probability settings and held-out validation (front-office#401).
  'live_params.json',
  'live_wp_validation.json',
  // Season win probability added and its reliability study (front-office#402).
  'player_wpa.json',
  'wpa_methodology.json',
  // standard_scores blocks of the top-level-array files (ZS-1, front-office#384).
  'projections_season_players.standard_scores.json',
  'clutch_leverage_metrics.standard_scores.json',
  'defensive_metrics.standard_scores.json',
] as const;

/** Sidecar freshness manifest (front-office#102); excluded from its own coverage. */
export const MANIFEST_FILE = 'data_manifest.json';

/** Every top-level public/data/*.json on disk, excluding the manifest. */
export function listTopLevelDataFiles(): string[] {
  return fs
    .readdirSync(DATA_DIR, { withFileTypes: true })
    .filter((e) => e.isFile() && e.name.endsWith('.json') && e.name !== MANIFEST_FILE)
    .map((e) => e.name)
    .sort();
}

export type DataFileName = (typeof EXPECTED_DATA_FILES)[number];

const cache = new Map<string, unknown>();

export function readJsonFile<T = unknown>(fileName: DataFileName): T {
  if (cache.has(fileName)) {
    return cache.get(fileName) as T;
  }
  const fullPath = path.join(DATA_DIR, fileName);
  const raw = fs.readFileSync(fullPath, 'utf-8');
  const parsed = JSON.parse(raw) as T;
  cache.set(fileName, parsed);
  return parsed;
}

export function readPlayerShotFile(playerId: string): PlayerShotData {
  const key = `shots/${playerId}.json`;
  if (cache.has(key)) {
    return cache.get(key) as PlayerShotData;
  }
  const fullPath = path.join(SHOTS_DIR, `${playerId}.json`);
  const raw = fs.readFileSync(fullPath, 'utf-8');
  const parsed = JSON.parse(raw) as PlayerShotData;
  cache.set(key, parsed);
  return parsed;
}

export function loadAllDatasets() {
  return {
    teams: readJsonFile<TeamProjection[]>('projections_season_teams.json'),
    players: readJsonFile<PlayerProjection[]>('projections_season_players.json'),
    metadata: readJsonFile<ModelMetadata>('projections_models_metadata.json'),
    diagnostics: readJsonFile<ModelDiagnostics>('projections_diagnostics.json'),
    cbaCapSheet: readJsonFile<WnbaCbaLeagueOverview>('cba_cap_sheet.json'),
    clutch: readJsonFile<ClutchProfile[]>('clutch_leverage_metrics.json'),
    coaches: readJsonFile<CoachingStaffMetric[]>('coaching_metrics.json'),
    defense: readJsonFile<DefensiveProfile[]>('defensive_metrics.json'),
    playerDna: readJsonFile<PlayerDnaProfile[]>('player_dna_profiles.json'),
    offseasonDraft: readJsonFile<OffseasonDraftProspect[]>('offseason_draft.json'),
    offseasonTeams: readJsonFile<OffseasonTeamProfile[]>('offseason_teams.json'),
    offseasonTransactions: readJsonFile<OffseasonTransaction[]>('offseason_transactions.json'),
    playoffSeries: readJsonFile<PlayoffMatchupsCatalog>('playoff_series_matchups.json'),
    playoffBracket2026: readJsonFile<PlayoffBracketSeason>('playoff_bracket_2026.json'),
    finalsGamePredictions: readJsonFile<FinalsGamePredictionSet>(
      'finals_game_predictions_2026.json'
    ),
    finalsSeriesBacktest: readJsonFile<FinalsSeriesBacktestSet>(
      'finals_series_backtest_2026.json'
    ),
    shotsIndex: readJsonFile<PlayerCatalogEntry[]>('shots_index.json'),
    shotsMetadata: readJsonFile<ShotsMetadata>('shots_metadata.json'),
    matchups: readJsonFile<MatchupsPayload>('matchups_slates.json'),
    variantComparison: readJsonFile<VariantComparison>('variant_comparison.json'),
  };
}
