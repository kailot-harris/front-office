/**
 * Freshness and source line for data pages (front-office#267, rubric D4).
 *
 * Every page that renders a JSON payload shows "Updated <date> · Source: <source>"
 * directly under its h1, with the date taken from the payload's own `generated_at`
 * (never the build time). A payload with no `generated_at` shows no line at all.
 */

import { formatUpdatedStamp } from '@/components/fo-shared/freshness';

/** Data sources, as the R builders that write each payload actually fetch them. */
export const DATA_SOURCES = {
  /** nflreadr::load_schedules / load_pbp / load_player_stats (nflverse). */
  nflverse: 'nflverse',
  /** nflreadr::load_pbp + load_nextgen_stats (build_player_dna_dataset.R). */
  nflverseNgs: 'nflverse play-by-play; NFL NextGenStats via nflverse',
  /**
   * nflreadr::load_pbp + load_ftn_charting + load_schedules (build_coaching_dataset.R).
   * "FTN Data via nflverse" is the credit the FTN licence asks for; keep it word for word.
   */
  nflverseFtn: 'nflverse play-by-play; FTN Data via nflverse',
  /**
   * nflreadr::load_pfr_advstats and load_snap_counts: tables Pro Football Reference compiles and
   * nflverse republishes (NFL_analytics#450).
   */
  pfr: 'Pro Football Reference via nflverse',
  /** /players: league leaders (build_player_leaders.R) above the quarterback table. */
  players: 'nflverse (play-by-play, player stats); Pro Football Reference via nflverse (advanced stats, snap counts)',
  /** /defense: leader cards, coverage (build_coverage_defenders.R) and team defense. */
  defense: 'nflverse (play-by-play, player stats); Pro Football Reference via nflverse (charting, snap counts)',
  /** /gallery: every chart is drawn from nflverse tables; the rookie snap-share animation from snap counts. */
  gallery: 'nflverse; Pro Football Reference via nflverse (rookie snap share)',
  /** The live wall reads the ESPN scoreboard; its game list comes from the nflverse schedule. */
  liveWall: 'nflverse schedule, ESPN live scoreboard',
  /** nflreadr::load_contracts (OverTheCap) + load_trades + load_schedules (export_offseason.R). */
  offseason: 'OverTheCap via nflverse, nflverse schedule and trades',
} as const;

/**
 * Reader-facing credit for each nflreadr loader a leader card can name in its `source`
 * (player_leaders.json writes the loader calls joined by " + ", e.g.
 * `nflreadr::load_pfr_advstats(stat_type = "rush") + load_pbp()`).
 */
const LEADER_LOADER_CREDITS: ReadonlyArray<readonly [RegExp, string]> = [
  [/load_pfr_advstats\(/, DATA_SOURCES.pfr],
  [/load_player_stats\(/, 'nflverse player stats'],
  [/load_pbp\(/, 'nflverse play-by-play'],
  // Snap counts (games played, defensive snaps) are compiled by Pro Football Reference.
  [/load_snap_counts\(/, DATA_SOURCES.pfr],
  // Licence credit strings; keep them word for word.
  [/load_ftn_charting\(/, 'FTN Data via nflverse'],
  [/load_nextgen_stats\(/, 'NFL NextGenStats via nflverse'],
];

/**
 * The credits behind one card's published `source`, in the order the source names them, each once.
 * The source is read part by part (parts are joined by " + "): a part naming a known loader becomes
 * its credit, and any other part is kept exactly as published, so no part is ever dropped. An
 * empty, blank or missing source has no parts.
 */
export function leaderSourceParts(source: string | null | undefined): string[] {
  if (typeof source !== 'string') return [];
  const parts = source
    .split(/\s*\+\s*/)
    .map((part) => part.trim())
    .filter((part) => part.length > 0)
    .map((part) => LEADER_LOADER_CREDITS.find(([re]) => re.test(part))?.[1] ?? part);
  return Array.from(new Set(parts));
}

/** "Pro Football Reference via nflverse; nflverse play-by-play" for one card's `source`. */
export function leaderCardSource(source: string | null | undefined): string {
  return leaderSourceParts(source).join('; ');
}

/** The credits behind several cards' sources, each once, in first-seen order. */
export function uniqueSourceParts(sources: ReadonlyArray<string | null | undefined>): string[] {
  return Array.from(new Set(sources.flatMap(leaderSourceParts)));
}

const asIso = (v: unknown): string | null => (typeof v === 'string' && v.length > 0 ? v : null);

function stampOf(item: unknown): string | null {
  if (!item || typeof item !== 'object' || Array.isArray(item)) return null;
  const o = item as Record<string, unknown>;
  // A few payloads (player_dna_profiles.json) spell the same field in camelCase.
  return asIso(o.generated_at) ?? asIso(o.generatedAt);
}

/**
 * The payload's `generated_at`. For an array payload (one row per team or player),
 * the latest row stamp. Several payloads together: the latest of them. Null when none has one.
 */
export function generatedAtOf(...payloads: unknown[]): string | null {
  let best: { iso: string; t: number } | null = null;
  for (const p of payloads) {
    const stamps = Array.isArray(p) ? p.map(stampOf) : [stampOf(p)];
    for (const iso of stamps) {
      if (!iso) continue;
      const t = Date.parse(iso);
      if (Number.isNaN(t)) continue;
      if (!best || t > best.t) best = { iso, t };
    }
  }
  return best?.iso ?? null;
}

/**
 * "2026-12-08" (the UTC date) from an ISO timestamp; null when it does not parse. Date only, the
 * same as the shared freshness line (owner, 2026-12-11).
 */
export function formatUpdated(iso: string | null | undefined): string | null {
  return formatUpdatedStamp(iso);
}
