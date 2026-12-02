/**
 * Raw ("unadjusted") on/off splits for the rotation explorer (NBA_analytics#304,
 * W3). Pure functions over one team's stints file (docs/rotations_contract.md,
 * section 1); no React, no fetch. tools/rotation_explorer_parity.R computes the
 * same numbers in R and the parity test compares them within 1e-9.
 *
 * Split: the stints where every "on" player is on the floor and no "off"
 * player is. Comparison: the rest of the team's stints.
 *
 * Every stat is 100 * sum(num) / sum(den) over a side's stints, with num and
 * den per stint exactly as rotation_stat_parts() in rotation_models.R (the
 * contract's formulas): counts are summed first, then the ratio is taken.
 *
 * Usage follows R3's pair reading (rotation_models.R header), generalised to
 * any number of "on" players: the split value is the "on" players' combined
 * share of the team's plays in the split; the comparison value is the sum, over
 * the "on" players, of each one's own share in the comparison stints where he
 * is on the floor. For a card link (on = [a, b], off = []) the difference is
 * rotation_raw()'s together-minus-apart figure. With no "on" player, usage is
 * not computed.
 *
 * Interval (approximate 95%, unadjusted): a game-clustered standard error,
 * deterministic so R reproduces it. For one ratio r = N / D over a side's
 * stints, grouped by game g (G = games with at least one stint on that side):
 *
 *   var(r) = G / (G - 1) * sum_g (num_g - r * den_g)^2 / D^2
 *
 * The usage comparison is a sum of ratios r_k = N_k / D_k; its linearised
 * per-game residual is z_g = sum_k (num_kg - r_k * den_kg) / D_k and
 * var = G / (G - 1) * sum_g z_g^2 (the same formula for one ratio).
 * SE of the difference = sqrt(var_split + var_comparison), scaled by 100 like
 * the stat; interval = difference -/+ 1.96 * SE. No interval when either side
 * has fewer than 2 games or a value is missing.
 */
import type { RotationFloors, RotationStatKey, RotationStintsFile } from '@/lib/types';

/** Contract order (ROTATION_STAT_KEYS in tests/contracts/schemas.ts). */
export const ROTATION_STAT_ORDER: readonly RotationStatKey[] = [
  'net_rating',
  'off_rating',
  'def_rating',
  'ast_rate',
  'ts_pct',
  'shot_mix',
  'tov_rate',
  'oreb_rate',
  'dreb_rate',
  'usage',
  'opp_efg_pct',
];

/** Mirrors ROTATION_SMALL_SAMPLE_MINUTES in config.R: under this many split minutes a row is "mostly noise". */
export const ROTATION_SMALL_SAMPLE_MINUTES = 100;

/**
 * Mirrors ROTATION_FLOOR_MINUTES_DEFAULT in config.R: the per-stat floor used
 * when the team's cards file (which carries `floors`) has not been published.
 */
export const ROTATION_FLOOR_MINUTES_DEFAULT = 300;

/**
 * Seasons the explorer offers when rotations/index.json has not been
 * published: the current season only (season_label(CURRENT_SEASON) in
 * config.R), the only season whose stints files are published.
 */
export const ROTATION_EXPLORER_SEASONS_FALLBACK: readonly string[] = ['2026-27'];

/** Two-sided 95% normal quantile used for the interval. */
export const ROTATION_INTERVAL_Z = 1.96;

export type SampleTier = 'noise' | 'small' | 'normal';

/** Contract sample tiers: under 100 minutes "noise"; 100 up to the floor "small"; at or above the floor "normal". */
export function sampleTier(minutes: number, floor: number): SampleTier {
  if (minutes < ROTATION_SMALL_SAMPLE_MINUTES) return 'noise';
  if (minutes < floor) return 'small';
  return 'normal';
}

/** Per-stat floors from the cards file, or the default for every stat when it is missing. */
export function resolveFloors(floors: RotationFloors | null | undefined): RotationFloors {
  const out = {} as RotationFloors;
  for (const k of ROTATION_STAT_ORDER) out[k] = floors?.[k] ?? ROTATION_FLOOR_MINUTES_DEFAULT;
  return out;
}

/** Per-stint numbers the splits need, computed once per file. */
export interface PreparedStints {
  n: number;
  gameIndex: Int32Array;
  minutes: Float64Array;
  possessions: Float64Array;
  /** Team stats (all but usage): per-stint numerator and denominator. */
  num: Record<Exclude<RotationStatKey, 'usage'>, Float64Array>;
  den: Record<RotationStatKey, Float64Array>;
  /** Lineups as player ids per stint. */
  lineups: string[][];
  /** Each player's own plays (fga + 0.44 * fta + tov) per stint; 0 when off the floor. */
  plays: Map<string, Float64Array>;
}

type TeamStat = Exclude<RotationStatKey, 'usage'>;
const TEAM_STATS = ROTATION_STAT_ORDER.filter((k): k is TeamStat => k !== 'usage');

export function prepareStints(file: RotationStintsFile): PreparedStints {
  const n = file.stints.length;
  const f = () => new Float64Array(n);
  const num = Object.fromEntries(TEAM_STATS.map((k) => [k, f()])) as PreparedStints['num'];
  const den = Object.fromEntries(ROTATION_STAT_ORDER.map((k) => [k, f()])) as PreparedStints['den'];
  const gameIndex = new Int32Array(n);
  const minutes = f();
  const possessions = f();
  const lineups: string[][] = [];
  const plays = new Map<string, Float64Array>();
  const games = new Map<string, number>();

  file.stints.forEach((s, i) => {
    if (!games.has(s.game_id)) games.set(s.game_id, games.size);
    gameIndex[i] = games.get(s.game_id)!;
    minutes[i] = s.minutes;
    possessions[i] = s.possessions;
    lineups.push(s.lineup.map(String));

    let fgaRim = 0, fgmRim = 0, fgaMid = 0, fgmMid = 0, fgaThree = 0, fgmThree = 0;
    let fta = 0, ast = 0, tov = 0, oreb = 0, dreb = 0;
    for (const p of s.player_counts) {
      fgaRim += p.fga_rim; fgmRim += p.fgm_rim;
      fgaMid += p.fga_mid; fgmMid += p.fgm_mid;
      fgaThree += p.fga_three; fgmThree += p.fgm_three;
      fta += p.fta; ast += p.ast; tov += p.tov; oreb += p.oreb; dreb += p.dreb;
      const id = String(p.player_id);
      let arr = plays.get(id);
      if (!arr) { arr = f(); plays.set(id, arr); }
      arr[i] += p.fga_rim + p.fga_mid + p.fga_three + 0.44 * p.fta + p.tov;
    }
    const FGA = fgaRim + fgaMid + fgaThree;
    const FGM = fgmRim + fgmMid + fgmThree;
    const os = s.opponent_shooting;

    num.net_rating[i] = s.team_points - s.opponent_points; den.net_rating[i] = s.possessions;
    num.off_rating[i] = s.team_points; den.off_rating[i] = s.possessions;
    num.def_rating[i] = s.opponent_points; den.def_rating[i] = s.possessions;
    num.ast_rate[i] = ast; den.ast_rate[i] = FGM;
    num.ts_pct[i] = s.team_points; den.ts_pct[i] = 2 * (FGA + 0.44 * fta);
    num.shot_mix[i] = fgaRim + fgaThree; den.shot_mix[i] = FGA;
    num.tov_rate[i] = tov; den.tov_rate[i] = FGA + 0.44 * fta + tov;
    num.oreb_rate[i] = oreb; den.oreb_rate[i] = s.oreb_chances;
    num.dreb_rate[i] = dreb; den.dreb_rate[i] = s.dreb_chances;
    num.opp_efg_pct[i] = os.fgm + 0.5 * os.fg3m; den.opp_efg_pct[i] = os.fga;
    den.usage[i] = FGA + 0.44 * fta + tov;
  });

  return { n, gameIndex, minutes, possessions, num, den, lineups, plays };
}

export interface SplitSelection {
  on: readonly string[];
  off: readonly string[];
}

export interface StatSplit {
  split: number | null;
  comparison: number | null;
  difference: number | null;
  /** Standard error of the difference (stat units), or null when no interval is shown. */
  se: number | null;
  intervalLow: number | null;
  intervalHigh: number | null;
  gamesSplit: number;
  gamesComparison: number;
}

export interface SplitResult {
  splitMinutes: number;
  splitPossessions: number;
  comparisonMinutes: number;
  comparisonPossessions: number;
  splitStints: number;
  splitGames: number;
  /** Usage is absent when no player is "on". */
  stats: Partial<Record<RotationStatKey, StatSplit>>;
}

interface Component {
  num: ArrayLike<number>;
  den: ArrayLike<number>;
  mask: Uint8Array;
}

interface Side {
  value: number | null;
  variance: number | null;
  games: number;
}

const ZEROS = new Map<number, Float64Array>();
const zeros = (n: number): Float64Array => {
  let z = ZEROS.get(n);
  if (!z) { z = new Float64Array(n); ZEROS.set(n, z); }
  return z;
};

function sideStat(comps: Component[], gameIndex: Int32Array): Side {
  if (comps.length === 0) return { value: null, variance: null, games: 0 };
  const n = gameIndex.length;
  const games = new Set<number>();
  for (let i = 0; i < n; i++) {
    for (const c of comps) {
      if (c.mask[i]) { games.add(gameIndex[i]); break; }
    }
  }
  const G = games.size;
  const z = new Map<number, number>();
  let value = 0;
  for (const c of comps) {
    let N = 0;
    let D = 0;
    for (let i = 0; i < n; i++) {
      if (c.mask[i]) { N += c.num[i]; D += c.den[i]; }
    }
    if (!Number.isFinite(D) || D <= 0) return { value: null, variance: null, games: G };
    const r = N / D;
    value += r;
    for (let i = 0; i < n; i++) {
      if (!c.mask[i]) continue;
      const g = gameIndex[i];
      z.set(g, (z.get(g) ?? 0) + (c.num[i] - r * c.den[i]) / D);
    }
  }
  let variance: number | null = null;
  if (G >= 2) {
    let ss = 0;
    for (const v of z.values()) ss += v * v;
    variance = (G / (G - 1)) * ss * 100 * 100;
  }
  return { value: 100 * value, variance, games: G };
}

/** Raw split for one on/off selection. Pass a PreparedStints (reused across selections) or a file. */
export function computeSplit(
  data: PreparedStints | RotationStintsFile,
  selection: SplitSelection,
): SplitResult {
  const p = 'gameIndex' in data ? data : prepareStints(data);
  const on = selection.on.map(String);
  const off = selection.off.map(String).filter((id) => !on.includes(id));
  const sel = new Uint8Array(p.n);
  const comp = new Uint8Array(p.n);
  let splitMinutes = 0, splitPossessions = 0, comparisonMinutes = 0, comparisonPossessions = 0;
  let splitStints = 0;
  const splitGames = new Set<number>();
  for (let i = 0; i < p.n; i++) {
    const l = p.lineups[i];
    const inSplit = on.every((id) => l.includes(id)) && !off.some((id) => l.includes(id));
    if (inSplit) {
      sel[i] = 1;
      splitMinutes += p.minutes[i];
      splitPossessions += p.possessions[i];
      splitStints += 1;
      splitGames.add(p.gameIndex[i]);
    } else {
      comp[i] = 1;
      comparisonMinutes += p.minutes[i];
      comparisonPossessions += p.possessions[i];
    }
  }

  const stats: SplitResult['stats'] = {};
  for (const stat of ROTATION_STAT_ORDER) {
    let s: Side;
    let c: Side;
    if (stat === 'usage') {
      if (on.length === 0) continue;
      const den = p.den.usage;
      const zero = zeros(p.n);
      const numOn = new Float64Array(p.n);
      for (const id of on) {
        const pl = p.plays.get(id) ?? zero;
        for (let i = 0; i < p.n; i++) numOn[i] += pl[i];
      }
      s = sideStat([{ num: numOn, den, mask: sel }], p.gameIndex);
      c = sideStat(
        on.map((id) => {
          const mask = new Uint8Array(p.n);
          for (let i = 0; i < p.n; i++) mask[i] = comp[i] && p.lineups[i].includes(id) ? 1 : 0;
          return { num: p.plays.get(id) ?? zero, den, mask };
        }),
        p.gameIndex,
      );
    } else {
      s = sideStat([{ num: p.num[stat], den: p.den[stat], mask: sel }], p.gameIndex);
      c = sideStat([{ num: p.num[stat], den: p.den[stat], mask: comp }], p.gameIndex);
    }
    const difference = s.value !== null && c.value !== null ? s.value - c.value : null;
    const se =
      difference !== null && s.variance !== null && c.variance !== null
        ? Math.sqrt(s.variance + c.variance)
        : null;
    stats[stat] = {
      split: s.value,
      comparison: c.value,
      difference,
      se,
      intervalLow: se !== null && difference !== null ? difference - ROTATION_INTERVAL_Z * se : null,
      intervalHigh: se !== null && difference !== null ? difference + ROTATION_INTERVAL_Z * se : null,
      gamesSplit: s.games,
      gamesComparison: c.games,
    };
  }

  return {
    splitMinutes,
    splitPossessions,
    comparisonMinutes,
    comparisonPossessions,
    splitStints,
    splitGames: splitGames.size,
    stats,
  };
}
