/**
 * Shape of public/data/change_board.json (schema 2; written by build_change_board.R, contract-tested in
 * tests/contracts/change_board.contract.test.ts). Players whose level (per 36 minutes, or a percentage)
 * over their last n games differs from their own earlier games this season by more than chance explains.
 * The file holds only the views the owner decided to show (study NBA_analytics#620); the page offers
 * the stats and windows the file contains.
 */
export type ChangeStatKey = 'pts' | 'reb' | 'oreb' | 'dreb' | 'ast' | 'fg3m' | 'blk' | 'tov' | 'ft_pct' | 'ts_pct' | 'usg';

/** per36: a rate per 36 minutes. pct: a percentage (change in percentage points). */
export type ChangeUnit = 'per36' | 'pct';

/** The file's schema version this page reads. Any other file is shown as unavailable. */
export const CHANGE_SCHEMA_VERSION = 2;

/** Order of the Stat menu (the file carries each stat's label). */
export const CHANGE_STAT_ORDER: ChangeStatKey[] = ['pts', 'reb', 'oreb', 'dreb', 'ast', 'fg3m', 'blk', 'tov', 'ft_pct', 'ts_pct', 'usg'];

/** [5, 9, 18] -> "5, 9 or 18"; [18] -> "18". */
export function joinWindows(ns: number[]): string {
  if (ns.length <= 1) return ns.join('');
  return `${ns.slice(0, -1).join(', ')} or ${ns[ns.length - 1]}`;
}

/** List titles. Usage has no better direction, so its lists are Up and Down (owner, 2026-12-26); who is listed is the same. */
export function changeListTitles(stat: ChangeStatKey): [string, string] {
  return stat === 'usg' ? ['Up', 'Down'] : ['Improved', 'Slumped'];
}

/** The page opens on All stats over this window when it lists anyone; otherwise see changeOpeningWindow. */
export const CHANGE_DEFAULT_WINDOW = 18;

export interface ChangeRow {
  id: string;
  name: string;
  team: string;
  position: 'G' | 'F' | 'C' | null;
  conference: 'East' | 'West';
  /** null: not known (never a guess). */
  rookie: boolean | null;
  /** In the board's unit: earlier games this season, the recent window, and the change between them. */
  earlier: number;
  recent: number;
  change: number;
  /** Minutes per game, earlier and recent. */
  min_earlier: number;
  min_recent: number;
  /** Estimated start of the change (YYYY-MM-DD) and games played since; null when not estimated. No range is published. */
  since: string | null;
  games_since: number | null;
}

export interface ChangeStatBoard {
  key: ChangeStatKey;
  label: string;
  unit: ChangeUnit;
  /** up: a rise is Improved. down: a fall is Improved (only the table headers are the same either way). */
  better: 'up' | 'down';
  /** Minimum attempts in each stretch (free-throw %: free-throw attempts); null when the stat has none. */
  min_den: number | null;
  tested: number;
  /**
   * early_read: the view held up only just in past seasons (owner, 2026-12-26). The page greys its values,
   * says "early read" and shows past_listings: real-game listings against the listings chance alone gave
   * (fixed denominators) over the study's 53 past-season nights. null for a shown view.
   */
  status: 'shown' | 'early_read';
  past_listings: { real: number; chance: number } | null;
  improved: ChangeRow[];
  slumped: ChangeRow[];
}

export interface ChangeBoardPayload {
  schema_version?: number;
  season: string;
  generated_at: string;
  /** null while the board waits for the season's first 150 league games. */
  through_date: string | null;
  league_games: number;
  /** The estimated start is always shown to the day (study #613). */
  date_display: 'date';
  rules: {
    min_minutes: number;
    active_days: number;
    earlier_min_games: number;
    min_league_games: number;
    q: number;
    windows: number[];
  };
  windows: { n: number; stats: ChangeStatBoard[] }[];
}

/** True when the view lists anyone. */
export const changeHasMovers = (s: ChangeStatBoard) => s.improved.length + s.slumped.length > 0;

/** Sort order inside a window: shown views before early reads, then menu order. */
export const byChangeStat = (a: ChangeStatBoard, b: ChangeStatBoard) =>
  Number(a.status === 'early_read') - Number(b.status === 'early_read') ||
  CHANGE_STAT_ORDER.indexOf(a.key) - CHANGE_STAT_ORDER.indexOf(b.key);

/**
 * The window the page opens on (always with All stats): the default window when any of its stats lists
 * anyone; otherwise a window where a shown view does, before one where only an early read does, then the
 * longest. When no window lists anyone, the default window, or the longest the file holds.
 */
export function changeOpeningWindow(windows: ChangeBoardPayload['windows']): number {
  // 2: a shown view lists someone. 1: only an early read does. 0: nobody is listed.
  const rank = (w: ChangeBoardPayload['windows'][number]) =>
    w.stats.some((s) => changeHasMovers(s) && s.status !== 'early_read') ? 2 : w.stats.some(changeHasMovers) ? 1 : 0;
  const preferred = windows.find((w) => w.n === CHANGE_DEFAULT_WINDOW);
  if (preferred && (rank(preferred) > 0 || windows.every((w) => rank(w) === 0))) return preferred.n;
  const [first] = [...windows].sort((a, b) => rank(b) - rank(a) || b.n - a.n);
  return first?.n ?? CHANGE_DEFAULT_WINDOW;
}
