/**
 * MLB archive adapter for the flow match check (front-office#434).
 *
 * MLB had no flow code before the shared layer: its archives are written by the shared
 * producer with MLB's adapter (MLB-Analytics web/lib/flow/mlbFlow.js) and the shared model
 * (shared-ui/live/wp/mlbLiveWp.js). This is an independent reading of the same archive
 * fields, written from the archive format alone, so the check still catches a stored curve
 * that the current model and model file would not give (a changed model file, an edited
 * archive, an adapter that reads the wrong field).
 *
 * After each play the input is the state before the next plate appearance: the play's
 * inning, half, outs and runners after it (`mlb` block), the score after it, and the game's
 * pre-game inputs (`wpInputs.pregameHomeWp`, `wpInputs.postseason`).
 *
 * Model: <web>/public/data/live/live_wp_model.json. The 2026 archives were written with the
 * fit that holds 2026 out (ADR 0003). After a refit (front-office#436) this check compares
 * them with the new model file, so expect it to fail for MLB until they are rewritten or the
 * check is pointed at the model version each archive records.
 *
 * Live part: MLB has no sport TypeScript to take golden values from, so its golden cases are
 * the R values in the exported model (shared-ui/live/wp/_fixtures/mlb_live_wp_model.json,
 * parity_sample), reproduced within the shared normal CDF's accuracy.
 */
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { liveHomeWp, parseMlbLiveWpModel, tableWp } from '../../../shared-ui/live/wp/mlbLiveWp.js';

export const sport = 'mlb';
export const liveModules = ['mlbLiveWp'];
const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
/** The R values are reproduced within the accuracy of common.js normCdf / normInv. */
export const LIVE_TOLERANCE = 1e-6;

export function loadContext(webDir) {
  const file = join(webDir, 'public/data/live/live_wp_model.json');
  if (!existsSync(file)) return { ok: false, error: `missing ${file}` };
  const r = parseMlbLiveWpModel(JSON.parse(readFileSync(file, 'utf8')));
  if (!r.ok) return { ok: false, error: `live_wp_model.json: ${r.error}` };
  return { ok: true, ctx: { model: r.model } };
}

/** Model input after each stored play. */
export function modelInputs(archive) {
  const w = archive.wpInputs ?? {};
  return archive.plays.map((p) => ({
    state: 'in',
    pregameHomeProb: w.pregameHomeWp ?? null,
    postseason: w.postseason === 1,
    inning: p.period,
    half: p.mlb?.half ?? null,
    outs: p.mlb?.outs ?? null,
    bases: p.mlb?.bases ?? null,
    lead: p.homeScore - p.awayScore,
  }));
}

export function createAdapter(webDir) {
  const r = loadContext(webDir);
  if (!r.ok) return r;
  const { model } = r.ctx;
  return {
    ok: true,
    adapter: { sport, regulationPeriods: 9, modelInputs },
    model: { sport, version: model.modelVersion, homeWp: (x) => liveHomeWp({ ...x, model }) },
  };
}

/** Live golden cases: the R parity sample in the shared fixture. */
export function checkLiveCases() {
  const raw = JSON.parse(readFileSync(join(ROOT, 'shared-ui/live/wp/_fixtures/mlb_live_wp_model.json'), 'utf8'));
  const parsed = parseMlbLiveWpModel(raw);
  if (!parsed.ok) return { cases: 0, failed: [`fixture: ${parsed.error}`] };
  const model = parsed.model;
  const failed = [];
  for (const c of raw.parity_sample ?? []) {
    const s = { inning: c.inning, half: c.half, outs: c.outs, bases: c.bases, lead: c.lead };
    const id = `${c.variant} ${c.inning}${c.half[0]} ${c.outs}o b${c.bases} lead ${c.lead} p ${c.pregame_home_prob}`;
    if (tableWp(model, s, c.variant) !== c.table_wp) failed.push(`${id}: table value differs`);
    const wp = liveHomeWp({ state: 'in', model, pregameHomeProb: c.pregame_home_prob, postseason: c.variant === 'postseason', ...s });
    if (!(Math.abs(wp - c.wp) <= LIVE_TOLERANCE)) failed.push(`${id}: got ${wp}, R ${c.wp}`);
  }
  return { cases: (raw.parity_sample ?? []).length, failed };
}
