/**
 * Browser-collected win-probability history for the card sparkline (front-office#353, epic #354).
 *
 * Framework-free ES module: no imports, so the plain-HTML landing page can load it with
 * <script type="module"> and each sport's Next app imports it from
 * components/fo-shared/live/wpHistory. Types live in wpHistory.d.ts beside this file.
 *
 * Rules (owner spec interview, 2026-12-09):
 *   - History comes only from the browser's own polls: each poll adds one point, the same
 *     probability the card shows. No extra ESPN calls, no ESPN probability series.
 *   - Keep the last 10 minutes of real time, in sessionStorage keyed by sport and game id,
 *     so moving to another page on the site and back keeps the line.
 *   - Drop a game once it is published final (dropGame).
 *   - Under 3 points the card says "collecting…" instead of drawing a line.
 *   - If sessionStorage is unavailable or full, keep nothing and never throw.
 * No made-up numbers: a point without a real probability in [0, 1] and a real time is ignored.
 */

/** How much real time the line covers. */
export const WINDOW_MS = 10 * 60 * 1000;
/** Points needed before a line is drawn. */
export const MIN_POINTS = 3;
/** Text shown while fewer than MIN_POINTS points exist. */
export const COLLECTING_TEXT = 'collecting…';
/** sessionStorage key prefix. */
export const KEY_PREFIX = 'fo-wp-history';

/** The sessionStorage key for one game. */
export const historyKey = (sport, gameId) => `${KEY_PREFIX}:${sport}:${gameId}`;

const isTime = (t) => typeof t === 'number' && Number.isFinite(t);
const isWp = (wp) => typeof wp === 'number' && Number.isFinite(wp) && wp >= 0 && wp <= 1;

/** The page's sessionStorage, or null when the browser blocks it (never throws). */
function defaultStorage() {
  try {
    return typeof globalThis.sessionStorage === 'undefined' ? null : globalThis.sessionStorage;
  } catch {
    return null;
  }
}
const storageOf = (opts) => (opts && 'storage' in opts ? opts.storage : defaultStorage());
const nowOf = (opts) => (opts && typeof opts.now === 'function' ? opts.now() : Date.now());

/** Points from a stored value: valid ones only, oldest first, one per time. Bad input gives []. */
export function parseHistory(raw) {
  if (typeof raw !== 'string' || raw === '') return [];
  let v;
  try {
    v = JSON.parse(raw);
  } catch {
    return [];
  }
  if (!v || v.v !== 1 || !Array.isArray(v.points)) return [];
  const out = [];
  for (const p of v.points) {
    if (Array.isArray(p) && isTime(p[0]) && isWp(p[1])) out.push({ t: p[0], wp: p[1] });
  }
  out.sort((a, b) => a.t - b.t);
  return out.filter((p, i) => i === 0 || p.t !== out[i - 1].t);
}

/** Keeps the points within WINDOW_MS of the newer of `nowMs` and the newest point. */
function inWindow(points, nowMs) {
  if (points.length === 0) return points;
  const newest = Math.max(points[points.length - 1].t, isTime(nowMs) ? nowMs : -Infinity);
  return points.filter((p) => p.t >= newest - WINDOW_MS);
}

const serialise = (points) => JSON.stringify({ v: 1, points: points.map((p) => [p.t, p.wp]) });

/** The stored points for one game within the last 10 minutes, oldest first ([] when none or storage is blocked). */
export function readHistory(sport, gameId, opts) {
  const storage = storageOf(opts);
  if (!storage) return [];
  try {
    return inWindow(parseHistory(storage.getItem(historyKey(sport, gameId))), nowOf(opts));
  } catch {
    return [];
  }
}

/**
 * Adds one poll's point and returns the points now kept (oldest first). A point already stored
 * at the same time (the same poll seen twice) is not added again. A point without a real time
 * and a probability in [0, 1] changes nothing. If storage is unavailable or full, nothing is
 * kept: the result is [] and it never throws.
 */
export function appendPoint(sport, gameId, point, opts) {
  const storage = storageOf(opts);
  if (!storage) return [];
  const key = historyKey(sport, gameId);
  try {
    const now = nowOf(opts);
    const points = parseHistory(storage.getItem(key));
    if (!point || !isTime(point.t) || !isWp(point.wp)) return inWindow(points, now);
    if (!points.some((p) => p.t === point.t)) {
      points.push({ t: point.t, wp: point.wp });
      points.sort((a, b) => a.t - b.t);
    }
    const kept = inWindow(points, now);
    storage.setItem(key, serialise(kept));
    return kept;
  } catch {
    try {
      storage.removeItem(key);
    } catch {
      // Storage is fully blocked; there is nothing to clean up.
    }
    return [];
  }
}

/** Forgets one game's history (call when the game is published final). Never throws. */
export function dropGame(sport, gameId, opts) {
  const storage = storageOf(opts);
  if (!storage) return;
  try {
    storage.removeItem(historyKey(sport, gameId));
  } catch {
    // Blocked storage holds nothing to drop.
  }
}

const pct = (wp) => `${Math.round(wp * 100)}%`;

/**
 * The text equivalent of the line, e.g. "Win probability moved from 54% to 71% over the last
 * 10 min" (with `label`, "BOS win probability moved ..."). Null under MIN_POINTS points.
 */
export function describe(points, label) {
  if (!Array.isArray(points) || points.length < MIN_POINTS) return null;
  const first = points[0];
  const last = points[points.length - 1];
  const mins = Math.max(1, Math.round((last.t - first.t) / 60000));
  const who = label ? `${label} win probability` : 'Win probability';
  const from = pct(first.wp);
  const to = pct(last.wp);
  return from === to
    ? `${who} stayed at ${to} over the last ${mins} min`
    : `${who} moved from ${from} to ${to} over the last ${mins} min`;
}
