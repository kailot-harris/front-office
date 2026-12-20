// ==============================================================================
// coachingTypes.ts
// Type definitions for WNBA Coaching Staff & Impact Analytics (Issues #145, #151)
// ==============================================================================

export interface HeadCoachInfo {
  name: string;
  tenureStart: number;
  tenureYears: number;
  registrySeason: number;
  sourceCitation: string;
  sourceVerifiedDate: string;
}

export interface CoachingMetrics {
  // 0-100 composite score. null when a part of it was not measured for this team
  // (no challenge rate): the rating is not published rather than built from fewer parts.
  coachImpactRating: number | null;
  talentExpectedWins: number;     // Wins predicted strictly from roster talent (44-game scale)
  actualProjectedWins: number;    // Model projection incorporating coaching & market
  coachingWinsAdded: number;      // Marginal win lift (delta)
  atoOffensivePpp: number;        // Points per possession on ATOs
  atoDefensivePppAllowed: number; // Opponent PPP on ATOs
  // Share of challenges overturned (0-1). null when the team has too few challenges
  // on record to give a rate; challengeAttempts still holds the real count.
  challengeSuccessRate: number | null;
  atoOffPossessions: number;      // Sample count of offensive ATO possessions
  atoDefPossessions: number;      // Sample count of defensive ATO possessions
  challengeAttempts: number;      // Sample count of coach's challenge events
}

export interface RadarPercentiles {
  atoMastery: number;
  tacticalInnovation: number;
  rotationEfficiency: number;
  inGameWpa: number | null;        // null when there is no challenge rate to rank
  playerDevelopment: number;
}

export interface CoachingStaffMetric {
  season?: number;
  teamAbbr: string;
  teamName: string;
  headCoach: HeadCoachInfo;
  metrics: CoachingMetrics;
  radarPercentiles: RadarPercentiles;
}

/** Shown wherever a coaching figure was not measured. */
export const COACHING_NO_DATA = 'no data';

/** Highest Coach Impact Rating first; staffs with no rating go last. */
export function byCoachImpactRatingDesc(a: CoachingStaffMetric, b: CoachingStaffMetric): number {
  const ra = a.metrics.coachImpactRating;
  const rb = b.metrics.coachImpactRating;
  if (ra == null && rb == null) return 0;
  if (ra == null) return 1;
  if (rb == null) return -1;
  return rb - ra;
}
