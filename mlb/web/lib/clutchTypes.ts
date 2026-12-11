// ==============================================================================
// web/lib/clutchTypes.ts
// Type definitions for True Clutch & Leverage Index Engine (/clutch)
// ==============================================================================

import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';

export interface LeverageBreakdown {
  lowPct: number | null;      // LI < 0.85
  medPct: number | null;      // 0.85 <= LI < 1.50
  highPct: number | null;     // 1.50 <= LI < 2.50
  extremePct: number | null;  // LI >= 2.50
}

export interface SituationSplit {
  pa: number | null;
  avg: number | null;
  obp: number | null;
  slg: number | null;
  wOBA: number | null;
  ops: number | null;
}

export interface FiremanRelieverStats {
  inheritedRunners: number;
  inheritedScored: number;
  strandRatePct: number; // IRS%
  shutdowns: number | null;    // WPA > +0.06
  meltdowns: number | null;    // WPA < -0.06
  firemanIndex: number | null; // Composite fireman rating
}

export interface ClutchProfile {
  playerId: string;
  mlbamId: string;
  playerName: string;
  team: string;
  playerType: 'Batter' | 'Pitcher';
  position: string | null;
  clutchArchetype: string;
  
  // Core sabermetric leverage ratings
  baseMetricLabel: string;
  baseMetricVal: number | null;    // e.g. base wOBA or base xFIP
  clutchMetricLabel: string;
  clutchMetricVal: number | null;  // e.g. high-LI wOBA or high-LI wOBA against
  deltaClutch: number | null;      // clutch - base (positive is good for batters, negative good for pitchers)
  
  clutchScore: number;      // Tango Clutch = (WPA / pLI) - WPA_base
  wpaTotal: number | null;         // Total Win Probability Added
  highLiWpa: number | null;        // WPA generated strictly in LI >= 1.50
  avgLeverageIndex: number | null; // pLI or gmLI
  
  leverageBreakdown: LeverageBreakdown;
  rispSplit: SituationSplit;
  firemanStats?: FiremanRelieverStats;
  // ZS-1 percentile / z-score fields (front-office#385). No clutch stat has a
  // split-half curve yet (front-office#335), so all are null (pending_335). A
  // profile carries only the fields of its own player type; the strand-rate
  // fields only when it has inherited runners.
  baseWobaPercentileLeague?: number | null;
  baseWobaZLeague?: number | null;
  baseWobaPercentilePosition?: number | null;
  baseWobaZPosition?: number | null;
  highLeverageWobaPercentileLeague?: number | null;
  highLeverageWobaZLeague?: number | null;
  highLeverageWobaPercentilePosition?: number | null;
  highLeverageWobaZPosition?: number | null;
  highLeverageWobaChangePercentileLeague?: number | null;
  highLeverageWobaChangeZLeague?: number | null;
  highLeverageWobaChangePercentilePosition?: number | null;
  highLeverageWobaChangeZPosition?: number | null;
  baseWobaAgainstPercentileLeague?: number | null;
  baseWobaAgainstZLeague?: number | null;
  baseWobaAgainstPercentilePosition?: number | null;
  baseWobaAgainstZPosition?: number | null;
  highLeverageWobaAgainstPercentileLeague?: number | null;
  highLeverageWobaAgainstZLeague?: number | null;
  highLeverageWobaAgainstPercentilePosition?: number | null;
  highLeverageWobaAgainstZPosition?: number | null;
  highLeverageWobaAgainstChangePercentileLeague?: number | null;
  highLeverageWobaAgainstChangeZLeague?: number | null;
  highLeverageWobaAgainstChangePercentilePosition?: number | null;
  highLeverageWobaAgainstChangeZPosition?: number | null;
  rispSplitAvgPercentileLeague?: number | null;
  rispSplitAvgZLeague?: number | null;
  rispSplitAvgPercentilePosition?: number | null;
  rispSplitAvgZPosition?: number | null;
  rispSplitObpPercentileLeague?: number | null;
  rispSplitObpZLeague?: number | null;
  rispSplitObpPercentilePosition?: number | null;
  rispSplitObpZPosition?: number | null;
  rispSplitSlgPercentileLeague?: number | null;
  rispSplitSlgZLeague?: number | null;
  rispSplitSlgPercentilePosition?: number | null;
  rispSplitSlgZPosition?: number | null;
  rispSplitWobaPercentileLeague?: number | null;
  rispSplitWobaZLeague?: number | null;
  rispSplitWobaPercentilePosition?: number | null;
  rispSplitWobaZPosition?: number | null;
  rispSplitOpsPercentileLeague?: number | null;
  rispSplitOpsZLeague?: number | null;
  rispSplitOpsPercentilePosition?: number | null;
  rispSplitOpsZPosition?: number | null;
  firemanStatsStrandRatePctPercentileLeague?: number | null;
  firemanStatsStrandRatePctZLeague?: number | null;
  firemanStatsStrandRatePctPercentilePosition?: number | null;
  firemanStatsStrandRatePctZPosition?: number | null;
}

export interface ClutchCatalog {
  generated_at: string;
  updatedAt: string;
  projectionsSnapshot?: {
    season: number;
    as_of_date: string | null;
  };
  totalProfiles: number;
  clutchLeaderBatters: string[];
  clutchLeaderPitchers: string[];
  /** ZS-1 block (front-office#385); every stat pending_335 for now. */
  standard_scores?: StandardScoresBlock;
  profiles: ClutchProfile[];
}
