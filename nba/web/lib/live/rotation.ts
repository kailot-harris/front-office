/**
 * Rotation timeline: who was on the floor when, rebuilt from substitution plays.
 *
 * ESPN logs a "Substitution" play for every in-game change (athletes = [entering,
 * leaving]) but logs nothing at the start of a period, when coaches often change
 * the five. So each period's opening lineup is inferred:
 *   - Period 1 opens with the box score starters.
 *   - Any player whose first appearance in the period is on a non-substitution
 *     play, or as the player leaving, was on the floor at the start.
 *   - The rest of the five is filled from the lineup that ended the previous
 *     period, skipping anyone whose first appearance in the period is entering.
 * Plays that can name a player who is not on the floor (technicals, ejections,
 * injury notes, timeouts) are ignored for that inference.
 * Players are assigned to teams by box score roster, never by play team id.
 *
 * Plus-minus: each stint and each lineup stretch carries the team's net score
 * change while it lasted, read from the running score on the plays (ESPN
 * homeScore/awayScore) in play order, so free throws around a substitution are
 * credited to the five on the floor when they were taken.
 */
import type { LiveBox, LivePlay } from '@/lib/live/espnAdapter';
import { gameSecondsAt, periodEndGameSec, periodStartGameSec } from '@/lib/live/liveClock';

export const LINEUP_SIZE = 5;
export const SUB_TYPE = 'Substitution';
/** Play types that can name a bench player, so they say nothing about who is on the floor. */
export const OFF_FLOOR_TYPE_RE = /technical|ejection|injury|official|timeout|delay|coach|replay|period|game/i;

export interface Stint {
  start: number;
  end: number;
  /** Team points scored minus points allowed during the stint. */
  plusMinus: number;
}

/** A stretch of game time with the same five on the floor. */
export interface Stretch extends Stint {
  lineup: string[];
}

export interface RotationPlayer {
  id: string;
  name: string;
  starter: boolean;
  stints: Stint[];
  onCourt: boolean;
}

export interface TeamRotation {
  teamId: string;
  abbr: string;
  players: RotationPlayer[];
  stretches: Stretch[];
}

/**
 * @param nowSec game seconds played now (the end of the last stint for anyone still on the floor).
 * @param homeId ESPN team id of the home team (plus-minus sign).
 */
export function buildRotation(plays: readonly LivePlay[], box: LiveBox, nowSec: number, homeId: string): TeamRotation[] {
  const sorted = [...plays].sort((a, b) => a.order - b.order);
  const lastPeriod = Math.max(1, ...sorted.map((p) => p.period));

  return box.teams.map((team) => {
    const sign = team.teamId === homeId ? 1 : -1;
    let margin = 0; // team margin after the last play read
    const roster = new Map(team.players.map((p) => [p.id, p]));
    const stints = new Map<string, Stint[]>();
    const open = new Map<string, { start: number; margin: number }>();
    const push = (id: string, s: { start: number; margin: number }, at: number) => {
      if (at > s.start) (stints.get(id) ?? stints.set(id, []).get(id)!).push({ start: s.start, end: at, plusMinus: margin - s.margin });
    };
    const close = (id: string, at: number) => {
      const s = open.get(id);
      if (s === undefined) return;
      open.delete(id);
      push(id, s, at);
    };
    const stretches: Stretch[] = [];
    let stretch: { start: number; margin: number } | null = null;
    const endStretch = (at: number) => {
      // A zero-length stretch (two substitutions at one clock) folds into the next one.
      if (!stretch || at <= stretch.start) return;
      stretches.push({ start: stretch.start, end: at, plusMinus: margin - stretch.margin, lineup: [...open.keys()] });
      stretch = { start: at, margin };
    };

    let prevLineup: string[] = team.players.filter((p) => p.starter).map((p) => p.id);

    for (let period = 1; period <= lastPeriod; period++) {
      const inPeriod = sorted.filter((p) => p.period === period);
      const firstSeen = new Map<string, 'on' | 'entering'>();
      for (const p of inPeriod) {
        const isSub = p.type === SUB_TYPE;
        if (!isSub && OFF_FLOOR_TYPE_RE.test(p.type)) continue;
        p.athletes.forEach((id, i) => {
          if (!roster.has(id) || firstSeen.has(id)) return;
          firstSeen.set(id, isSub && i === 0 ? 'entering' : 'on');
        });
      }
      const lineup: string[] = [];
      const add = (id: string) => {
        if (lineup.length < LINEUP_SIZE && !lineup.includes(id)) lineup.push(id);
      };
      if (period === 1) prevLineup.forEach(add);
      for (const [id, how] of firstSeen) if (how === 'on') add(id);
      for (const id of prevLineup) if (firstSeen.get(id) !== 'entering') add(id);

      const start = periodStartGameSec(period);
      for (const id of lineup) open.set(id, { start, margin });
      stretch = { start, margin };

      for (const p of inPeriod) {
        margin = sign * (p.homeScore - p.awayScore);
        if (p.type !== SUB_TYPE || p.athletes.length < 2) continue;
        const [entering, leaving] = p.athletes;
        if (!roster.has(entering) && !roster.has(leaving)) continue;
        const at = gameSecondsAt(p.period, p.clockSec);
        endStretch(at);
        if (roster.has(leaving)) close(leaving, at);
        if (roster.has(entering) && !open.has(entering)) open.set(entering, { start: at, margin });
      }

      const end = period === lastPeriod ? Math.min(nowSec, periodEndGameSec(period)) : periodEndGameSec(period);
      endStretch(end);
      prevLineup = [...open.keys()];
      if (period < lastPeriod) for (const id of prevLineup) close(id, end);
      else for (const [id, s] of open) push(id, s, end);
    }

    const onCourt = new Set(prevLineup);
    const players: RotationPlayer[] = team.players
      .filter((p) => stints.has(p.id) || onCourt.has(p.id))
      .map((p) => ({ id: p.id, name: p.name, starter: p.starter, stints: stints.get(p.id) ?? [], onCourt: onCourt.has(p.id) }))
      .sort((a, b) => Number(b.starter) - Number(a.starter) || total(b.stints) - total(a.stints));
    return { teamId: team.teamId, abbr: team.abbr, players, stretches };
  });
}

const total = (s: Stint[]) => s.reduce((n, x) => n + (x.end - x.start), 0);

/** Ids on the floor now, per team id. */
export function onCourtNow(rotation: readonly TeamRotation[]): Record<string, Set<string>> {
  return Object.fromEntries(rotation.map((t) => [t.teamId, new Set(t.players.filter((p) => p.onCourt).map((p) => p.id))]));
}

/** Largest |plus-minus| over every stint and stretch: the scale for the heat colors (at least 1). */
export function maxAbsPlusMinus(rotation: readonly TeamRotation[]): number {
  let m = 1;
  for (const t of rotation) {
    for (const s of t.stretches) m = Math.max(m, Math.abs(s.plusMinus));
    for (const p of t.players) for (const s of p.stints) m = Math.max(m, Math.abs(s.plusMinus));
  }
  return m;
}
