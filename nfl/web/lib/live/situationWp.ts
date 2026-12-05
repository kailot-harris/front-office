/**
 * Situation-aware live win probability (NFL_analytics#281), evaluated in the
 * browser from `web/public/data/live_wp_model.json`, which the R research
 * exports (interface contract "live WP model export v1").
 *
 * This file holds no model figures: every coefficient, tree, weight, table and
 * constant comes from the exported file. It only implements
 *   - the zod loader/validator for the export,
 *   - the canonical feature builder (contract section 2, the ONLY features a
 *     model may use, by these names, including `a*b` / `a*b*c` products and the
 *     `ep_off` bilinear lookup in `ep_table`),
 *   - one evaluator per model family (logistic, gam, xgboost, nnet), each
 *     returning a home-win logit z, and
 *   - `situationHomeWp`, which uses the model only when the export says it
 *     shipped and the live situation is complete, and otherwise returns today's
 *     score-and-clock `liveHomeWp` unchanged.
 *
 * Variant choice: `full` when both timeout counts are known, `no_timeouts`
 * otherwise (never imputed).
 */
import { z } from 'zod';
import { REGULATION_PERIOD_SEC, REGULATION_PERIODS } from '@/lib/live/liveClock';
import { liveHomeWp, REGULATION_SEC, type GamePhase } from '@/lib/live/liveWp';

// ---------------------------------------------------------------- features
/** Canonical feature names (contract section 2). Timeout features exist only in the `full` variant. */
export const BASE_FEATURES = [
  'lead',
  'sec_left',
  'frac_left',
  'is_ot',
  'lead_scaled',
  'pregame_margin',
  'pregame_x_frac',
  'poss_home',
  'down',
  'ydstogo',
  'yardline_100',
  'ep_off',
  'ep_home',
] as const;
export const TIMEOUT_FEATURES = ['home_timeouts', 'away_timeouts', 'timeouts_diff'] as const;
const CANONICAL = new Set<string>([...BASE_FEATURES, ...TIMEOUT_FEATURES]);
const TIMEOUT_SET = new Set<string>(TIMEOUT_FEATURES);

/** Factors of a feature name: "a" -> [a], "a*b" -> [a, b], "a*b*c" -> [a, b, c]; null if not canonical. */
export function featureFactors(name: string): string[] | null {
  const parts = name.split('*');
  if (parts.length > 3) return null;
  return parts.every((p) => CANONICAL.has(p)) ? parts : null;
}
const usesTimeouts = (name: string) => (featureFactors(name) ?? []).some((f) => TIMEOUT_SET.has(f));

// ---------------------------------------------------------------- schema
const num = z.number().finite();
const featureName = z.string().refine((f) => featureFactors(f) != null, { message: 'not a canonical feature' });
const increasing = (a: number[]) => a.every((v, i) => i === 0 || v > a[i - 1]);
const grid = z.array(num).min(1).refine(increasing, { message: 'grid must be strictly increasing' });

const LogisticSpec = z.object({ family: z.literal('logistic'), intercept: num, coef: z.record(featureName, num) });

const GamTerm = z.union([
  z.object({ type: z.literal('linear'), feature: featureName, coef: num }),
  z
    .object({ type: z.literal('smooth1d'), feature: featureName, x: grid, y: z.array(num) })
    .refine((t) => t.x.length === t.y.length, { message: 'smooth1d x and y differ in length' }),
  z
    .object({ type: z.literal('smooth2d'), features: z.tuple([featureName, featureName]), x: grid, y: grid, z: z.array(z.array(num)) })
    .refine((t) => t.z.length === t.x.length && t.z.every((row) => row.length === t.y.length), { message: 'smooth2d z must be len(x) by len(y)' }),
]);
const GamSpec = z.object({ family: z.literal('gam'), intercept: num, terms: z.array(GamTerm) });

export interface XgbNode {
  nodeid: number;
  leaf?: number;
  split?: string;
  split_condition?: number;
  yes?: number;
  no?: number;
  missing?: number;
  children?: XgbNode[];
}
const XgbNodeSchema: z.ZodType<XgbNode> = z.lazy(() =>
  z.union([
    z.object({ nodeid: z.number().int(), leaf: num }),
    z.object({
      nodeid: z.number().int(),
      split: z.string(),
      split_condition: num,
      yes: z.number().int(),
      no: z.number().int(),
      missing: z.number().int(),
      children: z.array(XgbNodeSchema).min(1),
    }),
  ]),
);
const XgbSpec = z
  .object({ family: z.literal('xgboost'), base_margin: num, features: z.array(featureName).min(1), trees: z.array(XgbNodeSchema) })
  .refine(
    (s) => {
      const allowed = new Set(s.features);
      const ok = (n: XgbNode): boolean => (n.children ? n.split != null && allowed.has(n.split) && n.children.every(ok) : true);
      return s.trees.every(ok);
    },
    { message: 'a tree splits on a feature not in `features`' },
  );

const NnetSpec = z
  .object({
    family: z.literal('nnet'),
    features: z.array(featureName).min(1),
    center: z.array(num),
    scale: z.array(num),
    W1: z.array(z.array(num)).min(1),
    b1: z.array(num),
    W2: z.array(num),
    b2: num,
  })
  .refine(
    (s) =>
      s.center.length === s.features.length &&
      s.scale.length === s.features.length &&
      s.scale.every((v) => v !== 0) &&
      s.W1.every((row) => row.length === s.features.length) &&
      s.b1.length === s.W1.length &&
      s.W2.length === s.W1.length,
    { message: 'nnet dimensions do not line up' },
  );

const ModelSpecSchema = z.union([LogisticSpec, GamSpec, XgbSpec, NnetSpec]);
export type ModelSpec = z.infer<typeof ModelSpecSchema>;

/** Every feature a spec reads. */
export function specFeatures(spec: ModelSpec): string[] {
  switch (spec.family) {
    case 'logistic':
      return Object.keys(spec.coef);
    case 'gam':
      return spec.terms.flatMap((t) => (t.type === 'smooth2d' ? [...t.features] : [t.feature]));
    case 'xgboost':
    case 'nnet':
      return [...spec.features];
  }
}

const EpTableSchema = z
  .object({ ydstogo_breaks: grid, yardline_breaks: grid, values: z.array(z.array(z.array(num))).length(4) })
  .refine((t) => t.values.every((d) => d.length === t.ydstogo_breaks.length && d.every((row) => row.length === t.yardline_breaks.length)), {
    message: 'ep_table values must be 4 x len(ydstogo_breaks) x len(yardline_breaks)',
  });
export type EpTable = z.infer<typeof EpTableSchema>;

const nullableTimeouts = z.union([z.literal(0), z.literal(1), z.literal(2), z.literal(3)]).nullable();
const LiveStateSchema = z.object({
  lead: num,
  period: z.number().int().positive(),
  clockSec: num,
  pregameMargin: num,
  poss: z.enum(['home', 'away']),
  down: z.number().int().min(1).max(4),
  ydsToGo: num,
  yardline100: num,
  homeTimeouts: nullableTimeouts,
  awayTimeouts: nullableTimeouts,
});

export const LiveWpModelSchema = z
  .object({
    schema_version: z.literal(1),
    generated_at: z.string(),
    code_commit: z.string(),
    status: z.enum(['shipped', 'not_shipped']),
    selected_family: z.enum(['logistic', 'gam', 'xgboost', 'nnet']),
    feature_constants: z.object({ frac_eps: num.nonnegative() }),
    ep_table: EpTableSchema,
    variants: z.object({ full: ModelSpecSchema, no_timeouts: ModelSpecSchema }),
    gate: z.object({ passed: z.boolean() }).passthrough(),
    cv: z.array(z.unknown()).optional(),
    // p_full is null when the state's timeouts are unknown (the full variant does not apply).
    parity_sample: z.array(z.object({ state: LiveStateSchema, p_full: num.nullable(), p_no_timeouts: num })).optional(),
  })
  .refine((m) => m.status !== 'shipped' || m.gate.passed, { message: 'status is "shipped" but gate.passed is false' })
  .refine((m) => !specFeatures(m.variants.no_timeouts).some(usesTimeouts), { message: 'the no_timeouts variant reads a timeout feature' })
  .refine((m) => m.variants.full.family === m.selected_family && m.variants.no_timeouts.family === m.selected_family, {
    message: 'variant family differs from selected_family',
  });
export type LiveWpModel = z.infer<typeof LiveWpModelSchema>;

/** The validated model, or null (with the first problem) when the payload fails the contract. */
export function parseLiveWpModel(raw: unknown): { ok: true; model: LiveWpModel } | { ok: false; error: string } {
  const r = LiveWpModelSchema.safeParse(raw);
  if (r.success) return { ok: true, model: r.data };
  const issue = r.error.issues[0];
  return { ok: false, error: issue ? `${issue.path.join('.')}: ${issue.message}` : 'schema' };
}

// ---------------------------------------------------------------- state -> features
/** Live state, home perspective (contract section 1). Situation fields are null when the feed has none. */
export interface LiveWpState {
  lead: number;
  period: number;
  clockSec: number;
  pregameMargin: number;
  poss: 'home' | 'away' | null;
  down: number | null;
  ydsToGo: number | null;
  yardline100: number | null;
  homeTimeouts: number | null;
  awayTimeouts: number | null;
}
export type CompleteState = LiveWpState & { poss: 'home' | 'away'; down: number; ydsToGo: number; yardline100: number };

export function isComplete(s: LiveWpState): s is CompleteState {
  return s.poss != null && s.down != null && s.ydsToGo != null && s.yardline100 != null;
}

export type Variant = 'full' | 'no_timeouts';
export const chooseVariant = (s: Pick<LiveWpState, 'homeTimeouts' | 'awayTimeouts'>): Variant =>
  s.homeTimeouts != null && s.awayTimeouts != null ? 'full' : 'no_timeouts';

/** Index i with xs[i] <= v <= xs[i+1] and the weight of xs[i+1], v clamped to the grid. */
function bracket(xs: readonly number[], v: number): [number, number] {
  const n = xs.length;
  if (n === 1 || v <= xs[0]) return [0, 0];
  if (v >= xs[n - 1]) return [n - 2, 1];
  let lo = 0;
  let hi = n - 1;
  while (hi - lo > 1) {
    const mid = (lo + hi) >> 1;
    if (xs[mid] <= v) lo = mid;
    else hi = mid;
  }
  return [lo, (v - xs[lo]) / (xs[lo + 1] - xs[lo])];
}

/** Linear interpolation on a grid, input clamped to the grid. */
export function interp1(xs: readonly number[], ys: readonly number[], v: number): number {
  const [i, w] = bracket(xs, v);
  return w === 0 ? ys[i] : ys[i] * (1 - w) + ys[i + 1] * w;
}

/** Bilinear interpolation, z[i][j] at (xs[i], ys[j]), inputs clamped to the grid. */
export function interp2(xs: readonly number[], ys: readonly number[], zz: readonly (readonly number[])[], u: number, v: number): number {
  const [i, a] = bracket(xs, u);
  const [j, b] = bracket(ys, v);
  const i1 = a === 0 ? i : i + 1;
  const j1 = b === 0 ? j : j + 1;
  return zz[i][j] * (1 - a) * (1 - b) + zz[i1][j] * a * (1 - b) + zz[i][j1] * (1 - a) * b + zz[i1][j1] * a * b;
}

/** Expected points for the offense at (down, ydsToGo, yardline100), from the exported table. */
export function epOff(t: EpTable, down: number, ydsToGo: number, yardline100: number): number {
  return interp2(t.ydstogo_breaks, t.yardline_breaks, t.values[down - 1], ydsToGo, yardline100);
}

/** Canonical feature values (contract section 2). Timeout features only when `variant` is 'full'. */
export function buildFeatures(s: CompleteState, model: Pick<LiveWpModel, 'feature_constants' | 'ep_table'>, variant: Variant): Record<string, number> {
  const secLeft = s.period <= REGULATION_PERIODS ? (REGULATION_PERIODS - s.period) * REGULATION_PERIOD_SEC + s.clockSec : s.clockSec;
  const fracLeft = secLeft / REGULATION_SEC;
  const possHome = s.poss === 'home' ? 1 : -1;
  const ep = epOff(model.ep_table, s.down, s.ydsToGo, s.yardline100);
  const f: Record<string, number> = {
    lead: s.lead,
    sec_left: secLeft,
    frac_left: fracLeft,
    is_ot: s.period > REGULATION_PERIODS ? 1 : 0,
    lead_scaled: s.lead / Math.sqrt(fracLeft + model.feature_constants.frac_eps),
    pregame_margin: s.pregameMargin,
    pregame_x_frac: s.pregameMargin * fracLeft,
    poss_home: possHome,
    down: s.down,
    ydstogo: s.ydsToGo,
    yardline_100: s.yardline100,
    ep_off: ep,
    ep_home: possHome * ep,
  };
  if (variant === 'full' && s.homeTimeouts != null && s.awayTimeouts != null) {
    f.home_timeouts = s.homeTimeouts;
    f.away_timeouts = s.awayTimeouts;
    f.timeouts_diff = s.homeTimeouts - s.awayTimeouts;
  }
  return f;
}

/** A feature or product value; null when a factor is absent. */
export function featureValue(features: Record<string, number>, name: string): number | null {
  const factors = featureFactors(name);
  if (!factors) return null;
  let v = 1;
  for (const k of factors) {
    const x = features[k];
    if (x === undefined || !Number.isFinite(x)) return null;
    v *= x;
  }
  return v;
}

// ---------------------------------------------------------------- evaluators (all return a home-win logit)
export const logistic = (z: number) => 1 / (1 + Math.exp(-z));

function need(features: Record<string, number>, name: string): number {
  const v = featureValue(features, name);
  if (v == null) throw new Error(`feature ${name} is not available`);
  return v;
}

function logitLogistic(spec: z.infer<typeof LogisticSpec>, f: Record<string, number>): number {
  let z = spec.intercept;
  for (const [name, c] of Object.entries(spec.coef)) z += c * need(f, name);
  return z;
}

function logitGam(spec: z.infer<typeof GamSpec>, f: Record<string, number>): number {
  let z = spec.intercept;
  for (const t of spec.terms) {
    if (t.type === 'linear') z += t.coef * need(f, t.feature);
    else if (t.type === 'smooth1d') z += interp1(t.x, t.y, need(f, t.feature));
    else z += interp2(t.x, t.y, t.z, need(f, t.features[0]), need(f, t.features[1]));
  }
  return z;
}

/**
 * One xgboost tree from its JSON dump. Goes `yes` when x < split_condition,
 * `missing` when x is null/NaN. Both sides are compared as 32-bit floats, as
 * xgboost stores features and thresholds.
 */
export function xgbTreeLeaf(node: XgbNode, f: Record<string, number>): number {
  let n = node;
  for (;;) {
    if (n.leaf !== undefined) return n.leaf;
    const x = featureValue(f, n.split!);
    const next = x == null || Number.isNaN(x) ? n.missing : Math.fround(x) < Math.fround(n.split_condition!) ? n.yes : n.no;
    const child = n.children!.find((c) => c.nodeid === next);
    if (!child) throw new Error(`xgboost node ${n.nodeid} has no child ${next}`);
    n = child;
  }
}

function logitXgb(spec: z.infer<typeof XgbSpec>, f: Record<string, number>): number {
  let z = spec.base_margin;
  for (const t of spec.trees) z += xgbTreeLeaf(t, f);
  return z;
}

function logitNnet(spec: z.infer<typeof NnetSpec>, f: Record<string, number>): number {
  const x = spec.features.map((name, k) => (need(f, name) - spec.center[k]) / spec.scale[k]);
  let z = spec.b2;
  spec.W1.forEach((row, i) => {
    let a = spec.b1[i];
    for (let k = 0; k < row.length; k++) a += row[k] * x[k];
    z += spec.W2[i] * logistic(a);
  });
  return z;
}

/** Home-win logit z of one model spec on a feature vector. Throws if a needed feature is absent. */
export function specLogit(spec: ModelSpec, features: Record<string, number>): number {
  switch (spec.family) {
    case 'logistic':
      return logitLogistic(spec, features);
    case 'gam':
      return logitGam(spec, features);
    case 'xgboost':
      return logitXgb(spec, features);
    case 'nnet':
      return logitNnet(spec, features);
  }
}

/** Model probability for a complete state and a given variant (no shipping check; used by the parity test). */
export function variantHomeWp(s: CompleteState, model: LiveWpModel, variant: Variant): number {
  return logistic(specLogit(model.variants[variant], buildFeatures(s, model, variant)));
}

// ---------------------------------------------------------------- live entry point
export interface FallbackArgs {
  /** Game phase from the feed; 'pre' and 'post' always use today's formula (tipoff number, settled result). */
  phase: GamePhase;
  sigma: number;
}
export type WpSource = 'situation_full' | 'situation_no_timeouts' | 'score_clock';

/** Live home win probability and which model produced it. */
export function situationHomeWpDetail(s: LiveWpState, model: LiveWpModel | null, fb: FallbackArgs): { wp: number; source: WpSource } {
  const scoreClock = () => ({
    wp: liveHomeWp({ state: fb.phase, lead: s.lead, period: s.period, clockSec: s.clockSec, margin: s.pregameMargin, sigma: fb.sigma }),
    source: 'score_clock' as const,
  });
  if (fb.phase !== 'in' || !model || model.status !== 'shipped' || !isComplete(s)) return scoreClock();
  const variant = chooseVariant(s);
  try {
    const wp = variantHomeWp(s, model, variant);
    if (!Number.isFinite(wp)) return scoreClock();
    return { wp, source: variant === 'full' ? 'situation_full' : 'situation_no_timeouts' };
  } catch {
    return scoreClock();
  }
}

/** Live home win probability: the situation model when shipped and the situation is complete, else today's formula. */
export function situationHomeWp(s: LiveWpState, model: LiveWpModel | null, fb: FallbackArgs): number {
  return situationHomeWpDetail(s, model, fb).wp;
}
