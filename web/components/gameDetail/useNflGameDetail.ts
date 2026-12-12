'use client';

/**
 * Fetch-on-open for one NFL game. A completed game loads games/<id>.json; an
 * upcoming game loads week_attribution/<season>_<week>.json and builds a detail
 * payload from the matchup plus that game's attribution entry. `envelopeSource`
 * is the envelope's `source` (ends in `_preliminary` for a same-night box score).
 */
import { useEffect, useState } from 'react';
import { BASE_PATH } from '@/lib/basePath';
import type {
  GameDetailEnvelope,
  GameExplainabilityPayload,
  NflGameDetailPayload,
  WeeklyAttributionDataset,
} from '@/lib/gameDetailTypes';
import type { MatchupGame } from '@/lib/types';
import { unwrapEnvelope } from './utils';

/** A top-level string field of a fetched JSON file, else null. */
function stringField(raw: unknown, key: string): string | null {
  const v = raw && typeof raw === 'object' ? (raw as Record<string, unknown>)[key] : null;
  return typeof v === 'string' ? v : null;
}

export interface NflGameDetailState {
  detail: NflGameDetailPayload | null;
  envelopeSource: string | null;
  /** The fetched file's generated_at (games/<id>.json or week_attribution/<season>_<week>.json). */
  generatedAt: string | null;
  loading: boolean;
  fetchError: string | null;
}

export function useNflGameDetail(matchup: MatchupGame | null): NflGameDetailState {
  const [detail, setDetail] = useState<NflGameDetailPayload | null>(null);
  const [envelopeSource, setEnvelopeSource] = useState<string | null>(null);
  const [generatedAt, setGeneratedAt] = useState<string | null>(null);
  const [loading, setLoading] = useState<boolean>(false);
  const [fetchError, setFetchError] = useState<string | null>(null);
  const gameId = matchup?.game_id ?? null;

  // Fetch game detail payload
  useEffect(() => {
    if (!gameId || !matchup) {
      setDetail(null);
      setEnvelopeSource(null);
      setGeneratedAt(null);
      setLoading(false);
      setFetchError(null);
      return;
    }

    let cancelled = false;
    setLoading(true);
    setFetchError(null);
    setEnvelopeSource(null);
    setGeneratedAt(null);

    const fetchDetail = async () => {
      try {
        if (matchup.is_completed) {
          const res = await fetch(`${BASE_PATH}/data/games/${gameId}.json`);
          if (!res.ok) {
            throw new Error(`HTTP ${res.status}`);
          }
          const raw = await res.json();
          const payload = unwrapEnvelope(raw);
          const rawSource =
            raw && typeof raw === 'object' && typeof (raw as GameDetailEnvelope).source === 'string'
              ? (raw as GameDetailEnvelope).source ?? null
              : null;
          if (!cancelled) {
            setDetail(payload);
            setEnvelopeSource(rawSource);
            setGeneratedAt(stringField(raw, 'generated_at'));
            setLoading(false);
          }
        } else {
          const season = matchup.season ?? 2026;
          const week = matchup.week;
          const res = await fetch(`${BASE_PATH}/data/week_attribution/${season}_${week}.json`);
          if (!res.ok) {
            throw new Error(`HTTP ${res.status}`);
          }
          const raw: WeeklyAttributionDataset = await res.json();
          const explainData: GameExplainabilityPayload | null =
            raw && Array.isArray(raw.games)
              ? raw.games.find((g: GameExplainabilityPayload) => g.game_id === gameId) ?? null
              : null;

          const synthesizedPayload: NflGameDetailPayload = {
            game_id: matchup.game_id,
            season: matchup.season,
            season_label: `${matchup.season}-${matchup.season + 1}`,
            week: matchup.week,
            week_label: `Week ${matchup.week}`,
            gameday: matchup.gameday,
            weekday: matchup.weekday ?? 'TBD',
            gametime: matchup.gametime ?? 'TBD',
            is_completed: false,
            has_box_score: false,
            away_team: {
              teamAbbr: matchup.away_team,
              teamName: matchup.away_team_name,
              score: null,
              is_winner: null,
            },
            home_team: {
              teamAbbr: matchup.home_team,
              teamName: matchup.home_team_name,
              score: null,
              is_winner: null,
            },
            forecast: {
              projected_margin: explainData?.predicted_margin ?? matchup.projected_margin ?? null,
              home_win_prob: explainData?.predicted_home_win_prob ?? matchup.home_win_prob ?? null,
              away_win_prob:
                explainData?.predicted_home_win_prob != null
                  ? 1 - explainData.predicted_home_win_prob
                  : matchup.away_win_prob ?? null,
              home_power_rating: matchup.home_power_rating ?? null,
              away_power_rating: matchup.away_power_rating ?? null,
              prediction_correct: null,
            },
            efficiency_factors: null,
            team_stats: null,
            leaders: null,
            box_score: null,
            injury_designations: null,
            explainability: explainData,
          };

          if (!cancelled) {
            setDetail(synthesizedPayload);
            setGeneratedAt(stringField(raw, 'generated_at'));
            setLoading(false);
          }
        }
      } catch (err: unknown) {
        if (!cancelled) {
          const msg = err instanceof Error ? err.message : 'Failed to load';
          setFetchError(msg);
          setDetail(null);
          setEnvelopeSource(null);
          setLoading(false);
        }
      }
    };

    fetchDetail();

    return () => {
      cancelled = true;
    };
  }, [gameId, matchup]);

  return { detail, envelopeSource, generatedAt, loading, fetchError };
}
