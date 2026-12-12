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
  nflverseNgs: 'nflverse (play-by-play, Next Gen Stats)',
  /** nflreadr::load_pbp + load_ftn_charting + load_schedules (build_coaching_dataset.R). */
  nflverseFtn: 'nflverse (play-by-play, FTN charting)',
  /** The live wall reads the ESPN scoreboard; its game list comes from the nflverse schedule. */
  liveWall: 'nflverse schedule, ESPN live scoreboard',
  /** nflreadr::load_contracts (OverTheCap) + load_trades + load_schedules (export_offseason.R). */
  offseason: 'OverTheCap via nflverse, nflverse schedule and trades',
} as const;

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
