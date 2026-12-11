/**
 * NFL situation-aware live win probability (front-office#352; moved from NFL Analytics
 * web/lib/live/situationWp.ts, NFL_analytics#281), evaluated in the browser from the sport's
 * `public/data/live_wp_model.json`, which the R research exports (interface contract
 * "live WP model export v1"). Framework-free ES module, types in nflSituationWp.d.ts.
 *
 * This file holds no model figures: every coefficient, tree, weight, table and constant comes
 * from the exported file. It implements
 *   - parseLiveWpModel, a hand-written check of the export that accepts exactly what the sport
 *     app's zod schema accepted (and returns the same cleaned object: unknown keys dropped,
 *     except under `gate`); _fixtures/parity.json holds the cases both were run on,
 *   - the canonical feature builder (contract section 2),
 *   - one evaluator per model family (logistic, gam, xgboost, nnet), each returning a
 *     home-win logit z, and
 *   - situationHomeWp, which uses the model only when the export says it shipped and the live
 *     situation is complete, and otherwise returns the score-and-clock liveHomeWp unchanged.
 *
 * Variant choice: `full` when both timeout counts are known, `no_timeouts` otherwise (never
 * imputed). No-made-up-numbers rule: when the lead, period, clock or pre-game margin is missing
 * the result is null, not a number.
 */
import { isFiniteNumber } from './common.js';
import { liveHomeWp, REGULATION_PERIOD_SEC, REGULATION_PERIODS, REGULATION_SEC } from './nflLiveWp.js';

// ---------------------------------------------------------------- features
/** Canonical feature names (contract section 2). Timeout features exist only in the `full` variant. */
export const BASE_FEATURES = Object.freeze([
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
]);
export const TIMEOUT_FEATURES = Object.freeze(['home_timeouts', 'away_timeouts', 'timeouts_diff']);
const CANONICAL = new Set([...BASE_FEATURES, ...TIMEOUT_FEATURES]);
const TIMEOUT_SET = new Set(TIMEOUT_FEATURES);

/** Factors of a feature name: "a" -> [a], "a*b" -> [a, b], "a*b*c" -> [a, b, c]; null if not canonical. */
export function featureFactors(name) {
  const parts = name.split('*');
  if (parts.length > 3) return null;
  return parts.every((p) => CANONICAL.has(p)) ? parts : null;
}
const usesTimeouts = (name) => (featureFactors(name) ?? []).some((f) => TIMEOUT_SET.has(f));

/** Every feature a spec reads. */
export function specFeatures(spec) {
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

// ---------------------------------------------------------------- the export check
// Mirrors the sport app's zod (3.25) schema rule for rule. Each check returns the cleaned
// value or throws Invalid; parseLiveWpModel turns the first problem into { ok: false, error }.
class Invalid extends Error {
  constructor(path, message) {
    super(message);
    this.path = path;
  }
}
const invalid = (path, message) => {
  throw new Invalid(path, message);
};
const isPlainObject = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);

function isNumber(v, path) {
  if (typeof v !== 'number' || Number.isNaN(v)) invalid(path, 'Expected number');
  return v;
}
function finite(v, path) {
  isNumber(v, path);
  if (!Number.isFinite(v)) invalid(path, 'Number must be finite');
  return v;
}
function integer(v, path) {
  isNumber(v, path);
  if (!Number.isInteger(v)) invalid(path, 'Expected integer, received float');
  return v;
}
function string(v, path) {
  if (typeof v !== 'string') invalid(path, 'Expected string');
  return v;
}
function literal(v, want, path) {
  if (v !== want) invalid(path, `Invalid literal value, expected ${JSON.stringify(want)}`);
  return v;
}
function oneOf(v, options, path) {
  if (typeof v !== 'string' || !options.includes(v)) invalid(path, `Expected ${options.map((o) => `'${o}'`).join(' | ')}`);
  return v;
}
function object(v, path) {
  if (!isPlainObject(v)) invalid(path, 'Expected object');
  return v;
}
function array(v, path, item, min = 0) {
  if (!Array.isArray(v)) invalid(path, 'Expected array');
  if (v.length < min) invalid(path, `Array must contain at least ${min} element(s)`);
  return v.map((x, i) => item(x, [...path, i]));
}
function union(v, path, branches) {
  for (const branch of branches) {
    try {
      return branch(v, path);
    } catch (e) {
      if (!(e instanceof Invalid)) throw e;
    }
  }
  return invalid(path, 'Invalid input');
}
const increasing = (a) => a.every((v, i) => i === 0 || v > a[i - 1]);

function featureName(v, path) {
  string(v, path);
  if (featureFactors(v) == null) invalid(path, 'not a canonical feature');
  return v;
}
function grid(v, path) {
  const a = array(v, path, finite, 1);
  if (!increasing(a)) invalid(path, 'grid must be strictly increasing');
  return a;
}
const finiteArray = (v, path) => array(v, path, finite);

function logisticSpec(v, path) {
  object(v, path);
  const out = { family: literal(v.family, 'logistic', [...path, 'family']), intercept: finite(v.intercept, [...path, 'intercept']) };
  object(v.coef, [...path, 'coef']);
  const coef = {};
  for (const key in v.coef) {
    if (key === '__proto__') continue;
    featureName(key, [...path, 'coef', key]);
    coef[key] = finite(v.coef[key], [...path, 'coef', key]);
  }
  out.coef = coef;
  return out;
}

function gamTerm(v, path) {
  return union(v, path, [
    (t, p) => {
      object(t, p);
      return { type: literal(t.type, 'linear', [...p, 'type']), feature: featureName(t.feature, [...p, 'feature']), coef: finite(t.coef, [...p, 'coef']) };
    },
    (t, p) => {
      object(t, p);
      const out = {
        type: literal(t.type, 'smooth1d', [...p, 'type']),
        feature: featureName(t.feature, [...p, 'feature']),
        x: grid(t.x, [...p, 'x']),
        y: finiteArray(t.y, [...p, 'y']),
      };
      if (out.x.length !== out.y.length) invalid(p, 'smooth1d x and y differ in length');
      return out;
    },
    (t, p) => {
      object(t, p);
      const type = literal(t.type, 'smooth2d', [...p, 'type']);
      if (!Array.isArray(t.features)) invalid([...p, 'features'], 'Expected array');
      if (t.features.length !== 2) invalid([...p, 'features'], 'Array must contain exactly 2 element(s)');
      const out = {
        type,
        features: [featureName(t.features[0], [...p, 'features', 0]), featureName(t.features[1], [...p, 'features', 1])],
        x: grid(t.x, [...p, 'x']),
        y: grid(t.y, [...p, 'y']),
        z: array(t.z, [...p, 'z'], finiteArray),
      };
      if (!(out.z.length === out.x.length && out.z.every((row) => row.length === out.y.length))) {
        invalid(p, 'smooth2d z must be len(x) by len(y)');
      }
      return out;
    },
  ]);
}

function gamSpec(v, path) {
  object(v, path);
  return {
    family: literal(v.family, 'gam', [...path, 'family']),
    intercept: finite(v.intercept, [...path, 'intercept']),
    terms: array(v.terms, [...path, 'terms'], gamTerm),
  };
}

function xgbNode(v, path) {
  return union(v, path, [
    (n, p) => {
      object(n, p);
      return { nodeid: integer(n.nodeid, [...p, 'nodeid']), leaf: finite(n.leaf, [...p, 'leaf']) };
    },
    (n, p) => {
      object(n, p);
      return {
        nodeid: integer(n.nodeid, [...p, 'nodeid']),
        split: string(n.split, [...p, 'split']),
        split_condition: finite(n.split_condition, [...p, 'split_condition']),
        yes: integer(n.yes, [...p, 'yes']),
        no: integer(n.no, [...p, 'no']),
        missing: integer(n.missing, [...p, 'missing']),
        children: array(n.children, [...p, 'children'], xgbNode, 1),
      };
    },
  ]);
}

function xgbSpec(v, path) {
  object(v, path);
  const out = {
    family: literal(v.family, 'xgboost', [...path, 'family']),
    base_margin: finite(v.base_margin, [...path, 'base_margin']),
    features: array(v.features, [...path, 'features'], featureName, 1),
    trees: array(v.trees, [...path, 'trees'], xgbNode),
  };
  const allowed = new Set(out.features);
  const ok = (n) => (n.children ? n.split != null && allowed.has(n.split) && n.children.every(ok) : true);
  if (!out.trees.every(ok)) invalid(path, 'a tree splits on a feature not in `features`');
  return out;
}

function nnetSpec(v, path) {
  object(v, path);
  const s = {
    family: literal(v.family, 'nnet', [...path, 'family']),
    features: array(v.features, [...path, 'features'], featureName, 1),
    center: finiteArray(v.center, [...path, 'center']),
    scale: finiteArray(v.scale, [...path, 'scale']),
    W1: array(v.W1, [...path, 'W1'], finiteArray, 1),
    b1: finiteArray(v.b1, [...path, 'b1']),
    W2: finiteArray(v.W2, [...path, 'W2']),
    b2: finite(v.b2, [...path, 'b2']),
  };
  const lined =
    s.center.length === s.features.length &&
    s.scale.length === s.features.length &&
    s.scale.every((x) => x !== 0) &&
    s.W1.every((row) => row.length === s.features.length) &&
    s.b1.length === s.W1.length &&
    s.W2.length === s.W1.length;
  if (!lined) invalid(path, 'nnet dimensions do not line up');
  return s;
}

const modelSpec = (v, path) => union(v, path, [logisticSpec, gamSpec, xgbSpec, nnetSpec]);

function epTable(v, path) {
  object(v, path);
  const t = {
    ydstogo_breaks: grid(v.ydstogo_breaks, [...path, 'ydstogo_breaks']),
    yardline_breaks: grid(v.yardline_breaks, [...path, 'yardline_breaks']),
    values: array(v.values, [...path, 'values'], (d, p) => array(d, p, finiteArray)),
  };
  if (t.values.length !== 4) invalid([...path, 'values'], 'Array must contain exactly 4 element(s)');
  if (!t.values.every((d) => d.length === t.ydstogo_breaks.length && d.every((row) => row.length === t.yardline_breaks.length))) {
    invalid(path, 'ep_table values must be 4 x len(ydstogo_breaks) x len(yardline_breaks)');
  }
  return t;
}

function timeouts(v, path) {
  if (v === null) return null;
  if (v === 0 || v === 1 || v === 2 || v === 3) return v;
  return invalid(path, 'Invalid input');
}

function liveState(v, path) {
  object(v, path);
  const period = integer(v.period, [...path, 'period']);
  if (!(period > 0)) invalid([...path, 'period'], 'Number must be greater than 0');
  const down = integer(v.down, [...path, 'down']);
  if (down < 1 || down > 4) invalid([...path, 'down'], 'Number must be between 1 and 4');
  return {
    lead: finite(v.lead, [...path, 'lead']),
    period,
    clockSec: finite(v.clockSec, [...path, 'clockSec']),
    pregameMargin: finite(v.pregameMargin, [...path, 'pregameMargin']),
    poss: oneOf(v.poss, ['home', 'away'], [...path, 'poss']),
    down,
    ydsToGo: finite(v.ydsToGo, [...path, 'ydsToGo']),
    yardline100: finite(v.yardline100, [...path, 'yardline100']),
    homeTimeouts: timeouts(v.homeTimeouts, [...path, 'homeTimeouts']),
    awayTimeouts: timeouts(v.awayTimeouts, [...path, 'awayTimeouts']),
  };
}

function paritySampleEntry(v, path) {
  object(v, path);
  return {
    state: liveState(v.state, [...path, 'state']),
    p_full: v.p_full === null ? null : finite(v.p_full, [...path, 'p_full']),
    p_no_timeouts: finite(v.p_no_timeouts, [...path, 'p_no_timeouts']),
  };
}

function liveWpModel(v) {
  const path = [];
  object(v, path);
  const fc = object(v.feature_constants, ['feature_constants']);
  const fracEps = finite(fc.frac_eps, ['feature_constants', 'frac_eps']);
  if (fracEps < 0) invalid(['feature_constants', 'frac_eps'], 'Number must be greater than or equal to 0');
  const variants = object(v.variants, ['variants']);
  const gate = object(v.gate, ['gate']);
  if (typeof gate.passed !== 'boolean') invalid(['gate', 'passed'], 'Expected boolean');
  const m = {
    schema_version: literal(v.schema_version, 1, ['schema_version']),
    generated_at: string(v.generated_at, ['generated_at']),
    code_commit: string(v.code_commit, ['code_commit']),
    status: oneOf(v.status, ['shipped', 'not_shipped'], ['status']),
    selected_family: oneOf(v.selected_family, ['logistic', 'gam', 'xgboost', 'nnet'], ['selected_family']),
    feature_constants: { frac_eps: fracEps },
    ep_table: epTable(v.ep_table, ['ep_table']),
    variants: { full: modelSpec(variants.full, ['variants', 'full']), no_timeouts: modelSpec(variants.no_timeouts, ['variants', 'no_timeouts']) },
    gate: { ...gate },
  };
  if (v.cv !== undefined) m.cv = array(v.cv, ['cv'], (x) => x);
  if (v.parity_sample !== undefined) m.parity_sample = array(v.parity_sample, ['parity_sample'], paritySampleEntry);
  if (m.status === 'shipped' && !m.gate.passed) invalid([], 'status is "shipped" but gate.passed is false');
  if (specFeatures(m.variants.no_timeouts).some(usesTimeouts)) invalid([], 'the no_timeouts variant reads a timeout feature');
  if (!(m.variants.full.family === m.selected_family && m.variants.no_timeouts.family === m.selected_family)) {
    invalid([], 'variant family differs from selected_family');
  }
  return m;
}

/** The validated model, or { ok: false, error } (the first problem) when the payload fails the contract. */
export function parseLiveWpModel(raw) {
  try {
    return { ok: true, model: liveWpModel(raw) };
  } catch (e) {
    if (e instanceof Invalid) return { ok: false, error: `${e.path.join('.')}: ${e.message}` };
    return { ok: false, error: `: ${e && e.message ? e.message : 'schema'}` };
  }
}

// ---------------------------------------------------------------- state -> features
/** Is the situation complete (possession, down, distance and field position all known)? */
export function isComplete(s) {
  return s.poss != null && s.down != null && s.ydsToGo != null && s.yardline100 != null;
}

/** `full` when both timeout counts are known, else `no_timeouts` (never imputed). */
export const chooseVariant = (s) => (s.homeTimeouts != null && s.awayTimeouts != null ? 'full' : 'no_timeouts');

/** Index i with xs[i] <= v <= xs[i+1] and the weight of xs[i+1], v clamped to the grid. */
function bracket(xs, v) {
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
export function interp1(xs, ys, v) {
  const [i, w] = bracket(xs, v);
  return w === 0 ? ys[i] : ys[i] * (1 - w) + ys[i + 1] * w;
}

/** Bilinear interpolation, z[i][j] at (xs[i], ys[j]), inputs clamped to the grid. */
export function interp2(xs, ys, zz, u, v) {
  const [i, a] = bracket(xs, u);
  const [j, b] = bracket(ys, v);
  const i1 = a === 0 ? i : i + 1;
  const j1 = b === 0 ? j : j + 1;
  return zz[i][j] * (1 - a) * (1 - b) + zz[i1][j] * a * (1 - b) + zz[i][j1] * (1 - a) * b + zz[i1][j1] * a * b;
}

/** Expected points for the offense at (down, ydsToGo, yardline100), from the exported table. */
export function epOff(t, down, ydsToGo, yardline100) {
  return interp2(t.ydstogo_breaks, t.yardline_breaks, t.values[down - 1], ydsToGo, yardline100);
}

/** Canonical feature values (contract section 2). Timeout features only when `variant` is 'full'. */
export function buildFeatures(s, model, variant) {
  const secLeft = s.period <= REGULATION_PERIODS ? (REGULATION_PERIODS - s.period) * REGULATION_PERIOD_SEC + s.clockSec : s.clockSec;
  const fracLeft = secLeft / REGULATION_SEC;
  const possHome = s.poss === 'home' ? 1 : -1;
  const ep = epOff(model.ep_table, s.down, s.ydsToGo, s.yardline100);
  const f = {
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
export function featureValue(features, name) {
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
const sigmoid = (z) => 1 / (1 + Math.exp(-z));

/** Logistic link, logit -> probability; null when z is not a number (missing). */
export function logistic(z) {
  if (typeof z !== 'number' || Number.isNaN(z)) return null;
  return sigmoid(z);
}

function need(features, name) {
  const v = featureValue(features, name);
  if (v == null) throw new Error(`feature ${name} is not available`);
  return v;
}

function logitLogistic(spec, f) {
  let z = spec.intercept;
  for (const [name, c] of Object.entries(spec.coef)) z += c * need(f, name);
  return z;
}

function logitGam(spec, f) {
  let z = spec.intercept;
  for (const t of spec.terms) {
    if (t.type === 'linear') z += t.coef * need(f, t.feature);
    else if (t.type === 'smooth1d') z += interp1(t.x, t.y, need(f, t.feature));
    else z += interp2(t.x, t.y, t.z, need(f, t.features[0]), need(f, t.features[1]));
  }
  return z;
}

/**
 * One xgboost tree from its JSON dump. Goes `yes` when x < split_condition, `missing` when x
 * is null/NaN. Both sides are compared as 32-bit floats, as xgboost stores features and
 * thresholds.
 */
export function xgbTreeLeaf(node, f) {
  let n = node;
  for (;;) {
    if (n.leaf !== undefined) return n.leaf;
    const x = featureValue(f, n.split);
    const next = x == null || Number.isNaN(x) ? n.missing : Math.fround(x) < Math.fround(n.split_condition) ? n.yes : n.no;
    const child = n.children.find((c) => c.nodeid === next);
    if (!child) throw new Error(`xgboost node ${n.nodeid} has no child ${next}`);
    n = child;
  }
}

function logitXgb(spec, f) {
  let z = spec.base_margin;
  for (const t of spec.trees) z += xgbTreeLeaf(t, f);
  return z;
}

function logitNnet(spec, f) {
  const x = spec.features.map((name, k) => (need(f, name) - spec.center[k]) / spec.scale[k]);
  let z = spec.b2;
  spec.W1.forEach((row, i) => {
    let a = spec.b1[i];
    for (let k = 0; k < row.length; k++) a += row[k] * x[k];
    z += spec.W2[i] * sigmoid(a);
  });
  return z;
}

/** Home-win logit z of one model spec on a feature vector. Throws if a needed feature is absent. */
export function specLogit(spec, features) {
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

/** The lead, period, clock and pre-game margin are all present. */
const hasCore = (s) => isFiniteNumber(s.lead) && isFiniteNumber(s.period) && isFiniteNumber(s.clockSec) && isFiniteNumber(s.pregameMargin);
/** The situation fields are all real numbers (isComplete only checks they are not null). */
const hasSituation = (s) => isFiniteNumber(s.down) && isFiniteNumber(s.ydsToGo) && isFiniteNumber(s.yardline100);

/**
 * Model probability for a complete state and a given variant (no shipping check; used by the
 * parity test). Null when a state input is missing or the model gives no finite number.
 */
export function variantHomeWp(s, model, variant) {
  if (!s || !model || !hasCore(s) || !isComplete(s) || !hasSituation(s)) return null;
  const wp = sigmoid(specLogit(model.variants[variant], buildFeatures(s, model, variant)));
  return Number.isFinite(wp) ? wp : null;
}

// ---------------------------------------------------------------- live entry point
const NO_FIGURE = Object.freeze({ wp: null, source: null });

/**
 * Live home win probability and which model produced it; { wp: null, source: null } when an
 * input is missing. fb.phase 'pre' and 'post' always use the score-and-clock formula (the
 * kickoff number, the settled result).
 */
export function situationHomeWpDetail(s, model, fb) {
  if (!s || !fb) return NO_FIGURE;
  const scoreClock = () => {
    const wp = liveHomeWp({ state: fb.phase, lead: s.lead, period: s.period, clockSec: s.clockSec, margin: s.pregameMargin, sigma: fb.sigma });
    return wp == null ? NO_FIGURE : { wp, source: 'score_clock' };
  };
  if (fb.phase !== 'in' || !model || model.status !== 'shipped' || !isComplete(s)) return scoreClock();
  if (!hasCore(s)) return NO_FIGURE;
  const variant = chooseVariant(s);
  try {
    const wp = sigmoid(specLogit(model.variants[variant], buildFeatures(s, model, variant)));
    if (!Number.isFinite(wp)) return scoreClock();
    return { wp, source: variant === 'full' ? 'situation_full' : 'situation_no_timeouts' };
  } catch {
    return scoreClock();
  }
}

/** Live home win probability: the situation model when shipped and the situation is complete, else the score-and-clock formula. */
export function situationHomeWp(s, model, fb) {
  return situationHomeWpDetail(s, model, fb).wp;
}
