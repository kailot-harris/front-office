/**
 * Pure helpers for the NFL Defense page (front-office#292). They select, filter and sort
 * figures from the source files; they never compute a new statistic.
 */
import type { PlayerLeadersPayload } from '@/lib/playerLeadersTypes';
import type { CoverageIndex, CoverageIndexEntry, CoverageStat } from '@/lib/coverageDefenders';
import { COVERAGE_STATS } from '@/lib/coverageDefenders';
import { clientSlice, type DeterrencePayload } from '@/lib/defenceDeterrence';
import { generatedAtOf } from '@/lib/dataStamp';
import type { TeamEpaProfile } from '@/lib/types';
import type {
  CoverageFilter,
  CoverageSortKey,
  DefenseCoverage,
  DefenseLeaders,
  DefensePageData,
  TeamDefenseRow,
  TeamSortKey,
} from './types';

export const DEFENSE_GROUP = 'defense';

export function defenseLeaders(payload: PlayerLeadersPayload | null): DefenseLeaders | null {
  if (!payload) return null;
  const cards = payload.cards.filter((c) => c.group === DEFENSE_GROUP);
  if (!cards.length) return null;
  const dates = cards.map((c) => c.through_date).filter((d): d is string => !!d).sort();
  return { season: payload.season, through_date: dates.length ? dates[dates.length - 1] : null, cards };
}

export function defenseCoverage(index: CoverageIndex | null): DefenseCoverage | null {
  if (!index) return null;
  return {
    season: index.season,
    through_week: index.through_week,
    norms: index.norms,
    tier_counts: index.tier_counts,
    players: index.players,
    limits: index.limits,
  };
}

export function teamDefenseRows(profiles: TeamEpaProfile[] | null): TeamDefenseRow[] {
  if (!profiles) return [];
  return profiles.map((p) => ({
    team: p.team,
    team_name: p.team_name,
    conference: p.conference,
    division: p.division,
    games_in_sample: p.games_in_sample,
    def_epa_per_play: p.def_epa_per_play,
    def_success_rate: p.def_success_rate,
    def_early_down_epa: p.def_early_down_epa,
    def_money_down_epa: p.def_money_down_epa,
    def_redzone_success: p.def_redzone_success,
    def_explosive_rate: p.def_explosive_rate,
  }));
}

/** Compose the page's view model. A missing source file leaves its section empty. */
export function buildDefensePageData(
  leaders: PlayerLeadersPayload | null,
  coverage: CoverageIndex | null,
  deterrence: DeterrencePayload | null,
  epa: TeamEpaProfile[] | null,
): DefensePageData {
  return {
    generated_at: generatedAtOf(leaders, coverage, deterrence, epa ?? []),
    leaders: defenseLeaders(leaders),
    coverage: defenseCoverage(coverage),
    teams: teamDefenseRows(epa),
    deterrence: deterrence ? clientSlice(deterrence) : null,
  };
}

export function filterCoverage(players: CoverageIndexEntry[], query: string, group: CoverageFilter): CoverageIndexEntry[] {
  const q = query.trim().toLowerCase();
  return players.filter(
    (p) =>
      (group === 'ALL' || p.position === group) &&
      (!q || p.player_name.toLowerCase().includes(q) || p.team.toLowerCase().includes(q)),
  );
}

/** Highest first; ties by name so the order is stable. */
export function sortCoverage(players: CoverageIndexEntry[], key: CoverageSortKey): CoverageIndexEntry[] {
  return [...players].sort((a, b) => b[key] - a[key] || a.player_name.localeCompare(b.player_name));
}

/** How many coverage figures are shown (ranked or early read) across every player and measure. */
export function coverageShownCount(c: DefenseCoverage): number {
  return COVERAGE_STATS.reduce((n, s: CoverageStat) => n + c.tier_counts[s].ranked + c.tier_counts[s].early_read, 0);
}

export const TEAM_COLUMNS: { key: TeamSortKey; label: string; format: 'epa' | 'pct' }[] = [
  { key: 'def_epa_per_play', label: 'EPA per play allowed', format: 'epa' },
  { key: 'def_success_rate', label: 'Success rate allowed', format: 'pct' },
  { key: 'def_early_down_epa', label: 'Early-down EPA allowed', format: 'epa' },
  { key: 'def_money_down_epa', label: 'Third/fourth-down EPA allowed', format: 'epa' },
  { key: 'def_explosive_rate', label: 'Explosive play rate allowed', format: 'pct' },
  { key: 'def_redzone_success', label: 'Red zone success allowed', format: 'pct' },
];

/**
 * Every column is an opponent figure, so lower is better: rank 1 is the lowest. A team with
 * no value sorts last.
 */
export function sortTeams(rows: TeamDefenseRow[], key: TeamSortKey): TeamDefenseRow[] {
  return [...rows].sort((a, b) => {
    const av = a[key];
    const bv = b[key];
    if (av === null && bv === null) return a.team.localeCompare(b.team);
    if (av === null) return 1;
    if (bv === null) return -1;
    return av - bv || a.team.localeCompare(b.team);
  });
}

export function formatTeamValue(v: number | null, format: 'epa' | 'pct'): string {
  if (v === null || !Number.isFinite(v)) return '—';
  if (format === 'pct') return `${v.toFixed(1)}%`;
  const sign = v > 0 ? '+' : v < 0 ? '−' : '';
  return `${sign}${Math.abs(v).toFixed(3)}`;
}

/** The games window the team table covers, or null when teams differ. */
export function teamWindow(rows: TeamDefenseRow[]): number | null {
  const sizes = new Set(rows.map((r) => r.games_in_sample));
  return sizes.size === 1 ? [...sizes][0] : null;
}
