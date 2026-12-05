/**
 * League summary grid (NBA_analytics#294, Phase 2): client-safe helpers for the
 * 3x3 cell order, shared `?min=` URL state, direction cues, symmetric style axis,
 * and team links. No fs here; league_estimates.json is read at build time by
 * lib/rotationsData.ts and passed down.
 */
import type {
  RotationLeagueEstimateRow,
  RotationLeagueEstimatesFile,
  RotationLeagueEstimatesOption,
  RotationLeagueStatBucket,
  RotationStatKey,
} from '@/lib/types';
import { ROTATION_STAT_META, rotationTeamSlug } from '@/lib/rotationsConfig';
import { NBA_TEAMS_METADATA } from '@/lib/teams';

export const ROTATION_LEAGUE_ESTIMATES_MISSING_MESSAGE =
  'League-wide pairing estimates have not been published yet.';

/** Number of ranked pairings shown per cell before the collapsible drawer. */
export const LEAGUE_GRID_DEFAULT_VISIBLE = 4;

export const LEAGUE_IMPACT_STATS: readonly RotationStatKey[] = [
  'net_rating',
  'off_rating',
  'def_rating',
  'ts_pct',
  'tov_rate',
  'oreb_rate',
  'dreb_rate',
  'opp_efg_pct',
];

export const LEAGUE_STYLE_STATS: readonly RotationStatKey[] = [
  'ast_rate',
  'shot_mix',
  'usage',
];

export type LeagueGridCell =
  | { kind: 'impact'; stat: RotationStatKey; mobileOrder: number; orderClass: string }
  | { kind: 'style'; stat: 'style'; mobileOrder: number; orderClass: string };

/**
 * 3x3 desktop grid cells in DOM order (`lg:grid-cols-3`, `lg:order-none`).
 * On narrow screens (`grid-cols-1`), `orderClass` places Style shifters right
 * after net_rating, off_rating, and def_rating.
 */
export const LEAGUE_GRID_CELLS: readonly LeagueGridCell[] = [
  { kind: 'impact', stat: 'net_rating', mobileOrder: 1, orderClass: 'order-1 lg:order-none' },
  { kind: 'impact', stat: 'off_rating', mobileOrder: 2, orderClass: 'order-2 lg:order-none' },
  { kind: 'impact', stat: 'def_rating', mobileOrder: 3, orderClass: 'order-3 lg:order-none' },
  { kind: 'impact', stat: 'ts_pct', mobileOrder: 5, orderClass: 'order-5 lg:order-none' },
  { kind: 'style', stat: 'style', mobileOrder: 4, orderClass: 'order-4 lg:order-none' },
  { kind: 'impact', stat: 'tov_rate', mobileOrder: 6, orderClass: 'order-6 lg:order-none' },
  { kind: 'impact', stat: 'oreb_rate', mobileOrder: 7, orderClass: 'order-7 lg:order-none' },
  { kind: 'impact', stat: 'dreb_rate', mobileOrder: 8, orderClass: 'order-8 lg:order-none' },
  { kind: 'impact', stat: 'opp_efg_pct', mobileOrder: 9, orderClass: 'order-9 lg:order-none' },
];

type ParamsLike = { get(name: string): string | null } | null | undefined;

/** Parse `?min=` against the file's options, falling back to `minutes_default`. */
export function parseLeagueMin(
  params: ParamsLike,
  file: Pick<RotationLeagueEstimatesFile, 'minutes_default' | 'minutes_options'>,
): number {
  const raw = params ? params.get('min') : null;
  const min = raw !== null && /^\d+$/.test(raw) ? Number(raw) : NaN;
  return file.minutes_options.includes(min) ? min : file.minutes_default;
}

/**
 * Build the query string for `min`, preserving other parameters and omitting
 * `min` when it equals `file.minutes_default`.
 */
export function leagueGridQuery(
  current: string,
  min: number,
  file: Pick<RotationLeagueEstimatesFile, 'minutes_default'>,
): string {
  const q = new URLSearchParams(current.startsWith('?') ? current.slice(1) : current);
  if (min === file.minutes_default) {
    q.delete('min');
  } else {
    q.set('min', String(min));
  }
  return q.toString().replace(/%2C/gi, ',');
}

export function leagueOption(
  file: RotationLeagueEstimatesFile,
  min: number,
): RotationLeagueEstimatesOption | null {
  return file.options.find((o) => o.min_minutes === min) ?? null;
}

/** Up to `topN` qualifying (`clear_of_zero`) rows from a bucket; never pads. */
export function leagueBucketRows(
  bucket: RotationLeagueStatBucket | undefined,
  topN: number,
): RotationLeagueEstimateRow[] {
  if (!bucket) return [];
  return bucket.rows.filter((r) => r.clear_of_zero).slice(0, topN);
}

export type ImpactDirection = 'beneficial' | 'detrimental' | 'neutral';

/**
 * Direction cue for an estimate: Impact stats flip when `better === 'lower'`
 * (`def_rating`, `tov_rate`, `opp_efg_pct`); Style stats (`better === null`)
 * are always neutral.
 */
export function impactDirection(stat: RotationStatKey, adjusted: number): ImpactDirection {
  const better = ROTATION_STAT_META[stat].better;
  if (better === null || adjusted === 0) return 'neutral';
  if (better === 'lower') return adjusted < 0 ? 'beneficial' : 'detrimental';
  return adjusted > 0 ? 'beneficial' : 'detrimental';
}

/** Root-relative link to `/rotations/<team>?stat=<key>&min=<option>` (next/link adds basePath). */
export function leagueRowHref(team: string, stat: RotationStatKey, min: number): string {
  return `/rotations/${rotationTeamSlug(team)}?stat=${stat}&min=${min}`;
}

/** Partial/empty state text when fewer than `topN` pairings clear zero. */
export function leagueClearCountMessage(
  totalClear: number,
  topN: number,
  min: number,
): string | null {
  if (totalClear <= 0) return `No pairings clear zero at ${min} minutes`;
  if (totalClear < topN) {
    return `Only ${totalClear} ${totalClear === 1 ? 'pairing clears' : 'pairings clear'} zero at ${min} minutes`;
  }
  return null;
}

/** Symmetric axis `[-maxAbs, +maxAbs]` centered at zero for Style shifters rows. */
export function symmetricStyleAxis(
  rows: readonly Pick<RotationLeagueEstimateRow, 'adjusted' | 'interval_low' | 'interval_high'>[],
): { lo: number; hi: number } {
  let maxAbs = 0;
  for (const r of rows) {
    maxAbs = Math.max(
      maxAbs,
      Math.abs(r.interval_low),
      Math.abs(r.interval_high),
      Math.abs(r.adjusted),
    );
  }
  if (maxAbs === 0) return { lo: -1, hi: 1 };
  const bound = maxAbs * 1.05;
  return { lo: -bound, hi: bound };
}

/** Contrast-safe team color for neutral Style shifters markers on dark surfaces. */
export function leagueTeamColor(team: string): string {
  const meta = NBA_TEAMS_METADATA[team.toUpperCase()];
  return meta?.colors.onDark ?? meta?.colors.primary ?? '#94a3b8';
}

export function capitaliseStatName(stat: RotationStatKey): string {
  const name = ROTATION_STAT_META[stat].name;
  return name.charAt(0).toUpperCase() + name.slice(1);
}

/**
 * Fallback formatter for a single player name when no collision table is
 * available: first initial + last name (keeping suffixes like "Jr.").
 */
export function formatShortPlayerName(fullName: string): string {
  const trimmed = fullName.trim();
  if (!trimmed) return '';
  const parts = trimmed.split(/\s+/);
  if (parts.length < 2) return trimmed;
  const first = parts[0];
  const last = parts.slice(1).join(' ');
  if (first.length <= 1) return `${first} ${last}`;
  const prefix = first.slice(0, 1);
  return prefix.endsWith('.') ? `${prefix} ${last}` : `${prefix}. ${last}`;
}

/**
 * Build a map from player ID to the shortest uniquely identifiable name:
 * `F. Last` by default, extending the first-name prefix one letter at a time
 * whenever multiple distinct players share the same `(first initial, last name)`
 * combination (e.g., `Do. Mitchell` / `Da. Mitchell`, `Mil. Bridges` / `Mik. Bridges`).
 * If the full first name is needed (e.g., `Ty` vs `Tyler`), omits the period.
 */
export function buildUniquePlayerShortNames(
  players: Iterable<{ id: string; name: string }>,
): Map<string, string> {
  const unique = new Map<string, { id: string; first: string; last: string; raw: string }>();
  for (const p of players) {
    if (unique.has(p.id)) continue;
    const trimmed = p.name.trim();
    if (!trimmed) continue;
    const parts = trimmed.split(/\s+/);
    if (parts.length < 2) {
      unique.set(p.id, { id: p.id, first: trimmed, last: '', raw: trimmed });
    } else {
      unique.set(p.id, {
        id: p.id,
        first: parts[0],
        last: parts.slice(1).join(' '),
        raw: trimmed,
      });
    }
  }

  const groups = new Map<string, Array<{ id: string; first: string; last: string; raw: string }>>();
  const result = new Map<string, string>();

  for (const entry of unique.values()) {
    if (!entry.last) {
      result.set(entry.id, entry.raw);
      continue;
    }
    const key = `${entry.first.slice(0, 1).toLowerCase()}|${entry.last.toLowerCase()}`;
    const list = groups.get(key);
    if (list) list.push(entry);
    else groups.set(key, [entry]);
  }

  for (const group of groups.values()) {
    for (const p of group) {
      let len = 1;
      if (group.length > 1) {
        while (len < p.first.length) {
          const pPrefix = p.first.slice(0, len).toLowerCase();
          const collides = group.some(
            (q) => q.id !== p.id && q.first.slice(0, len).toLowerCase() === pPrefix,
          );
          if (!collides) break;
          len += 1;
        }
      }
      if (len >= p.first.length) {
        result.set(p.id, `${p.first} ${p.last}`);
      } else {
        const prefix = p.first.slice(0, len);
        result.set(p.id, prefix.endsWith('.') ? `${prefix} ${p.last}` : `${prefix}. ${p.last}`);
      }
    }
  }

  return result;
}

/** Collect every player across all options & stats in `league_estimates.json` for stable short names. */
export function buildLeaguePlayerShortNames(
  file: Pick<RotationLeagueEstimatesFile, 'options'>,
): Map<string, string> {
  const players: Array<{ id: string; name: string }> = [];
  for (const opt of file.options) {
    for (const bucket of Object.values(opt.stats)) {
      if (!bucket) continue;
      for (const row of bucket.rows) {
        players.push({ id: row.player_a_id, name: row.player_a_name });
        players.push({ id: row.player_b_id, name: row.player_b_name });
      }
    }
  }
  return buildUniquePlayerShortNames(players);
}
