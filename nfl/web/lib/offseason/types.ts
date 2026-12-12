/**
 * offseason.json (front-office#292), written by export_offseason.R (Stage 14.0g) and read by
 * /offseason. Money is in $ millions, as OverTheCap publishes it.
 */

export type OffseasonPhase = 'regular_season' | 'postseason' | 'offseason';

export interface PendingFreeAgent {
  player: string;
  position: string;
  team: string;
  apy: number;
  value: number;
  guaranteed: number;
  year_signed: number;
  years: number;
}

export interface TeamCapCommitment {
  team: string;
  name: string;
  /** Sum of next-season cap numbers of every active contract on the team. */
  committed: number;
  /** Players whose contract runs into next season. */
  players_under_contract: number;
  /** null until the league announces next season's cap. */
  cap_space: number | null;
  pending_fa_count: number;
  pending_fa_apy: number;
}

export type DraftGroup =
  | 'non_playoff'
  | 'wild_card_loser'
  | 'divisional_loser'
  | 'conference_loser'
  | 'super_bowl_loser'
  | 'super_bowl_winner';

export interface DraftPick {
  pick: number;
  team: string;
  name: string;
  group: DraftGroup;
  record: string;
  win_pct: number;
  sos: number;
  tie_unresolved: boolean;
}

export interface TradeItem {
  from: string;
  to: string;
  kind: 'player' | 'pick';
  player: string | null;
  pick_season: number | null;
  pick_round: number | null;
  pick_number: number | null;
  conditional: boolean;
}

export interface OffseasonTrade {
  trade_id: number;
  trade_date: string;
  teams: string[];
  items: TradeItem[];
}

export interface OffseasonDataset {
  schema_version: 1;
  sport: 'nfl';
  season: number;
  next_season: number;
  generated_at: string;
  phase: OffseasonPhase;
  sources: {
    contracts: string;
    contracts_fetched_at: string | null;
    trades: string;
    trades_fetched_at: string | null;
    schedule: string;
  };
  free_agents: {
    final_season: number;
    total: number;
    total_apy: number;
    per_team_limit: number;
    league_top: PendingFreeAgent[];
    by_team: Record<string, PendingFreeAgent[]>;
  };
  cap: {
    season: number;
    cap_ceiling: number | null;
    teams: TeamCapCommitment[];
  };
  draft_order: {
    draft_year: number;
    status: 'not_set' | 'partial' | 'complete';
    picks: DraftPick[];
  };
  trades: {
    available: boolean;
    window_start: string | null;
    latest_source_date: string | null;
    trades: OffseasonTrade[];
  };
}
