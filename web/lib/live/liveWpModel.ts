'use client';

/**
 * MLB's own live win-probability model for the browser (front-office#434, model #433).
 *
 * Loads public/data/live/live_wp_model.json once per page visit, only when a live game needs
 * it, and wraps it with the shared model (components/fo-shared/live/wp/mlbLiveWp.js) through
 * lib/flow/mlbFlow.js, so a card shows the same number the flow archives store for the same
 * game state. Never ESPN's or MLB's own win expectancy (front-office#419 / ADR 0002).
 */
import { useEffect, useState } from 'react';
import { BASE_PATH } from '@/lib/basePath';
import { createMlbWpModel, liveInput } from '@/lib/flow/mlbFlow.js';
import type { LiveGame } from '@/lib/live/espnAdapter';

export type MlbWpModel = ReturnType<typeof createMlbWpModel>;
export type LiveWpModelState = { status: 'idle' | 'loading' | 'unavailable' } | { status: 'ready'; model: MlbWpModel };

export const LIVE_WP_MODEL_URL = `${BASE_PATH}/data/live/live_wp_model.json`;
export const LIVE_WP_MISSING = 'Live win probability not available: an input the model needs is missing';

let cache: Promise<LiveWpModelState> | null = null;

export function loadLiveWpModel(fetchFn: typeof fetch = fetch): Promise<LiveWpModelState> {
  if (!cache) {
    cache = fetchFn(LIVE_WP_MODEL_URL)
      .then(async (res) => (res.ok ? ({ status: 'ready', model: createMlbWpModel(await res.json()) } as const) : ({ status: 'unavailable' } as const)))
      .catch(() => ({ status: 'unavailable' }) as const);
  }
  return cache;
}

/** Test hook: forget the loaded model. */
export const resetLiveWpModel = () => {
  cache = null;
};

export function useLiveWpModel(enabled: boolean): LiveWpModelState {
  const [state, setState] = useState<LiveWpModelState>({ status: 'idle' });
  useEffect(() => {
    if (!enabled) return;
    let cancelled = false;
    setState((s) => (s.status === 'ready' ? s : { status: 'loading' }));
    loadLiveWpModel().then((s) => {
      if (!cancelled) setState(s);
    });
    return () => {
      cancelled = true;
    };
  }, [enabled]);
  return state;
}

/**
 * Home win probability for a live card: the model at ESPN's inning, half, outs, runners and
 * score, tilted by the committed pre-game probability. Null when any input is missing.
 */
export function cardHomeWp(model: MlbWpModel, live: LiveGame, pregameHomeWp: number | null, postseason: boolean): number | null {
  if (pregameHomeWp == null) return null;
  const wp = model.homeWp(liveInput({ game: live, pregameHomeWp, postseason }));
  return typeof wp === 'number' && Number.isFinite(wp) ? wp : null;
}

/**
 * The committed pre-game home probability a live card may use: only the Elo model's
 * probability before first pitch (projection_source "walk_forward"), never a current-Elo
 * projection made later. Null when the row has none.
 */
export function pregameHomeWp(row: { home_win_prob: number | null; projection_source: string | null }): number | null {
  const p = row.home_win_prob;
  if (row.projection_source !== 'walk_forward' || typeof p !== 'number' || !(p > 0 && p < 1)) return null;
  return p;
}
