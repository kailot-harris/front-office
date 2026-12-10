/**
 * Pure view helpers for the Rotation & Bullpen page (front-office#290). No data is made up here:
 * every helper only formats or orders what rotation_bullpen.json holds.
 */
import type {
  BullpenRole,
  EntryInningBucket,
  Reliever,
  RotationBullpenDataset,
  RotationBullpenTeam,
  ScoreState,
} from './types';

export const ENTRY_INNING_BUCKETS: EntryInningBucket[] = ['1-5', '6', '7', '8', '9+'];
export const SCORE_STATES: ScoreState[] = ['lead_4plus', 'lead_1_3', 'tied', 'trail_1_3', 'trail_4plus'];

export const ROLE_LABEL: Record<BullpenRole, string> = {
  closer: 'Closer',
  setup: 'Setup',
  middle: 'Middle relief',
};

export const SCORE_STATE_LABEL: Record<ScoreState, string> = {
  lead_4plus: 'Up 4+',
  lead_1_3: 'Up 1-3',
  tied: 'Tied',
  trail_1_3: 'Down 1-3',
  trail_4plus: 'Down 4+',
};

export const ENTRY_INNING_LABEL: Record<EntryInningBucket, string> = {
  '1-5': '1st-5th',
  '6': '6th',
  '7': '7th',
  '8': '8th',
  '9+': '9th+',
};

/** Decimal innings to baseball notation: 5.6667 -> "5.2" (5 innings and 2 outs). */
export function ipNotation(ip: number | null | undefined): string {
  if (ip === null || ip === undefined || !Number.isFinite(ip)) return '—';
  const outs = Math.round(ip * 3);
  return `${Math.floor(outs / 3)}.${outs % 3}`;
}

/** Clubs sorted by name, for the picker. */
export function sortedTeams(data: RotationBullpenDataset | null): RotationBullpenTeam[] {
  if (!data) return [];
  return [...data.teams].sort((a, b) => a.team_name.localeCompare(b.team_name));
}

export function findTeam(data: RotationBullpenDataset | null, team: string | null): RotationBullpenTeam | null {
  if (!data || !team) return null;
  return data.teams.find((t) => t.team === team) ?? null;
}

/** Counts in order with each one's share of the total (0 when there is nothing to share). */
export function shares<K extends string>(counts: Record<K, number>, keys: K[]): { key: K; count: number; share: number }[] {
  const total = keys.reduce((s, k) => s + (counts[k] ?? 0), 0);
  return keys.map((key) => ({ key, count: counts[key] ?? 0, share: total > 0 ? (counts[key] ?? 0) / total : 0 }));
}

/** The bucket a reliever entered in most often; null when no entry was recorded. */
export function usualEntry<K extends string>(counts: Record<K, number>, keys: K[]): K | null {
  let best: K | null = null;
  let n = 0;
  for (const k of keys) {
    if ((counts[k] ?? 0) > n) {
      n = counts[k];
      best = k;
    }
  }
  return best;
}

/** Share of a reliever's recorded entries made with his club ahead by 1 to 3 runs or tied. */
export function closeGameShare(r: Reliever): number | null {
  const all = shares(r.entry_score, SCORE_STATES);
  const total = all.reduce((s, x) => s + x.count, 0);
  if (total === 0) return null;
  return (r.entry_score.lead_1_3 + r.entry_score.tied + r.entry_score.trail_1_3) / total;
}

export function pct(x: number | null | undefined, digits = 0): string {
  if (x === null || x === undefined || !Number.isFinite(x)) return '—';
  return `${(x * 100).toFixed(digits)}%`;
}

/** Relievers grouped by role, in closer, setup, middle relief order. */
export function relieversByRole(team: RotationBullpenTeam): { role: BullpenRole; relievers: Reliever[] }[] {
  const roles: BullpenRole[] = ['closer', 'setup', 'middle'];
  return roles.map((role) => ({ role, relievers: team.bullpen.filter((r) => r.role === role) }));
}
