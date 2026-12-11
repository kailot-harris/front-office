/**
 * The in-game win probability's fit and held-out validation (front-office#401), written by
 * tools/derive_live_wp.R to public/data/live_wp_validation.json and shown on the methodology
 * page. A file that is missing or malformed gives null: the page then shows no numbers.
 */
import fs from 'node:fs';
import path from 'node:path';

export interface CalibrationBin {
  bin: string;
  n: number;
  mean_predicted?: number;
  observed?: number;
}

export interface LiveWpValidation {
  training_seasons: number[];
  holdout_seasons: number[];
  settings: {
    regulation_minutes: number;
    quarter_minutes: number;
    overtime_minutes: number;
    home_edge_points: number;
    home_edge_fitted: number;
    home_edge_fitted_se: number;
    home_edge_games: number;
    margin_sigma: number;
    margin_sigma_fitted: number;
    points_per_possession: number;
    offensive_rebound_rate: number;
  };
  holdout: {
    games: number;
    moments: number;
    brier: { live: number; score_only: number; pregame: number };
    log_loss: { live: number; score_only: number; pregame: number };
    brier_gain_ci95: [number, number];
    by_quarter: Record<string, { n: number; brier_live: number; brier_pregame: number }>;
    calibration: CalibrationBin[];
    calibration_mean_abs_gap: number;
  };
}

const isNum = (v: unknown): v is number => typeof v === 'number' && Number.isFinite(v);
const allNum = (o: unknown, keys: string[]): boolean =>
  !!o && typeof o === 'object' && keys.every((k) => isNum((o as Record<string, unknown>)[k]));

/** The validation payload, or null when any number the page shows is missing. */
export function parseLiveWpValidation(raw: unknown): LiveWpValidation | null {
  if (!raw || typeof raw !== 'object') return null;
  const r = raw as Record<string, unknown>;
  const s = r.settings;
  const h = r.holdout as Record<string, unknown> | undefined;
  if (!Array.isArray(r.training_seasons) || !Array.isArray(r.holdout_seasons) || !r.holdout_seasons.every(isNum)) return null;
  if (!allNum(s, ['regulation_minutes', 'quarter_minutes', 'overtime_minutes', 'home_edge_points', 'home_edge_fitted', 'home_edge_fitted_se', 'home_edge_games', 'margin_sigma', 'margin_sigma_fitted', 'points_per_possession', 'offensive_rebound_rate'])) return null;
  if (!h || !allNum(h, ['games', 'moments', 'calibration_mean_abs_gap'])) return null;
  const trio = ['live', 'score_only', 'pregame'];
  if (!allNum(h.brier, trio) || !allNum(h.log_loss, trio)) return null;
  const ci = h.brier_gain_ci95;
  if (!Array.isArray(ci) || ci.length !== 2 || !ci.every(isNum)) return null;
  const q = h.by_quarter;
  if (!q || typeof q !== 'object' || !Object.values(q).every((b) => allNum(b, ['n', 'brier_live', 'brier_pregame']))) return null;
  if (!Array.isArray(h.calibration) || !h.calibration.every((b) => b && typeof b === 'object' && typeof (b as CalibrationBin).bin === 'string' && isNum((b as CalibrationBin).n))) return null;
  return raw as LiveWpValidation;
}

export function loadLiveWpValidation(dataDir = path.join(process.cwd(), 'public', 'data')): LiveWpValidation | null {
  const file = path.join(dataDir, 'live_wp_validation.json');
  if (!fs.existsSync(file)) return null;
  try {
    return parseLiveWpValidation(JSON.parse(fs.readFileSync(file, 'utf8')));
  } catch {
    return null;
  }
}
