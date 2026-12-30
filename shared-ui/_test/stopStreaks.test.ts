import { describe, expect, it } from 'vitest';
import type { FlowPlay } from '../../components/fo-shared/live/flow/archive.js';
import { detectUnansweredRuns } from '../../components/fo-shared/live/flow/runLabels.js';
import {
  DEFAULT_MIN_STOPS,
  detectStopStreaks,
  formatStopBreakdown,
  runAndStopEntries,
  splitPossessions,
} from '../../components/fo-shared/live/flow/stopStreaks.js';

/**
 * Defensive stop streaks. SYNCED FILE: source front-office/shared-ui/_test/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 *
 * Every list here is built by hand. `game()` fills in the running score and the clock, so a
 * test states only what matters: who, what kind of play, and any stored detail.
 */
type Side = 'home' | 'away';
interface Row {
  side: Side | null;
  type: string;
  text?: string;
  /** Points scored on the play; 0 for a miss. */
  points?: number;
  shooting?: boolean;
  names?: string[] | null;
  clock?: number;
  period?: number;
  homeWp?: number;
}

function game(rows: Row[], sport: 'nba' | 'wnba' = 'nba'): FlowPlay[] {
  let home = 0;
  let away = 0;
  return rows.map((r, i) => {
    const points = r.points ?? 0;
    if (r.side === 'home') home += points;
    if (r.side === 'away') away += points;
    const block: Record<string, unknown> = { points, shooting: r.shooting ?? false };
    if (r.names !== null) block.athleteNames = r.names ?? ['Player One'];
    return {
      order: i,
      period: r.period ?? 1,
      clockSec: r.clock ?? 700 - i * 5,
      wallclock: null,
      homeScore: home,
      awayScore: away,
      side: r.side,
      type: r.type,
      text: r.text ?? '',
      scoring: points > 0,
      athleteIds: [],
      homeWp: r.homeWp ?? 0.5,
      [sport]: block,
    };
  });
}

const make = (side: Side, more: Partial<Row> = {}): Row => ({ side, type: 'Jump Shot', points: 2, shooting: true, ...more });
const miss = (side: Side, more: Partial<Row> = {}): Row => ({ side, type: 'Jump Shot', shooting: true, ...more });
const ft = (side: Side, nth: string, made: boolean, more: Partial<Row> = {}): Row => ({
  side,
  type: `Free Throw - ${nth}`,
  points: made ? 1 : 0,
  shooting: true,
  ...more,
});
const dreb = (side: Side, more: Partial<Row> = {}): Row => ({ side, type: 'Defensive Rebound', ...more });
const oreb = (side: Side, more: Partial<Row> = {}): Row => ({ side, type: 'Offensive Rebound', ...more });
const lose = (side: Side, type = 'Out of Bounds - Lost Ball Turnover', more: Partial<Row> = {}): Row => ({ side, type, ...more });
const horn = (period = 1, more: Partial<Row> = {}): Row => ({ side: null, type: 'End Period', period, clock: 0, ...more });

/** `n` away possessions lost, each answered by a home basket, so the home defense gets `n` stops. */
const homeStops = (n: number): Row[] =>
  Array.from({ length: n }, () => [lose('away'), make('home')]).flat();

const shape = (rows: Row[], sport?: 'nba' | 'wnba') =>
  splitPossessions(game(rows, sport)).map((p) => [p.offense, p.points, p.kind]);

describe('splitPossessions', () => {
  it('ends a possession on a turnover, a made basket and a defensive rebound after a miss', () => {
    expect(shape([lose('away'), make('home', { points: 3 }), miss('away'), dreb('home')])).toEqual([
      ['away', 0, 'turnover'],
      ['home', 3, null],
      ['away', 0, 'missedShot'],
    ]);
  });

  it('keeps the possession through an offensive rebound', () => {
    expect(shape([miss('away'), oreb('away'), make('away')])).toEqual([['away', 2, null]]);
  });

  it('counts traveling, whose type does not contain the word turnover', () => {
    expect(shape([lose('away', 'Traveling')])).toEqual([['away', 0, 'turnover']]);
  });

  it('counts an offensive foul and its turnover row as one possession', () => {
    for (const foul of ['Offensive Charge', 'Offensive Foul']) {
      expect(shape([lose('away', foul), lose('away', 'Offensive Foul Turnover')])).toEqual([['away', 0, 'turnover']]);
    }
  });

  it('keeps a made basket, its missed extra shot and the rebound as one scoring possession', () => {
    const rows = [make('away', { clock: 300 }), ft('away', '1 of 1', false, { clock: 300 }), dreb('home', { clock: 298 })];
    expect(shape(rows)).toEqual([['away', 2, null]]);
  });

  it('still sees the extra shot when the feed stamps it a second after the basket', () => {
    const rows = [make('away', { clock: 300 }), ft('away', '1 of 1', false, { clock: 299 }), dreb('home', { clock: 298 })];
    expect(shape(rows)).toEqual([['away', 2, null]]);
  });

  it('adds a made extra shot to the basket before it, not to the next possession', () => {
    const rows = [make('away', { clock: 300 }), ft('away', '1 of 1', true, { clock: 300 }), lose('home')];
    expect(shape(rows)).toEqual([
      ['away', 3, null],
      ['home', 0, 'turnover'],
    ]);
  });

  it('ends on the last free throw when it is made, and not before', () => {
    expect(shape([ft('away', '1 of 2', false), ft('away', '2 of 2', true)])).toEqual([['away', 1, null]]);
  });

  it('counts a trip with every free throw missed as a possession with no points', () => {
    expect(shape([ft('away', '1 of 2', false), ft('away', '2 of 2', false), dreb('home')])).toEqual([
      ['away', 0, 'missedFreeThrow'],
    ]);
  });

  it('keeps the point of a trip whose last free throw is missed', () => {
    expect(shape([ft('away', '1 of 2', true), ft('away', '2 of 2', false), dreb('home')])).toEqual([['away', 1, null]]);
  });

  it('does not end a possession on a technical free throw', () => {
    expect(shape([ft('home', 'Technical', true), miss('away'), dreb('home')])).toEqual([['away', 0, 'missedShot']]);
  });

  it('ends an open possession at the end of a period', () => {
    expect(shape([miss('away', { clock: 9 }), horn()])).toEqual([['away', 0, 'missedShot']]);
  });

  it('makes no possession at the horn when nothing was recorded since the last one', () => {
    expect(shape([make('away', { clock: 9 }), horn()])).toEqual([['away', 2, null]]);
  });

  it('marks a miss with 3 seconds or less left as ended by the clock, on a rebound or the horn', () => {
    const ended = (rows: Row[]) => splitPossessions(game(rows)).map((p) => p.endedByClock);
    expect(ended([miss('away', { clock: 3 }), dreb('home', { clock: 1 })])).toEqual([true]);
    expect(ended([miss('away', { clock: 0.4 }), horn()])).toEqual([true]);
    expect(ended([miss('away', { clock: 3.1 }), dreb('home', { clock: 1 })])).toEqual([false]);
    // A turnover or a missed free throw that late is still a stop.
    expect(ended([lose('away', 'Traveling', { clock: 1 })])).toEqual([false]);
    expect(ended([ft('away', '2 of 2', false, { clock: 1 }), horn()])).toEqual([false]);
  });

  it('reads types with a line break in them', () => {
    expect(shape([lose('away', 'Bad Pass\nTurnover')])).toEqual([['away', 0, 'turnover']]);
  });

  it('returns nothing for plays without a basketball block', () => {
    const plays = game([lose('away')]).map(({ nba, ...p }) => ({ ...p, nfl: nba }));
    expect(splitPossessions(plays)).toEqual([]);
  });
});

describe('forced stops', () => {
  const forced = (rows: Row[], sport?: 'nba' | 'wnba') => splitPossessions(game(rows, sport)).map((p) => p.forced);

  it('reads the stored stealer and blocker, whatever the text says', () => {
    expect(forced([lose('away', 'Bad Pass Turnover', { names: ['A', 'B'] })])).toEqual([true]);
    expect(forced([lose('away', 'Lost Ball Turnover', { names: ['A', 'B'] })], 'wnba')).toEqual([true]);
    expect(forced([miss('away', { names: ['A', 'B'] }), dreb('home')])).toEqual([true]);
    expect(forced([miss('away', { names: ['A'] }), dreb('home')])).toEqual([false]);
    expect(forced([lose('away', 'Bad Pass Turnover', { names: ['A'] })])).toEqual([false]);
  });

  it('reads offensive fouls and clock violations from the type', () => {
    for (const type of ['Offensive Foul Turnover', 'Shot Clock Turnover', '8-Second Turnover', '5-Second Turnover']) {
      expect(forced([lose('away', type)]), type).toEqual([true]);
    }
  });

  it('does not count other turnovers as forced', () => {
    for (const type of ['Traveling', '3-Second Turnover', 'Offensive Goaltending Turnover', 'Lane Violation Turnover']) {
      expect(forced([lose('away', type)]), type).toEqual([false]);
    }
  });

  it('falls back to either wording only when the stored name is missing', () => {
    const steal = (text: string) => forced([lose('away', 'Bad Pass Turnover', { names: null, text })]);
    const block = (text: string) => forced([miss('away', { names: null, text }), dreb('home')]);
    expect(steal('A bad pass (B steals)')).toEqual([true]);
    expect(steal('A lost it. B came away with the steal.')).toEqual([true]);
    expect(steal('A bad pass')).toEqual([false]);
    expect(block("B blocks A's layup")).toEqual([true]);
    expect(block('A missed a layup, blocked by B.')).toEqual([true]);
    expect(block('A missed a layup.')).toEqual([false]);
  });

  it('goes by the last miss: a block the offense rebounds does not make a later miss forced', () => {
    expect(forced([miss('away', { names: ['A', 'B'] }), oreb('away'), miss('away'), dreb('home')])).toEqual([false]);
  });
});

describe('detectStopStreaks', () => {
  it('lists streaks of 5 stops by default, or of the length asked for', () => {
    expect(DEFAULT_MIN_STOPS).toBe(5);
    expect(detectStopStreaks(game(homeStops(4)))).toEqual([]);
    expect(detectStopStreaks(game(homeStops(4)), { minStops: 4 })).toHaveLength(1);
    expect(detectStopStreaks(game(homeStops(5)))).toHaveLength(1);
  });

  it('carries the team, the plays, the counts, the points scored and the win-probability change', () => {
    const plays = game([
      make('away', { homeWp: 0.4 }),
      make('home', { homeWp: 0.45 }),
      miss('away', { names: ['A', 'B'] }),
      dreb('home'),
      make('home', { points: 3 }),
      lose('away', 'Traveling'),
      ft('away', '1 of 1', false),
      dreb('home', { homeWp: 0.6 }),
      make('home'),
      make('away'),
    ]);
    expect(detectStopStreaks(plays, { minStops: 3 })).toEqual([
      {
        team: 'home',
        stops: 3,
        startIdx: 2,
        endIdx: 7,
        kinds: { missedShot: 1, turnover: 1, missedFreeThrow: 1 },
        forced: 1,
        points: 3,
        startTeamWp: 45,
        endTeamWp: 60,
        deltaWp: 15,
        active: false,
      },
    ]);
  });

  it('ends when the other side scores, even one free throw', () => {
    const one = [ft('away', '1 of 2', true), ft('away', '2 of 2', false), dreb('home')];
    const streaks = detectStopStreaks(game([...homeStops(3), ...one, ...homeStops(2)]), { minStops: 2 });
    expect(streaks.map((s) => s.stops)).toEqual([3, 2]);
  });

  it('ends on a technical free throw by the other side', () => {
    const rows = [...homeStops(3), ft('away', 'Technical', true), ...homeStops(3)];
    expect(detectStopStreaks(game(rows))).toEqual([]);
  });

  it('ends on a technical free throw made while the defense has the ball', () => {
    const rows = [...homeStops(3), miss('home'), ft('away', 'Technical', true), oreb('home'), make('home'), ...homeStops(3)];
    expect(detectStopStreaks(game(rows))).toEqual([]);
  });

  it('is not broken by a basket and a missed extra shot of its own', () => {
    const rows = [...homeStops(2), ft('home', '1 of 1', false), dreb('away'), ...homeStops(3)];
    expect(detectStopStreaks(game(rows)).map((s) => s.stops)).toEqual([5]);
  });

  it('does not count the rebound of a missed extra shot as a stop', () => {
    const rows = [make('away', { clock: 300 }), ft('away', '1 of 1', false, { clock: 300 }), dreb('home', { clock: 299 }), ...homeStops(4)];
    expect(detectStopStreaks(game(rows))).toEqual([]);
  });

  it('carries across periods and skips a possession ended by the clock', () => {
    const second = homeStops(3).map((r, i) => ({ ...r, period: 2, clock: 700 - i }));
    const late = [miss('away', { clock: 2 }), horn()];
    const [streak, ...rest] = detectStopStreaks(game([...homeStops(2), ...late, ...second]));
    expect(rest).toEqual([]);
    expect(streak.stops).toBe(5);
    expect(streak.kinds).toEqual({ missedShot: 0, turnover: 5, missedFreeThrow: 0 });
  });

  it('tracks both defenses at once', () => {
    const rows = Array.from({ length: 5 }, () => [lose('away'), lose('home')]).flat();
    expect(detectStopStreaks(game(rows)).map((s) => [s.team, s.stops])).toEqual([
      ['home', 5],
      ['away', 5],
    ]);
  });

  it('reads no play after upToIndex, and says whether the streak is still going', () => {
    const plays = game([...homeStops(6), make('away')]);
    const at = detectStopStreaks(plays, { upToIndex: 8 });
    expect(at).toEqual(detectStopStreaks(plays.slice(0, 9)));
    expect(at.map((s) => [s.stops, s.active])).toEqual([[5, true]]);
    expect(detectStopStreaks(plays).map((s) => [s.stops, s.active])).toEqual([[6, false]]);
  });
});

describe('formatStopBreakdown', () => {
  const line = (missedShot: number, turnover: number, missedFreeThrow: number, forced: number) =>
    formatStopBreakdown({ kinds: { missedShot, turnover, missedFreeThrow }, forced });

  it('lists the kinds with their forced count, leaving out any that are zero', () => {
    expect(line(4, 2, 0, 2)).toBe('4 missed shots, 2 turnovers (2 forced)');
    expect(line(5, 1, 0, 1)).toBe('5 missed shots, 1 turnover (1 forced)');
    expect(line(0, 5, 0, 0)).toBe('5 turnovers');
    expect(line(1, 3, 1, 0)).toBe('1 missed shot, 3 turnovers, 1 missed free throw');
    expect(line(3, 0, 2, 0)).toBe('3 missed shots, 2 missed free throws');
  });
});

describe('runAndStopEntries', () => {
  const entries = (rows: Row[]) => {
    const plays = game(rows);
    return runAndStopEntries(detectUnansweredRuns(plays), detectStopStreaks(plays)).map((e) =>
      e.kind === 'run' ? ['run', e.run.team, e.run.points, e.stops?.stops ?? null] : ['stops', e.streak.team, e.streak.stops],
    );
  };
  const quiet = (n: number) => Array.from({ length: n }, () => [lose('home'), lose('away')]).flat();

  it('puts a streak on the run it overlaps instead of listing it again', () => {
    expect(entries([make('away'), make('home'), ...homeStops(5), make('away')])).toEqual([['run', 'home', 12, 5]]);
  });

  it('lists a streak alone when no listed run of that team overlaps it', () => {
    const rows = [make('away'), ...quiet(5), make('home'), make('away'), make('home')];
    expect(entries(rows)).toEqual([
      ['stops', 'away', 5],
      ['stops', 'home', 5],
    ]);
  });

  it('leaves a run without a listed streak as it is, and orders everything by first play', () => {
    const threes = Array.from({ length: 4 }, () => [make('home', { points: 3 }), lose('away')]).flat();
    expect(entries([make('away'), make('home'), ...quiet(5), make('away'), make('home'), make('away'), ...threes])).toEqual([
      ['stops', 'away', 5],
      ['stops', 'home', 5],
      ['run', 'home', 12, null],
    ]);
  });
});
