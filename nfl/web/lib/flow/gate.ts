/**
 * Scheduling gate for the game-flow archiver (pure; no I/O, no clock reads).
 *
 * Every decision is made from `now`, the committed `_state.json` and what the
 * scoreboard says, so the archiver does not care how or how often it is
 * triggered: a late or skipped run simply finds more games due.
 *
 *   expectedEnd = scheduled start + median regulation span + otPeriods * median per-OT-period span
 *
 * A started, non-final game is not due before its expected end. From the
 * expected end on it is checked, then re-checked after waiting 5, 10, 20 and
 * 40 minutes (doubling), then every 60 minutes (the cap) until ESPN marks it
 * final. A game the scoreboard already shows as final is always due (once:
 * after its file is written it is archived and skipped).
 *
 * Bootstrap: while a median the formula needs is null (nothing archived yet),
 * no game length is invented; every started, non-final game is due on every run.
 *
 * Medians are measured from archived files: the span between play wall-clock
 * times, split into regulation (first play to the last regulation-period play)
 * and overtime (last regulation play to the last play, divided by the number
 * of OT periods). Nothing here holds a game length.
 */
import type { FlowArchive, FlowMedians, FlowStateGame } from './archiveSchema';

/** Back-off waits after the first check at the expected end, in minutes, then the cap. From the issue spec. */
export const BACKOFF_MINUTES = [5, 10, 20, 40] as const;
export const BACKOFF_CAP_MINUTES = 60;

const MIN_MS = 60_000;

/** Wait before the next check after `step` checks that found the game not yet final. */
export function backoffMinutes(step: number): number {
  return step < BACKOFF_MINUTES.length ? BACKOFF_MINUTES[step] : BACKOFF_CAP_MINUTES;
}

export function median(xs: readonly number[]): number | null {
  if (xs.length === 0) return null;
  const s = [...xs].sort((a, b) => a - b);
  const m = Math.floor(s.length / 2);
  return s.length % 2 === 1 ? s[m] : (s[m - 1] + s[m]) / 2;
}

const ms = (iso: string | null | undefined): number | null => {
  if (!iso) return null;
  const t = Date.parse(iso);
  return Number.isFinite(t) ? t : null;
};

/** Regulation span and per-OT-period span (seconds) of one archived game, from play wall-clock times. */
export function gameSpans(a: Pick<FlowArchive, 'plays' | 'periods'>, regulationPeriods: number): { regulationSec: number | null; perOtSec: number | null } {
  const timed = a.plays.map((p) => ({ period: p.period, t: ms(p.wallclock) })).filter((p): p is { period: number; t: number } => p.t != null);
  if (timed.length < 2) return { regulationSec: null, perOtSec: null };
  const first = timed[0].t;
  const reg = timed.filter((p) => p.period <= regulationPeriods);
  const lastReg = reg.length > 0 ? reg[reg.length - 1].t : null;
  const regulationSec = lastReg != null && lastReg > first ? (lastReg - first) / 1000 : null;
  const otPeriods = Math.max(0, a.periods - regulationPeriods);
  let perOtSec: number | null = null;
  if (otPeriods > 0 && lastReg != null) {
    const last = timed[timed.length - 1].t;
    if (last > lastReg) perOtSec = (last - lastReg) / 1000 / otPeriods;
  }
  return { regulationSec, perOtSec };
}

/** Medians over archived files, with sample sizes. Recomputed every run. */
export function computeMedians(archives: readonly Pick<FlowArchive, 'plays' | 'periods'>[], regulationPeriods: number): FlowMedians {
  const reg: number[] = [];
  const ot: number[] = [];
  for (const a of archives) {
    const s = gameSpans(a, regulationPeriods);
    if (s.regulationSec != null) reg.push(s.regulationSec);
    if (s.perOtSec != null) ot.push(s.perOtSec);
  }
  return { regulationSec: median(reg), regulationN: reg.length, perOtSec: median(ot), perOtN: ot.length };
}

/** Expected end (ISO), or null when a median it needs has no sample yet. */
export function expectedEnd(startIso: string, otPeriods: number, m: FlowMedians): string | null {
  const start = ms(startIso);
  if (start == null || m.regulationSec == null) return null;
  if (otPeriods > 0 && m.perOtSec == null) return null;
  return new Date(start + (m.regulationSec + otPeriods * (m.perOtSec ?? 0)) * 1000).toISOString();
}

export interface GateGame {
  /** Scheduled start (ISO). */
  start: string;
  /** Scoreboard phase. */
  state: 'pre' | 'in' | 'post';
  /** Current period from the scoreboard (OT when above the regulation count). */
  period: number;
  /** An archive file already exists. */
  hasFile: boolean;
}

export interface GateDecision {
  due: boolean;
  reason: 'archived' | 'not-started' | 'final' | 'bootstrap' | 'before-expected-end' | 'waiting' | 'check';
  /** The state entry to keep when the check (if any) does not end in a written file; null = no entry. */
  entry: FlowStateGame | null;
}

/**
 * Should this game's summary be fetched now? `entry` is the game's current
 * state entry (undefined for a game not seen before).
 */
export function decide(game: GateGame, entry: FlowStateGame | undefined, m: FlowMedians, now: Date, regulationPeriods: number): GateDecision {
  const nowIso = now.toISOString();
  if (game.hasFile) {
    const e: FlowStateGame = entry
      ? { ...entry, status: 'archived' }
      : { start: game.start, expectedEnd: null, nextCheck: nowIso, step: 0, status: 'archived' };
    return { due: false, reason: 'archived', entry: e };
  }
  if (game.state === 'pre') return { due: false, reason: 'not-started', entry: entry ?? null };
  const otPeriods = Math.max(0, game.period - regulationPeriods);
  const end = expectedEnd(game.start, otPeriods, m);
  if (game.state === 'post') {
    return { due: true, reason: 'final', entry: { start: game.start, expectedEnd: end, nextCheck: nowIso, step: entry?.step ?? 0, status: 'pending' } };
  }
  if (end == null) {
    // nextCheck is left as it was so a bootstrap run does not rewrite the state file for nothing.
    return { due: true, reason: 'bootstrap', entry: { start: game.start, expectedEnd: null, nextCheck: entry?.nextCheck ?? nowIso, step: entry?.step ?? 0, status: 'pending' } };
  }
  const endMs = Date.parse(end);
  // A later expected end (overtime began, or the medians moved) restarts the back-off from it.
  const prevEnd = ms(entry?.expectedEnd ?? null);
  const restart = !entry || entry.expectedEnd == null || (prevEnd != null && endMs > prevEnd);
  const step = restart ? 0 : entry!.step;
  const nextCheck = restart ? end : entry!.nextCheck;
  const base: FlowStateGame = { start: game.start, expectedEnd: end, nextCheck, step, status: 'pending' };
  if (now.getTime() < endMs) return { due: false, reason: 'before-expected-end', entry: base };
  if (now.getTime() < Date.parse(nextCheck)) return { due: false, reason: 'waiting', entry: base };
  return { due: true, reason: 'check', entry: base };
}

/** The entry after a check that found the game not final yet: one more back-off step. */
export function afterNotFinal(entry: FlowStateGame, now: Date): FlowStateGame {
  if (entry.expectedEnd == null) return entry; // bootstrap: due again next run, nothing to advance
  return { ...entry, step: entry.step + 1, nextCheck: new Date(now.getTime() + backoffMinutes(entry.step) * MIN_MS).toISOString() };
}

/** The entry once the archive file is written. */
export const afterArchived = (entry: FlowStateGame, now: Date): FlowStateGame => ({ ...entry, nextCheck: now.toISOString(), status: 'archived' });

/**
 * Re-fetching players for an archived game that has none.
 *
 * A game is written even when ESPN's core plays feed fails (an HTTP 503 during
 * the 2026-12-06 backfill left 401873032 with no players on any play), and an
 * archived game is never fetched again by `decide`. So the archiver also looks
 * at archived files: one whose plays all have empty `athleteIds` is re-fetched,
 * at most once per PLAYERS_RETRY_MINUTES and PLAYERS_RETRY_MAX times in all,
 * counted in the state entry's `playersRetries`.
 */
export const PLAYERS_RETRY_MINUTES = 60;
export const PLAYERS_RETRY_MAX = 8;

/** True when the archive has plays but no play lists a player. */
export const hasNoPlayers = (a: Pick<FlowArchive, 'plays'>): boolean =>
  a.plays.length > 0 && a.plays.every((p) => p.athleteIds.length === 0);

export interface PlayersRetryDecision {
  due: boolean;
  reason: 'due' | 'waiting' | 'gave-up';
}

/**
 * Should an archived game with no players be re-fetched now? `entry` is its
 * state entry; a game with no entry or no `playersRetries` has never been
 * retried and is due.
 */
export function playersRetry(entry: FlowStateGame | undefined, now: Date): PlayersRetryDecision {
  const tries = entry?.playersRetries;
  if (tries == null) return { due: true, reason: 'due' };
  if (tries >= PLAYERS_RETRY_MAX) return { due: false, reason: 'gave-up' };
  const next = ms(entry!.nextCheck);
  if (next != null && now.getTime() < next) return { due: false, reason: 'waiting' };
  return { due: true, reason: 'due' };
}

/**
 * The entry after a write or re-fetch that still has no players: one more
 * failure counted (`counted` false for the first write, which is not a retry)
 * and the next try PLAYERS_RETRY_MINUTES out.
 */
export const afterPlayersMissing = (entry: FlowStateGame, now: Date, counted = true): FlowStateGame => ({
  ...entry,
  status: 'archived',
  playersRetries: (entry.playersRetries ?? 0) + (counted ? 1 : 0),
  nextCheck: new Date(now.getTime() + PLAYERS_RETRY_MINUTES * MIN_MS).toISOString(),
});

/** The entry once players are filled in: the retry count is dropped. */
export function afterPlayersFilled(entry: FlowStateGame, now: Date): FlowStateGame {
  const { playersRetries: _done, ...rest } = entry;
  return { ...rest, nextCheck: now.toISOString(), status: 'archived' };
}

/**
 * The text version of an archive (NBA_analytics#590 producer): null for an
 * archive of the provider's own sentences (every file written before site
 * text), a non-negative whole number for site text, or 'invalid' for anything
 * else, which refuses the retry (fail closed: never guess the kind of text).
 */
export function textVersionOf(a: FlowArchive): number | null | 'invalid' {
  if (!Object.prototype.hasOwnProperty.call(a, 'textVersion')) return null;
  const v = (a as { textVersion?: unknown }).textVersion;
  return typeof v === 'number' && Number.isInteger(v) && v >= 0 ? v : 'invalid';
}

/** NFL play-block fields that come from the provider's structured play, never from its sentence. */
const NFL_STABLE = ['seq', 'driveId', 'teamId', 'penalty', 'turnover', 'yards', 'down', 'distance', 'yardLine'] as const;

/**
 * Why play `f` of a fresh build is not play `p` of the archive, or null when it
 * is. Stable fields decide (NFL_analytics#464): order, period, clock, type,
 * both scores, side, scoring and, for NFL, the provider's play id (`seq`),
 * drive, team, penalty and turnover flags, yards, down, distance and yard line.
 * The sentence is compared too, but only when both files hold the same kind of
 * text: after site text (NBA_analytics#590) a fresh build's sentence differs
 * from an old file's by design and says nothing about whether the play is the
 * same.
 */
export function playMismatch(p: FlowArchive['plays'][number], f: FlowArchive['plays'][number], sameText: boolean): string | null {
  if (f.order !== p.order) return 'order';
  if (f.period !== p.period) return 'period';
  if (f.clockSec !== p.clockSec) return 'clock';
  if (f.type !== p.type) return 'type';
  if (f.homeScore !== p.homeScore || f.awayScore !== p.awayScore) return 'score';
  if (f.side !== p.side) return 'side';
  if (f.scoring !== p.scoring) return 'scoring';
  if ((p.nfl == null) !== (f.nfl == null)) return 'nfl';
  if (p.nfl && f.nfl) {
    for (const k of NFL_STABLE) if (p.nfl[k] !== f.nfl[k]) return k;
  }
  if (sameText && f.text !== p.text) return 'text';
  return null;
}

/**
 * Copy the players from a fresh build of a game onto its archived file, leaving
 * everything else in the file as it was (win probabilities and text included: a
 * later build may no longer have the same pre-game inputs). Refuses when the
 * fresh build's plays are not the archived plays: the count differs, a stable
 * field of a play differs, or (same kind of text only) its sentence differs;
 * also when either file's text version is not a whole number. See playMismatch.
 */
export function withPlayersFrom(
  archived: FlowArchive,
  fresh: FlowArchive,
): { ok: true; archive: FlowArchive } | { ok: false; error: string } {
  if (fresh.plays.length !== archived.plays.length) {
    return { ok: false, error: `play count changed (${archived.plays.length} archived, ${fresh.plays.length} now)` };
  }
  const va = textVersionOf(archived);
  const vf = textVersionOf(fresh);
  if (va === 'invalid' || vf === 'invalid') return { ok: false, error: 'text version is not a whole number' };
  const sameText = va === vf;
  let why: string | null = null;
  const plays = archived.plays.map((p, i) => {
    const f = fresh.plays[i];
    const m = playMismatch(p, f, sameText);
    if (m != null) {
      why ??= m;
      return null;
    }
    const out = { ...p, athleteIds: [...f.athleteIds] };
    if (p.nfl && f.nfl) out.nfl = { ...p.nfl, participants: f.nfl.participants.map((x) => ({ ...x })) };
    return out;
  });
  const bad = plays.findIndex((p) => p == null);
  if (bad >= 0) return { ok: false, error: `play ${bad} ${why} changed since it was archived` };
  return { ok: true, archive: { ...archived, plays: plays as FlowArchive['plays'] } };
}
