/**
 * WNBA adapter for the shared "Why the model said this" block (front-office#321, WM-2).
 *
 * Source: data/forecast_factors.json, written by the R pipeline (forecast_factors.R) in the same
 * run as matchups_slates.json. Each entry is already in the block's shape: the terms of that
 * game's published forecast in points (home perspective), largest first, adding up to its
 * projected margin, with the published home win probability. The adapter only checks the entry
 * and passes it on; it adds, renames and drops nothing, so the block shows the pipeline's numbers.
 *
 * Only forecasts made before the game have factors (owner decision 2026-12-12): a
 * rating-differential fill-in, or a logged forecast that cannot be split into the model's terms,
 * has an entry with no factors, a `no_factors_reason` and a plain `no_factors_note`. The block
 * then shows its "No breakdown for this game." line and the panel adds the note under it.
 */
import { useEffect, useState } from 'react';
import { BASE_PATH } from './basePath';
import type { ModelReasonFactor, ModelReasons } from '@/components/fo-shared/reasonShape';

export const FORECAST_FACTORS_FILE = 'forecast_factors.json';

export interface ForecastFactorsEntry {
  game_id: string;
  game_date: string;
  generated_at: string | null;
  home_team: string;
  away_team: string;
  home_win_probability: number | null;
  unit: 'points';
  projection_basis: string | null;
  projected_margin: number | null;
  model_label?: string | null;
  factors: ModelReasonFactor[];
  no_factors_reason: string | null;
  /** One plain sentence saying why there is no breakdown, or null when there are factors. */
  no_factors_note: string | null;
}

export interface ForecastFactorsPayload {
  schema_version: number;
  season: number;
  generated_at: string;
  unit: 'points';
  margin_sigma: number;
  hca_points: number;
  games: ForecastFactorsEntry[];
}

const isNum = (x: unknown): x is number => typeof x === 'number' && Number.isFinite(x);

const isFactor = (f: unknown): f is ModelReasonFactor => {
  const x = f as ModelReasonFactor;
  return (
    !!x &&
    typeof x.key === 'string' &&
    typeof x.label === 'string' &&
    (x.favors === 'home' || x.favors === 'away') &&
    isNum(x.size) &&
    x.size > 0 &&
    typeof x.description === 'string'
  );
};

/** The block's input for one game's entry, or null when there is no entry. */
export function wnbaModelReasons(entry: ForecastFactorsEntry | null | undefined): ModelReasons | null {
  if (!entry || typeof entry.game_id !== 'string') return null;
  const factors = Array.isArray(entry.factors) ? entry.factors.filter(isFactor) : [];
  return {
    game_id: entry.game_id,
    generated_at: entry.generated_at ?? null,
    home_team: entry.home_team,
    away_team: entry.away_team,
    home_win_probability: isNum(entry.home_win_probability) ? entry.home_win_probability : null,
    unit: 'points',
    factors,
    model_label: entry.model_label ?? null,
  };
}

/** The entry for one game in a parsed payload, or null. */
export function findForecastFactors(payload: ForecastFactorsPayload | null, gameId: string): ForecastFactorsEntry | null {
  if (!payload || !Array.isArray(payload.games)) return null;
  return payload.games.find((g) => g.game_id === gameId) ?? null;
}

// One fetch per page load, shared by every panel open. A failed fetch is not kept.
let request: Promise<ForecastFactorsPayload | null> | null = null;

export function loadForecastFactors(): Promise<ForecastFactorsPayload | null> {
  if (!request) {
    const p = fetch(`${BASE_PATH}/data/${FORECAST_FACTORS_FILE}`)
      .then((res) => (res.ok ? (res.json() as Promise<ForecastFactorsPayload>) : null))
      .catch(() => null);
    p.then((v) => {
      if (v === null && request === p) request = null;
    });
    request = p;
  }
  return request;
}

/** Test hook: forget the fetched payload. */
export function clearForecastFactorsCache(): void {
  request = null;
}

export interface WnbaModelReasonsState {
  reasons: ModelReasons | null;
  /** Why there is no breakdown, when the file says (no_factors_note); null otherwise. */
  note: string | null;
}

/** The block's input for a game once the file is in: `undefined` while loading. */
export function useWnbaModelReasons(gameId: string): WnbaModelReasonsState | undefined {
  const [state, setState] = useState<({ id: string } & WnbaModelReasonsState) | null>(null);
  useEffect(() => {
    let live = true;
    loadForecastFactors().then((payload) => {
      if (!live) return;
      const entry = findForecastFactors(payload, gameId);
      const note = entry && entry.factors?.length === 0 && entry.no_factors_note ? entry.no_factors_note : null;
      setState({ id: gameId, reasons: wnbaModelReasons(entry), note });
    });
    return () => {
      live = false;
    };
  }, [gameId]);
  return state && state.id === gameId ? { reasons: state.reasons, note: state.note } : undefined;
}
