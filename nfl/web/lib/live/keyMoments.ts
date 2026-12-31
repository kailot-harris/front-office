/**
 * Key moments for the NFL live companion, derived from the play-by-play score
 * columns (which side scored is read from the score change, so a play with a
 * missing team id is still counted correctly).
 *
 * - Biggest swings: the plays that moved the home win probability most, each
 *   labelled with what kind of play it was (`playKind`).
 *   - Score-and-clock (no situation model): only scoring plays can move the
 *     probability, so only they are candidates, and the list is simply the
 *     largest moves (unchanged from before the situation model).
 *   - Situation-aware (the shipped model, via `playHomeWps`): every play is a
 *     candidate, since a sack, a turnover or a fourth-down stop moves the
 *     probability too, and the variety rule in `pickSwings` applies.
 * - Defensive plays (situation-aware only; score-and-clock cannot see them):
 *   takeaways, sacks, fourth-down stops and safeties, with the probability each
 *   moved toward the defense, biggest first.
 * - Lead changes and ties (0-0 at kickoff is not a tie).
 * - Largest lead for each side.
 * - Unanswered points: points by one side while the other scored none. The
 *   current streak and the biggest streak are reported once they reach RUN_MIN.
 * - Turnovers: plays ESPN flags as a turnover, in game order.
 */
import type { LivePlay } from '@/lib/live/espnAdapter';
import { kickoffWp, playHomeWps, playPossSide, type PlayWpContext } from '@/lib/live/playWp';

export const SWING_COUNT = 5;
/** Display rule: how many defensive plays the Key moments tab lists. */
export const DEFENSIVE_COUNT = 3;
/** Two unanswered touchdowns. */
export const RUN_MIN = 14;
/** Display rule, not a model constant: a non-scoring gain of 20+ yards is the usual "explosive play" cut-off. */
export const BIG_PLAY_YARDS = 20;

export type Side = 'home' | 'away';

export const PLAY_KINDS = [
  'td_pass',
  'td_run',
  'return_td',
  'field_goal',
  'safety',
  'interception',
  'fumble_lost',
  'sack',
  'fourth_down_stop',
  'missed_kick',
  'big_play',
  'other',
] as const;
export type PlayKind = (typeof PLAY_KINDS)[number];
const TOUCHDOWN_KINDS = new Set<PlayKind>(['td_pass', 'td_run', 'return_td']);
export const DEFENSIVE_KINDS = new Set<PlayKind>(['interception', 'fumble_lost', 'sack', 'fourth_down_stop', 'safety']);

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

/** A takeaway, sack, fourth-down stop or safety, credited to the defense. */
export interface DefensivePlay {
  seq: number;
  kind: PlayKind;
  /** The defending side. */
  side: Side;
  period: number;
  clockSec: number;
  text: string;
  /** Win probability moved toward the defending side on this play. */
  gain: number;
}

export interface LeadMark {
  lead: number;
  period: number;
  clockSec: number;
}

export interface Run {
  side: Side;
  points: number;
  fromPeriod: number;
  fromClockSec: number;
  toPeriod: number;
  toClockSec: number;
}

export interface Turnover {
  seq: number;
  period: number;
  clockSec: number;
  text: string;
  /** ESPN team id that had the ball (and gave it up), when given. */
  teamId: string | null;
}

export interface KeyMoments {
  swings: Swing[];
  /** Empty unless the situation model is in use. */
  defensive: DefensivePlay[];
  /** True when the probabilities came from the situation model. */
  situational: boolean;
  leadChanges: number;
  ties: number;
  largestLead: Record<Side, LeadMark | null>;
  currentRun: Run | null;
  biggestRun: Run | null;
  turnovers: Turnover[];
}

/** Situation context for `keyMoments`: `playHomeWps`' context without the margin and sigma (passed separately). */
export type MomentsContext = Omit<PlayWpContext, 'margin' | 'sigma'>;

/** Plays that are not football plays (no snap): never swing candidates. */
const NOISE_TYPE = /timeout|end period|end of (half|game|regulation)|two-minute warning|end quarter/i;
const KICK_TYPE = /punt|field goal|kickoff|extra point/i;

/** Yards to go on a 4th-down snap ("4th & 2" -> 2, "4th & Goal" -> Infinity: anything short of a score fails); null if not 4th down. */
function fourthDownToGo(downDistance: string | null): number | null {
  const m = /^\s*4th\s*&\s*(\d{1,2}|goal)\s*$/i.exec(downDistance ?? '');
  if (!m) return null;
  return /^goal$/i.test(m[1]) ? Infinity : Number(m[1]);
}

/**
 * What kind of play this was, from ESPN's play type, text and flags.
 * `points` is the score change on the play; `next` is the following play (for a
 * fourth-down stop when the gain is not given: the ball changed hands).
 */
export function playKind(p: LivePlay, points: number, next: LivePlay | null = null): PlayKind {
  const type = p.type;
  const text = p.text;
  if (/interception/i.test(type) || /\bINTERCEPTED\b/i.test(text)) return 'interception';
  if (/fumble/i.test(type) || /fumble/i.test(text)) {
    if (p.turnover || /fumble (recovery \(opponent\)|return touchdown)/i.test(type)) return 'fumble_lost';
  }
  if (/safety/i.test(type) || /\bSAFETY\b/.test(text)) return 'safety';
  if (/blocked/i.test(type) || /field goal missed|missed field goal/i.test(type)) return 'missed_kick';
  if (/(punt|kickoff|kick) return touchdown/i.test(type)) return 'return_td';
  if (/passing touchdown/i.test(type)) return 'td_pass';
  if (/rushing touchdown/i.test(type)) return 'td_run';
  if (points >= 6) {
    if (/rush/i.test(type)) return 'td_run';
    if (/pass/i.test(type)) return 'td_pass';
    if (/punt|kick/i.test(type)) return 'return_td';
  }
  if (/field goal good/i.test(type) || points === 3) return 'field_goal';
  if (/sack/i.test(type)) return 'sack';
  const toGo = fourthDownToGo(p.downDistance);
  if (toGo != null && points === 0 && !p.penalty && !KICK_TYPE.test(type) && !NOISE_TYPE.test(type) && !/penalty/i.test(type)) {
    const failed = p.yards != null ? p.yards < toGo : next != null && p.teamId != null && next.teamId != null && next.teamId !== p.teamId;
    if (failed) return 'fourth_down_stop';
  }
  if (!p.penalty && p.yards != null && p.yards >= BIG_PLAY_YARDS && !KICK_TYPE.test(type)) return 'big_play';
  return 'other';
}

/** Kinds that share one cap in the variety rule: every touchdown counts as one kind. */
const capGroup = (k: PlayKind): string => (TOUCHDOWN_KINDS.has(k) ? 'touchdown' : k);

/** The variety cap for a list of `count` swings: half the list, rounded down, at least one. */
export const maxPerKind = (count: number) => Math.max(1, Math.floor(count / 2));

/**
 * Variety rule: largest |delta| first, but at most `maxPerKind(count)` swings of
 * one kind (all touchdowns count as one kind), so the list is not all
 * touchdowns; the freed places go to the next-biggest swings of other kinds.
 * Only when too few plays of other kinds exist are the remaining places filled
 * with the next-biggest capped swings, so the list is never shorter than it can be.
 */
export function pickSwings(candidates: readonly Swing[], count: number): Swing[] {
  const cap = maxPerKind(count);
  const ranked = [...candidates].sort((a, b) => Math.abs(b.delta) - Math.abs(a.delta));
  const out: Swing[] = [];
  const skipped: Swing[] = [];
  const used = new Map<string, number>();
  for (const s of ranked) {
    if (out.length >= count) break;
    const g = capGroup(s.kind);
    const n = used.get(g) ?? 0;
    if (n >= cap) {
      skipped.push(s);
      continue;
    }
    used.set(g, n + 1);
    out.push(s);
  }
  for (const s of skipped) {
    if (out.length >= count) break;
    out.push(s);
  }
  return out.sort((a, b) => Math.abs(b.delta) - Math.abs(a.delta));
}

/**
 * Key moments. With `situation` (and a shipped model in it) the probabilities
 * come from `playHomeWps` (down, distance, field position, possession); without
 * it they are the score-and-clock numbers and the result is as before.
 */
export function keyMoments(
  plays: readonly LivePlay[],
  margin: number,
  sigma: number,
  swingCount = SWING_COUNT,
  situation: MomentsContext | null = null,
  /** Playoff games: overtime plays have no probability, so they are never listed as swings. */
  hideOvertime = false,
): KeyMoments {
  const sorted = [...plays].sort((a, b) => a.order - b.order);
  const situational = situation != null && situation.model != null && situation.model.status === 'shipped';
  // Without the shipped model, playHomeWps returns the score-and-clock numbers (the team ids are then unused).
  const wps = situational
    ? playHomeWps(sorted, { ...situation!, margin, sigma, hideOvertime })
    : playHomeWps(sorted, { homeId: '', awayId: '', homeAbbr: '', awayAbbr: '', model: null, margin, sigma, hideOvertime });
  const swings: Swing[] = [];
  const defensive: DefensivePlay[] = [];
  let prevWp = kickoffWp({ margin, sigma });
  let prevHome = 0;
  let prevAway = 0;
  let leader: Side | null = null;
  let lastLeader: Side | null = null;
  let leadChanges = 0;
  let ties = 0;
  const largestLead: Record<Side, LeadMark | null> = { home: null, away: null };
  let run: Run | null = null;
  let biggestRun: Run | null = null;
  const turnovers: Turnover[] = [];

  for (let i = 0; i < sorted.length; i++) {
    const p = sorted[i];
    const lead = p.homeScore - p.awayScore;
    const wp = wps[i];
    const dHome = p.homeScore - prevHome;
    const dAway = p.awayScore - prevAway;
    const scored = dHome !== 0 || dAway !== 0;
    if (p.turnover) turnovers.push({ seq: p.seq, period: p.period, clockSec: p.clockSec, text: p.text, teamId: p.teamId });

    // A swing needs a real probability before and after the play; a missing one is never estimated.
    if ((scored || (situational && !NOISE_TYPE.test(p.type))) && wp != null && prevWp != null) {
      const kind = playKind(p, Math.abs(dHome) + Math.abs(dAway), sorted[i + 1] ?? null);
      const delta = wp - prevWp;
      swings.push({ seq: p.seq, kind, period: p.period, clockSec: p.clockSec, text: p.text, delta, wpAfter: wp, homeScore: p.homeScore, awayScore: p.awayScore });
      if (situational && DEFENSIVE_KINDS.has(kind)) {
        // A safety is credited to the side that scored the two points; anything else to the side without the ball.
        const offense = playPossSide(p, situation!.homeId, situation!.awayId);
        const side: Side | null = kind === 'safety' && (dHome > 0) !== (dAway > 0) ? (dHome > 0 ? 'home' : 'away') : offense ? (offense === 'home' ? 'away' : 'home') : null;
        const gain = side === 'home' ? delta : -delta;
        if (side && gain > 0) defensive.push({ seq: p.seq, kind, side, period: p.period, clockSec: p.clockSec, text: p.text, gain });
      }
    }

    if (scored) {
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
    prevWp = wp;
  }

  return {
    swings: situational ? pickSwings(swings, swingCount) : swings.sort((a, b) => Math.abs(b.delta) - Math.abs(a.delta)).slice(0, swingCount),
    defensive: defensive.sort((a, b) => b.gain - a.gain).slice(0, DEFENSIVE_COUNT),
    situational,
    leadChanges,
    ties,
    largestLead,
    currentRun: run && run.points >= RUN_MIN ? run : null,
    biggestRun: biggestRun && biggestRun.points >= RUN_MIN ? biggestRun : null,
    turnovers,
  };
}
