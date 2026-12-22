/**
 * Shape of public/data/change_board.json (written by build_change_board.R, contract-tested in
 * tests/contracts/change_board.contract.test.ts). Players whose per-minute level over their last 9 or
 * 18 games differs from their own earlier games this season by more than chance explains.
 */
export type ChangeStatKey = 'pra' | 'pts' | 'reb' | 'ast' | 'fg3m' | 'blk';

/** The page opens on these (the file does not carry them). */
export const CHANGE_DEFAULT_WINDOW = 18;
export const CHANGE_DEFAULT_STAT: ChangeStatKey = 'pra';

export interface ChangeRow {
  id: string;
  name: string;
  team: string;
  position: 'G' | 'F' | 'C' | null;
  conference: 'East' | 'West';
  /** null: not known (never a guess). */
  rookie: boolean | null;
  /** Rates per 36 minutes: earlier games this season, the recent window, and the change between them. */
  earlier36: number;
  recent36: number;
  change36: number;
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
  tested: number;
  improved: ChangeRow[];
  slumped: ChangeRow[];
}

export interface ChangeBoardPayload {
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
