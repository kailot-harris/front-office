/**
 * Archive gate (NBA_analytics#371): decides, from committed state alone, which games a
 * producer run should look at. Pure functions; no I/O, no clock reads (callers pass `now`),
 * and no assumption about how often or how punctually the producer is triggered.
 *
 * - Expected end = scheduled start + median regulation length + OT periods x median
 *   length per OT period. A game is not due before its expected end.
 * - After the expected end, checks back off: +5, +10, +20, +40 minutes, then every
 *   60 minutes (the cap) until ESPN marks the game final.
 * - Bootstrap: while a median the game needs is null (nothing archived yet, or no
 *   overtime archived yet for a game in overtime), no game length is assumed; every
 *   started, non-final game is due on every run (expectedEnd is null).
 * - Medians are measured from archived files (first-to-last play wallclock), never
 *   hand-set; see computeMedians.
 */
import type { FlowArchive, FlowGameState, FlowMedians } from '@/lib/flow/archiveSchema';

/** Minutes to wait after each unsuccessful check past the expected end; the last entry repeats. */
export const BACKOFF_MINUTES = [5, 10, 20, 40, 60] as const;
const MIN_MS = 60_000;

/** Delay after the `step`-th unsuccessful check (step 1 = first check, +5 min). */
export function backoffMs(step: number): number {
  const i = Math.min(Math.max(step, 1), BACKOFF_MINUTES.length) - 1;
  return BACKOFF_MINUTES[i] * MIN_MS;
}

/**
 * Expected end of a game, or null in bootstrap mode (a median is missing).
 * @param otPeriods overtime periods known so far (0 in regulation).
 */
export function expectedEnd(startIso: string, otPeriods: number, m: FlowMedians): string | null {
  const ot = Math.max(0, otPeriods);
  if (m.regulationSec == null || (ot > 0 && m.perOtSec == null)) return null;
  const start = Date.parse(startIso);
  return new Date(start + (m.regulationSec + (ot > 0 ? ot * (m.perOtSec as number) : 0)) * 1000).toISOString();
}

/** New state entry for a game first seen on the scoreboard. */
export function initialGameState(startIso: string, otPeriods: number, m: FlowMedians): FlowGameState {
  const end = expectedEnd(startIso, otPeriods, m);
  return { start: new Date(Date.parse(startIso)).toISOString(), expectedEnd: end, nextCheck: end ?? new Date(Date.parse(startIso)).toISOString(), step: 0, status: 'pending' };
}

/**
 * Refresh a pending game's expected end from the latest medians and OT count. If the
 * expected end moves later (overtime, or a longer median), the back-off restarts from it.
 */
export function refreshExpectedEnd(g: FlowGameState, otPeriods: number, m: FlowMedians): FlowGameState {
  if (g.status !== 'pending') return g;
  const end = expectedEnd(g.start, otPeriods, m);
  if (end == null) return { ...g, expectedEnd: null };
  if (g.expectedEnd != null && Date.parse(end) <= Date.parse(g.expectedEnd)) return { ...g, expectedEnd: end };
  return { ...g, expectedEnd: end, nextCheck: end, step: 0 };
}

export type DueReason = 'bootstrap' | 'not_started' | 'before_expected_end' | 'backoff_wait' | 'due' | 'archived';

/** Whether a pending game should be checked on this run. */
export function gateGame(g: FlowGameState, nowMs: number): { due: boolean; reason: DueReason } {
  if (g.status === 'archived') return { due: false, reason: 'archived' };
  if (nowMs < Date.parse(g.start)) return { due: false, reason: 'not_started' };
  if (g.expectedEnd == null) return { due: true, reason: 'bootstrap' };
  if (nowMs < Date.parse(g.expectedEnd)) return { due: false, reason: 'before_expected_end' };
  if (nowMs < Date.parse(g.nextCheck)) return { due: false, reason: 'backoff_wait' };
  return { due: true, reason: 'due' };
}

/** State after a check that found the game not final yet. */
export function afterNotFinal(g: FlowGameState, nowMs: number): FlowGameState {
  // Bootstrap: due on every run anyway; leave the entry unchanged so the state file does not churn.
  if (g.expectedEnd == null) return g;
  const step = g.step + 1;
  return { ...g, step, nextCheck: new Date(nowMs + backoffMs(step)).toISOString() };
}

/** State after the game's archive file was written. */
export const afterArchived = (g: FlowGameState): FlowGameState => ({ ...g, status: 'archived' });

// ---------- medians ----------

export function median(xs: readonly number[]): number | null {
  if (xs.length === 0) return null;
  const s = [...xs].sort((a, b) => a - b);
  const mid = Math.floor(s.length / 2);
  return s.length % 2 ? s[mid] : (s[mid - 1] + s[mid]) / 2;
}

/**
 * Wallclock spans of one archived game, in seconds:
 * - regulation: first play to the last play of the last regulation period;
 * - each OT period: last play of the previous period to the last play of that period
 *   (so the break before the OT is counted, and the pieces add up to the whole game).
 * Plays without a wallclock are ignored; a span that cannot be measured is left out.
 */
export function gameSpans(a: Pick<FlowArchive, 'plays'>, regulationPeriods: number): { regulationSec: number | null; otSec: number[] } {
  const timed = a.plays.filter((p) => p.wallclock != null).map((p) => ({ period: p.period, t: Date.parse(p.wallclock as string) })).filter((p) => Number.isFinite(p.t));
  if (timed.length < 2) return { regulationSec: null, otSec: [] };
  const lastIn = new Map<number, number>();
  for (const p of timed) lastIn.set(p.period, Math.max(lastIn.get(p.period) ?? -Infinity, p.t));
  const first = Math.min(...timed.map((p) => p.t));
  const regEnd = lastIn.get(regulationPeriods);
  const regulationSec = regEnd != null && regEnd > first ? (regEnd - first) / 1000 : null;
  const otSec: number[] = [];
  const maxPeriod = Math.max(...lastIn.keys());
  for (let p = regulationPeriods + 1; p <= maxPeriod; p++) {
    const end = lastIn.get(p);
    const prev = lastIn.get(p - 1);
    if (end != null && prev != null && end > prev) otSec.push((end - prev) / 1000);
  }
  return { regulationSec, otSec };
}

/** Medians and sample sizes over archived games (regulation vs per OT period). */
export function computeMedians(archives: readonly Pick<FlowArchive, 'plays'>[], regulationPeriods: number): FlowMedians {
  const reg: number[] = [];
  const ot: number[] = [];
  for (const a of archives) {
    const s = gameSpans(a, regulationPeriods);
    if (s.regulationSec != null) reg.push(s.regulationSec);
    ot.push(...s.otSec);
  }
  return { regulationSec: median(reg), regulationN: reg.length, perOtSec: median(ot), perOtN: ot.length };
}
