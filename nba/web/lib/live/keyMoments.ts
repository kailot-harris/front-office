/**
 * Key moments for the live companion, all derived from the play-by-play score
 * column (which side scored is read from the score change, so a play with a
 * missing team id is still counted correctly).
 *
 * - Biggest swings: the plays that moved the home win probability most. With
 *   the possession context (lib/live/possession.ts) the probability knows who
 *   has the ball, so steals, blocks, turnovers and rebounds move it too and can
 *   be swings; at most MAX_THREES_IN_SWINGS of the swings are 3-pointers, so the
 *   list shows more than the long-range makes.
 * - Defensive plays: steals and blocks after which the defending side scored
 *   on the possession it gained, ranked by how far the probability moved toward
 *   that side from before the steal or block to the score.
 * - Lead changes and ties (0-0 at tip is not a tie).
 * - Largest lead for each side.
 * - Unanswered runs: points by one side while the other scored none. The
 *   current run and the biggest run are reported once they reach RUN_MIN.
 * - Field goal drought: game time since each side's last made field goal
 *   (a 2- or 3-point score change), reported once it reaches DROUGHT_MIN_SEC.
 */
import type { LivePlay } from '@/lib/live/espnAdapter';
import { NBA_WP_MODEL, nbaModelInputs } from '@/lib/flow/nbaFlow';
import { isTurnover, livePossessionStates, owner, playSide, type PossessionContext, type PossessionState } from '@/lib/live/possession';
import { isBlockPlay, isStealPlay } from '@/lib/live/defensiveFields';
import { gameSecondsAt } from '@/lib/live/liveClock';

export const SWING_COUNT = 5;
/** Display rule, not a model constant: the most 3-pointers among the swings. */
export const MAX_THREES_IN_SWINGS = 2;
export const DEFENSIVE_COUNT = 3;
export const RUN_MIN = 6;
export const DROUGHT_MIN_SEC = 180;

export type Side = 'home' | 'away';

export type PlayKind = 'three' | 'two' | 'free_throw' | 'steal' | 'block' | 'turnover' | 'offensive_rebound' | 'defensive_rebound' | 'other';

export interface Swing {
  seq: number;
  kind: PlayKind;
  period: number;
  clockSec: number;
  text: string;
  /** Change in home win probability on this play (positive = toward home). */
  delta: number;
  wpAfter: number;
  homeScore: number;
  awayScore: number;
}

export interface LeadMark {
  lead: number;
  period: number;
  clockSec: number;
}

export interface Run {
  side: Side;
  points: number;
  /** Where the run started and ended. */
  fromPeriod: number;
  fromClockSec: number;
  toPeriod: number;
  toClockSec: number;
}

/** A steal or block that led to points on the possession it won. */
export interface DefensivePlay {
  seq: number;
  kind: 'steal' | 'block';
  side: Side;
  player: string | null;
  period: number;
  clockSec: number;
  text: string;
  /** Points the defending side scored on the possession it gained. */
  points: number;
  /** Win probability moved toward the defending side, from before the play to after the score (can be negative late in a game). */
  gain: number;
}

export interface KeyMoments {
  swings: Swing[];
  defensive: DefensivePlay[];
  leadChanges: number;
  ties: number;
  largestLead: Record<Side, LeadMark | null>;
  currentRun: Run | null;
  biggestRun: Run | null;
  /** Game seconds since each side's last made field goal, when at least DROUGHT_MIN_SEC. */
  drought: Record<Side, number | null>;
}

/** Fall-back for the kind (removed in NBA_analytics#593) and, for now, the only source of the player's name. */
const STEAL_RE = /\((.+?) steals\)/;
const BLOCK_RE = /^(.+?) blocks /;

/** What kind of play this was; `points` is the score change on it. */
export function playKind(p: Pick<LivePlay, 'type' | 'text' | 'shooting' | 'scoring'> & { athletes?: readonly string[] }, points: number): PlayKind {
  if (points === 3) return 'three';
  if (points === 2) return 'two';
  if (points === 1 || p.type.startsWith('Free Throw')) return 'free_throw';
  if (isTurnover(p.type)) return isStealPlay({ type: p.type, text: p.text, athleteIds: p.athletes }, STEAL_RE) ? 'steal' : 'turnover';
  if (isBlockPlay({ type: p.type, text: p.text, athleteIds: p.athletes, shooting: p.shooting, scoring: p.scoring }, BLOCK_RE)) return 'block';
  if (p.type === 'Offensive Rebound') return 'offensive_rebound';
  if (p.type === 'Defensive Rebound') return 'defensive_rebound';
  return 'other';
}

/** Largest |delta| first, with at most `maxThrees` 3-pointers. */
export function pickSwings(candidates: readonly Swing[], count: number, maxThrees = MAX_THREES_IN_SWINGS): Swing[] {
  const out: Swing[] = [];
  let threes = 0;
  for (const s of [...candidates].sort((a, b) => Math.abs(b.delta) - Math.abs(a.delta))) {
    if (out.length >= count) break;
    if (s.kind === 'three') {
      if (threes >= maxThrees) continue;
      threes += 1;
    }
    out.push(s);
  }
  return out;
}

/**
 * Steals and blocks that the defending side turned into points. The defending side must
 * gain the ball (a steal gives it at once; after a block it needs the rebound). Its points
 * are counted until it loses the ball, plus the free throws that finish an and-one.
 */
export function defensivePlays(
  plays: readonly LivePlay[],
  states: readonly PossessionState[],
  wps: readonly number[],
  wpBefore: readonly number[],
  ctx: Pick<PossessionContext, 'homeId' | 'awayId'>,
): DefensivePlay[] {
  const out: DefensivePlay[] = [];
  const other = (s: Side): Side => (s === 'home' ? 'away' : 'home');
  const scoreOf = (p: LivePlay, s: Side) => (s === 'home' ? p.homeScore : p.awayScore);
  for (let i = 0; i < plays.length; i++) {
    const p = plays[i];
    const kind = playKind(p, 0);
    if (kind !== 'steal' && kind !== 'block') continue;
    const actor = playSide(p, ctx.homeId, ctx.awayId);
    if (!actor) continue;
    const side = other(actor);
    const m = (kind === 'steal' ? STEAL_RE : BLOCK_RE).exec(p.text);
    // The play where the defending side has the ball: the steal itself, or the rebound after a block.
    let j = i;
    while (j < plays.length && owner(states[j]) !== side && states[j] !== 'none' && !(j > i && states[j] === actor)) j += 1;
    if (j >= plays.length || owner(states[j]) !== side) continue;
    const start = scoreOf(plays[i], side);
    // Its points until it loses the ball (a made shot hands the ball over on the same play).
    const scored = (k: number) => k > 0 && scoreOf(plays[k], side) > scoreOf(plays[k - 1], side);
    let lastScore = -1;
    let k = j;
    for (; k < plays.length; k++) {
      if (scored(k)) lastScore = k;
      if (owner(states[k]) !== side) break;
    }
    // And-one: the defending side's free throws right after its made shot.
    if (lastScore >= 0) {
      for (let f = lastScore + 1; f < plays.length; f++) {
        const q = plays[f];
        if (q.type.startsWith('Free Throw') && playSide(q, ctx.homeId, ctx.awayId) === side) {
          if (scored(f)) lastScore = f;
          continue;
        }
        if (states[f] !== states[f - 1]) break;
      }
    }
    if (lastScore < 0) continue;
    const points = scoreOf(plays[lastScore], side) - start;
    if (points <= 0) continue;
    const dHome = wps[lastScore] - wpBefore[i];
    out.push({
      seq: p.seq,
      kind,
      side,
      player: m ? m[1].trim() : null,
      period: p.period,
      clockSec: p.clockSec,
      text: p.text,
      points,
      gain: side === 'home' ? dHome : -dHome,
    });
  }
  return out;
}

/**
 * Home win probability after each play (and before the first), possession-aware when ctx is
 * given. Null when the shared model gives no figure for any play (a missing margin or sigma):
 * a series with holes is not drawn or ranked, and nothing is filled in. The inputs and the
 * model are the ones the flow archive uses (lib/flow/nbaFlow.ts, the shared flow layer), so
 * the live view and the archived game flow show the same number for the same play.
 */
export function playWps(
  sorted: readonly LivePlay[],
  margin: number | null,
  sigma: number | null,
  ctx?: PossessionContext | null,
): WpSeries | null {
  const states: PossessionState[] = ctx ? livePossessionStates(sorted, ctx.homeId, ctx.awayId) : sorted.map(() => 'none');
  const tip = NBA_WP_MODEL.homeWp({ state: 'in', lead: 0, period: 1, clockSec: 720, margin, sigma });
  if (tip == null) return null;
  const inputs = nbaModelInputs(
    sorted.map((p) => ({ type: p.type, side: ctx ? playSide(p, ctx.homeId, ctx.awayId) : null, shooting: p.shooting, scoring: p.scoring, homeScore: p.homeScore, awayScore: p.awayScore, period: p.period, clockSec: p.clockSec })),
    margin,
    sigma,
    ctx ? ctx.params : null,
  );
  const wps: number[] = [];
  for (const input of inputs) {
    const wp = NBA_WP_MODEL.homeWp(input);
    if (wp == null) return null;
    wps.push(wp);
  }
  return { states, wps, before: wps.map((_, i) => (i === 0 ? tip : wps[i - 1])) };
}

/**
 * Score-only key moments (leads, ties, runs, droughts) for a game with no win probability:
 * no swings and no defensive plays, since both are measured in win probability.
 */
export function keyMomentsWithoutWp(sorted: readonly LivePlay[], swingCount = SWING_COUNT): KeyMoments {
  // The series is never read for what is returned: swings and defensive plays are dropped.
  const blank = sorted.map(() => Number.NaN);
  const km = keyMomentsFromWps(sorted, { states: sorted.map(() => 'none'), wps: blank, before: blank }, swingCount, null);
  return { ...km, swings: [], defensive: [] };
}

/** Key moments; score-only (no swings) when the game has no win probability. */
export function keyMoments(
  plays: readonly LivePlay[],
  margin: number | null,
  sigma: number | null,
  swingCount = SWING_COUNT,
  ctx: PossessionContext | null = null,
): KeyMoments {
  const sorted = [...plays].sort((a, b) => a.order - b.order);
  const series = playWps(sorted, margin, sigma, ctx);
  return series ? keyMomentsFromWps(sorted, series, swingCount, ctx) : keyMomentsWithoutWp(sorted, swingCount);
}

/** Win probability series for keyMomentsFromWps: home WP after each play, before each play, and possession state. */
export interface WpSeries {
  states: readonly PossessionState[];
  wps: readonly number[];
  before: readonly number[];
}

/**
 * keyMoments over a given win-probability series (e.g. the values stored in an archived
 * game, NBA_analytics#371), so the swings match what was shown when the game was archived.
 * `sorted` must be in play order. `ids` (the two ESPN team ids) makes possession changes
 * count as swings and enables the defensive plays, as the possession context does live.
 */
export function keyMomentsFromWps(
  sorted: readonly LivePlay[],
  { states, wps, before }: WpSeries,
  swingCount = SWING_COUNT,
  ids: Pick<PossessionContext, 'homeId' | 'awayId'> | null = null,
): KeyMoments {
  const ctx = ids;
  const swings: Swing[] = [];
  let prevHome = 0;
  let prevAway = 0;
  let leader: Side | null = null;
  let lastLeader: Side | null = null;
  let leadChanges = 0;
  let ties = 0;
  const largestLead: Record<Side, LeadMark | null> = { home: null, away: null };
  let run: Run | null = null;
  let biggestRun: Run | null = null;
  const lastFg: Record<Side, number> = { home: 0, away: 0 };
  let nowSec = 0;

  for (let i = 0; i < sorted.length; i++) {
    const p = sorted[i];
    const lead = p.homeScore - p.awayScore;
    nowSec = Math.max(nowSec, gameSecondsAt(p.period, p.clockSec));
    const wp = wps[i];
    const dHome = p.homeScore - prevHome;
    const dAway = p.awayScore - prevAway;
    const possessionChanged = ctx != null && i > 0 && states[i] !== states[i - 1] && states[i] !== 'none';
    if (dHome !== 0 || dAway !== 0 || possessionChanged) {
      swings.push({
        seq: p.seq,
        kind: playKind(p, Math.abs(dHome + dAway)),
        period: p.period,
        clockSec: p.clockSec,
        text: p.text,
        delta: wp - before[i],
        wpAfter: wp,
        homeScore: p.homeScore,
        awayScore: p.awayScore,
      });
    }

    if (dHome !== 0 || dAway !== 0) {

      // A lead change is the other side going ahead of whoever led last (a tie in between does not reset it).
      const nowLeader: Side | null = lead > 0 ? 'home' : lead < 0 ? 'away' : null;
      if (nowLeader === null) {
        if (leader !== null) ties += 1;
      } else {
        if (lastLeader !== null && nowLeader !== lastLeader) leadChanges += 1;
        lastLeader = nowLeader;
        const best = largestLead[nowLeader];
        if (!best || Math.abs(lead) > best.lead) largestLead[nowLeader] = { lead: Math.abs(lead), period: p.period, clockSec: p.clockSec };
      }
      leader = nowLeader;

      for (const [side, d] of [['home', dHome], ['away', dAway]] as [Side, number][]) {
        if (d <= 0) continue;
        if (d === 2 || d === 3) lastFg[side] = gameSecondsAt(p.period, p.clockSec);
        const prev: Run | null = run;
        const next: Run =
          prev && prev.side === side
            ? { ...prev, points: prev.points + d, toPeriod: p.period, toClockSec: p.clockSec }
            : { side, points: d, fromPeriod: p.period, fromClockSec: p.clockSec, toPeriod: p.period, toClockSec: p.clockSec };
        run = next;
        if (!biggestRun || next.points > biggestRun.points) biggestRun = next;
      }
      prevHome = p.homeScore;
      prevAway = p.awayScore;
    }
  }

  const drought: Record<Side, number | null> = { home: null, away: null };
  for (const side of ['home', 'away'] as Side[]) {
    const gap = nowSec - lastFg[side];
    if (gap >= DROUGHT_MIN_SEC) drought[side] = gap;
  }

  return {
    swings: pickSwings(swings, swingCount),
    defensive: ctx
      ? defensivePlays(sorted, states, wps, before, ctx)
          .sort((a, b) => b.gain - a.gain)
          .slice(0, DEFENSIVE_COUNT)
      : [],
    leadChanges,
    ties,
    largestLead,
    currentRun: run && run.points >= RUN_MIN ? run : null,
    biggestRun: biggestRun && biggestRun.points >= RUN_MIN ? biggestRun : null,
    drought,
  };
}
