/**
 * Archive gate for the shared flow producer (front-office#429; moved from NBA Analytics
 * web/lib/flow/gate.ts, NBA_analytics#371). Decides, from committed state alone, which games
 * a producer run should look at. Pure functions: no I/O, no clock reads (callers pass `now`),
 * no assumption about how often or how punctually the producer is triggered.
 *
 * - Expected end = scheduled start + median regulation length + OT periods x median length
 *   per OT period. A game is not due before its expected end.
 * - After the expected end, checks back off: +5, +10, +20, +40 minutes, then every 60 minutes
 *   (the cap) until the feed marks the game final.
 * - Bootstrap: while a median the game needs is null (nothing archived yet, or no overtime
 *   archived yet for a game in overtime), no game length is assumed; every started, non-final
 *   game is due on every run (expectedEnd is null).
 * - Medians are measured from archived files (first-to-last play wallclock), never hand-set.
 * "Overtime" is any period past the sport's regulation periods (extra innings for MLB).
 */

/** Minutes to wait after each unsuccessful check past the expected end; the last entry repeats. */
export const BACKOFF_MINUTES = [5, 10, 20, 40, 60];
const MIN_MS = 60_000;

export const EMPTY_MEDIANS = { regulationSec: null, regulationN: 0, perOtSec: null, perOtN: 0 };

/** Delay after the `step`-th unsuccessful check (step 1 = first check, +5 min). */
export function backoffMs(step) {
  const i = Math.min(Math.max(step, 1), BACKOFF_MINUTES.length) - 1;
  return BACKOFF_MINUTES[i] * MIN_MS;
}

/** Expected end of a game, or null in bootstrap mode (a median is missing). */
export function expectedEnd(startIso, otPeriods, m) {
  const ot = Math.max(0, otPeriods);
  if (m.regulationSec == null || (ot > 0 && m.perOtSec == null)) return null;
  const start = Date.parse(startIso);
  return new Date(start + (m.regulationSec + (ot > 0 ? ot * m.perOtSec : 0)) * 1000).toISOString();
}

/** New state entry for a game first seen on the scoreboard. */
export function initialGameState(startIso, otPeriods, m) {
  const end = expectedEnd(startIso, otPeriods, m);
  const start = new Date(Date.parse(startIso)).toISOString();
  return { start, expectedEnd: end, nextCheck: end ?? start, step: 0, status: 'pending' };
}

/** Refresh a pending game's expected end; if it moves later, the back-off restarts from it. */
export function refreshExpectedEnd(g, otPeriods, m) {
  if (g.status !== 'pending') return g;
  const end = expectedEnd(g.start, otPeriods, m);
  if (end == null) return { ...g, expectedEnd: null };
  if (g.expectedEnd != null && Date.parse(end) <= Date.parse(g.expectedEnd)) return { ...g, expectedEnd: end };
  return { ...g, expectedEnd: end, nextCheck: end, step: 0 };
}

/** Whether a pending game should be checked on this run. */
export function gateGame(g, nowMs) {
  if (g.status === 'archived') return { due: false, reason: 'archived' };
  if (nowMs < Date.parse(g.start)) return { due: false, reason: 'not_started' };
  if (g.expectedEnd == null) return { due: true, reason: 'bootstrap' };
  if (nowMs < Date.parse(g.expectedEnd)) return { due: false, reason: 'before_expected_end' };
  if (nowMs < Date.parse(g.nextCheck)) return { due: false, reason: 'backoff_wait' };
  return { due: true, reason: 'due' };
}

/** State after a check that found the game not final yet (bootstrap entries are left unchanged). */
export function afterNotFinal(g, nowMs) {
  if (g.expectedEnd == null) return g;
  const step = g.step + 1;
  return { ...g, step, nextCheck: new Date(nowMs + backoffMs(step)).toISOString() };
}

/** State after the game's archive file was written. */
export const afterArchived = (g) => ({ ...g, status: 'archived' });

export function median(xs) {
  if (xs.length === 0) return null;
  const s = [...xs].sort((a, b) => a - b);
  const mid = Math.floor(s.length / 2);
  return s.length % 2 ? s[mid] : (s[mid - 1] + s[mid]) / 2;
}

/**
 * Wallclock spans of one archived game, in seconds: regulation (first play to the last play
 * of the last regulation period) and each OT period (last play of the previous period to the
 * last play of that period). Plays without a wallclock are ignored.
 */
export function gameSpans(a, regulationPeriods) {
  const timed = a.plays.filter((p) => p.wallclock != null).map((p) => ({ period: p.period, t: Date.parse(p.wallclock) })).filter((p) => Number.isFinite(p.t));
  if (timed.length < 2) return { regulationSec: null, otSec: [] };
  const lastIn = new Map();
  for (const p of timed) lastIn.set(p.period, Math.max(lastIn.get(p.period) ?? -Infinity, p.t));
  const first = Math.min(...timed.map((p) => p.t));
  const regEnd = lastIn.get(regulationPeriods);
  const regulationSec = regEnd != null && regEnd > first ? (regEnd - first) / 1000 : null;
  const otSec = [];
  const maxPeriod = Math.max(...lastIn.keys());
  for (let p = regulationPeriods + 1; p <= maxPeriod; p++) {
    const end = lastIn.get(p);
    const prev = lastIn.get(p - 1);
    if (end != null && prev != null && end > prev) otSec.push((end - prev) / 1000);
  }
  return { regulationSec, otSec };
}

/** Medians and sample sizes over archived games (regulation vs per OT period). */
export function computeMedians(archives, regulationPeriods) {
  const reg = [];
  const ot = [];
  for (const a of archives) {
    const s = gameSpans(a, regulationPeriods);
    if (s.regulationSec != null) reg.push(s.regulationSec);
    ot.push(...s.otSec);
  }
  return { regulationSec: median(reg), regulationN: reg.length, perOtSec: median(ot), perOtN: ot.length };
}
