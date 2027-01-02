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
  season?: number;
  playerId: string;
  playerName: string;
  team: string;
  position: string;
  clutchArchetype: string;
  clutchFga: number;
  clutchPoints: number | null;
  clutchFgPct: number | null;
  clutchScoringPlays: number | null;
  clutchPpp: number | null;
  // ZS-1 percentile and z fields (front-office#384). No clutch stat is
  // ranked (early read or hidden), so always null. Block:
  // clutch_leverage_metrics.standard_scores.json.
  clutchFgPctPercentileLeague?: number | null;
  clutchFgPctZLeague?: number | null;
  clutchFgPctPercentilePosition?: number | null;
  clutchFgPctZPosition?: number | null;
  clutchPppPercentileLeague?: number | null;
  clutchPppZLeague?: number | null;
  clutchPppPercentilePosition?: number | null;
  clutchPppZPosition?: number | null;
  clutchPointsPercentileLeague?: number | null;
  clutchPointsZLeague?: number | null;
  clutchPointsPercentilePosition?: number | null;
  clutchPointsZPosition?: number | null;
  provenance: string;
}
