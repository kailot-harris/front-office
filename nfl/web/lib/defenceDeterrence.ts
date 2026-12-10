/**
 * Defence deterrence and contest (front-office#339, NF-1).
 *
 * Shape of web/public/data/defence/defence_deterrence.json (build_defence_deterrence.R) and the
 * pure helpers the charts use. Wording rules: "against this defence"; no causal wording; no
 * defender names (the data holds none). The percentile is shown; the z-score only in the
 * tooltip and the detail panel.
 */

export type DeterrenceStat = 'deterrence' | 'success_rate' | 'epa_per_play';
export type DeterrenceTier = 'ranked' | 'early_read' | 'hidden';
export type DeterrenceFamily = 'pass' | 'run';

export interface DeterrenceFigure {
  tier: DeterrenceTier;
  /** Plays behind this figure: all opponent passes/runs (deterrence) or plays in the cell (contest). */
  sample: number;
  value: number | null;
  observed: number | null;
  expected: number | null;
  lo: number | null;
  hi: number | null;
  percentile: number | null;
  z: number | null;
  rank: number | null;
  ranked_teams: number | null;
}

interface CellBase {
  id: string;
  plays: number;
  deterrence: DeterrenceFigure;
  success_rate: DeterrenceFigure;
  epa_per_play: DeterrenceFigure;
}

export interface PassCell extends CellBase {
  depth: 'short' | 'deep';
  direction: 'left' | 'middle' | 'right';
  mean_air_yards: number | null;
}

export type RunLane = CellBase;

export interface DeterrenceTeam {
  team: string;
  team_name: string;
  games: number;
  pass_plays: number;
  run_plays: number;
  pass_grid: PassCell[];
  run_lanes: RunLane[];
}

export interface ReliabilityCurvePoint {
  n_per_half: number;
  sample: number;
  teams: number;
  r: number | null;
  r_sb: number | null;
  r_sb_lo: number | null;
  r_sb_hi: number | null;
}

export interface ReliabilityMeasure {
  measure_id: string;
  family: DeterrenceFamily;
  category: string;
  stat: DeterrenceStat;
  unit: string;
  full_season: { teams: number; r: number | null; r_sb: number | null; r_sb_lo: number | null; r_sb_hi: number | null };
  min_sample_early_read: number | null;
  min_sample_ranked: number | null;
  curve: ReliabilityCurvePoint[];
}

export interface DeterrencePayload {
  schema_version: string;
  generated_at: string;
  season: number;
  through_week: number;
  source: string;
  method: Record<string, unknown> & { tier_rule: { ranked_at: number; early_read_at: number; note: string } };
  limits: string[];
  reliability: {
    settings: Record<string, unknown>;
    qualifies: { measure_id: string; ranked: number; early_read: number; hidden: number }[];
    measures: ReliabilityMeasure[];
  };
  league: {
    pass_cells: { id: string; plays: number; share: number; success_rate: number; epa_per_play: number; mean_air_yards: number | null }[];
    run_lanes: { id: string; plays: number; share: number; success_rate: number; epa_per_play: number }[];
  };
  teams: DeterrenceTeam[];
}

export const PASS_CELL_ORDER = ['deep_left', 'deep_middle', 'deep_right', 'short_left', 'short_middle', 'short_right'] as const;
export const RUN_LANE_ORDER = ['left_end', 'left_tackle', 'left_guard', 'middle', 'right_guard', 'right_tackle', 'right_end'] as const;

export const STAT_LABEL: Record<DeterrenceStat, string> = {
  deterrence: 'Where they went',
  success_rate: 'Success rate',
  epa_per_play: 'EPA per play',
};

export function cellLabel(id: string): string {
  const words = id.split('_');
  const s = words.join(' ');
  return s.charAt(0).toUpperCase() + s.slice(1);
}

/** "deep middle" phrase used inside sentences. */
const phrase = (id: string): string => id.split('_').join(' ');

const abs1 = (x: number, d: number): string => Math.abs(x).toFixed(d);

export function formatShift(value: number, stat: DeterrenceStat): string {
  const d = stat === 'epa_per_play' ? 2 : 1;
  const sign = value > 0 ? '+' : value < 0 ? '−' : '±';
  return `${sign}${abs1(value, d)}${stat === 'epa_per_play' ? '' : ' pts'}`;
}

/** ▲ above / ▼ below / ● level: the direction is never carried by colour alone. */
export function directionGlyph(value: number | null): string {
  if (value === null) return '';
  return value > 0 ? '▲' : value < 0 ? '▼' : '●';
}

export function tierLabel(f: DeterrenceFigure): string {
  if (f.tier === 'ranked') return 'Ranked';
  if (f.tier === 'early_read') return `Early read (${f.sample} plays)`;
  return `Hidden: below the reliability bar (${f.sample} plays)`;
}

export function ordinal(n: number): string {
  const s = ['th', 'st', 'nd', 'rd'];
  const v = n % 100;
  return `${n}${s[(v - 20) % 10] ?? s[v] ?? s[0]}`;
}

/**
 * One plain sentence for a figure, e.g. "Opponents threw deep middle 3.2 points less often
 * against this defence than those offences did against other defences."
 */
export function figureSentence(family: DeterrenceFamily, id: string, stat: DeterrenceStat, f: DeterrenceFigure): string {
  const where = family === 'pass' ? `${phrase(id)} throws` : id === 'middle' ? 'runs up the middle' : `runs at ${phrase(id)}`;
  if (f.tier === 'hidden' || f.value === null) {
    return `No reliable read on ${where} yet (${f.sample} plays).`;
  }
  const prefix = f.tier === 'early_read' ? `Early read, ${f.sample} plays: ` : '';
  const v = f.value;
  if (stat === 'deterrence') {
    const verb = family === 'pass' ? `threw ${phrase(id)}` : id === 'middle' ? 'ran up the middle' : `ran at ${phrase(id)}`;
    if (v === 0) return `${prefix}Opponents ${verb} as often against this defense as those offenses did against other defenses.`;
    return `${prefix}Opponents ${verb} ${abs1(v, 1)} points ${v < 0 ? 'less' : 'more'} often against this defense than those offenses did against other defenses.`;
  }
  if (stat === 'success_rate') {
    if (v === 0) return `${prefix}Opponents' success rate on ${where} matched those offenses' rate against other defenses.`;
    return `${prefix}Opponents' success rate on ${where} was ${abs1(v, 1)} points ${v < 0 ? 'lower' : 'higher'} against this defense than those offenses' rate against other defenses.`;
  }
  if (v === 0) return `${prefix}Opponents' EPA per play on ${where} matched those offenses' figure against other defenses.`;
  return `${prefix}Opponents gained ${abs1(v, 2)} EPA per play ${v < 0 ? 'less' : 'more'} on ${where} against this defense than those offenses did against other defenses.`;
}

/** The headline sentence for a team: the largest shown deterrence shift, ranked figures first. */
export function headlineSentence(team: DeterrenceTeam, family: DeterrenceFamily): string {
  const cells: CellBase[] = family === 'pass' ? team.pass_grid : team.run_lanes;
  const shown = cells.filter((c) => c.deterrence.tier !== 'hidden' && c.deterrence.value !== null);
  if (!shown.length) {
    return family === 'pass'
      ? 'No pass cell has a reliable enough sample for a read yet.'
      : 'No run lane has a reliable enough sample for a read yet.';
  }
  const ranked = shown.filter((c) => c.deterrence.tier === 'ranked');
  const pool = ranked.length ? ranked : shown;
  const top = pool.reduce((a, b) => (Math.abs(b.deterrence.value as number) > Math.abs(a.deterrence.value as number) ? b : a));
  return figureSentence(family, top.id, 'deterrence', top.deterrence);
}

/** Tooltip text: the only place besides the detail panel where the z-score appears. */
export function figureTooltip(family: DeterrenceFamily, id: string, stat: DeterrenceStat, f: DeterrenceFigure): string {
  const parts = [`${cellLabel(id)}, ${STAT_LABEL[stat].toLowerCase()}`];
  if (f.value === null || f.tier === 'hidden') {
    parts.push(`${f.sample} plays; hidden, below the reliability bar`);
  } else {
    parts.push(`shift ${formatShift(f.value, stat)}`);
    if (f.lo !== null && f.hi !== null) parts.push(`95% interval ${formatShift(f.lo, stat)} to ${formatShift(f.hi, stat)}`);
    parts.push(`${f.sample} plays`);
    if (f.tier === 'ranked' && f.percentile !== null) parts.push(`${ordinal(f.percentile)} percentile`);
    if (f.tier === 'ranked' && f.z !== null) parts.push(`z-score ${f.z.toFixed(2)}`);
    if (f.tier === 'early_read') parts.push('early read, unranked');
  }
  return parts.join('; ');
}

/** Largest absolute shown value for a statistic across one team's cells (bar scale). */
export function scaleMax(cells: CellBase[], stat: DeterrenceStat): number {
  const vals = cells.map((c) => c[stat]).filter((f) => f.tier !== 'hidden' && f.value !== null).map((f) => Math.abs(f.value as number));
  const fallback = stat === 'epa_per_play' ? 0.2 : 5;
  return Math.max(fallback, ...vals);
}

export function teamSlice(payload: DeterrencePayload, team: string): DeterrenceTeam | null {
  return payload.teams.find((t) => t.team === team) ?? null;
}

/** The payload without the reliability curves, for client components (keeps the page small). */
export function clientSlice(payload: DeterrencePayload): DeterrencePayload {
  return { ...payload, reliability: { ...payload.reliability, measures: [] } };
}
