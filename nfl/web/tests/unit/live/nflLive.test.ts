import { describe, expect, it } from 'vitest';
import fixture from '../../fixtures/live/espn_summary_kc_la_final.json';
import { adaptEvent, adaptScoreboard, adaptSummary, lastPlayFrom, parseClock, scoreboardPollMs, type LivePlay } from '@/lib/live/espnAdapter';
import { formatClock, gameSecondsAt, periodLabel, periodStartGameSec } from '@/lib/live/liveClock';
import { isClutch, liveHomeWp, marginNote, ONE_SCORE } from '@/lib/live/liveWp';
import { keyMoments, RUN_MIN } from '@/lib/live/keyMoments';

describe('NFL live clock', () => {
  it('maps quarter clocks to game seconds, overtime as 10 minutes', () => {
    expect(gameSecondsAt(1, 900)).toBe(0);
    expect(gameSecondsAt(3, 300)).toBe(2 * 900 + 600);
    expect(periodStartGameSec(5)).toBe(3600);
    expect(gameSecondsAt(5, 0)).toBe(3600 + 600);
    expect(periodLabel(4)).toBe('Q4');
    expect(periodLabel(5)).toBe('OT');
    expect(periodLabel(6)).toBe('2OT');
    expect(formatClock(65.7)).toBe('1:05');
  });
});

describe('NFL live win probability', () => {
  it('starts at the pre-game number and settles at the final', () => {
    const pre = liveHomeWp({ state: 'in', lead: 0, period: 1, clockSec: 900, margin: 3, sigma: 12.6 });
    expect(pre).toBeGreaterThan(0.5);
    expect(liveHomeWp({ state: 'post', lead: 7, period: 4, clockSec: 0, margin: -3, sigma: 12.6 })).toBe(1);
    expect(liveHomeWp({ state: 'post', lead: 0, period: 5, clockSec: 0, margin: 3, sigma: 12.6 })).toBe(0.5);
  });
  it('calls a one-score game in the last five minutes or overtime clutch', () => {
    expect(isClutch('in', 4, 299, ONE_SCORE)).toBe(true);
    expect(isClutch('in', 4, 299, ONE_SCORE + 1)).toBe(false);
    expect(isClutch('in', 4, 400, 3)).toBe(false);
    expect(isClutch('in', 5, 500, 0)).toBe(true);
    expect(isClutch('post', 4, 0, 0)).toBe(false);
  });

  it('margin note states the scoreboard, not the model', () => {
    // The case that prompted this: tied on the scoreboard while the model sits far
    // off a coin flip, so every win-probability signal reads "not close".
    expect(marginNote('in', 0)).toBe('Tied');
    expect(marginNote('in', ONE_SCORE)).toBe('One score');
    expect(marginNote('in', -ONE_SCORE)).toBe('One score');
    expect(marginNote('in', ONE_SCORE + 1)).toBeNull();
    // Only while the game is actually in progress.
    expect(marginNote('post', 0)).toBeNull();
    expect(marginNote('pre', 0)).toBeNull();
    expect(marginNote('in', Number.NaN)).toBeNull();
  });
});

describe('ESPN adapter', () => {
  const event = {
    id: '401873098',
    date: '2026-12-06T18:00Z',
    status: { clock: 312, displayClock: '5:12', period: 2, type: { name: 'STATUS_IN_PROGRESS', state: 'in', completed: false, shortDetail: '5:12 - 2nd' } },
    competitions: [
      {
        competitors: [
          { homeAway: 'home', score: '10', team: { id: '1', abbreviation: 'ATL' } },
          { homeAway: 'away', score: '14', team: { id: '8', abbreviation: 'DET' } },
        ],
        situation: { down: 3, distance: 4, possession: '1', shortDownDistanceText: '3rd & 4', possessionText: 'DET 38', isRedZone: false },
        odds: [{ details: 'must be dropped' }],
      },
    ],
  };
  it('reads a live event, its situation, and nothing else', () => {
    const r = adaptEvent(event);
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(r.game).toMatchObject({ eventId: '401873098', state: 'in', period: 2, clockSec: 312, home: { abbr: 'ATL', score: 10 }, away: { abbr: 'DET', score: 14 } });
    expect(r.game.situation).toEqual({
      possession: '1', downDistance: '3rd & 4', ballOn: 'DET 38', redZone: false,
      possSide: 'home', down: 3, distance: 4, yardline100: 38, homeTimeouts: null, awayTimeouts: null,
    });
    expect(JSON.stringify(r.game)).not.toContain('must be dropped');
  });
  const withSituation = (situation: object) => {
    const r = adaptEvent({ ...event, competitions: [{ ...event.competitions[0], situation }] });
    if (!r.ok) throw new Error('event did not parse');
    return r.game.situation;
  };
  it('derives yardline_100 on both halves of the field and at midfield', () => {
    // ATL (id 1) is home, DET (id 8) is away.
    expect(withSituation({ possession: '1', possessionText: 'ATL 30' })?.yardline100).toBe(70); // home ball, own half
    expect(withSituation({ possession: '1', possessionText: 'DET 12' })?.yardline100).toBe(12); // home ball, opponent half
    expect(withSituation({ possession: '8', possessionText: 'DET 25' })?.yardline100).toBe(75); // away ball, own half
    expect(withSituation({ possession: '8', possessionText: 'ATL 41' })?.yardline100).toBe(41); // away ball, opponent half
    expect(withSituation({ possession: '8', possessionText: 'ATL 50' })?.yardline100).toBe(50);
    expect(withSituation({ possession: '1', possessionText: '50' })?.yardline100).toBe(50);
    expect(withSituation({ possession: '8', possessionText: 'ATL 1' })?.yardline100).toBe(1);
    expect(withSituation({ possession: '1', possessionText: 'ATL 1' })?.yardline100).toBe(99);
  });
  it('uses ESPN yardLine (yards from the home goal line) only when possessionText is absent', () => {
    expect(withSituation({ possession: '1', yardLine: 20, down: 1 })?.yardline100).toBe(80);
    expect(withSituation({ possession: '8', yardLine: 71, down: 1 })?.yardline100).toBe(71);
    expect(withSituation({ possession: '8', yardLine: 50, down: 1 })?.yardline100).toBe(50);
    expect(withSituation({ possession: '8', possessionText: 'DET 25', yardLine: 3 })?.yardline100).toBe(75);
  });
  it('reads down, distance, possession side and timeouts; nulls for missing or malformed values', () => {
    const s = withSituation({ down: 2, distance: 7, possession: '8', possessionText: 'ATL 41', homeTimeouts: 3, awayTimeouts: 0 });
    expect(s).toMatchObject({ possSide: 'away', down: 2, distance: 7, yardline100: 41, homeTimeouts: 3, awayTimeouts: 0 });
    const m = withSituation({ down: 0, distance: 'x', possession: '99', possessionText: 'XYZ 30', homeTimeouts: 5, awayTimeouts: '2' });
    expect(m).toMatchObject({ possSide: null, down: null, distance: null, yardline100: null, homeTimeouts: null, awayTimeouts: null });
    const u = withSituation({ down: -1, possession: '1', possessionText: 'ATL 35', homeTimeouts: 2.5 });
    expect(u).toMatchObject({ possSide: 'home', down: null, yardline100: 65, homeTimeouts: null, awayTimeouts: null });
    expect(withSituation({ possession: '1', possessionText: 'XYZ 30' })?.yardline100).toBeNull(); // unknown team
    expect(withSituation({ possession: '1', possessionText: 'ATL' })?.yardline100).toBeNull();
    expect(withSituation({ possessionText: 'ATL 30' })).toMatchObject({ possSide: null, yardline100: null });
    expect(() => withSituation({ down: { nested: true }, possession: 7, isRedZone: 'yes' })).not.toThrow();
    expect(withSituation({ down: { nested: true }, possession: 7, isRedZone: 'yes' })).toBeNull();
  });
  it('still drops odds and every other non-whitelisted field from the situation', () => {
    const s = withSituation({ down: 1, distance: 10, possession: '1', possessionText: 'ATL 25', odds: { details: 'must be dropped' }, lastPlay: { text: 'x' } });
    expect(Object.keys(s ?? {}).sort()).toEqual(['awayTimeouts', 'ballOn', 'distance', 'down', 'downDistance', 'homeTimeouts', 'possSide', 'possession', 'redZone', 'yardline100']);
    expect(JSON.stringify(s)).not.toContain('must be dropped');
  });
  // #305: the Live wall's only "what just happened" signal, and it rides along on
  // the scoreboard poll the feed already makes — no extra request, no summary call.
  it('reads the scoreboard last-play text onto the game, not onto the situation', () => {
    const withLastPlay = {
      ...event,
      competitions: [
        {
          ...event.competitions[0],
          situation: { ...event.competitions[0].situation, lastPlay: { text: '  D.Montgomery left guard for 4 yards  ', odds: 'must be dropped' } },
        },
      ],
    };
    const r = adaptEvent(withLastPlay);
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(r.game.lastPlay).toBe('D.Montgomery left guard for 4 yards');
    expect(Object.keys(r.game.situation ?? {})).not.toContain('lastPlay');
    expect(JSON.stringify(r.game)).not.toContain('must be dropped');
  });

  it('leaves lastPlay null when it is absent, blank, not a string, or the game is not live', () => {
    expect(lastPlayFrom(undefined)).toBeNull();
    expect(lastPlayFrom(null)).toBeNull();
    expect(lastPlayFrom('nope')).toBeNull();
    expect(lastPlayFrom({})).toBeNull();
    expect(lastPlayFrom({ lastPlay: {} })).toBeNull();
    expect(lastPlayFrom({ lastPlay: { text: '   ' } })).toBeNull();
    expect(lastPlayFrom({ lastPlay: { text: 42 } })).toBeNull();
    expect(lastPlayFrom({ lastPlay: 'kick' })).toBeNull();
    expect(lastPlayFrom({ lastPlay: { text: 'End of quarter' } })).toBe('End of quarter');

    const sit = { lastPlay: { text: 'T.Kelce caught for 9 yards' } };
    const live = adaptEvent({ ...event, competitions: [{ ...event.competitions[0], situation: sit }] });
    expect(live.ok && live.game.lastPlay).toBe('T.Kelce caught for 9 yards');
    const pre = adaptEvent({
      ...event,
      status: { ...event.status, type: { ...event.status.type, name: 'STATUS_SCHEDULED', state: 'pre' } },
      competitions: [{ ...event.competitions[0], situation: sit }],
    });
    expect(pre.ok && pre.game.lastPlay).toBeNull();
    const noSituation = adaptEvent({ ...event, competitions: [{ competitors: event.competitions[0].competitors }] });
    expect(noSituation.ok && noSituation.game.lastPlay).toBeNull();
  });

  it('tolerates a missing situation and rejects a bad score', () => {
    const noSit = { ...event, competitions: [{ competitors: event.competitions[0].competitors }] };
    const r = adaptEvent(noSit);
    expect(r.ok && r.game.situation).toBeNull();
    const bad = { ...event, competitions: [{ competitors: [{ ...event.competitions[0].competitors[0], score: 'x' }, event.competitions[0].competitors[1]] }] };
    expect(adaptEvent(bad).ok).toBe(false);
    expect(adaptScoreboard({ nope: 1 }).ok).toBe(false);
  });
  it('polls fast while live, slow at a break or before kickoff, and stops when all are final', () => {
    expect(scoreboardPollMs([{ state: 'in', inBreak: false }])).toBe(15_000);
    expect(scoreboardPollMs([{ state: 'in', inBreak: true }])).toBe(60_000);
    expect(scoreboardPollMs([{ state: 'post', inBreak: false }])).toBeNull();
    expect(parseClock('12:05')).toBe(725);
    expect(parseClock('nope')).toBeNull();
  });
});

describe('summary adapter (real KC @ LAR final)', () => {
  const s = adaptSummary(fixture);
  if (!s.ok) throw new Error('fixture did not parse');

  it('reads every drive and play, in feed (game) order, ending at the final score', () => {
    expect(s.drives.length).toBe(18);
    expect(s.plays.length).toBe(177);
    expect(s.skipped).toBe(0);
    for (let i = 0; i < s.plays.length; i++) expect(s.plays[i].order).toBe(i);
    // In this feed (as in every 2026 week 10-13 final checked) feed order and sequenceNumber order agree.
    for (let i = 1; i < s.plays.length; i++) expect(s.plays[i].seq).toBeGreaterThan(s.plays[i - 1].seq);
    const last = s.plays[s.plays.length - 1];
    expect([last.homeScore, last.awayScore]).toEqual([10, 17]);
    expect(s.plays.some((p) => p.downDistance && /&/.test(p.downDistance))).toBe(true);
  });
  it('builds the box score by category and the team stat lines', () => {
    expect(s.box?.teams.map((t) => t.abbr)).toEqual(['KC', 'LAR']);
    const passing = s.box!.teams[0].categories.find((c) => c.name === 'passing')!;
    expect(passing.columns[0]).toBe('C/ATT');
    expect(passing.rows.length).toBeGreaterThan(0);
    expect(s.teamStats?.length).toBe(2);
    expect(s.teamStats![0].stats.totalYards).toMatch(/^\d+$/);
    expect(s.teamStats![0].stats.possessionTime).toMatch(/^\d+:\d\d$/);
  });
  it('treats a summary with no drives as a game not started, and a broken drives block as unavailable', () => {
    expect(adaptSummary({})).toMatchObject({ ok: true, plays: [], drives: [] });
    expect(adaptSummary({ drives: 'x' }).ok).toBe(false);
  });
  it('marks the current drive as in progress and does not double count its plays', () => {
    const prev = (fixture as { drives: { previous: unknown[] } }).drives.previous;
    const live = adaptSummary({ drives: { previous: prev.slice(0, -1), current: prev[prev.length - 1] } });
    expect(live.ok && live.drives[live.drives.length - 1].inProgress).toBe(true);
    const dup = adaptSummary({ drives: { previous: prev, current: prev[prev.length - 1] } });
    expect(dup.ok && dup.plays.length).toBe(177);
  });
  it('finds key moments in the real game', () => {
    const k = keyMoments(s.plays, -4.2, 12.6);
    expect(k.swings.length).toBeGreaterThan(0);
    expect(k.largestLead.away?.lead).toBeGreaterThanOrEqual(7);
    expect(k.turnovers.length).toBe(s.plays.filter((p) => p.turnover).length);
  });
});

let seq = 0;
const sp = (period: number, clockSec: number, homeScore: number, awayScore: number, text = ''): LivePlay => ({
  seq: ++seq, order: seq, period, clockSec, homeScore, awayScore, text, scoring: true, type: '', teamId: null, driveId: null,
  downDistance: null, ballOn: null, yards: null, turnover: false, penalty: false,
});

describe('NFL key moments', () => {
  it('counts lead changes and ties and tracks unanswered points', () => {
    seq = 0;
    const plays = [sp(1, 800, 0, 7), sp(1, 400, 7, 7), sp(2, 600, 14, 7), sp(2, 100, 17, 7), sp(3, 500, 17, 14), sp(4, 200, 17, 21)];
    const k = keyMoments(plays, 0, 12.6);
    expect(k.ties).toBe(1);
    expect(k.leadChanges).toBe(2);
    expect(k.largestLead.home).toMatchObject({ lead: 10 });
    expect(k.biggestRun).toMatchObject({ side: 'home', points: 17 });
    expect(k.currentRun).toMatchObject({ side: 'away', points: 14 });
    expect(RUN_MIN).toBe(14);
  });
  it('weights a late score above an early one', () => {
    seq = 0;
    const k = keyMoments([sp(1, 800, 7, 0, 'early'), { ...sp(4, 15, 7, 0, 'incomplete'), scoring: false }, sp(4, 10, 7, 7, 'late')], 0, 12.6, 1);
    expect(k.swings[0].text).toBe('late');
  });
});
