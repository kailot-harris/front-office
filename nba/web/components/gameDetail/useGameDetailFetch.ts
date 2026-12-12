'use client';

/**
 * Fetch-on-open for one game's detail file (games/<id>.json) or attribution file
 * (explainability/<id>.json), shared by GamePanel and the rotation game
 * panel. Only the requested game's file is fetched. A failed fetch or a 404 sets
 * `error`; `retry()` fetches again.
 */
import { useCallback, useEffect, useState } from 'react';
import { BASE_PATH } from '@/lib/basePath';
import type {
  GameDetailEnvelope,
  GameDetailPayload,
  GameExplainabilityEnvelope,
  GameExplainabilityPayload,
} from '@/lib/gameDetailTypes';

export type GameFetchKind = 'detail' | 'explainability' | null;

export function unwrapEnvelope(raw: unknown): GameDetailPayload {
  if (raw && typeof raw === 'object' && 'data' in raw) {
    const candidate = (raw as GameDetailEnvelope).data;
    if (candidate && typeof candidate === 'object' && 'game_id' in candidate) {
      return candidate;
    }
  }
  return raw as GameDetailPayload;
}

/**
 * Unwrap explainability/<game_id>.json (issue #147). Throws on a malformed file
 * or a file for another game, so the caller shows its error state instead of a
 * blank Attribution tab.
 */
export function unwrapExplainabilityEnvelope(raw: unknown, gameId: string): GameExplainabilityPayload {
  if (raw && typeof raw === 'object' && 'data' in raw) {
    const env = raw as GameExplainabilityEnvelope;
    if (env.game_id !== undefined && String(env.game_id) !== gameId) {
      throw new Error(`Attribution file is for game ${String(env.game_id)}, not ${gameId}.`);
    }
    const candidate = env.data;
    if (candidate && typeof candidate === 'object' && 'projection_basis' in candidate) {
      return candidate;
    }
  }
  throw new Error('Attribution file is malformed.');
}

export interface GameDetailFetchState {
  detail: GameDetailPayload | null;
  /** Envelope generated_at timestamp from the fetched file, if present. */
  generatedAt: string | null;
  /** Optional envelope provenance tag (e.g. "nightly_preliminary"), null when morning-finalized. */
  source: string | null;
  /** Keyed by game so a previous game's payload never renders under the next game. */
  explFile: { gameId: string; data: GameExplainabilityPayload } | null;
  loading: boolean;
  error: string | null;
  retry: () => void;
}

export interface GameDetailFetchOptions {
  /**
   * Log a contract violation on HTTP 404 (the matchup slate promised the file).
   * The rotation panel turns this off: a rotation game may not have a file yet.
   */
  reportMissing?: boolean;
}

export function useGameDetailFetch(
  gameId: string | null,
  fetchKind: GameFetchKind,
  { reportMissing = true }: GameDetailFetchOptions = {},
): GameDetailFetchState {
  const [detail, setDetail] = useState<GameDetailPayload | null>(null);
  const [generatedAt, setGeneratedAt] = useState<string | null>(null);
  const [source, setSource] = useState<string | null>(null);
  const [explFile, setExplFile] = useState<GameDetailFetchState['explFile']>(null);
  const [loading, setLoading] = useState<boolean>(false);
  const [error, setError] = useState<string | null>(null);
  const [retryToken, setRetryToken] = useState<number>(0);

  const retry = useCallback(() => {
    setRetryToken((prev) => prev + 1);
  }, []);

  // Reset fetched data when switching games or closing.
  useEffect(() => {
    setDetail(null);
    setGeneratedAt(null);
    setSource(null);
    setExplFile(null);
    setError(null);
  }, [gameId, fetchKind]);

  useEffect(() => {
    if (!gameId || fetchKind === null) {
      setLoading(false);
      return;
    }

    let cancelled = false;
    setLoading(true);
    setError(null);

    const load = async () => {
      try {
        if (fetchKind === 'detail') {
          const res = await fetch(`${BASE_PATH}/data/games/${gameId}.json`);
          if (!res.ok) {
            if (res.status === 404 && reportMissing) {
              console.error(
                `[GamePanel] Contract violation: HTTP 404 for game ${gameId} while has_game_detail is true.`,
              );
            }
            throw new Error(`Unable to load game detail (HTTP ${res.status}).`);
          }

          const raw: unknown = await res.json();
          const payload = unwrapEnvelope(raw);
          const genAt =
            raw && typeof raw === 'object' && 'generated_at' in raw && typeof (raw as { generated_at?: unknown }).generated_at === 'string'
              ? (raw as { generated_at: string }).generated_at
              : null;
          const src =
            raw && typeof raw === 'object' && 'source' in raw && typeof (raw as { source?: unknown }).source === 'string'
              ? (raw as { source: string }).source
              : null;
          if (!cancelled) {
            setDetail(payload);
            setGeneratedAt(genAt);
            setSource(src);
            setLoading(false);
          }
        } else {
          const res = await fetch(`${BASE_PATH}/data/explainability/${gameId}.json`);
          if (!res.ok) {
            if (res.status === 404 && reportMissing) {
              console.error(
                `[GamePanel] Contract violation: HTTP 404 for game ${gameId} while has_explainability is true.`,
              );
            }
            throw new Error(`Unable to load attribution (HTTP ${res.status}).`);
          }

          const raw: unknown = await res.json();
          const payload = unwrapExplainabilityEnvelope(raw, gameId);
          // Kept for the "Why the model said this" block's date line (front-office#320).
          const genAt = typeof (raw as { generated_at?: unknown }).generated_at === 'string'
            ? (raw as { generated_at: string }).generated_at
            : null;
          if (!cancelled) {
            setExplFile({ gameId, data: payload });
            setGeneratedAt(genAt);
            setLoading(false);
          }
        }
      } catch (err: unknown) {
        if (!cancelled) {
          const fallback =
            fetchKind === 'detail' ? 'Failed to load game detail.' : 'Failed to load attribution.';
          setError(err instanceof Error ? err.message : fallback);
          setLoading(false);
        }
      }
    };

    void load();

    return () => {
      cancelled = true;
    };
  }, [gameId, fetchKind, retryToken, reportMissing]);

  return { detail, generatedAt, source, explFile, loading, error, retry };
}
