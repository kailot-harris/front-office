/** Pure helpers for the Offseason page (front-office#292). */
import type { DraftGroup, OffseasonDataset, TeamCapCommitment, TradeItem } from './types';

/** $ millions -> "$55.0M"; "-" for a missing value. */
export function money(m: number | null | undefined): string {
  if (m == null || !Number.isFinite(m)) return '-';
  return `${m < 0 ? '-' : ''}$${Math.abs(m).toFixed(1)}M`;
}

export function pct3(x: number): string {
  return x.toFixed(3).replace(/^0/, '');
}

export const DRAFT_GROUP_LABEL: Record<DraftGroup, string> = {
  non_playoff: 'Missed the playoffs',
  wild_card_loser: 'Lost in the Wild Card round',
  divisional_loser: 'Lost in the Divisional round',
  conference_loser: 'Lost a Conference Championship',
  super_bowl_loser: 'Lost the Super Bowl',
  super_bowl_winner: 'Won the Super Bowl',
};

export type CapSortKey = 'committed' | 'players_under_contract' | 'pending_fa_count' | 'pending_fa_apy';

/** Cap table rows, largest first on the chosen column, ties by team. */
export function sortCapTeams(teams: TeamCapCommitment[], key: CapSortKey): TeamCapCommitment[] {
  return [...teams].sort((a, b) => b[key] - a[key] || a.team.localeCompare(b.team));
}

/** Teams that have at least one pending free agent listed, alphabetical. */
export function teamsWithFreeAgents(data: OffseasonDataset): string[] {
  return Object.keys(data.free_agents.by_team)
    .filter((t) => (data.free_agents.by_team[t] ?? []).length > 0)
    .sort();
}

/** "2027 1st-round pick (#20)", "2028 2nd-round pick (conditional)", or the player name. */
export function tradeItemLabel(item: TradeItem): string {
  if (item.kind === 'player') return item.player ?? 'Player';
  const round = item.pick_round == null ? '' : `${ordinal(item.pick_round)}-round `;
  const parts = [`${item.pick_season ?? ''} ${round}pick`.trim()];
  const notes: string[] = [];
  if (item.pick_number != null) notes.push(`#${item.pick_number}`);
  if (item.conditional) notes.push('conditional');
  return notes.length ? `${parts[0]} (${notes.join(', ')})` : parts[0];
}

export function ordinal(n: number): string {
  const s = ['th', 'st', 'nd', 'rd'];
  const v = n % 100;
  return `${n}${s[(v - 20) % 10] ?? s[v] ?? s[0]}`;
}

/** Why the draft order is not (fully) set yet, or null when it is complete. */
export function draftOrderNote(data: OffseasonDataset): string | null {
  const d = data.draft_order;
  if (d.status === 'complete') return null;
  if (d.status === 'not_set') {
    return data.phase === 'regular_season'
      ? `The ${d.draft_year} draft order is set once the ${data.season} regular season ends (picks 1-18) and fills in as playoff teams are knocked out.`
      : `Picks 1-18 appear once every playoff team is on the schedule.`;
  }
  return 'Later picks fill in as each playoff round finishes; the Super Bowl winner picks last.';
}

/** Why there are no offseason trades to list. */
export function tradesNote(data: OffseasonDataset): string | null {
  const t = data.trades;
  if (!t.available) return 'The trades feed could not be read on this run.';
  if (t.trades.length) return null;
  if (!t.window_start) return `Offseason trades are listed once the ${data.season} season's Super Bowl has been played.`;
  return `No trade dated after ${t.window_start} is in the feed yet.`;
}
