/**
 * The NFL Defense page (front-office#292): one view model composed from four datasets the
 * pipeline already publishes. Nothing here is computed from scratch; every figure is copied
 * from its source file.
 *
 * - player_leaders.json (build_player_leaders.R): the defense leader cards.
 * - coverage/coverage_index.json (build_coverage_defenders.R): corners and safeties.
 * - defence/defence_deterrence.json (build_defence_deterrence.R): against each defense.
 * - team_epa_profiles.json (export_web_datasets.R): team defensive EPA, last games window.
 */
import type { LeaderCard } from '@/lib/playerLeadersTypes';
import type { CoverageGroup, CoverageIndexEntry, CoverageNorm, CoverageStat, CoverageTier } from '@/lib/coverageDefenders';
import type { DeterrencePayload } from '@/lib/defenceDeterrence';

export interface DefenseLeaders {
  /** As player_leaders.json writes it (a string, e.g. "2026"). */
  season: string;
  through_date: string | null;
  /** The cards of the "defense" group, in file order. */
  cards: LeaderCard[];
}

export interface DefenseCoverage {
  season: number;
  through_week: number;
  norms: CoverageNorm[];
  tier_counts: Record<CoverageStat, Record<CoverageTier, number>>;
  players: CoverageIndexEntry[];
  limits: string[];
}

/** One team's defensive row from team_epa_profiles.json (opponent figures; lower is better). */
export interface TeamDefenseRow {
  team: string;
  team_name: string;
  conference: 'AFC' | 'NFC';
  division: string;
  games_in_sample: number;
  def_epa_per_play: number;
  def_success_rate: number;
  def_early_down_epa: number | null;
  def_money_down_epa: number | null;
  def_redzone_success: number | null;
  def_explosive_rate: number | null;
}

export interface DefensePageData {
  /** Latest generated_at of the source files, for the page's DataStamp. */
  generated_at: string | null;
  leaders: DefenseLeaders | null;
  coverage: DefenseCoverage | null;
  teams: TeamDefenseRow[];
  /** Deterrence payload without its reliability curves (clientSlice); null when the file is missing. */
  deterrence: DeterrencePayload | null;
}

export type CoverageFilter = 'ALL' | CoverageGroup;
export type CoverageSortKey = 'targets' | 'pass_snaps_estimated' | 'games';
export type TeamSortKey =
  | 'def_epa_per_play'
  | 'def_success_rate'
  | 'def_early_down_epa'
  | 'def_money_down_epa'
  | 'def_redzone_success'
  | 'def_explosive_rate';
