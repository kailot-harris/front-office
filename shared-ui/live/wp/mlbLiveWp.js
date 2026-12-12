/**
 * MLB live win probability (front-office#433, PAR-5; epic #419). Framework-free ES module,
 * types in mlbLiveWp.d.ts. The site's own model (ADR 0002): a win-expectancy table by
 * inning, half, outs, base state and score difference, fitted in R from past MLB
 * play-by-play (MLB-Analytics mlb_live_wp_model.R; 2026 held out of the fit, ADR 0003), and
 * shifted by the site's pre-game prediction, the same approach as NBA and NFL:
 *
 *   P(home win) = Phi( Phi^-1(WE) + (Phi^-1(p) - Phi^-1(WE0)) * sqrt(f) )
 *
 * WE  = the table value for the state (an average home team against an average road team)
 * WE0 = the table value at the first pitch (inning 1, top, 0 outs, bases empty, tied)
 * p   = the logged pre-game home win probability
 * f   = share of the 54 regulation outs still to be played (1 at the first pitch; in extra
 *       innings the current inning's outs only, as NBA/NFL handle overtime)
 *
 * At the first pitch this is p exactly. It is the NBA/NFL formula
 * Phi((lead + m f) / (sigma sqrt f)) with the score-and-time part replaced by the table.
 *
 * This file holds no model figures: the table, its encoding and the regulation outs all come
 * from the exported `live_wp_model.json` (parseMlbLiveWpModel checks it). No clock.
 * No-made-up-numbers rule: a missing or invalid input gives null, never a figure.
 */
import { isFiniteNumber, normCdf, normInv, settled } from './common.js';

export { TIPOFF_GATE, normCdf, normInv, upsetStatus } from './common.js';

export const REGULATION_INNINGS = 9;
export const HALVES = Object.freeze(['top', 'bottom']);
/** Table variants: extra innings start with a runner on second (regular season) or empty (postseason). */
export const VARIANTS = Object.freeze(['regular_season', 'postseason']);
/** Base-state bitmask: 1 = runner on first, 2 = second, 4 = third. */
export const basesMask = (first, second, third) => (first ? 1 : 0) + (second ? 2 : 0) + (third ? 4 : 0);

const isInt = (v) => Number.isInteger(v);
const isProb = (p) => isFiniteNumber(p) && p > 0 && p < 1;

// ---------------------------------------------------------------- the export check
/** The validated model, or { ok: false, error } (the first problem) when it fails the contract. */
export function parseMlbLiveWpModel(raw) {
  const fail = (error) => ({ ok: false, error });
  if (raw == null || typeof raw !== 'object' || Array.isArray(raw)) return fail('model: expected object');
  if (raw.schema_version !== 1) return fail('schema_version: expected 1');
  if (raw.sport !== 'mlb') return fail('sport: expected "mlb"');
  if (typeof raw.model_version !== 'string' || raw.model_version === '') return fail('model_version: expected string');
  const enc = raw.encoding;
  if (enc == null || typeof enc !== 'object') return fail('encoding: expected object');
  const { lead_min: leadMin, lead_max: leadMax } = enc;
  if (!isInt(leadMin) || !isInt(leadMax) || leadMin >= 0 || leadMax <= 0) return fail('encoding.lead_min / lead_max: expected integers around 0');
  const outs = raw.pregame_shift?.regulation_outs;
  if (!isInt(outs) || outs <= 0) return fail('pregame_shift.regulation_outs: expected a positive integer');
  const starts = raw.extras_start_bases;
  const nLead = leadMax - leadMin + 1;
  const tables = {};
  for (const v of VARIANTS) {
    const t = raw.tables?.[v];
    if (!isInt(starts?.[v]) || starts[v] < 0 || starts[v] > 7) return fail(`extras_start_bases.${v}: expected 0..7`);
    if (!Array.isArray(t) || t.length !== REGULATION_INNINGS + 1) return fail(`tables.${v}: expected ${REGULATION_INNINGS + 1} innings`);
    for (let i = 0; i < t.length; i++) {
      if (!Array.isArray(t[i]) || t[i].length !== 2) return fail(`tables.${v}.${i}: expected 2 halves`);
      for (let h = 0; h < 2; h++) {
        if (!Array.isArray(t[i][h]) || t[i][h].length !== 3) return fail(`tables.${v}.${i}.${h}: expected 3 out counts`);
        for (let o = 0; o < 3; o++) {
          if (!Array.isArray(t[i][h][o]) || t[i][h][o].length !== 8) return fail(`tables.${v}.${i}.${h}.${o}: expected 8 base states`);
          for (let b = 0; b < 8; b++) {
            const row = t[i][h][o][b];
            if (!Array.isArray(row) || row.length !== nLead) return fail(`tables.${v}.${i}.${h}.${o}.${b}: expected ${nLead} leads`);
            if (!row.every((x) => isFiniteNumber(x) && x >= 0 && x <= 1)) return fail(`tables.${v}.${i}.${h}.${o}.${b}: values must be in [0, 1]`);
          }
        }
      }
    }
    tables[v] = t;
  }
  return {
    ok: true,
    model: {
      modelVersion: raw.model_version,
      leadMin,
      leadMax,
      regulationOuts: outs,
      extrasStartBases: { regular_season: starts.regular_season, postseason: starts.postseason },
      tables,
    },
  };
}

// ---------------------------------------------------------------- state
/**
 * The state before the next plate appearance, or a settled result. A half with 3 outs is
 * over: it moves to the start of the next half (bases empty, or the extra-inning runner), or
 * ends the game (home ahead after the top of the 9th or later; any lead after the bottom of
 * the 9th or later). The home team ahead in the bottom of the 9th or later has won (walk-off).
 * Returns { settled: 0 | 0.5 | 1 } or { inning, half, outs, bases, lead }; null if invalid.
 */
export function nextState({ inning, half, outs, bases, lead }, model, variant = 'regular_season') {
  if (!isInt(inning) || inning < 1 || !HALVES.includes(half) || !isInt(outs) || outs < 0 || outs > 3) return null;
  if (!isInt(lead) || !isInt(bases) || bases < 0 || bases > 7) return null;
  if (!model || !VARIANTS.includes(variant)) return null;
  const late = inning >= REGULATION_INNINGS;
  if (half === 'bottom' && late && lead > 0) return { settled: 1 };
  if (outs < 3) return { inning, half, outs, bases, lead };
  if (half === 'top') {
    if (late && lead > 0) return { settled: 1 };
    return { inning, half: 'bottom', outs: 0, bases: startBases(inning, model, variant), lead };
  }
  if (late && lead !== 0) return { settled: settled(lead) };
  return { inning: inning + 1, half: 'top', outs: 0, bases: startBases(inning + 1, model, variant), lead };
}

const startBases = (inning, model, variant) => (inning > REGULATION_INNINGS ? model.extrasStartBases[variant] : 0);

/** Share of regulation outs still to be played; extra innings count the current inning's outs. */
export function remainingFraction(inning, half, outs, model) {
  const i = Math.min(inning, REGULATION_INNINGS);
  const left = (REGULATION_INNINGS - i) * 6 + (3 - outs) + (half === 'top' ? 3 : 0);
  return left / model.regulationOuts;
}

/** Table win expectancy for the home team (no pre-game shift); null when an input is invalid. */
export function tableWp(model, { inning, half, outs, bases, lead }, variant = 'regular_season') {
  const s = nextState({ inning, half, outs, bases, lead }, model, variant);
  if (s == null) return null;
  if ('settled' in s) return s.settled;
  const i = Math.min(s.inning, REGULATION_INNINGS + 1) - 1;
  const d = Math.min(Math.max(s.lead, model.leadMin), model.leadMax) - model.leadMin;
  return model.tables[variant][i][s.half === 'top' ? 0 : 1][s.outs][s.bases][d];
}

/** Table value at the first pitch (WE0). */
export const firstPitchWp = (model, variant = 'regular_season') =>
  model.tables[variant][0][0][0][0][-model.leadMin];

/**
 * Live probability that the home team wins, or null when an input it needs is missing.
 *   state           'pre' | 'in' | 'post'
 *   pregameHomeProb the logged pre-game home win probability, in (0, 1)
 *   lead            home runs minus away runs
 *   inning, half, outs, bases  the game state before the next plate appearance
 *   postseason      true in the postseason (no extra-inning runner)
 */
export function liveHomeWp({ state, model, pregameHomeProb, inning, half, outs, bases, lead, postseason = false } = {}) {
  if (state !== 'pre' && state !== 'in' && state !== 'post') return null;
  if (state === 'post') return isFiniteNumber(lead) ? settled(lead) : null;
  if (!isProb(pregameHomeProb)) return null;
  if (state === 'pre') return pregameHomeProb;
  if (!model) return null;
  const variant = postseason ? 'postseason' : 'regular_season';
  const s = nextState({ inning, half, outs, bases, lead }, model, variant);
  if (s == null) return null;
  if ('settled' in s) return s.settled;
  const we = tableWp(model, s, variant);
  if (!isFiniteNumber(we)) return null;
  if (we <= 0 || we >= 1) return we;
  const we0 = firstPitchWp(model, variant);
  const f = remainingFraction(s.inning, s.half, s.outs, model);
  return normCdf(normInv(we) + (normInv(pregameHomeProb) - normInv(we0)) * Math.sqrt(f));
}
