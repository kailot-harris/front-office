/**
 * Excitement index, ported from the NBA board (NBA_analytics#353) as part of
 * the Live wall (NFL_analytics#305) and deliberately carved out of the
 * live-companion parity ticket (#306) so it is not built twice.
 *
 * Pure function of a game's win-probability trajectory: sums absolute WP swings
 * across consecutive observations and counts 50%-line lead changes, mapping
 * total WP movement onto a 0-10 excitement score with plain-English tiers.
 *
 * Sport-agnostic on purpose: the input is a WP trajectory and nothing else, so
 * the NFL and NBA boards score the same trajectory identically.
 */

export type ExcitementTier = 'Routine' | 'Competitive' | 'Tense' | 'Thriller' | 'Instant classic';

export interface ExcitementSummary {
  /** Normalized 0.0 to 10.0 excitement score. */
  score: number;
  /** Cumulative |WP_t - WP_{t-1}| across the trajectory. */
  totalSwing: number;
  /** Number of times the 50% favorite flipped. */
  leadChanges: number;
  tier: ExcitementTier;
}

export function excitementTier(score: number): ExcitementTier {
  if (score >= 8.5) return 'Instant classic';
  if (score >= 6.5) return 'Thriller';
  if (score >= 4.5) return 'Tense';
  if (score >= 2.5) return 'Competitive';
  return 'Routine';
}

export function computeExcitementIndex(points: readonly { y: number }[]): ExcitementSummary | null {
  if (points.length < 2) return null;
  let totalSwing = 0;
  let leadChanges = 0;
  let prevSide: -1 | 0 | 1 = points[0].y > 0.5 ? 1 : points[0].y < 0.5 ? -1 : 0;

  for (let i = 1; i < points.length; i++) {
    const prev = points[i - 1].y;
    const cur = points[i].y;
    if (!Number.isFinite(prev) || !Number.isFinite(cur)) continue;
    totalSwing += Math.abs(cur - prev);
    const side: -1 | 0 | 1 = cur > 0.5 ? 1 : cur < 0.5 ? -1 : 0;
    if (side !== 0 && prevSide !== 0 && side !== prevSide) {
      leadChanges += 1;
    }
    if (side !== 0) prevSide = side;
  }

  // Scale total WP swing (a routine game sits well under 1.0, a seesaw game 3.5+) to [0, 10].
  const score = Math.min(10, Math.round(totalSwing * 25) / 10);
  return {
    score,
    totalSwing: Math.round(totalSwing * 1000) / 1000,
    leadChanges,
    tier: excitementTier(score),
  };
}
