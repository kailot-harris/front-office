/**
 * Which figures the team report may name as standing out (NBA_analytics#710).
 * A figure needs a published split-half reliability of at least 0.7; the owner
 * approved these two, in this order. Ties in the standouts follow this order.
 * The reliability values record what was approved; no code reads them. The corner-three
 * figure differs a little by team, and its published tier decides whether it is ordered.
 */
export const STANDOUT_FIGURES = [
  // docs/research/team_reliability_study.md: offensive rating.
  { key: 'ortg', reliability: 0.7104 },
  // team_shot_defence corner-three share agreement r; docs/research/arena_effect_study.md.
  { key: 'corner3_share', reliability: 0.8122 },
] as const;

/** A standout is in the highest or lowest this many places. */
export const STANDOUT_DEPTH = 3;
/** Most standouts printed. */
export const STANDOUT_MAX = 3;
