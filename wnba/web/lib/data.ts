import fs from 'fs';
import path from 'path';
import {
  TeamProjection,
  PlayerProjection,
  ModelMetadata,
  ModelDiagnostics,
  ActualTeamRecord,
  VariantComparison,
} from './types';
import { Matchup, MatchupsPayload } from './matchupTypes';
import { PlayoffBracketSeason } from './playoffTypes';
import { OffseasonMonitorDataset } from './offseasonTypes';
import type { VisualMediaIndexEntry } from './visualMedia';

export function getTeamsData(): TeamProjection[] {
  const filePath = path.join(process.cwd(), 'public', 'data', 'projections_season_teams.json');
  if (!fs.existsSync(filePath)) return [];
  const fileContent = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(fileContent) as TeamProjection[];
}

export function getPlayersData(): PlayerProjection[] {
  const filePath = path.join(process.cwd(), 'public', 'data', 'projections_season_players.json');
  if (!fs.existsSync(filePath)) return [];
  const fileContent = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(fileContent) as PlayerProjection[];
}

export function getMetadata(): ModelMetadata {
  const filePath = path.join(process.cwd(), 'public', 'data', 'projections_models_metadata.json');
  if (!fs.existsSync(filePath)) {
    return {
      schema_version: '1.0',
      pipeline_stage: 'season_long_projections',
      generated_at: new Date().toISOString(),
      season: 2026,
      n_simulations: 1000,
      margin_sigma: 14.0,
      home_court_advantage: 2.4,
      total_schedule_games: 330,
      teams_count: 15,
      players_count: 0,
      models: {
        ensemble: {
          name: 'Multi-Model Ensemble Blend',
          weights: {
            variant_bottom_up: 0.35,
            variant_rapm: 0.25,
            variant_shot_fatigue: 0.2,
            variant_embeddings: 0.2,
          },
          description: 'Weighted blend of bottom-up BPM, stint RAPM, shot-fatigue, and latent style embeddings',
        },
        variant_bottom_up: {
          name: 'Production Bottom-Up Rotation BPM',
          weight: 0.35,
          description: 'Minute-weighted player BPM ratings aggregated over 200-minute active roster rotations',
        },
        variant_rapm: {
          name: 'Bayesian Stint-Level RAPM',
          weight: 0.25,
          description: 'Ridge-regularized adjusted plus-minus stint ratings centered across league possessions',
        },
        variant_shot_fatigue: {
          name: 'Shot Quality & Circadian Travel Fatigue',
          weight: 0.2,
          description: 'Ratings adjusted for spatial shot-quality regression and travel/circadian rest fatigue',
        },
        variant_embeddings: {
          name: '16-D Style Latent Embeddings',
          weight: 0.2,
          description: 'Expected win probability modulated by 16-D team stylistic similarity matrix',
        },
      },
    };
  }
  const fileContent = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(fileContent) as ModelMetadata;
}

export function getDiagnostics(): ModelDiagnostics {
  const filePath = path.join(process.cwd(), 'public', 'data', 'projections_diagnostics.json');
  if (!fs.existsSync(filePath)) {
    return {
      generated_at: new Date().toISOString(),
      totalResolvedGames: 0,
      overallAccuracy: null,
      brierScore: null,
      brierSkillScore: null,
      logLoss: null,
      homeWinRate: null,
      calibration: [],
      accuracyDrift: [],
      residualDistribution: [],
    };
  }
  const fileContent = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(fileContent) as ModelDiagnostics;
}

export function getCapSheetData(): {
  hardSalaryCap: number;
  capFloor: number;
  teams: Array<{
    teamAbbr: string;
    teamName: string;
    conference: string;
    hardSalaryCap: number;
    rosterCount: number;
    corePlayer: string;
  }>;
} | null {
  const filePath = path.join(process.cwd(), 'public', 'data', 'cba_cap_sheet.json');
  if (!fs.existsSync(filePath)) return null;
  const fileContent = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(fileContent);
}

export function getPlayoffBracketData(): (PlayoffBracketSeason & { champion?: string }) | null {
  const filePath = path.join(process.cwd(), 'public', 'data', 'playoff_bracket_2026.json');
  if (!fs.existsSync(filePath)) return null;
  const fileContent = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(fileContent);
}

export function getOffseasonMonitorData(): OffseasonMonitorDataset | null {
  const filePath = path.join(process.cwd(), 'public', 'data', 'offseason_monitor.json');
  if (!fs.existsSync(filePath)) return null;
  const fileContent = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(fileContent) as OffseasonMonitorDataset;
}



/** Visual media index (export_visual_media_index.R): the single source for the Gallery page. */
export function getVisualMediaIndex(): VisualMediaIndexEntry[] {
  const filePath = path.join(process.cwd(), 'public', 'data', 'visual_media_index.json');
  const fileContent = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(fileContent) as VisualMediaIndexEntry[];
}

export function getMatchupsData(): MatchupsPayload | null {
  const filePath = path.join(process.cwd(), 'public', 'data', 'matchups_slates.json');
  if (!fs.existsSync(filePath)) return null;
  const fileContent = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(fileContent) as MatchupsPayload;
}

/**
 * Derive actual regular-season team W-L, pointsFor, and pointsAgainst from
 * completed games in matchups_slates.json. Skips pending games, postseason
 * games, and rows lacking finite scores.
 */
export function deriveActualTeamRecords(
  matchups: readonly Pick<
    Matchup,
    'is_completed' | 'season_type' | 'home_team' | 'away_team' | 'home_score' | 'away_score'
  >[],
): Record<string, ActualTeamRecord> {
  const records: Record<string, ActualTeamRecord> = {};

  const ensureTeam = (abbr: string): ActualTeamRecord => {
    let rec = records[abbr];
    if (!rec) {
      rec = { wins: 0, losses: 0, pointsFor: 0, pointsAgainst: 0 };
      records[abbr] = rec;
    }
    return rec;
  };

  for (const game of matchups) {
    if (!game.is_completed) continue;
    if (game.season_type && game.season_type !== 'regular') continue;

    const { home_team, away_team, home_score, away_score } = game;
    if (
      typeof home_score !== 'number' ||
      typeof away_score !== 'number' ||
      !Number.isFinite(home_score) ||
      !Number.isFinite(away_score)
    ) {
      continue;
    }

    const home = ensureTeam(home_team);
    const away = ensureTeam(away_team);

    home.pointsFor += home_score;
    home.pointsAgainst += away_score;
    away.pointsFor += away_score;
    away.pointsAgainst += home_score;

    if (home_score > away_score) {
      home.wins += 1;
      away.losses += 1;
    } else if (away_score > home_score) {
      away.wins += 1;
      home.losses += 1;
    }
  }

  return records;
}

/** Build-time actual regular-season team records derived from matchups_slates.json. */
export function getActualTeamRecords(): Record<string, ActualTeamRecord> {
  const payload = getMatchupsData();
  if (!payload?.matchups) return {};
  return deriveActualTeamRecords(payload.matchups);
}

/** Per-variant classification comparison across WNBA evaluation populations (Plan C). */
export function getVariantComparison(): VariantComparison | null {
  const filePath = path.join(process.cwd(), 'public', 'data', 'variant_comparison.json');
  if (!fs.existsSync(filePath)) return null;
  const fileContent = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(fileContent) as VariantComparison;
}

/**
 * The `generated_at` of a published payload in public/data, or null when the file is
 * missing, unreadable, not an object, or has no string `generated_at` (front-office#267).
 * Never falls back to the current time.
 */
export function getPayloadGeneratedAt(fileName: string): string | null {
  try {
    const filePath = path.join(process.cwd(), 'public', 'data', fileName);
    const parsed = JSON.parse(fs.readFileSync(filePath, 'utf-8'));
    const value = parsed && !Array.isArray(parsed) ? parsed.generated_at : undefined;
    return typeof value === 'string' && value.length > 0 ? value : null;
  } catch {
    return null;
  }
}
