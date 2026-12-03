/**
 * Minimum clutch field-goal attempts for a player to get clutch rates, a USCI
 * rank and an archetype (NBA#90). Must equal MIN_CLUTCH_FGA in
 * build_clutch_dataset.R. 20 is the default; the value is the owner's to tune.
 */
export const CLUTCH_MIN_FGA = 20;
export const CLUTCH_DEF_MIN_GAMES_FLOOR = 5;
export const CLUTCH_DEF_SEASON_SHARE = 0.15;

export type ConfidenceLevel = 90 | 95 | 99;

const CI_Z_SCORES: Record<ConfidenceLevel, number> = {
  90: 1.644854,
  95: 1.959964,
  99: 2.575829,
};

export interface ClutchDwpaLens {
  est: number | null;
  se: number | null;
  ciLow: number | null;
  ciHigh: number | null;
}

export function computeClutchCiBounds(
  lens: ClutchDwpaLens | null | undefined,
  level: ConfidenceLevel = 95
): { est: number; moe: number; low: number; high: number } | null {
  if (!lens || lens.est == null || lens.se == null) return null;
  if (level === 95 && lens.ciLow != null && lens.ciHigh != null) {
    const moe = Number(((lens.ciHigh - lens.ciLow) / 2).toFixed(2));
    return { est: lens.est, moe, low: lens.ciLow, high: lens.ciHigh };
  }
  const z = CI_Z_SCORES[level];
  const moe = Number((z * lens.se).toFixed(2));
  return {
    est: lens.est,
    moe,
    low: Number((lens.est - moe).toFixed(2)),
    high: Number((lens.est + moe).toFixed(2)),
  };
}

/**
 * Season the clutch play-by-play covers. build_clutch_dataset.R reads
 * cache/nba_pbp_cache.rds (else cache/nba_pbp_2026.rds); both hold the 2025-26
 * season (games 2025-10-21 to 2026-06-13: regular season, play-in and playoffs).
 */
export const CLUTCH_DATA_SEASON = '2025-2026';
export interface ShotZoneStats {
  fga: number;
  fgm: number;
  pct: number;
}

export interface ClutchShotBreakdown {
  totalClutchFga: number;
  rim: ShotZoneStats;
  mid: ShotZoneStats;
  three: ShotZoneStats;
}

export interface ClutchProfile {
  playerId: string;
  playerName: string;
  team: string;
  position: string;
  /** Clutch field-goal attempts (the sample behind every clutch rate). */
  clutchFga: number;
  /** Clutch games played (used for defensive c-dWPA qualification). */
  clutchGames?: number;
  /** true when clutchFga >= CLUTCH_MIN_FGA. */
  qualified: boolean;
  /** true when clutchGames >= minDefGames. */
  qualifiedDef?: boolean;
  /** USCI rank among qualified players (1 = highest); null when not qualified. */
  clutchRank: number | null;
  /** null when the player is under CLUTCH_MIN_FGA. */
  clutchArchetype: string | null;
  clutchMpg: number | null;
  clutchUsgPct: number | null;
  clutchTsPct: number | null;
  baseTsPct: number | null;
  tsDelta: number | null;
  usciScore: number | null; // Unassisted Shot Creation Index
  unassistedFgmPct: number | null;
  clutchPpp: number | null;
  tovFragility: number | null; // Delta TOV% under pressure
  cDwpa: number | null; // Backward-compatible Hybrid c-dWPA point estimate (%)
  cDwpaEvent?: ClutchDwpaLens;
  cDwpaOnCourt?: ClutchDwpaLens;
  cDwpaHybrid?: ClutchDwpaLens;
  shotBreakdown: ClutchShotBreakdown;
}
