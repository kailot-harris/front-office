import fs from 'fs';
import path from 'path';
import { TeamProjection, PlayerProjection, ModelMetadata, ModelDiagnostics, VariantComparison, ActualTeamRecord } from './types';
import { MatchupsDataset, MatchupGame } from './matchupTypes';
import type { VisualMediaIndexEntry } from './visualMedia';

export function getTeamsData(): TeamProjection[] {
  const filePath = path.join(process.cwd(), 'public', 'data', 'projections_season_teams.json');
  const fileContent = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(fileContent) as TeamProjection[];
}

export function getPlayersData(): PlayerProjection[] {
  const filePath = path.join(process.cwd(), 'public', 'data', 'projections_season_players.json');
  const fileContent = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(fileContent) as PlayerProjection[];
}

export function getMetadata(): ModelMetadata {
  const filePath = path.join(process.cwd(), 'public', 'data', 'projections_models_metadata.json');
  const fileContent = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(fileContent) as ModelMetadata;
}

export function getDiagnostics(): ModelDiagnostics {
  const filePath = path.join(process.cwd(), 'public', 'data', 'projections_diagnostics.json');
  const fileContent = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(fileContent) as ModelDiagnostics;
}

/** variant_comparison.json (Plan C). Null when the file has not been built yet. */
export function getVariantComparison(): VariantComparison | null {
  const filePath = path.join(process.cwd(), 'public', 'data', 'variant_comparison.json');
  if (!fs.existsSync(filePath)) return null;
  return JSON.parse(fs.readFileSync(filePath, 'utf-8')) as VariantComparison;
}

/** Per-game weekly matchup slates: see build_matchups_dataset.R and lib/matchupTypes.ts. */
export function getMatchupsData(): MatchupsDataset {
  const filePath = path.join(process.cwd(), 'public', 'data', 'matchups_slates.json');
  const fileContent = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(fileContent) as MatchupsDataset;
}

/** Visual media index (export_visual_media_index.R): the single source for the Gallery page. */
export function getVisualMediaIndex(): VisualMediaIndexEntry[] {
  const filePath = path.join(process.cwd(), 'public', 'data', 'visual_media_index.json');
  const fileContent = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(fileContent) as VisualMediaIndexEntry[];
}

/**
 * Derive actual team W-L, pointsFor, and pointsAgainst from completed games in
 * matchups_slates.json. Skips pending games or rows lacking finite scores.
 */
export function deriveActualTeamRecords(
  matchups: readonly MatchupGame[],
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

/** Build-time actual team records derived from matchups_slates.json. */
export function getActualTeamRecords(): Record<string, ActualTeamRecord> {
  const { matchups } = getMatchupsData();
  return deriveActualTeamRecords(matchups);
}

/** Live-model constants exported by R (export_live_params.R). The in-game companion reads sigma here, never a literal. */
export function getLiveParams(): { sigma: number; modelVersion: string; possession: import('./live/possession').PossessionParams } {
  const filePath = path.join(process.cwd(), 'public', 'data', 'live_params.json');
  const raw = JSON.parse(fs.readFileSync(filePath, 'utf-8')) as {
    model_version?: unknown;
    win_probability?: { margin_sigma?: unknown; points_per_possession?: unknown; offensive_rebound_rate?: unknown };
  };
  const wp = raw.win_probability;
  const sigma = wp?.margin_sigma;
  if (typeof sigma !== 'number' || !Number.isFinite(sigma) || sigma <= 0) {
    throw new Error('live_params.json: win_probability.margin_sigma must be a positive number');
  }
  const ppp = wp?.points_per_possession;
  const oreb = wp?.offensive_rebound_rate;
  if (typeof ppp !== 'number' || !Number.isFinite(ppp) || ppp <= 0) {
    throw new Error('live_params.json: win_probability.points_per_possession must be a positive number');
  }
  if (typeof oreb !== 'number' || !Number.isFinite(oreb) || oreb < 0 || oreb > 1) {
    throw new Error('live_params.json: win_probability.offensive_rebound_rate must be in [0, 1]');
  }
  return { sigma, modelVersion: String(raw.model_version ?? ''), possession: { pointsPerPossession: ppp, offensiveReboundRate: oreb } };
}

/**
 * Season totals for the live companion's "Hot & cold" tab, keyed by ESPN athlete id
 * (player_leaders.json season_totals is columnar). Only the listed teams (our codes) are kept.
 */
export function getSeasonPlayerLines(teams: readonly string[]): Record<string, import('./live/hotCold').SeasonLine> {
  const filePath = path.join(process.cwd(), 'public', 'data', 'player_leaders.json');
  const raw = JSON.parse(fs.readFileSync(filePath, 'utf-8')) as {
    season_totals?: { players?: Record<string, unknown[]> };
  };
  const cols = raw.season_totals?.players;
  const need = ['player_id', 'team', 'games', 'min', 'pts', 'fga', 'fta', 'fg3m', 'fg3a'] as const;
  if (!cols || need.some((k) => !Array.isArray(cols[k]))) return {};
  const keep = new Set(teams);
  const num = (k: (typeof need)[number], i: number) => {
    const v = Number(cols[k][i]);
    return Number.isFinite(v) ? v : 0;
  };
  const out: Record<string, import('./live/hotCold').SeasonLine> = {};
  cols.player_id.forEach((id, i) => {
    if (!keep.has(String(cols.team[i]))) return;
    out[String(id)] = { games: num('games', i), min: num('min', i), pts: num('pts', i), fga: num('fga', i), fta: num('fta', i), fg3m: num('fg3m', i), fg3a: num('fg3a', i) };
  });
  return out;
}
