/**
 * The two things a sport supplies to the shared flow layer (front-office#429, epic #419
 * decision 1): its win-probability model and its data adapter. Types in contracts.d.ts.
 * Everything else (archive format, producer, replay, chart points, the match check) is shared.
 *
 * SportWpModel     { sport, version, homeWp(input) }
 *   homeWp gives the home team's win probability for one model input, or null when an input
 *   it needs is missing (never a stand-in figure). `version` is written into every archive
 *   the model's numbers go into (archive.js modelVersion).
 *
 * SportFlowAdapter { sport, regulationPeriods, scheduleDate, listGames, buildArchive,
 *                    wpInputsFor, modelInputs, liveInput, gameSec, burstOf }
 *   play-by-play -> archive rows:  listGames, buildArchive (header and plays, no homeWp)
 *   game state   -> model inputs:  wpInputsFor (pre-game inputs per game),
 *                                  modelInputs (one input per stored play),
 *                                  liveInput (the live view's current game state)
 *   replay and chart:              gameSec (x position of a play), burstOf (replay step)
 *   optional siteText (boolean, off unless true): the producer writes each play's text with the
 *   site's wording library and the rows carry no provider sentence (producer.js; NBA_analytics#590).
 */

export const MODEL_KEYS = ['sport', 'version', 'homeWp'];
export const ADAPTER_FUNCTIONS = ['scheduleDate', 'listGames', 'buildArchive', 'wpInputsFor', 'modelInputs', 'liveInput', 'gameSec', 'burstOf'];

/** Problems with a sport's model object ([] when it meets the contract). */
export function modelProblems(m) {
  if (m == null || typeof m !== 'object') return ['model: not an object'];
  const out = [];
  if (typeof m.sport !== 'string' || !m.sport) out.push('model.sport: not a non-empty string');
  if (typeof m.version !== 'string' || !m.version) out.push('model.version: not a non-empty string');
  if (typeof m.homeWp !== 'function') out.push('model.homeWp: not a function');
  return out;
}

/** Problems with a sport's adapter ([] when it meets the contract). `only` limits the functions checked. */
export function adapterProblems(a, only = ADAPTER_FUNCTIONS) {
  if (a == null || typeof a !== 'object') return ['adapter: not an object'];
  const out = [];
  if (typeof a.sport !== 'string' || !a.sport) out.push('adapter.sport: not a non-empty string');
  if (!(Number.isInteger(a.regulationPeriods) && a.regulationPeriods >= 1)) out.push('adapter.regulationPeriods: not a whole number >= 1');
  for (const f of only) if (typeof a[f] !== 'function') out.push(`adapter.${f}: not a function`);
  if (a.siteText !== undefined && typeof a.siteText !== 'boolean') out.push('adapter.siteText: not true or false');
  return out;
}

/**
 * Home win probability after each play of an archive-shaped game ({ home, away, wpInputs,
 * plays }), through the sport's adapter and model. All or nothing: null when the game has no
 * pre-game inputs or the model gives null for any play, so an archive never stores a partial
 * curve.
 */
export function playHomeWps(game, adapter, model) {
  const w = game.wpInputs;
  if (w == null || !Object.values(w).some((v) => v != null)) return null;
  const inputs = adapter.modelInputs(game);
  if (!Array.isArray(inputs) || inputs.length !== game.plays.length) throw new Error(`${adapter.sport} modelInputs gave ${inputs?.length} inputs for ${game.plays.length} plays`);
  const wps = [];
  for (const x of inputs) {
    const wp = model.homeWp(x);
    if (wp == null) return null;
    wps.push(wp);
  }
  return wps;
}
