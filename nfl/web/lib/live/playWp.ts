/**
 * Home win probability after each play of a live game, situation-aware where
 * the play-by-play allows it.
 *
 * The probability after a play is the probability at the next snap: the score
 * after the play, plus the down, distance, field position and offense of the
 * next play that carries them (`downDistance`, `ballOn`, `teamId`). Plays with
 * no down (kickoffs, timeouts, period ends) are stepped over, but only while
 * the score stays the same, so a touchdown is credited to the touchdown and
 * not to the kickoff after it. When no later snap is usable:
 *   - after the newest play, the live scoreboard situation (`ctx.current`) is
 *     used when given and its score matches;
 *   - otherwise the score-and-clock formula (`liveHomeWp`) is used.
 * Timeouts are not on plays, so they are always null here and the model's
 * `no_timeouts` variant applies (never imputed). Every model number comes from
 * the exported model via `situationHomeWp`; this file holds none. Both models are the
 * shared ones (components/fo-shared/live/wp, front-office#352): a play whose inputs are
 * missing gets null, never a stand-in figure.
 */
import type { LivePlay } from '@/lib/live/espnAdapter';
import { yardline100From } from '@/lib/live/espnAdapter';
import { liveHomeWp } from '@/components/fo-shared/live/wp/nflLiveWp';
import { REGULATION_PERIOD_SEC, REGULATION_PERIODS } from '@/lib/live/liveClock';
import { isComplete, situationHomeWp, type LiveWpModel, type LiveWpState } from '@/components/fo-shared/live/wp/nflSituationWp';

export interface PlayWpContext {
  /** ESPN team ids and abbreviations (as ESPN writes them in "KC 29" ball positions). */
  homeId: string;
  awayId: string;
  homeAbbr: string;
  awayAbbr: string;
  /** Pre-game projected margin (home perspective) and the margin sigma, as the card uses them. */
  margin: number;
  sigma: number;
  /** The exported situation model; null (or not shipped) means score-and-clock for every play. */
  model: LiveWpModel | null;
  /** The live scoreboard situation, used after the newest play when no later snap is in the feed. */
  current?: LiveWpState | null;
  /** Playoff games (NFL_analytics#516): overtime plays get null, and no regulation value reads from overtime. */
  hideOvertime?: boolean;
}

const ORDINAL: Record<string, number> = { '1st': 1, '2nd': 2, '3rd': 3, '4th': 4 };

/** Down and yards to go from ESPN's "3rd & 4" / "1st & Goal" text; "Goal" is the distance to the end zone. */
export function parseDownDistance(text: string | null, yardline100: number | null): { down: number; ydsToGo: number } | null {
  if (text == null) return null;
  const m = /^\s*(1st|2nd|3rd|4th)\s*&\s*(\d{1,2}|goal)\s*$/i.exec(text);
  if (!m) return null;
  const down = ORDINAL[m[1].toLowerCase()];
  if (/^goal$/i.test(m[2])) return yardline100 == null ? null : { down, ydsToGo: yardline100 };
  const ydsToGo = Number(m[2]);
  return ydsToGo >= 1 ? { down, ydsToGo } : null;
}

/** Which side has the ball at this play's snap, from the play's team id. */
export function playPossSide(p: Pick<LivePlay, 'teamId'>, homeId: string, awayId: string): 'home' | 'away' | null {
  return p.teamId == null ? null : p.teamId === homeId ? 'home' : p.teamId === awayId ? 'away' : null;
}

/** The situation at a play's snap (lead filled in by the caller); null fields when the play lacks them. */
export function snapSituation(p: LivePlay, ctx: Pick<PlayWpContext, 'homeId' | 'awayId' | 'homeAbbr' | 'awayAbbr'>) {
  const poss = playPossSide(p, ctx.homeId, ctx.awayId);
  const yardline100 = yardline100From(p.ballOn, null, poss, ctx.homeAbbr, ctx.awayAbbr);
  const dd = parseDownDistance(p.downDistance, yardline100);
  return { poss, down: dd?.down ?? null, ydsToGo: dd?.ydsToGo ?? null, yardline100 };
}

/** Score-and-clock home win probability after a play (today's curve); null when an input is missing. */
const scoreClockWp = (p: LivePlay, ctx: Pick<PlayWpContext, 'margin' | 'sigma'>) =>
  liveHomeWp({ state: 'in', lead: p.homeScore - p.awayScore, period: p.period, clockSec: p.clockSec, margin: ctx.margin, sigma: ctx.sigma });

/** Home win probability at kickoff, before the first play; null when the margin or sigma is missing. */
export const kickoffWp = (ctx: Pick<PlayWpContext, 'margin' | 'sigma'>) =>
  liveHomeWp({ state: 'in', lead: 0, period: 1, clockSec: REGULATION_PERIOD_SEC, margin: ctx.margin, sigma: ctx.sigma });

/**
 * Home win probability after each play, aligned to `plays` sorted by feed order (`order`)
 * (the returned array's i-th value belongs to the i-th play in game order).
 */
export function playHomeWps(plays: readonly LivePlay[], ctx: PlayWpContext): (number | null)[] {
  const sorted = [...plays].sort((a, b) => a.order - b.order);
  if (ctx.hideOvertime) {
    const reg = sorted.filter((p) => p.period <= REGULATION_PERIODS);
    const current = ctx.current && (ctx.current.period ?? 0) <= REGULATION_PERIODS && reg.length === sorted.length ? ctx.current : null;
    const regWps = playHomeWps(reg, { ...ctx, current, hideOvertime: false });
    const byPlay = new Map(reg.map((p, i) => [p, regWps[i]]));
    return sorted.map((p) => byPlay.get(p) ?? null);
  }
  const model = ctx.model && ctx.model.status === 'shipped' ? ctx.model : null;
  if (!model) return sorted.map((p) => scoreClockWp(p, ctx));
  const fb = { phase: 'in' as const, sigma: ctx.sigma };
  const snaps = sorted.map((p) => snapSituation(p, ctx));
  return sorted.map((p, i) => {
    const lead = p.homeScore - p.awayScore;
    let reachedEnd = true;
    for (let j = i + 1; j < sorted.length; j++) {
      const q = sorted[j];
      // The snap of play j follows the score after play j-1; stop once points went up in between.
      const before = sorted[j - 1];
      if (before.homeScore !== p.homeScore || before.awayScore !== p.awayScore) {
        reachedEnd = false;
        break;
      }
      const state: LiveWpState = {
        lead,
        period: q.period,
        clockSec: q.clockSec,
        pregameMargin: ctx.margin,
        ...snaps[j],
        homeTimeouts: null,
        awayTimeouts: null,
      };
      if (isComplete(state)) return situationHomeWp(state, model, fb);
    }
    // No later snap in the feed with this score (and nothing scored since): the live scoreboard is the next snap.
    if (reachedEnd) reachedEnd = sorted.slice(i + 1).every((q) => q.homeScore === p.homeScore && q.awayScore === p.awayScore);
    const cur = ctx.current;
    if (reachedEnd && cur && cur.lead === lead && isComplete(cur)) {
      // Timeouts dropped here too, so the newest point uses the same variant as the rest of the curve
      // (a switch of variant on the last play would read as a swing that no play made).
      return situationHomeWp({ ...cur, pregameMargin: ctx.margin, homeTimeouts: null, awayTimeouts: null }, model, fb);
    }
    return scoreClockWp(p, ctx);
  });
}
