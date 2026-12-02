/**
 * Rotation analysis (NBA_analytics#294): client-safe constants shared by the
 * /rotations routes, the sidebar and the standings table. No fs here, so the
 * Sidebar (a client component) can import it. File loaders live in
 * lib/rotationsData.ts.
 */
import type { RotationStatCategory, RotationStatKey } from '@/lib/types';

/**
 * Launch flag. While false, the "Rotations" sidebar entry and the link from the
 * /teams standings table are not rendered; /rotations, /rotations/<team> and
 * /rotations/methodology still build and work by direct URL. Flip to true when
 * the pilot launches. At that point also add 'Rotations' to NAV_GROUPS in
 * lib/navOrder.ts (byte-identical in all four sport repos) and to the
 * front-office landing accordion, then move the entry into Sidebar's NAV_ITEMS.
 */
export const ROTATIONS_NAV_ENABLED = false;

/**
 * Pilot team slugs used by generateStaticParams when
 * public/data/rotations/index.json has not been published yet. Mirrors
 * ROTATION_PILOT_TEAMS in config.R (NYK, LAL); file names and URLs use lower case.
 */
export const ROTATION_PILOT_TEAM_SLUGS_FALLBACK: readonly string[] = ['nyk', 'lal'];

/**
 * Mirrors ROTATION_MAX_CARDS in config.R: cards shown per team, all Impact
 * findings (#317); fewer than this is the partial state.
 */
export const ROTATION_MAX_CARDS = 9;

/** Shown wherever a rotation file the page needs does not exist yet. */
export const ROTATION_DATA_MISSING_MESSAGE = 'Rotation data has not been published yet.';

/** Upper-case team code (as used inside files) to the lower-case URL/file slug. */
export const rotationTeamSlug = (team: string): string => team.toLowerCase();

export interface RotationStatMeta {
  /** Lower-case name used inside sentences, e.g. "defensive rating". */
  name: string;
  /** Unit of a card's adjusted, raw and interval values (docs/rotations_contract.md). */
  unit: 'points per 100 possessions' | 'percentage points';
  /**
   * Which direction is better for the team, or null where neither is (shot
   * mix, usage, assist rate). Defensive rating, turnover rate and opponent eFG%
   * are lower-is-better.
   */
  better: 'higher' | 'lower' | null;
  /**
   * Category (#317), mirroring ROTATION_STAT_CATEGORY_<STAT> in config.R:
   * 'impact' exactly when `better` is set, 'style' when it is null. Only
   * Impact stats are tested and carded; the explorer groups rows by category.
   */
  category: RotationStatCategory;
}

/** Display names, units, direction and category for the 11 rotation stats. */
export const ROTATION_STAT_META: Record<RotationStatKey, RotationStatMeta> = {
  net_rating: { name: 'net rating', unit: 'points per 100 possessions', better: 'higher', category: 'impact' },
  off_rating: { name: 'offensive rating', unit: 'points per 100 possessions', better: 'higher', category: 'impact' },
  def_rating: { name: 'defensive rating', unit: 'points per 100 possessions', better: 'lower', category: 'impact' },
  ast_rate: { name: 'assist rate', unit: 'percentage points', better: null, category: 'style' },
  ts_pct: { name: 'true shooting %', unit: 'percentage points', better: 'higher', category: 'impact' },
  shot_mix: { name: 'rim-or-three shot share', unit: 'percentage points', better: null, category: 'style' },
  tov_rate: { name: 'turnover rate', unit: 'percentage points', better: 'lower', category: 'impact' },
  oreb_rate: { name: 'offensive rebound rate', unit: 'percentage points', better: 'higher', category: 'impact' },
  dreb_rate: { name: 'defensive rebound rate', unit: 'percentage points', better: 'higher', category: 'impact' },
  usage: { name: 'usage', unit: 'percentage points', better: null, category: 'style' },
  opp_efg_pct: { name: 'opponent eFG%', unit: 'percentage points', better: 'lower', category: 'impact' },
};

/** Categories in display order, with their headings (explorer row groups, #317). */
export const ROTATION_CATEGORY_ORDER: readonly RotationStatCategory[] = ['impact', 'style'];
export const ROTATION_CATEGORY_LABEL: Record<RotationStatCategory, string> = {
  impact: 'Impact',
  style: 'Style',
};

/**
 * Explorer URL format, shared by the insight cards (W4, #301), which build it,
 * and the explorer (W3, #304), which parses it:
 *
 *   /rotations/<slug>?season=<YYYY-YY>&on=<id>,<id>[&off=<id>,<id>]#explorer
 *
 * - `<slug>` is the lower-case team code (rotationTeamSlug).
 * - `season` is a season label such as 2026-27 (a card's `explorer.season`,
 *   which equals its file's season, i.e. the current season).
 * - `on` and `off` are comma-separated ESPN player ids (digit strings); `off`
 *   is left out when empty. Commas are written literally, never as %2C; the
 *   parser accepts both because the query is decoded before it is split.
 * - `#explorer` scrolls to the explorer section.
 *
 * The path is root-relative on purpose: pass it to next/link, which adds the
 * basePath. Never put it in a plain <a href>.
 */
export interface RotationExplorerParams {
  /** Season label, or null when absent or malformed (the explorer then uses its default). */
  season: string | null;
  on: string[];
  off: string[];
}

const SEASON_LABEL_RE = /^\d{4}-\d{2}$/;
const PLAYER_ID_RE = /^\d+$/;

const cleanIds = (ids: readonly string[]): string[] => {
  const out: string[] = [];
  for (const raw of ids) {
    const id = raw.trim();
    if (PLAYER_ID_RE.test(id) && !out.includes(id)) out.push(id);
  }
  return out;
};

/** Href that opens the explorer on one split, e.g. a card's `explorer` link. */
export function rotationExplorerHref(
  team: string,
  link: { season: string; on: readonly string[]; off: readonly string[] },
): string {
  const on = cleanIds(link.on);
  const off = cleanIds(link.off).filter((id) => !on.includes(id));
  const query = [`season=${encodeURIComponent(link.season)}`, `on=${on.join(',')}`];
  if (off.length > 0) query.push(`off=${off.join(',')}`);
  return `/rotations/${rotationTeamSlug(team)}?${query.join('&')}#explorer`;
}

type SearchParamsLike =
  | { get(name: string): string | null }
  | Record<string, string | string[] | undefined>
  | string;

const readParam = (params: SearchParamsLike, name: string): string | null => {
  if (typeof params === 'string') {
    return new URLSearchParams(params.startsWith('?') ? params.slice(1) : params).get(name);
  }
  if (typeof (params as { get?: unknown }).get === 'function') {
    return (params as { get(name: string): string | null }).get(name);
  }
  const value = (params as Record<string, string | string[] | undefined>)[name];
  if (Array.isArray(value)) return value[0] ?? null;
  return value ?? null;
};

const splitIds = (value: string | null): string[] =>
  value ? cleanIds(value.split(',')) : [];

/**
 * Inverse of rotationExplorerHref's query string. Accepts URLSearchParams (or
 * next/navigation's useSearchParams()), a Next searchParams record, or a raw
 * query string. Malformed ids are dropped, duplicates removed, and an id in
 * both lists stays in `on` only.
 */
export function parseRotationExplorerParams(params: SearchParamsLike): RotationExplorerParams {
  const seasonRaw = readParam(params, 'season');
  const season = seasonRaw && SEASON_LABEL_RE.test(seasonRaw) ? seasonRaw : null;
  const on = splitIds(readParam(params, 'on'));
  const off = splitIds(readParam(params, 'off')).filter((id) => !on.includes(id));
  return { season, on, off };
}
