/**
 * Defence deterrence and contest (front-office#339, NF-1; coarser groupings front-office#358).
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

/** A category of a coarser grouping (direction, depth, inside or outside). */
export type GroupCell = CellBase;

export type CoarseViewId = 'pass_direction' | 'pass_depth' | 'run_direction' | 'run_inside_outside';
export type DetailViewId = 'pass_grid' | 'run_lanes';
export type DeterrenceViewId = DetailViewId | CoarseViewId;

/** Contest pooled across every cell (or lane): each play still compared with its own offence in its own cell. */
export interface PooledContest {
  plays: number;
  success_rate: DeterrenceFigure;
  epa_per_play: DeterrenceFigure;
}

export interface DeterrenceTeam {
  team: string;
  team_name: string;
  games: number;
  pass_plays: number;
  run_plays: number;
  pass_grid: PassCell[];
  run_lanes: RunLane[];
  /** Coarser groupings (#358); optional so a pre-#358 file still renders the grid and lanes. */
  views?: Record<CoarseViewId, GroupCell[]>;
  pooled_contest?: Record<DeterrenceFamily, PooledContest>;
}

/** Tier counts over one grouping: all defences x categories x the three figures. */
export interface ViewSummary {
  id: DeterrenceViewId;
  family: DeterrenceFamily;
  label: string;
  detail: boolean;
  categories: string[];
  figures: number;
  ranked: number;
  early_read: number;
  hidden: number;
  shown_share: number;
  deterrence_shown_share: number;
}

export interface DefaultView {
  view: DeterrenceViewId;
  /** True when more than half the grouping's figures are shown; false when no grouping gets there. */
  majority_shown: boolean;
  shown_share: number;
}

export interface MeasureSummary {
  measure_id: string;
  view: DeterrenceViewId;
  family: DeterrenceFamily;
  category: string;
  stat: DeterrenceStat;
  ranked: number;
  early_read: number;
  hidden: number;
  full_season_r_sb: number | null;
  median_sample_per_game: number;
  min_sample_early_read: number | null;
  games_early_read: number | null;
  min_sample_ranked: number | null;
  games_ranked: number | null;
}

export interface PoolingSummary {
  family: DeterrenceFamily;
  stat: 'success_rate' | 'epa_per_play';
  pooled_measure_id: string;
  pooled_full_season_r_sb: number | null;
  pooled_ranked: number;
  pooled_early_read: number;
  pooled_hidden: number;
  pooled_games_early_read: number | null;
  pooled_games_ranked: number | null;
  cells_median_full_season_r_sb: number | null;
  cells_best_full_season_r_sb: number | null;
  cells_shown_figures: number;
  cells_figures: number;
  helps: boolean;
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
  view: DeterrenceViewId;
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
  views: ViewSummary[];
  default_view: { pass: DefaultView; run: DefaultView; rule: string };
  pooling: PoolingSummary[];
  reliability: {
    settings: Record<string, unknown>;
    qualifies: { measure_id: string; ranked: number; early_read: number; hidden: number }[];
    summary: MeasureSummary[];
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

/** Category order for each coarser grouping (left to right; short before deep; inside before outside). */
export const COARSE_ORDER: Record<CoarseViewId, readonly string[]> = {
  pass_direction: ['left', 'middle', 'right'],
  pass_depth: ['short', 'deep'],
  run_direction: ['left', 'middle', 'right'],
  run_inside_outside: ['inside', 'outside'],
};

/** Groupings offered per family, detail last. */
export const FAMILY_VIEWS: Record<DeterrenceFamily, readonly DeterrenceViewId[]> = {
  pass: ['pass_direction', 'pass_depth', 'pass_grid'],
  run: ['run_direction', 'run_inside_outside', 'run_lanes'],
};

export const VIEW_LABEL: Record<DeterrenceViewId, string> = {
  pass_grid: 'Grid (detail)',
  pass_direction: 'Direction',
  pass_depth: 'Depth',
  run_lanes: 'Seven lanes (detail)',
  run_direction: 'Direction',
  run_inside_outside: 'Inside or outside',
};

export const isCoarseView = (v: DeterrenceViewId): v is CoarseViewId => v !== 'pass_grid' && v !== 'run_lanes';

/** The page's starting grouping for a family: the published default (payload.default_view), else the detail view. */
export function defaultViewFor(defaults: Partial<Record<DeterrenceFamily, DefaultView>> | null | undefined, family: DeterrenceFamily): DeterrenceViewId {
  const v = defaults?.[family]?.view;
  if (v && (FAMILY_VIEWS[family] as readonly string[]).includes(v)) return v;
  return family === 'pass' ? 'pass_grid' : 'run_lanes';
}

/** Cells of one grouping for a team (detail views return the grid or the lanes). */
export function viewCells(team: DeterrenceTeam, view: DeterrenceViewId): CellBase[] {
  if (view === 'pass_grid') return team.pass_grid;
  if (view === 'run_lanes') return team.run_lanes;
  const cells = team.views?.[view] ?? [];
  const order = COARSE_ORDER[view];
  return [...cells].sort((a, b) => order.indexOf(a.id) - order.indexOf(b.id));
}

export const STAT_LABEL: Record<DeterrenceStat, string> = {
  deterrence: 'Where they went',
  success_rate: 'Success rate',
  epa_per_play: 'EPA per play',
};

export function cellLabel(id: string): string {
  if (id === 'all') return 'All plays';
  const words = id.split('_');
  const s = words.join(' ');
  return s.charAt(0).toUpperCase() + s.slice(1);
}

/** "deep middle" phrase used inside sentences. */
const phrase = (id: string): string => id.split('_').join(' ');

/** Where a pass or run went, for sentences: "deep middle throws", "short throws", "runs outside". */
function wherePhrase(family: DeterrenceFamily, id: string): string {
  if (family === 'pass') {
    if (id === 'left' || id === 'right') return `throws to the ${id}`;
    if (id === 'middle') return 'throws over the middle';
    return `${phrase(id)} throws`;
  }
  if (id === 'middle') return 'runs up the middle';
  if (id === 'inside' || id === 'outside') return `runs ${id}`;
  if (id === 'left' || id === 'right') return `runs to the ${id}`;
  return `runs at ${phrase(id)}`;
}

/** Verb phrase for deterrence sentences: "threw deep middle", "threw to the left", "ran outside". */
function verbPhrase(family: DeterrenceFamily, id: string): string {
  if (family === 'pass') {
    if (id === 'left' || id === 'right') return `threw to the ${id}`;
    if (id === 'middle') return 'threw over the middle';
    if (id === 'short' || id === 'deep') return `threw ${id}`;
    return `threw ${phrase(id)}`;
  }
  if (id === 'middle') return 'ran up the middle';
  if (id === 'inside' || id === 'outside') return `ran ${id}`;
  if (id === 'left' || id === 'right') return `ran to the ${id}`;
  return `ran at ${phrase(id)}`;
}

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
  const where = id === 'all' ? (family === 'pass' ? 'all charted throws' : 'all designed runs') : wherePhrase(family, id);
  if (f.tier === 'hidden' || f.value === null) {
    return `No reliable read on ${where} yet (${f.sample} plays).`;
  }
  const prefix = f.tier === 'early_read' ? `Early read, ${f.sample} plays: ` : '';
  const v = f.value;
  if (stat === 'deterrence') {
    const verb = verbPhrase(family, id);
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
export function headlineSentence(team: DeterrenceTeam, family: DeterrenceFamily, view?: DeterrenceViewId): string {
  const cells: CellBase[] = view ? viewCells(team, view) : family === 'pass' ? team.pass_grid : team.run_lanes;
  const shown = cells.filter((c) => c.deterrence.tier !== 'hidden' && c.deterrence.value !== null);
  if (!shown.length) {
    const what = view && isCoarseView(view) ? (family === 'pass' ? 'pass group' : 'run group') : family === 'pass' ? 'pass cell' : 'run lane';
    return `No ${what} has a reliable enough sample for a read of where they went yet.`;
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
  return { ...payload, reliability: { ...payload.reliability, measures: [], summary: [] } };
}
