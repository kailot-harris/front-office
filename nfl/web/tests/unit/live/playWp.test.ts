/**
 * playHomeWps: home win probability after each play, situation-aware where the
 * play-by-play has the next snap, score-and-clock otherwise. Model numbers come
 * from the hand-built synthetic fixture (tests/fixtures/live/wp_model_synthetic.json).
 */
import { describe, expect, it } from 'vitest';
import synthetic from '../../fixtures/live/wp_model_synthetic.json';
import type { LivePlay } from '@/lib/live/espnAdapter';
import { liveHomeWp } from '@/components/fo-shared/live/wp/nflLiveWp';
import { parseLiveWpModel, variantHomeWp, type CompleteState, type LiveWpModel, type LiveWpState } from '@/components/fo-shared/live/wp/nflSituationWp';
import { parseDownDistance, playHomeWps, snapSituation, type PlayWpContext } from '@/lib/live/playWp';

const load = (patch: object = {}): LiveWpModel => {
  const r = parseLiveWpModel({ ...synthetic.model, ...patch });
  if (!r.ok) throw new Error(r.error);
  return r.model;
};
const MODEL = load();
const SIGMA = 12.6; // test-only sigma
const MARGIN = 2.5;
// Home ATL (id 1), away DET (id 8).
const CTX: PlayWpContext = { homeId: '1', awayId: '8', homeAbbr: 'ATL', awayAbbr: 'DET', margin: MARGIN, sigma: SIGMA, model: MODEL };

const play = (seq: number, o: Partial<LivePlay> = {}): LivePlay => ({
  seq, order: o.order ?? seq, period: 2, clockSec: 600, homeScore: 7, awayScore: 3, text: '', scoring: false, type: 'Rush', teamId: '1', driveId: 'd',
  downDistance: '1st & 10', ballOn: 'ATL 25', yards: 4, turnover: false, penalty: false, ...o,
});
const scoreClock = (p: LivePlay) => liveHomeWp({ state: 'in', lead: p.homeScore - p.awayScore, period: p.period, clockSec: p.clockSec, margin: MARGIN, sigma: SIGMA });
/** A real number from the shared model; a null here (a missing input) would be a test bug, so it throws. */
const real = (x: number | null): number => {
  if (x == null) throw new Error('expected a probability, got null');
  return x;
};
const model = (s: Omit<CompleteState, 'pregameMargin' | 'homeTimeouts' | 'awayTimeouts'>) =>
  real(variantHomeWp({ ...s, pregameMargin: MARGIN, homeTimeouts: null, awayTimeouts: null }, MODEL, 'no_timeouts'));

describe('parseDownDistance / snapSituation', () => {
  it('reads "3rd & 4" and "1st & Goal"; anything else is null', () => {
    expect(parseDownDistance('3rd & 4', 60)).toEqual({ down: 3, ydsToGo: 4 });
    expect(parseDownDistance('1st & Goal', 7)).toEqual({ down: 1, ydsToGo: 7 });
    expect(parseDownDistance('1st & Goal', null)).toBeNull();
    expect(parseDownDistance('Kickoff', 50)).toBeNull();
    expect(parseDownDistance(null, 50)).toBeNull();
  });
  it('maps the ball position with the scoreboard rule (own half 100 - N, opponent half N)', () => {
    expect(snapSituation(play(1, { ballOn: 'ATL 25' }), CTX)).toEqual({ poss: 'home', down: 1, ydsToGo: 10, yardline100: 75 });
    expect(snapSituation(play(1, { ballOn: 'ATL 25', teamId: '8', downDistance: '2nd & 3' }), CTX)).toEqual({ poss: 'away', down: 2, ydsToGo: 3, yardline100: 25 });
    expect(snapSituation(play(1, { teamId: null }), CTX).poss).toBeNull();
  });
});

describe('playHomeWps', () => {
  it('without a model (or a not-shipped one) is the score-and-clock number for every play', () => {
    const plays = [play(1), play(2, { homeScore: 14 }), play(3)];
    for (const m of [null, load({ status: 'not_shipped' })]) {
      expect(playHomeWps(plays, { ...CTX, model: m })).toEqual(plays.map(scoreClock));
    }
  });

  it('uses the next snap (down, distance, field position, offense) with the score after the play', () => {
    const a = play(1, { clockSec: 600, ballOn: 'ATL 25' });
    const b = play(2, { clockSec: 570, downDistance: '2nd & 6', ballOn: 'ATL 29', teamId: '1' });
    const c = play(3, { clockSec: 540, downDistance: '3rd & 1', ballOn: 'DET 40', teamId: '1' });
    const w = playHomeWps([a, b, c], CTX);
    expect(w[0]).toBeCloseTo(model({ lead: 4, period: 2, clockSec: 570, poss: 'home', down: 2, ydsToGo: 6, yardline100: 71 }), 12);
    expect(w[1]).toBeCloseTo(model({ lead: 4, period: 2, clockSec: 540, poss: 'home', down: 3, ydsToGo: 1, yardline100: 40 }), 12);
    // The last play, no scoreboard situation given: score and clock.
    expect(w[2]).toBe(scoreClock(c));
  });

  it('returns values aligned to plays in feed order, whatever the input order', () => {
    const plays = [play(1), play(2, { downDistance: '2nd & 6' }), play(3, { downDistance: '3rd & 2' })];
    expect(playHomeWps([plays[2], plays[0], plays[1]], CTX)).toEqual(playHomeWps(plays, CTX));
  });

  it('steps over snaps without a down while the score holds, so a touchdown is credited to the touchdown', () => {
    const td = play(1, { homeScore: 14, type: 'Passing Touchdown', scoring: true });
    const kick = play(2, { homeScore: 14, type: 'Kickoff', downDistance: null, ballOn: 'ATL 35' });
    const next = play(3, { homeScore: 14, teamId: '8', downDistance: '1st & 10', ballOn: 'DET 25', clockSec: 590 });
    const w = playHomeWps([td, kick, next], CTX);
    const after = model({ lead: 11, period: 2, clockSec: 590, poss: 'away', down: 1, ydsToGo: 10, yardline100: 75 });
    expect(w[0]).toBeCloseTo(after, 12);
    expect(w[1]).toBeCloseTo(after, 12);
  });

  it('falls back to score and clock when points were scored before the next usable snap', () => {
    const a = play(1);
    const returnTd = play(2, { awayScore: 10, type: 'Kickoff Return Touchdown', downDistance: null, ballOn: null });
    const c = play(3, { awayScore: 10, downDistance: '1st & 10' });
    expect(playHomeWps([a, returnTd, c], CTX)[0]).toBe(scoreClock(a));
  });

  it('after the newest play uses the live scoreboard situation when its score matches (timeouts dropped), else score and clock', () => {
    const a = play(1, { homeScore: 7, awayScore: 3 });
    const current: LiveWpState = { lead: 4, period: 2, clockSec: 560, pregameMargin: MARGIN, poss: 'away', down: 3, ydsToGo: 8, yardline100: 60, homeTimeouts: 2, awayTimeouts: 1 };
    const expected = model({ lead: 4, period: 2, clockSec: 560, poss: 'away', down: 3, ydsToGo: 8, yardline100: 60 });
    expect(playHomeWps([a], { ...CTX, current })[0]).toBeCloseTo(expected, 12);
    // A kickoff after the newest score still reaches the scoreboard.
    const kick = play(2, { downDistance: null, ballOn: null, type: 'Kickoff' });
    expect(playHomeWps([a, kick], { ...CTX, current })[0]).toBeCloseTo(expected, 12);
    // Scoreboard ahead of the play-by-play (different score): not used.
    expect(playHomeWps([a], { ...CTX, current: { ...current, lead: 11 } })[0]).toBe(scoreClock(a));
    // Incomplete scoreboard situation: not used.
    expect(playHomeWps([a], { ...CTX, current: { ...current, down: null } })[0]).toBe(scoreClock(a));
  });
});

describe('play order', () => {
  it('follows feed order, not seq: a late-logged play (high seq) keeps its place in the game', () => {
    const a = play(1, { order: 0, clockSec: 600 });
    const late = play(99, { order: 1, clockSec: 570, downDistance: '2nd & 6', ballOn: 'ATL 29' });
    const c = play(2, { order: 2, clockSec: 540, downDistance: '3rd & 2', ballOn: 'ATL 33' });
    const relabeled = [a, { ...late, seq: 2 }, { ...c, seq: 3 }];
    expect(playHomeWps([c, late, a], CTX)).toEqual(playHomeWps(relabeled, CTX));
  });
});

describe('playHomeWps with a missing input (front-office#352)', () => {
  it('gives null for every play when sigma is missing, never a stand-in figure', () => {
    const plays = [play(1), play(2, { homeScore: 14 })];
    expect(playHomeWps(plays, { ...CTX, model: null, sigma: Number.NaN })).toEqual([null, null]);
    // With the shipped model the situation number needs no sigma; the score-and-clock one (the newest play) does.
    const w = playHomeWps([play(1), play(2, { downDistance: '2nd & 6' }), play(3, { homeScore: 14 })], { ...CTX, sigma: 0 });
    expect(w[0]).toBeCloseTo(model({ lead: 4, period: 2, clockSec: 600, poss: 'home', down: 2, ydsToGo: 6, yardline100: 75 }), 12);
    expect(w[2]).toBeNull();
  });
});

describe('playHomeWps with hideOvertime (playoff games, NFL_analytics#516)', () => {
  const reg = [play(1), play(2, { downDistance: '2nd & 6' })];
  const ot = [play(3, { period: 5, clockSec: 600 }), play(4, { period: 5, clockSec: 570, downDistance: '2nd & 6' })];
  const current: LiveWpState = { lead: 4, period: 5, clockSec: 560, pregameMargin: MARGIN, poss: 'home', down: 2, ydsToGo: 6, yardline100: 71, homeTimeouts: null, awayTimeouts: null };

  it('gives null for every overtime play and reads nothing from overtime into regulation', () => {
    for (const model of [CTX.model, null]) {
      const w = playHomeWps([...reg, ...ot], { ...CTX, model, current, hideOvertime: true });
      expect(w.slice(2)).toEqual([null, null]);
      // The last regulation play is valued as if no overtime snap or situation were known.
      expect(w.slice(0, 2)).toEqual(playHomeWps(reg, { ...CTX, model }));
    }
  });

  it('is off by default: overtime plays keep their number', () => {
    expect(playHomeWps([...reg, ...ot], CTX).every((w) => w != null)).toBe(true);
  });
});
