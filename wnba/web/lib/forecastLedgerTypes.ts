/**
 * forecast_ledger.json (contract v1), written by build_forecast_ledger.R.
 *
 * One row per game per kind. A "genuine" row's forecast was written before the
 * game started; a "backtest" row was reconstructed afterwards. The file is
 * append-only: once written, only `home_won` may change (from null to a result).
 * All times are UTC ISO 8601.
 */

export type ForecastLedgerKind = 'genuine' | 'backtest';

export interface ForecastLedgerRow {
  game_id: string;
  /** YYYY-MM-DD, the game's local date. */
  game_date: string;
  /** Scheduled tip, UTC ISO 8601. */
  game_start: string;
  home_team: string;
  away_team: string;
  kind: ForecastLedgerKind;
  /** When the forecast was written, UTC ISO 8601. Never rewritten. */
  forecast_generated_at: string;
  home_win_probability: number;
  /** Always 0.5. */
  baseline_coin_flip: number;
  /** Shrunk pre-game records combined with log5, shifted by last season's home advantage. */
  baseline_home_record: number;
  /** null until the game is final. */
  home_won: boolean | null;
}

export interface ForecastLedger {
  schema_version: 1;
  sport: 'wnba';
  season: string;
  generated_at: string;
  rows: ForecastLedgerRow[];
}
