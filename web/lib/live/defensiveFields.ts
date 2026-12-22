/**
 * Steals and blocks read from the play's fields, not its sentence (NBA_analytics#588,
 * part of front-office#505).
 *
 * - A steal is a turnover play (a live-ball turnover, not an offensive foul or charge)
 *   that names a second athlete: `athletes[0]` lost the ball, `athletes[1]` took it.
 * - A block is a missed field goal attempt (a shooting play that did not score and is not
 *   a free throw) that names a second athlete: `athletes[0]` shot, `athletes[1]` blocked.
 *
 * The old text pattern is kept only as a fall-back for a play that does not carry the
 * second athlete id; kailot-harris/NBA_analytics#593 removes it.
 */
import { isTurnover } from '@/lib/live/possession';

type Ids = readonly string[] | null | undefined;

const hasSecond = (ids: Ids): boolean => Boolean(ids && ids[1]);

export function isStealPlay(p: { type: string; text: string; athleteIds: Ids }, fallback: RegExp): boolean {
  if (!isTurnover(p.type)) return false;
  if (hasSecond(p.athleteIds)) return !/foul|charge/i.test(p.type);
  return fallback.test(p.text);
}

export function isBlockPlay(
  p: { type: string; text: string; athleteIds: Ids; shooting: boolean; scoring: boolean },
  fallback: RegExp,
): boolean {
  if (!p.shooting || p.scoring || p.type.startsWith('Free Throw')) return false;
  if (hasSecond(p.athleteIds)) return true;
  return fallback.test(p.text);
}
