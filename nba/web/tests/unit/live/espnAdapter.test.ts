import { describe, expect, it } from 'vitest';
import {
  adaptBox,
  adaptEvent,
  adaptScoreboard,
  adaptSummary,
  lastPlayText,
  parseClock,
  scoreboardDates,
  scoreboardPollMs,
  scoreboardUrl,
  SUMMARY_POLL_MS,
  summaryUrl,
} from '@/lib/live/espnAdapter';

function espnEvent(over: Record<string, unknown> = {}, status: Record<string, unknown> = {}) {
  return {
    id: '401909450',
    date: '2026-12-05T00:00Z',
    name: 'Philadelphia 76ers at Atlanta Hawks',
    status: {
      clock: 332,
      displayClock: '5:32',
      period: 2,
      type: { name: 'STATUS_IN_PROGRESS', state: 'in', completed: false, detail: '5:32 - 2nd Quarter', shortDetail: '5:32 - 2nd' },
      ...status,
    },
    competitions: [
      {
        odds: [{ details: 'ATL -1.5', provider: { name: 'x' } }],
        competitors: [
          { homeAway: 'home', score: '48', team: { id: '1', abbreviation: 'ATL', displayName: 'Atlanta Hawks' }, records: [] },
          { homeAway: 'away', score: '51', team: { id: '20', abbreviation: 'PHI', displayName: 'Philadelphia 76ers' } },
        ],
      },
    ],
    ...over,
  };
}

describe('scoreboard adapter', () => {
  it('normalizes a live event and keeps only whitelisted fields', () => {
    const r = adaptEvent(espnEvent());
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(r.game).toEqual({
      eventId: '401909450',
      startTime: '2026-12-05T00:00Z',
      state: 'in',
      statusName: 'STATUS_IN_PROGRESS',
      detail: '5:32 - 2nd',
      period: 2,
      clockSec: 332,
      displayClock: '5:32',
      inBreak: false,
      home: { espnId: '1', abbr: 'ATL', score: 48 },
      away: { espnId: '20', abbr: 'PHI', score: 51 },
      lastPlay: null,
    });
    expect(JSON.stringify(r.game)).not.toMatch(/odds|details|provider|displayName/);
  });
  it('marks halftime as a break', () => {
    const r = adaptEvent(espnEvent({}, { clock: 0, displayClock: '0.0', type: { name: 'STATUS_HALFTIME', state: 'in', completed: false } }));
    expect(r.ok && r.game.inBreak).toBe(true);
  });
  it('treats a missing score before tip as 0 but fails a live game with a bad score', () => {
    const pre = espnEvent({}, { period: 0, clock: 0, type: { name: 'STATUS_SCHEDULED', state: 'pre', completed: false } });
    (pre.competitions[0].competitors[0] as Record<string, unknown>).score = undefined;
    expect(adaptEvent(pre).ok).toBe(true);
    const bad = espnEvent();
    (bad.competitions[0].competitors[0] as Record<string, unknown>).score = 'abc';
    expect(adaptEvent(bad)).toMatchObject({ ok: false, eventId: '401909450' });
  });
  it('fails a schema change rather than guessing', () => {
    const r = adaptEvent(espnEvent({}, { period: 'two' }));
    expect(r).toMatchObject({ ok: false, eventId: '401909450' });
    expect(adaptScoreboard({ leagues: [] })).toMatchObject({ ok: false });
    const sb = adaptScoreboard({ events: [espnEvent(), { id: 'x' }] });
    expect(sb.ok && sb.events.map((e) => e.ok)).toEqual([true, false]);
  });
});

describe('summary adapter', () => {
  const play = (seq: number, clock: string, h: number, a: number) => ({
    id: `p${seq}`,
    sequenceNumber: String(seq),
    text: `play ${seq}`,
    homeScore: h,
    awayScore: a,
    period: { number: 1 },
    clock: { displayValue: clock },
    scoringPlay: h + a > 0,
  });
  it('keeps plays in feed (game) order, not sequenceNumber order, and drops extra keys', () => {
    // ESPN lists plays in game order; a play logged late (here seq 9, at 11:30) keeps its place in the feed even
    // though its sequenceNumber is higher than the plays after it. Sorting by sequenceNumber would move it to the
    // end and send the game clock backward (the whole-game curve drew backward lines this way).
    const s = adaptSummary({
      plays: [play(1, '12:00', 0, 0), play(9, '11:30', 2, 0), play(2, '11:00', 2, 0), play(3, '10:01', 4, 0)],
      winprobability: [{ homeWinPercentage: 0.5 }],
      pickcenter: [],
    });
    expect(s.ok).toBe(true);
    if (!s.ok) return;
    expect(s.plays.map((p) => p.seq)).toEqual([1, 9, 2, 3]);
    expect(s.plays.map((p) => p.order)).toEqual([0, 1, 2, 3]);
    const clocks = s.plays.map((p) => p.clockSec);
    expect(clocks.every((c, i) => i === 0 || c <= clocks[i - 1])).toBe(true);
    expect(s.plays[3]).toEqual({ seq: 3, order: 3, period: 1, clockSec: 601, homeScore: 4, awayScore: 0, text: 'play 3', scoring: true, shooting: false, points: 0, type: '', teamId: null, athletes: [], wallclock: null });
    expect(s.box).toBeNull();
  });
  it('reads play type, team, points and participants', () => {
    const s = adaptSummary({
      plays: [{ ...play(5, '9:00', 3, 0), scoreValue: 3, type: { text: 'Jump Shot' }, team: { id: '1' }, participants: [{ athlete: { id: 'a1' } }, { athlete: { id: 'a2' } }] }],
    });
    expect(s.ok && s.plays[0]).toMatchObject({ points: 3, type: 'Jump Shot', teamId: '1', athletes: ['a1', 'a2'] });
  });
  describe('box score', () => {
    const keys = ['minutes', 'points', 'fieldGoalsMade-fieldGoalsAttempted', 'threePointFieldGoalsMade-threePointFieldGoalsAttempted', 'freeThrowsMade-freeThrowsAttempted', 'rebounds', 'assists', 'turnovers', 'steals', 'blocks', 'offensiveRebounds', 'defensiveRebounds', 'fouls', 'plusMinus'];
    const athlete = (id: string, stats: string[], extra: Record<string, unknown> = {}) => ({ athlete: { id, displayName: `P ${id}`, position: { abbreviation: 'G' } }, starter: true, stats, ...extra });
    const team = (id: string, abbr: string, athletes: unknown[], k = keys) => ({ team: { id, abbreviation: abbr }, statistics: [{ keys: k, athletes }] });
    const line = ['30', '21', '8-15', '3-6', '2-2', '7', '5', '2', '1', '0', '1', '6', '3', '+4'];
    it('parses players by column key, marks DNP and ignores extra keys', () => {
      const box = adaptBox({
        players: [team('1', 'ATL', [athlete('a', line), athlete('b', [], { didNotPlay: true, starter: false })]), team('20', 'PHI', [athlete('c', line)])],
        odds: [{ details: 'x' }],
      });
      expect(box?.teams.map((t) => t.abbr)).toEqual(['ATL', 'PHI']);
      expect(box?.teams[0].players[0]).toEqual({ id: 'a', name: 'P a', position: 'G', starter: true, dnp: false, min: 30, pts: 21, fgm: 8, fga: 15, tpm: 3, tpa: 6, ftm: 2, fta: 2, oreb: 1, dreb: 6, reb: 7, ast: 5, tov: 2, stl: 1, blk: 0, pf: 3, pm: 4 });
      expect(box?.teams[0].players[1]).toMatchObject({ id: 'b', dnp: true, min: 0, pts: 0 });
      expect(JSON.stringify(box)).not.toContain('details');
    });
    it('reads a reordered column by key', () => {
      const rev = [...keys].reverse();
      const box = adaptBox({ players: [team('1', 'ATL', [athlete('a', [...line].reverse())], rev), team('20', 'PHI', [athlete('c', line)])] });
      expect(box?.teams[0].players[0]).toMatchObject({ min: 30, pts: 21, pm: 4 });
    });
    it('reads a single-dash cell as zero (ESPN mid-game minutes, PHI-ATL 2026-12-04)', () => {
      const early = ['-', '0', '0-1', '0-0', '-', '0', '0', '0', '0', '0', '0', '0', '0', '-1'];
      const box = adaptBox({ players: [team('1', 'ATL', [athlete('a', line), athlete('w', early, { starter: false })]), team('20', 'PHI', [athlete('c', line)])] });
      expect(box).not.toBeNull();
      expect(box?.teams[0].players[1]).toMatchObject({ id: 'w', dnp: false, min: 0, fgm: 0, fga: 1, ftm: 0, fta: 0, pm: -1 });
    });
    it('is null when a key is missing, a stat is garbled, or there are not two teams', () => {
      expect(adaptBox({ players: [team('1', 'ATL', [athlete('a', line)], keys.slice(1)), team('20', 'PHI', [])] })).toBeNull();
      expect(adaptBox({ players: [team('1', 'ATL', [athlete('a', ['x', ...line.slice(1)])]), team('20', 'PHI', [])] })).toBeNull();
      expect(adaptBox({ players: [team('1', 'ATL', [])] })).toBeNull();
      expect(adaptBox(undefined)).toBeNull();
    });
  });
  it('is unavailable when most plays fail the schema', () => {
    expect(adaptSummary({ plays: [play(1, '12:00', 0, 0), { bad: 1 }, { bad: 2 }] })).toMatchObject({ ok: false });
    expect(adaptSummary({})).toMatchObject({ ok: false });
  });
  it('parses clocks', () => {
    expect(parseClock('5:32')).toBe(332);
    expect(parseClock('0.4')).toBeCloseTo(0.4);
    expect(parseClock('12:00')).toBe(720);
    expect(parseClock('soon')).toBeNull();
  });
});

describe('polling plan', () => {
  it('asks for the ET date, and last night too before 6 AM ET', () => {
    expect(scoreboardDates(new Date('2026-12-05T01:30:00Z'))).toEqual(['20261204']); // 8:30 PM ET Dec 4
    expect(scoreboardDates(new Date('2026-12-05T06:30:00Z'))).toEqual(['20261204', '20261205']); // 1:30 AM ET Dec 5
  });
  it('2 s once live or past the scheduled start, up to 60 s before it, stops when all final', () => {
    const now = Date.parse('2026-12-05T00:00:00Z');
    const g = (state: 'pre' | 'in' | 'post', startTime: string, inBreak = false) => ({ state, inBreak, startTime });
    expect(scoreboardPollMs([g('in', '2026-12-05T00:00Z'), g('pre', '2026-12-05T02:30Z')], now)).toBe(2_000);
    expect(scoreboardPollMs([g('in', '2026-12-05T00:00Z', true)], now)).toBe(2_000);
    // Scheduled start passed but ESPN has not flipped the game to live yet: poll fast to catch the tip.
    expect(scoreboardPollMs([g('pre', '2026-12-04T23:55Z')], now)).toBe(2_000);
    expect(scoreboardPollMs([g('pre', 'not a date')], now)).toBe(2_000);
    // Before the scheduled start: 60 s, shortened so the next poll lands on the start.
    expect(scoreboardPollMs([g('pre', '2026-12-05T02:30Z')], now)).toBe(60_000);
    expect(scoreboardPollMs([g('pre', '2026-12-05T00:00:25Z')], now)).toBe(25_000);
    expect(scoreboardPollMs([g('pre', '2026-12-05T00:00:01Z')], now)).toBe(2_000);
    expect(scoreboardPollMs([g('post', '2026-12-04T23:00Z')], now)).toBeNull();
    expect(scoreboardPollMs([], now)).toBe(60_000);
  });
  it('polls the open game summary every 2 s', () => {
    expect(SUMMARY_POLL_MS).toBe(2_000);
  });
  it('builds feed URLs', () => {
    expect(scoreboardUrl('https://site.api.espn.com', '20261204')).toBe(
      'https://site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard?dates=20261204',
    );
    expect(summaryUrl('http://localhost:5179', '401909450')).toBe('http://localhost:5179/apis/site/v2/sports/basketball/nba/summary?event=401909450');
  });
});

/**
 * Scoreboard `situation.lastPlay.text` (#395): the only play-level signal the wall's tiles
 * have, since they never call the per-game summary endpoint.
 */
describe('scoreboard lastPlay', () => {
  const withSituation = (situation: unknown) =>
    espnEvent({
      competitions: [
        {
          situation,
          competitors: [
            { homeAway: 'home', score: '48', team: { id: '1', abbreviation: 'ATL' } },
            { homeAway: 'away', score: '51', team: { id: '20', abbreviation: 'PHI' } },
          ],
        },
      ],
    });

  it('reads situation.lastPlay.text onto the game', () => {
    const r = adaptEvent(withSituation({ lastPlay: { text: 'Trae Young makes 26-foot three point jumper' } }));
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(r.game.lastPlay).toBe('Trae Young makes 26-foot three point jumper');
  });

  it('trims the text and treats a blank string as no play', () => {
    expect(lastPlayText({ lastPlay: { text: '  Jump ball  ' } })).toBe('Jump ball');
    expect(lastPlayText({ lastPlay: { text: '   ' } })).toBeNull();
    expect(lastPlayText({ lastPlay: { text: '' } })).toBeNull();
  });

  it('is null for every shape ESPN might send instead', () => {
    expect(lastPlayText(undefined)).toBeNull();
    expect(lastPlayText(null)).toBeNull();
    expect(lastPlayText({})).toBeNull();
    expect(lastPlayText({ lastPlay: null })).toBeNull();
    expect(lastPlayText({ lastPlay: {} })).toBeNull();
    expect(lastPlayText({ lastPlay: { text: 42 } })).toBeNull();
    expect(lastPlayText('Jump ball')).toBeNull();
  });

  it('never fails the event: a malformed situation leaves the score intact', () => {
    const r = adaptEvent(withSituation({ lastPlay: { text: { nested: 'wrong' } }, extra: 1 }));
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(r.game.lastPlay).toBeNull();
    expect(r.game.home.score).toBe(48);
    expect(r.game.away.score).toBe(51);
  });

  it('keeps only the text, dropping the rest of situation', () => {
    const r = adaptEvent(
      withSituation({
        lastPlay: { text: 'PHI defensive rebound', id: '401909450123', probability: { homeWinPercentage: 0.61 } },
        downDistanceText: 'should never appear',
      }),
    );
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(r.game.lastPlay).toBe('PHI defensive rebound');
    expect(JSON.stringify(r.game)).not.toMatch(/homeWinPercentage|downDistanceText/);
  });

  it('is null when the whole scoreboard has no situation at all', () => {
    const sb = adaptScoreboard({ events: [espnEvent()] });
    expect(sb.ok).toBe(true);
    if (!sb.ok) return;
    const first = sb.events[0];
    expect(first.ok).toBe(true);
    if (!first.ok) return;
    expect(first.game.lastPlay).toBeNull();
  });
});
