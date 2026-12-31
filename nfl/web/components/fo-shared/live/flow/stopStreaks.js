/**
 * Defensive stop streaks for basketball Game Flow: consecutive possessions in which one
 * team keeps the other from scoring. Belongs to the team, never to a player.
 *
 * Pure, framework- and I/O-free. Reads an archive's plays with their `nba` or `wnba` block;
 * plays without one (NFL, MLB) give no possessions. Points come from the scoring plays, not
 * from changes in homeScore / awayScore, which can step back and forth between feed rows.
 *
 * SYNCED FILE: source front-office/shared-ui/live/flow/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import { computeRunWpDelta } from './runLabels.js';

/** Fewest straight stops listed in a replay. */
export const DEFAULT_MIN_STOPS = 5;

/** A shot missed with this many seconds or less left in the period was ended by the clock. */
export const CLOCK_ENDED_MAX_SEC = 3;

const FORCED_TURNOVER = /offensive (foul|charge)|shot clock|8-second|5-second/i;
const STEAL_TEXT = /\bsteals\b|came away with the steal/i;
const BLOCK_TEXT = /\bblocks\b|\bblocked by\b/i;

const blockOf = (play) => play.nba ?? play.wnba ?? null;
const otherSide = (side) => (side === 'home' ? 'away' : 'home');
const isTurnover = (type) => /turnover/i.test(type) || /^traveling$/i.test(type);

/** The defender's name is stored second (blocker or stealer); the text is read only without it. */
const hasDefender = (play, wording) => Boolean(blockOf(play)?.athleteNames?.[1]) || wording.test(play.text ?? '');

/** Every finished possession in plays[0..limit], and every scoring play as { side, idx, points }. */
function readPlays(plays, limit) {
  const possessions = [];
  const scores = [];
  let startIdx = 0;
  let scored = { home: 0, away: 0 };
  /** Side of the last shot or free throw since the last possession ended. */
  let shooter = null;
  /** The last miss since then: { side, kind, blocked, late }. */
  let lastMiss = null;
  /** The possession that just ended on a made basket, while an extra shot can still follow. */
  let basket = null;

  const reset = (nextIdx) => {
    startIdx = nextIdx;
    scored = { home: 0, away: 0 };
    shooter = null;
    lastMiss = null;
    basket = null;
  };
  const end = (offense, endIdx, how) => {
    const points = scored[offense];
    const possession = {
      offense,
      startIdx,
      endIdx,
      points,
      kind: points > 0 ? null : how.kind,
      forced: points === 0 && how.forced,
      endedByClock: points === 0 && how.late === true,
    };
    possessions.push(possession);
    reset(endIdx + 1);
    return possession;
  };
  const SCORED = { kind: null, forced: false };

  for (let i = 0; i <= limit; i++) {
    const play = plays[i];
    const { side } = play;
    const type = play.type.replace(/\s+/g, ' ').trim();
    const block = blockOf(play);
    if (play.scoring && side) {
      const points = Number(block?.points) || 0;
      scored[side] += points;
      scores.push({ side, idx: i, points });
    }

    if (type === 'End Period') {
      if (shooter) end(shooter, i, lastMiss ?? SCORED);
      else reset(i + 1);
    } else if (!side) {
      continue;
    } else if (isTurnover(type)) {
      end(side, i, { kind: 'turnover', forced: FORCED_TURNOVER.test(type) || hasDefender(play, STEAL_TEXT) });
    } else if (/^free throw/i.test(type)) {
      const nth = type.match(/(\d) of (\d)/);
      if (!nth) continue; // technical: the ball stays with whoever had it
      if (nth[2] === '1' && basket?.offense === side) {
        // Extra shot after a made basket: part of the possession that basket ended. Matched by
        // order, not by equal clocks, because the feed can stamp it a second later.
        basket.points += scored[side];
        if (play.scoring) {
          basket.endIdx = i;
          reset(i + 1);
        } else {
          // The rebound decides who has the ball, so the possession is open again.
          const reopened = possessions.pop();
          startIdx = reopened.startIdx;
          scored = { home: 0, away: 0, [side]: reopened.points };
          shooter = side;
          lastMiss = { side, kind: 'missedFreeThrow', forced: false };
          basket = null;
        }
        continue;
      }
      shooter = side;
      basket = null;
      if (!play.scoring) lastMiss = { side, kind: 'missedFreeThrow', forced: false };
      else if (nth[1] === nth[2]) end(side, i, SCORED);
    } else if (block?.shooting) {
      if (play.scoring) {
        basket = end(side, i, SCORED);
      } else {
        shooter = side;
        basket = null;
        lastMiss = { side, kind: 'missedShot', forced: hasDefender(play, BLOCK_TEXT), late: play.clockSec <= CLOCK_ENDED_MAX_SEC };
      }
    } else if (type === 'Defensive Rebound' && lastMiss && lastMiss.side !== side) {
      end(otherSide(side), i, lastMiss);
    }
  }
  return { possessions, scores };
}

/** Split a basketball play list into finished possessions, in order. */
export function splitPossessions(plays) {
  if (!Array.isArray(plays) || !plays.some(blockOf)) return [];
  return readPlays(plays, plays.length - 1).possessions;
}

/**
 * Runs of at least `minStops` straight stops by one defense, in order of their first play.
 * A streak carries across periods, skips possessions ended by the clock, and ends when the
 * other side scores. Plays after `upToIndex` are never read.
 */
export function detectStopStreaks(plays, options = {}) {
  const minStops = options.minStops ?? DEFAULT_MIN_STOPS;
  const limit = Math.min(plays.length - 1, Math.floor(options.upToIndex ?? plays.length - 1));
  if (!plays.slice(0, limit + 1).some(blockOf)) return [];
  const { possessions, scores } = readPlays(plays, limit);
  const scoredBetween = (side, from, to) => scores.filter((s) => s.side === side && s.idx >= from && s.idx <= to);

  const streaks = [];
  for (const team of ['home', 'away']) {
    const offense = otherSide(team);
    let open = null;
    const close = (active) => {
      if (open && open.stops >= minStops) {
        const points = scoredBetween(team, open.startIdx, open.endIdx).reduce((sum, s) => sum + s.points, 0);
        streaks.push({ ...open, points, ...computeRunWpDelta(plays, team, open.startIdx, open.endIdx), active });
      }
      open = null;
    };
    for (const p of possessions) {
      if (p.offense !== offense) continue;
      if (open && scoredBetween(offense, open.endIdx + 1, p.endIdx).length > 0) close(false);
      if (p.kind == null || p.endedByClock) continue;
      open ??= { team, stops: 0, startIdx: p.startIdx, endIdx: p.endIdx, kinds: { missedShot: 0, turnover: 0, missedFreeThrow: 0 }, forced: 0 };
      open.stops += 1;
      open.endIdx = p.endIdx;
      open.kinds[p.kind] += 1;
      if (p.forced) open.forced += 1;
    }
    if (open) close(scoredBetween(offense, open.endIdx + 1, limit).length === 0);
  }
  return streaks.sort((a, b) => a.startIdx - b.startIdx);
}

const KIND_WORDS = [
  ['missedShot', 'missed shot'],
  ['turnover', 'turnover'],
  ['missedFreeThrow', 'missed free throw'],
];

/** "4 missed shots, 2 turnovers (2 forced)"; a count of zero is left out. */
export function formatStopBreakdown({ kinds, forced }) {
  const parts = KIND_WORDS.filter(([kind]) => kinds[kind] > 0).map(
    ([kind, words]) => `${kinds[kind]} ${words}${kinds[kind] === 1 ? '' : 's'}`,
  );
  return parts.join(', ') + (forced > 0 ? ` (${forced} forced)` : '');
}

/**
 * The replay's list, in game order: each run with the same team's streak that overlaps it, and
 * each streak that overlaps no listed run on its own. A score ends both a run and a streak, so
 * at most one streak goes with a run.
 */
export function runAndStopEntries(runs, streaks) {
  const overlaps = (run, streak) => run.team === streak.team && run.startIdx <= streak.endIdx && streak.startIdx <= run.endIdx;
  const entries = [
    ...runs.map((run) => ({ kind: 'run', startIdx: run.startIdx, run, stops: streaks.find((s) => overlaps(run, s)) ?? null })),
    ...streaks
      .filter((streak) => !runs.some((run) => overlaps(run, streak)))
      .map((streak) => ({ kind: 'stops', startIdx: streak.startIdx, streak })),
  ];
  return entries.sort((a, b) => a.startIdx - b.startIdx);
}
