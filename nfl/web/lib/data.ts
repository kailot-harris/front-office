import fs from 'fs';
import path from 'path';
import {
  StandingsDataset,
  MatchupsDataset,
  TeamEpaProfile,
  PlayoffDataset,
  QbProfile,
  DiagnosticsDataset,
  VisualMediaItem,
  CoachingDataset,
  SalaryCapDataset,
  PassingCatalogEntry,
  PassingMetadata,
  PlayerDnaDataset,
  ClutchProfile,
  GameDetailEnvelope,
  VariantComparison,
} from './types';
import type { PlayerLeadersPayload } from './playerLeadersTypes';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';
import type { PlayerWpaFile } from './wpaTypes';
import type { DeterrencePayload } from './defenceDeterrence';
import type { RushIndex } from './rusherLanes';
import type { CoverageIndex } from './coverageDefenders';
import type { MomentumPayload } from './momentumTypes';
import type { MomentumMethodologyPayload } from './momentumMethodologyTypes';
import { parseLiveWpModel, type LiveWpModel } from '@/components/fo-shared/live/wp/nflSituationWp';
import { parseLiveQbRosters, type LiveQbRosters } from './live/qbChange';
import type { AccountabilityGameInput } from './live/accountability';
import { seasonLinesFromExport, type SeasonLine } from './live/hotCold';
import type { PostseasonDataset, ProjectedField } from './postseason/types';
import type { DefensePageData } from './defense/types';
import { buildDefensePageData } from './defense/view';
import type { OffseasonDataset } from './offseason/types';

function readJsonFile<T>(filename: string): T {
  const filePath = path.join(process.cwd(), 'public', 'data', filename);
  if (!fs.existsSync(filePath)) {
    throw new Error(`Data file not found: ${filePath}. Please run tools/export_web_datasets.R.`);
  }
  const content = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(content) as T;
}

export function getStandingsData(): StandingsDataset {
  return readJsonFile<StandingsDataset>('standings_projections.json');
}

export function getMatchupsData(): MatchupsDataset {
  return readJsonFile<MatchupsDataset>('matchups_current_week.json');
}

export function getTeamEpaProfiles(): TeamEpaProfile[] {
  return readJsonFile<TeamEpaProfile[]>('team_epa_profiles.json');
}

export function getPlayoffPicture(): PlayoffDataset {
  return readJsonFile<PlayoffDataset>('playoff_picture.json');
}

// League leaders panel (NFL_analytics#230). A missing or unreadable file shows an
// "unavailable" note on /players instead of failing the build.
export function getPlayerLeaders(): PlayerLeadersPayload | null {
  try {
    return readJsonFile<PlayerLeadersPayload>('player_leaders.json');
  } catch (error) {
    console.error('Error reading player_leaders.json:', error);
    return null;
  }
}

// Season Win Probability Added (front-office#400). A missing or unreadable file shows an
// "unavailable" note on /players instead of failing the build.
export function getPlayerWpa(): PlayerWpaFile | null {
  try {
    return readJsonFile<PlayerWpaFile>('player_wpa.json');
  } catch (error) {
    console.error('Error reading player_wpa.json:', error);
    return null;
  }
}

// Momentum Board (NFL_analytics#226). A missing or unreadable file shows an
// "unavailable" note on /momentum instead of failing the build.
export function getMomentumBoard(): MomentumPayload | null {
  try {
    return readJsonFile<MomentumPayload>('momentum_board.json');
  } catch (error) {
    console.error('Error reading momentum_board.json:', error);
    return null;
  }
}

// Momentum Board methodology (NFL_analytics#226), written by
// tools/publish_momentum_methodology.R. Missing file: "unavailable" note on the page.
export function getMomentumMethodology(): MomentumMethodologyPayload | null {
  try {
    return readJsonFile<MomentumMethodologyPayload>('momentum_methodology.json');
  } catch (error) {
    console.error('Error reading momentum_methodology.json:', error);
    return null;
  }
}

export function getQbProfiles(): QbProfile[] {
  return readJsonFile<QbProfile[]>('player_qb_profiles.json');
}

/**
 * A standard_scores block (front-office#386): from a sidecar
 * (`<name>.standard_scores.json`, for files whose top level is an array) or from the
 * file itself. Null when the file or its block is missing: cells then show values only.
 */
export function getStandardScoresBlock(filename: string): StandardScoresBlock | null {
  try {
    const doc = readJsonFile<{ standard_scores?: StandardScoresBlock | null }>(filename);
    return doc && typeof doc === 'object' && doc.standard_scores ? doc.standard_scores : null;
  } catch {
    return null;
  }
}

/** The QB table's percentile and z-score rules (player_qb_profiles.standard_scores.json). */
export function getQbProfileScores(): StandardScoresBlock | null {
  return getStandardScoresBlock('player_qb_profiles.standard_scores.json');
}

export function getDiagnosticsData(): DiagnosticsDataset {
  return readJsonFile<DiagnosticsDataset>('model_diagnostics.json');
}

export function getVariantComparison(): VariantComparison | null {
  const filePath = path.join(process.cwd(), 'public', 'data', 'variant_comparison.json');
  if (!fs.existsSync(filePath)) {
    return null;
  }
  return JSON.parse(fs.readFileSync(filePath, 'utf-8')) as VariantComparison;
}

export function getVisualMediaIndex(): VisualMediaItem[] {
  return readJsonFile<VisualMediaItem[]>('visual_media_index.json');
}

/** The real playoff bracket (front-office#287); null until export_postseason.R has written it. */
export function getPostseason(): PostseasonDataset | null {
  const filePath = path.join(process.cwd(), 'public', 'data', 'postseason.json');
  if (!fs.existsSync(filePath)) return null;
  return readJsonFile<PostseasonDataset>('postseason.json');
}

/** The field if the season ended now (NFL_analytics#507); null until export_postseason.R has written it. */
export function getPostseasonProjectedField(): ProjectedField | null {
  const filePath = path.join(process.cwd(), 'public', 'data', 'postseason_projected_field.json');
  if (!fs.existsSync(filePath)) return null;
  return readJsonFile<ProjectedField>('postseason_projected_field.json');
}

export function getCoachingProfiles(): CoachingDataset {
  return readJsonFile<CoachingDataset>('coaching_profiles.json');
}

/** The Offseason page's data (front-office#292); null until export_offseason.R has written it. */
export function getOffseason(): OffseasonDataset | null {
  const filePath = path.join(process.cwd(), 'public', 'data', 'offseason.json');
  if (!fs.existsSync(filePath)) return null;
  return readJsonFile<OffseasonDataset>('offseason.json');
}

export function getSalaryCapData(): SalaryCapDataset {
  return readJsonFile<SalaryCapDataset>('salary_cap_profiles.json');
}

export function getPassingIndex(): PassingCatalogEntry[] {
  return readJsonFile<PassingCatalogEntry[]>('passing_index.json');
}

// Defence deterrence and contest (front-office#339), in the defence/ subfolder. A missing
// file shows an "unavailable" note instead of failing the build.
export function getDefenceDeterrence(): DeterrencePayload | null {
  try {
    return readJsonFile<DeterrencePayload>('defence/defence_deterrence.json');
  } catch (error) {
    console.error('Error reading defence/defence_deterrence.json:', error);
    return null;
  }
}

// Rusher run direction index (front-office#340), in the rushing/ subfolder beside one file per
// rusher. A missing file shows an "unavailable" note instead of failing the build.
export function getRushingIndex(): RushIndex | null {
  try {
    return readJsonFile<RushIndex>('rushing/rushing_index.json');
  } catch (error) {
    console.error('Error reading rushing/rushing_index.json:', error);
    return null;
  }
}

// Coverage defenders index (front-office#341), in the coverage/ subfolder beside one file per
// corner or safety. A missing file leaves the methodology summary out instead of failing the build.
export function getCoverageIndex(): CoverageIndex | null {
  try {
    return readJsonFile<CoverageIndex>('coverage/coverage_index.json');
  } catch (error) {
    console.error('Error reading coverage/coverage_index.json:', error);
    return null;
  }
}

// NFL Defense page (front-office#292): composed from four files the pipeline already
// publishes (player_leaders.json, coverage/coverage_index.json, defence/defence_deterrence.json,
// team_epa_profiles.json). A missing file leaves its section empty; null only when all four are missing.
export function getDefensePageData(): DefensePageData | null {
  const optional = <T>(filename: string): T | null => {
    const filePath = path.join(process.cwd(), 'public', 'data', filename);
    if (!fs.existsSync(filePath)) return null;
    return readJsonFile<T>(filename);
  };
  const leaders = optional<PlayerLeadersPayload>('player_leaders.json');
  const coverage = optional<CoverageIndex>('coverage/coverage_index.json');
  const deterrence = optional<DeterrencePayload>('defence/defence_deterrence.json');
  const epa = optional<TeamEpaProfile[]>('team_epa_profiles.json');
  if (!leaders && !coverage && !deterrence && !epa) return null;
  return buildDefensePageData(leaders, coverage, deterrence, epa);
}

export function getPassingMetadata(): PassingMetadata {
  return readJsonFile<PassingMetadata>('passing_metadata.json');
}

export function getPlayerDnaProfiles(): PlayerDnaDataset {
  return readJsonFile<PlayerDnaDataset>('player_dna_profiles.json');
}
export function getClutchData(): ClutchProfile[] {
  return readJsonFile<ClutchProfile[]>('clutch_leverage_metrics.json');
}

export function getGameDetail(gameId: string): GameDetailEnvelope | null {
  const filePath = path.join(process.cwd(), 'public', 'data', 'games', `${gameId}.json`);
  if (!fs.existsSync(filePath)) {
    return null;
  }
  const content = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(content) as GameDetailEnvelope;
}


/** In-game companion parameters; sigma is the margin sigma the pre-game model uses. */
export function getLiveParams(): { sigma: number; modelVersion: string; accountabilityStartDate: string } {
  const raw = readJsonFile<{
    model_version?: unknown;
    win_probability?: { margin_sigma?: unknown };
    accountability_start_date?: unknown;
  }>('live_params.json');
  const sigma = raw.win_probability?.margin_sigma;
  if (typeof sigma !== 'number' || !Number.isFinite(sigma) || sigma <= 0) {
    throw new Error('live_params.json: win_probability.margin_sigma must be a positive number');
  }
  // Absent in a file written before #306; an empty date simply grades every exported row,
  // which is already the window export_live_accountability.R applied.
  const since = raw.accountability_start_date;
  return {
    sigma,
    modelVersion: String(raw.model_version ?? ''),
    accountabilityStartDate: typeof since === 'string' ? since : '',
  };
}

/** game_id -> ESPN event id, from the team/schedule crosswalk. Games without an ESPN id are left out. */
export function getLiveEventIds(): Record<string, string> {
  const raw = readJsonFile<{ games?: { game_id?: unknown; espn_event_id?: unknown }[] }>('nfl_team_crosswalk.json');
  const out: Record<string, string> = {};
  for (const g of raw.games ?? []) {
    if (typeof g.game_id !== 'string') continue;
    const ev = g.espn_event_id;
    if ((typeof ev === 'string' && ev.length > 0) || typeof ev === 'number') out[g.game_id] = String(ev);
  }
  return out;
}

/**
 * Situation-aware live win-probability model (NFL_analytics#281), exported by the R
 * research as live_wp_model.json. Null when the file is absent or fails the contract,
 * so the page keeps today's score-and-clock number; never throws at build.
 */
export function getLiveWpModel(): LiveWpModel | null {
  const filePath = path.join(process.cwd(), 'public', 'data', 'live_wp_model.json');
  try {
    if (!fs.existsSync(filePath)) return null;
    const parsed = parseLiveWpModel(JSON.parse(fs.readFileSync(filePath, 'utf-8')));
    if (parsed.ok) return parsed.model;
    console.error(`live_wp_model.json failed the contract (${parsed.error}); using the score-and-clock live number.`);
    return null;
  } catch (error) {
    console.error('Error reading live_wp_model.json:', error);
    return null;
  }
}

/**
 * Live QB rosters and the QB-change shift (live_qb_rosters.json, NFL_analytics#282).
 * Optional input: null when the file is absent, unreadable or fails the contract,
 * so the live layer simply makes no QB-change adjustment.
 */
/**
 * Logged, completed games for the public accountability bar (live_accountability.json,
 * NFL_analytics#306), written by export_live_accountability.R.
 *
 * Optional input: an empty list when the file is absent or unreadable, so the bar simply
 * does not render. Rows missing a field the summary needs are dropped rather than coerced --
 * a half-read row would quietly change a published accuracy number.
 */
export function getLiveAccountability(): AccountabilityGameInput[] {
  const filePath = path.join(process.cwd(), 'public', 'data', 'live_accountability.json');
  if (!fs.existsSync(filePath)) return [];
  try {
    const raw = JSON.parse(fs.readFileSync(filePath, 'utf-8')) as { games?: unknown };
    if (!Array.isArray(raw.games)) return [];
    const out: AccountabilityGameInput[] = [];
    for (const g of raw.games as Record<string, unknown>[]) {
      if (
        typeof g?.game_id !== 'string' ||
        typeof g.game_date !== 'string' ||
        typeof g.home_team !== 'string' ||
        typeof g.away_team !== 'string' ||
        typeof g.projection_basis !== 'string' ||
        typeof g.predicted_winner !== 'string' ||
        typeof g.actual_winner !== 'string'
      ) {
        continue;
      }
      out.push({
        game_id: g.game_id,
        game_date: g.game_date,
        home_team: g.home_team,
        away_team: g.away_team,
        is_completed: g.is_completed === true,
        projection_basis: g.projection_basis,
        predicted_winner: g.predicted_winner,
        home_win_prob: typeof g.home_win_prob === 'number' && Number.isFinite(g.home_win_prob) ? g.home_win_prob : null,
        actual_winner: g.actual_winner,
        correct: typeof g.correct === 'boolean' ? g.correct : null,
      });
    }
    return out;
  } catch {
    return [];
  }
}

export function getLiveQbRosters(): LiveQbRosters | null {
  const filePath = path.join(process.cwd(), 'public', 'data', 'live_qb_rosters.json');
  if (!fs.existsSync(filePath)) return null;
  try {
    return parseLiveQbRosters(JSON.parse(fs.readFileSync(filePath, 'utf-8')));
  } catch {
    return null;
  }
}

/**
 * Season totals per offensive player for the live Hot & cold tab (live_season_lines.json,
 * NFL_analytics#307), keyed by ESPN athlete id. Optional input: null when the file is
 * absent, unreadable or wrong-shaped, in which case the tab says so rather than grading
 * every player against nothing.
 */
export function getLiveSeasonLines(): Record<string, SeasonLine> | null {
  const filePath = path.join(process.cwd(), 'public', 'data', 'live_season_lines.json');
  if (!fs.existsSync(filePath)) return null;
  try {
    const lines = seasonLinesFromExport(JSON.parse(fs.readFileSync(filePath, 'utf-8')));
    return Object.keys(lines).length > 0 ? lines : null;
  } catch {
    return null;
  }
}
