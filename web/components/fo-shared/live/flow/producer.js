/**
 * Shared game-flow archive producer (front-office#429; generalised from NBA Analytics
 * web/lib/flow/producer.ts, NBA_analytics#371). The sport supplies its adapter and model
 * (contracts.js); storage is passed in, so this module does no I/O of its own.
 *
 * Trigger-agnostic: every scheduling decision is made from `now`, the committed state and the
 * archived files, never from when or how often the job was started.
 *
 * Default run (no dates):
 *   1. Recompute the length medians from every archived file.
 *   2. Candidate dates: yesterday and today (the sport's schedule date) plus the date of every
 *      game still pending in state.
 *   3. A date's games are listed only if the state has no game on it yet (discovery) or one of
 *      its pending games is due (gate.js).
 *   4. A final game without a file: build the rows (adapter.buildArchive), add homeWp from the
 *      model (contracts.js playHomeWps) and the model version, validate (archive.js) and write.
 *      A due game that is not final: advance its back-off.
 * Backfill (dates given): every listed date is read, with a pause between feed requests, and
 * every final game without a file is archived. Idempotent: a game with a file is never fetched.
 *
 * Store: { readState(): state|null, writeState(state), listArchives(): archive[],
 *          hasArchive(gameId): boolean, writeArchive(gameId, archive),
 *          writeProviderRows?(gameId, rawArchive) }
 *
 * Site-written play text (kailot-harris/NBA_analytics#590, programme front-office#505), a
 * per-sport switch that is off unless the sport's adapter sets `siteText: true`:
 *   off  the rows are stored as the adapter built them; the archive is exactly what this module
 *        wrote before the switch existed (no `textVersion`, `text` untouched).
 *   on   the adapter puts no provider sentence in the rows (every row's `text` is null or
 *        absent; a row with text fails the game) and may hand the provider's sentences
 *        separately as `rows.providerText`, one entry (string or null) per play. Each play's
 *        `text` becomes describePlay's sentence (playText.js), the archive carries
 *        `textVersion`, and every sentence must pass the own-words check against the provider's
 *        in memory. Then the provider's rows go to the sport's private store
 *        (store.writeProviderRows, the layout tools/check_own_words.mjs reads) before they are
 *        dropped; only then is the archive written. Any failure fails that game closed: nothing
 *        is written and it stays pending. Error messages carry game ids, play orders and field
 *        values only, never a sentence or a store location.
 * The switch lives in the sport's own adapter, not in this shared file, so the shared files
 * stay byte-identical in every sport and each sport turns it on in its own repo.
 */
import { FLOW_SCHEMA_VERSION, archiveProblems } from './archive.js';
import { playHomeWps } from './contracts.js';
import { EMPTY_MEDIANS, afterArchived, afterNotFinal, computeMedians, gateGame, initialGameState, refreshExpectedEnd } from './gate.js';
import { PLAY_TEXT_VERSION, PlayTextError, describePlay, ownWordsCheck, rowNames } from './playText.js';

export const STATE_SCHEMA_VERSION = 1;
/** Archived entries older than this are dropped from state (their files keep runs idempotent). */
export const STATE_KEEP_DAYS = 3;
const DAY_MS = 24 * 3600 * 1000;

export const emptyState = () => ({ schemaVersion: STATE_SCHEMA_VERSION, medians: { ...EMPTY_MEDIANS }, games: {} });

/** YYYY-MM-DD dates from `from` to `to`, inclusive. */
export function datesBetween(from, to) {
  const out = [];
  const end = Date.parse(`${to}T00:00:00Z`);
  for (let t = Date.parse(`${from}T00:00:00Z`); t <= end; t += DAY_MS) out.push(new Date(t).toISOString().slice(0, 10));
  return out;
}

/** Whether a sport's adapter has turned site-written play text on (off unless exactly true). */
export const siteTextOn = (adapter) => adapter != null && adapter.siteText === true;

/**
 * The archive for one game from the adapter's rows: homeWp from the model, the version-2
 * header, validated. `{ ok, archive }` or `{ ok: false, error }`. With the adapter's
 * `siteText` on, see siteTextArchive: `{ ok, archive, providerRows }`.
 */
export function assembleArchive(rows, wpInputs, adapter, model) {
  if (siteTextOn(adapter)) return siteTextArchive(rows, wpInputs, adapter, model);
  const { providerText, ...plain } = rows;
  if (providerText !== undefined) return { ok: false, error: 'rows carry providerText but the adapter has siteText off' };
  return assembleRows(plain, wpInputs, adapter, model);
}

/**
 * Site text on (kailot-harris/NBA_analytics#590): every play's `text` is the wording library's
 * sentence, written from the row's fields with the whole game as context, and the archive
 * carries `textVersion`. `rows.providerText` (optional, one string or null per play) is the
 * provider's sentences, kept out of the rows: each site sentence must pass the own-words check
 * against its provider sentence, and they come back as `providerRows` (the archive with the
 * provider's sentence as each play's `text`, no textVersion) for the sport's private store.
 * Fails closed: any problem gives `{ ok: false, error }` and nothing to write. Errors name play
 * orders and field values only.
 */
const fieldPath = (message) => {
  const at = String(message).split(':')[0];
  return /^[A-Za-z][\w.]*$/.test(at) ? at : 'a field';
};

function siteTextArchive(rows, wpInputs, adapter, model) {
  const { providerText, ...plain } = rows;
  const n = plain.plays.length;
  if (providerText !== undefined) {
    if (!Array.isArray(providerText) || providerText.length !== n) return { ok: false, error: `providerText: not a list of ${n} entries, one per play` };
    const bad = providerText.findIndex((t) => t !== null && typeof t !== 'string');
    if (bad >= 0) return { ok: false, error: `providerText.${bad}: not a string or null` };
  }
  const carried = plain.plays.findIndex((p) => p.text != null);
  if (carried >= 0) return { ok: false, error: `play ${carried}: the adapter put a provider sentence in the row (siteText on: rows carry none)` };
  // The game the wording reads: header and every row (NFL extra points look across the game).
  const textless = plain.plays.map(({ text, ...r }) => r); // eslint-disable-line @typescript-eslint/no-unused-vars
  const game = { home: plain.home, away: plain.away, periods: Math.max(...plain.plays.map((p) => p.period)), plays: textless };
  const site = [];
  for (let i = 0; i < n; i++) {
    let s;
    try {
      s = describePlay(adapter.sport, textless[i], game);
    } catch (e) {
      // The library's message repeats the rejected value, which could be any text the feed sent:
      // only the field path (the part before the first colon) is reported.
      if (e instanceof PlayTextError) return { ok: false, error: `play ${i}: wording failed at ${fieldPath(e.message)}` };
      throw e;
    }
    const provider = providerText?.[i];
    if (typeof provider === 'string' && provider.trim() !== '') {
      const r = ownWordsCheck(s, provider, rowNames(adapter.sport, textless[i], game));
      if (!r.pass) return { ok: false, error: `play ${i}: failed the own-words check (rule ${r.rule})` };
    }
    site.push(s);
  }
  const built = assembleRows({ ...plain, plays: plain.plays.map((p, i) => ({ ...p, text: site[i] })) }, wpInputs, adapter, model, PLAY_TEXT_VERSION);
  if (!built.ok) return built;
  const { textVersion, ...header } = built.archive; // eslint-disable-line @typescript-eslint/no-unused-vars
  const kept = Array.isArray(providerText) && providerText.some((t) => typeof t === 'string');
  const providerRows = kept ? { ...header, plays: built.archive.plays.map((p, i) => ({ ...p, text: providerText[i] })) } : null;
  return { ok: true, archive: built.archive, providerRows };
}

function assembleRows(rows, wpInputs, adapter, model, textVersion) {
  const base = { ...rows, wpInputs: wpInputs ?? {}, plays: rows.plays.map((p, i) => ({ ...p, order: i, homeWp: null })) };
  const wps = wpInputs ? playHomeWps(base, adapter, model) : null;
  const nullInputs = Object.fromEntries(Object.keys(wpInputs ?? { margin: null, sigma: null }).map((k) => [k, null]));
  const archive = {
    schemaVersion: FLOW_SCHEMA_VERSION,
    sport: adapter.sport,
    gameId: rows.gameId,
    season: rows.season,
    date: rows.date,
    generatedAt: rows.generatedAt,
    ...(textVersion === undefined ? {} : { textVersion }),
    status: 'final',
    home: rows.home,
    away: rows.away,
    periods: Math.max(...base.plays.map((p) => p.period)),
    wpInputs: wps ? wpInputs : nullInputs,
    modelVersion: model.version,
    plays: base.plays.map((p, i) => ({ ...p, homeWp: wps ? wps[i] : null })),
  };
  const problems = archiveProblems(archive);
  return problems.length ? { ok: false, error: `archive failed the contract: ${problems[0]}` } : { ok: true, archive };
}

/**
 * One producer run. Options: { adapter, model, store, now: Date, dates: string[]|null,
 * dryRun, fetchJson, delayMs, sleep? }. Returns a summary of what it did.
 */
export async function runProducer(o) {
  const { adapter, model, store } = o;
  const sleep = o.sleep ?? ((ms) => new Promise((r) => setTimeout(r, ms)));
  const nowMs = o.now.getTime();
  const state = store.readState() ?? emptyState();
  state.medians = computeMedians(store.listArchives(), adapter.regulationPeriods);
  const s = {
    sport: adapter.sport, modelVersion: model.version, mode: o.dates ? 'backfill' : 'gated', dryRun: !!o.dryRun, now: o.now.toISOString(), dates: [],
    listsFetched: 0, newFiles: 0, written: [], skippedExisting: 0, pending: 0, due: [], errors: [], noWpInputs: [], medians: state.medians,
  };

  let dates;
  if (o.dates) dates = o.dates;
  else {
    const set = new Set([adapter.scheduleDate(new Date(nowMs - DAY_MS).toISOString()), adapter.scheduleDate(o.now.toISOString())]);
    for (const g of Object.values(state.games)) if (g.status === 'pending') set.add(adapter.scheduleDate(g.start));
    dates = [...set].sort();
  }

  let requests = 0;
  const fetchJson = async (url) => {
    if (o.dates && requests > 0) await sleep(o.delayMs ?? 0);
    requests += 1;
    return o.fetchJson(url);
  };

  for (const date of dates) {
    const onDate = Object.entries(state.games).filter(([, g]) => adapter.scheduleDate(g.start) === date);
    if (!o.dates) {
      const due = onDate.filter(([, g]) => gateGame(g, nowMs).due).map(([id]) => id);
      s.due.push(...due);
      if (onDate.length > 0 && due.length === 0) continue;
    }
    s.dates.push(date);
    let listed;
    try {
      listed = await adapter.listGames(date, fetchJson);
      s.listsFetched += 1;
    } catch (e) {
      s.errors.push(`games ${date}: ${e.message}`);
      continue;
    }
    if (!listed.ok) {
      s.errors.push(`games ${date}: ${listed.error}`);
      continue;
    }
    for (const g of listed.games) {
      const id = g.gameId;
      if (g.calledOff) {
        delete state.games[id];
        continue;
      }
      let entry = state.games[id] ?? initialGameState(g.startTime, g.otPeriods, state.medians);
      entry = refreshExpectedEnd(entry, g.otPeriods, state.medians);
      if (store.hasArchive(id)) {
        s.skippedExisting += 1;
        state.games[id] = afterArchived(entry);
        continue;
      }
      if (!g.final) {
        if (!o.dates && gateGame(entry, nowMs).due) entry = afterNotFinal(entry, nowMs);
        state.games[id] = entry;
        continue;
      }
      try {
        const wpInputs = adapter.wpInputsFor(id);
        const rows = await adapter.buildArchive(id, { fetchJson, generatedAt: o.now.toISOString() });
        const built = rows.ok ? assembleArchive(rows.rows, wpInputs, adapter, model) : rows;
        if (!built.ok) {
          s.errors.push(`game ${id}: ${built.error}`);
          state.games[id] = afterNotFinal(entry, nowMs);
          continue;
        }
        if (built.providerRows && !o.dryRun) {
          // The provider's sentences go to the sport's private store before they are dropped.
          // Its location is the sport's configuration; the error never repeats the writer's
          // message, which could name a path on this machine.
          let kept = false;
          if (typeof store.writeProviderRows === 'function') {
            try {
              store.writeProviderRows(id, built.providerRows);
              kept = true;
            } catch {
              kept = false;
            }
          }
          if (!kept) {
            s.errors.push(`game ${id}: ${typeof store.writeProviderRows === 'function' ? 'could not write the private store' : 'siteText is on but the store has no private store writer'}`);
            state.games[id] = afterNotFinal(entry, nowMs);
            continue;
          }
        }
        if (!o.dryRun) store.writeArchive(id, built.archive);
        s.newFiles += 1;
        s.written.push(id);
        if (built.archive.plays.every((p) => p.homeWp == null)) s.noWpInputs.push(id);
        state.games[id] = afterArchived(entry);
      } catch (e) {
        s.errors.push(`game ${id}: ${e.message}`);
      }
    }
  }

  for (const [id, g] of Object.entries(state.games)) {
    if (g.status === 'archived' && nowMs - Date.parse(g.start) > STATE_KEEP_DAYS * DAY_MS) delete state.games[id];
  }
  s.pending = Object.values(state.games).filter((g) => g.status === 'pending').length;
  if (s.newFiles > 0 && !o.dryRun) state.medians = computeMedians(store.listArchives(), adapter.regulationPeriods);
  s.medians = state.medians;
  if (!o.dryRun) store.writeState(state);
  return s;
}
