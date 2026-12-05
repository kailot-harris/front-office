import { describe, expect, it } from 'vitest';
import {
  AWARDS_FIRST_PERIOD,
  AWARDS_UNAVAILABLE_MESSAGE,
  awardTotals,
  awardsVisibleAt,
  computeGameAwards,
  formatNetPoints,
  playValue,
  winningSide,
} from '@/lib/flow/awards';
import { nbaGameAwards, nbaPlayersOnPlay } from '@/lib/flow/nbaAwards';
import type { FlowArchive, FlowPlay } from '@/lib/flow/archiveSchema';
import { buildNbaArchive } from '@/lib/flow/nbaArchive';
import { GENERATED_AT, loadSummary } from './fixtures';

/**
 * The regulation fixture archived with pre-game inputs, so every play carries a
 * stored homeWp. `fixtures.archiveOf` deliberately builds without inputs, which
 * leaves homeWp null for the whole game and nothing for the awards to measure.
 */
function archiveWithStoredWp(): FlowArchive {
  const built = buildNbaArchive(loadSummary('summary_401909088.json'), GENERATED_AT, {
    margin: -2.5,
    sigma: 12,
    possession: { pointsPerPossession: 1.1, offensiveReboundRate: 0.3 },
  });
  if (!built.ok) throw new Error(built.error);
  return built.archive;
}

/** One player on a play: id, display name and the roster side ESPN placed them on. */
type Who = [id: string, name: string, side: 'home' | 'away' | null];

/**
 * A play carrying the fields the awards read: stored home win probability, the
 * possession side, and the credited players in the `nba` block's parallel arrays.
 */
function play(
  order: number,
  homeWp: number | null,
  side: 'home' | 'away' | null,
  who: Who[],
  period = AWARDS_FIRST_PERIOD,
): FlowPlay {
  return {
    order,
    period,
    clockSec: 600,
    wallclock: null,
    homeScore: 0,
    awayScore: 0,
    side,
    type: 'test',
    text: 'test play',
    scoring: false,
    athleteIds: who.map(([id]) => id),
    homeWp,
    nba: {
      points: 0,
      shooting: false,
      pointsAttempted: null,
      athleteNames: who.map(([, name]) => name),
      athleteSides: who.map(([, , s]) => s),
    },
  };
}

function archiveWith(plays: FlowPlay[], homeScore = 110, awayScore = 100): FlowArchive {
  const hasWp = plays.some((p) => p.homeWp != null);
  return {
    schemaVersion: 1,
    sport: 'nba',
    gameId: '401900000',
    season: 2027,
    date: '2026-12-04',
    generatedAt: '2026-12-05T12:00:00.000Z',
    status: 'final',
    home: { id: '1', abbr: 'HOM', name: 'Home', score: homeScore },
    away: { id: '2', abbr: 'AWY', name: 'Away', score: awayScore },
    periods: 4,
    wpInputs: hasWp ? { margin: 2.5, sigma: 12 } : { margin: null, sigma: null },
    plays,
  };
}

const netOf = (totals: ReturnType<typeof awardTotals>, id: string) => totals.find((t) => t.id === id)?.net;
const rowOf = (totals: ReturnType<typeof awardTotals>, id: string) => totals.find((t) => t.id === id)!;

describe('play value: the change in stored win probability across a play', () => {
  it('is the difference from the previous play', () => {
    const plays = [play(0, 0.5, 'home', []), play(1, 0.62, 'home', [])];
    expect(playValue(plays, 1)).toBeCloseTo(0.12, 12);
  });

  it('is null for the first play, which has no predecessor to measure against', () => {
    expect(playValue([play(0, 0.5, 'home', [])], 0)).toBeNull();
  });

  it('is null when the game stored no win probability', () => {
    const plays = [play(0, null, 'home', []), play(1, null, 'home', [])];
    expect(playValue(plays, 1)).toBeNull();
  });
});

describe('even split of a play value', () => {
  it('splits a gain evenly between the gaining team players on the play', () => {
    const plays = [
      play(0, 0.5, 'home', []),
      play(1, 0.6, 'home', [
        ['a', 'Scorer', 'home'],
        ['b', 'Assister', 'home'],
      ]),
    ];
    const totals = awardTotals(plays, nbaPlayersOnPlay, 1);

    expect(totals).toHaveLength(2);
    expect(netOf(totals, 'a')).toBeCloseTo(0.05, 12);
    expect(netOf(totals, 'b')).toBeCloseTo(0.05, 12);
  });

  it('splits the same amount as a loss among the conceding team players on the play', () => {
    const plays = [
      play(0, 0.5, 'home', []),
      play(1, 0.6, 'home', [
        ['a', 'Scorer', 'home'],
        ['d', 'Defender One', 'away'],
        ['e', 'Defender Two', 'away'],
      ]),
    ];
    const totals = awardTotals(plays, nbaPlayersOnPlay, 1);

    expect(netOf(totals, 'a')).toBeCloseTo(0.1, 12);
    expect(netOf(totals, 'd')).toBeCloseTo(-0.05, 12);
    expect(netOf(totals, 'e')).toBeCloseTo(-0.05, 12);
  });

  it('leaves a player out when ESPN placed them on neither roster', () => {
    const plays = [play(0, 0.5, 'home', []), play(1, 0.6, 'home', [['z', 'Unplaced', null]])];
    expect(awardTotals(plays, nbaPlayersOnPlay, 1)).toEqual([]);
  });
});

describe('net totals: gains minus losses', () => {
  it('debits a player for a play that moved win probability against their team', () => {
    const plays = [
      play(0, 0.5, 'home', []),
      play(1, 0.6, 'home', [['a', 'Scorer', 'home']]),
      play(2, 0.55, 'home', [['a', 'Scorer', 'home']]),
    ];
    const totals = awardTotals(plays, nbaPlayersOnPlay, 2);

    // +0.10 on the first play, then -0.05 on the second: net +0.05, not +0.15.
    expect(netOf(totals, 'a')).toBeCloseTo(0.05, 12);
  });

  it('can leave a player net negative', () => {
    const plays = [
      play(0, 0.5, 'home', []),
      play(1, 0.4, 'home', [['a', 'Turnover', 'home']]),
    ];
    expect(netOf(awardTotals(plays, nbaPlayersOnPlay, 1), 'a')).toBeCloseTo(-0.1, 12);
  });
});

describe('offense and defense assignment', () => {
  it('books the possession team credit as offense and the other team as defense', () => {
    // Home has the ball and loses win probability: a steal, block or defensive
    // rebound. The defender gains, the ball handler is debited.
    const plays = [
      play(0, 0.5, 'home', []),
      play(1, 0.44, 'home', [
        ['a', 'Ball Handler', 'home'],
        ['d', 'Stealer', 'away'],
      ]),
    ];
    const totals = awardTotals(plays, nbaPlayersOnPlay, 1);

    const handler = rowOf(totals, 'a');
    expect(handler.offense).toBeCloseTo(-0.06, 12);
    expect(handler.defense).toBe(0);

    const stealer = rowOf(totals, 'd');
    expect(stealer.defense).toBeCloseTo(0.06, 12);
    expect(stealer.offense).toBe(0);
  });

  it('counts a play with no recorded possession towards net only', () => {
    const plays = [play(0, 0.5, null, []), play(1, 0.6, null, [['a', 'Scorer', 'home']])];
    const row = rowOf(awardTotals(plays, nbaPlayersOnPlay, 1), 'a');

    expect(row.net).toBeCloseTo(0.1, 12);
    expect(row.offense).toBe(0);
    expect(row.defense).toBe(0);
  });
});

describe('winning-team filter', () => {
  const plays = [
    play(0, 0.5, 'home', []),
    play(1, 0.56, 'home', [['a', 'Home Scorer', 'home']]),
    play(2, 0.3, 'away', [['x', 'Away Star', 'away']]),
  ];

  it('names the offensive and defensive winners from the winning team only', () => {
    // Away leads every net total, but home won the game.
    const awards = computeGameAwards(archiveWith(plays, 110, 100), nbaPlayersOnPlay, 2);

    expect(awards.winningSide).toBe('home');
    expect(awards.offensive?.players.map((p) => p.id)).toEqual(['a']);
    expect(awards.offensive?.players[0].side).toBe('home');
    expect(awards.defensive?.players.every((p) => p.side === 'home')).toBe(true);
  });

  it('names the impact player from either team', () => {
    const awards = computeGameAwards(archiveWith(plays, 110, 100), nbaPlayersOnPlay, 2);

    expect(awards.impact?.players.map((p) => p.id)).toEqual(['x']);
    expect(awards.impact?.value).toBeCloseTo(0.26, 12);
  });

  it('leaves the winning-team awards unset when the archived final score is level', () => {
    const level = archiveWith(plays, 100, 100);

    expect(winningSide(level)).toBeNull();
    const awards = computeGameAwards(level, nbaPlayersOnPlay, 2);
    expect(awards.offensive).toBeNull();
    expect(awards.defensive).toBeNull();
    expect(awards.impact).not.toBeNull();
  });
});

describe('ties', () => {
  it('shows every tied player', () => {
    const plays = [
      play(0, 0.5, 'home', []),
      play(1, 0.6, 'home', [
        ['a', 'First', 'home'],
        ['b', 'Second', 'home'],
      ]),
    ];
    const awards = computeGameAwards(archiveWith(plays), nbaPlayersOnPlay, 1);

    expect(awards.offensive?.players.map((p) => p.id)).toEqual(['a', 'b']);
    expect(awards.offensive?.value).toBeCloseTo(0.05, 12);
    expect(awards.impact?.players.map((p) => p.id)).toEqual(['a', 'b']);
  });

  it('treats totals reached by different arithmetic as tied within the tolerance', () => {
    // 0.3 - 0.1 and 0.2 are the same total but not the same float.
    const plays = [
      play(0, 0.5, 'home', []),
      play(1, 0.8, 'home', [['a', 'First', 'home']]),
      play(2, 0.7, 'home', [['a', 'First', 'home']]),
      play(3, 0.9, 'home', [['b', 'Second', 'home']]),
    ];
    const totals = awardTotals(plays, nbaPlayersOnPlay, 3);

    expect(netOf(totals, 'a')).not.toBe(netOf(totals, 'b'));
    const awards = computeGameAwards(archiveWith(plays), nbaPlayersOnPlay, 3);
    expect(awards.offensive?.players.map((p) => p.id)).toEqual(['a', 'b']);
  });
});

describe('hidden until the second half', () => {
  it('starts at period 3', () => {
    expect(AWARDS_FIRST_PERIOD).toBe(3);
  });

  it('is hidden through the first half and shown from the second half on', () => {
    const plays = [
      play(0, 0.5, 'home', [], 1),
      play(1, 0.5, 'home', [], 2),
      play(2, 0.5, 'home', [], 3),
      play(3, 0.5, 'home', [], 4),
      play(4, 0.5, 'home', [], 5),
    ];

    expect(awardsVisibleAt(plays, 0)).toBe(false);
    expect(awardsVisibleAt(plays, 1)).toBe(false);
    expect(awardsVisibleAt(plays, 2)).toBe(true);
    expect(awardsVisibleAt(plays, 3)).toBe(true);
    expect(awardsVisibleAt(plays, 4)).toBe(true); // overtime
  });

  it('is hidden when there is no play at the index', () => {
    expect(awardsVisibleAt([], 0)).toBe(false);
  });
});

describe('games with no stored win probability', () => {
  it('reports the awards as unavailable', () => {
    const plays = [
      play(0, null, 'home', [['a', 'Scorer', 'home']]),
      play(1, null, 'home', [['a', 'Scorer', 'home']]),
    ];
    const awards = computeGameAwards(archiveWith(plays), nbaPlayersOnPlay, 1);

    expect(awards.available).toBe(false);
    expect(awards.offensive).toBeNull();
    expect(awards.defensive).toBeNull();
    expect(awards.impact).toBeNull();
  });

  it('has a message for the card to show', () => {
    expect(AWARDS_UNAVAILABLE_MESSAGE).toBe('Awards unavailable for this game.');
  });
});

describe('net totals in percentage points', () => {
  it('writes win-probability units as signed percentage points', () => {
    expect(formatNetPoints(0.0423)).toBe('+4.2 pp');
    expect(formatNetPoints(-0.168)).toBe('-16.8 pp');
    expect(formatNetPoints(0)).toBe('0.0 pp');
  });

  it('does not sign a total that rounds to zero', () => {
    expect(formatNetPoints(-0.0001)).toBe('0.0 pp');
  });
});

describe('a real archived game', () => {
  it('names winners from the archived play-by-play', () => {
    const archive = archiveWithStoredWp();
    const awards = nbaGameAwards(archive, archive.plays.length - 1);

    expect(awards.available).toBe(true);
    expect(awards.winningSide).toBe(winningSide(archive));
    for (const leaders of [awards.offensive, awards.defensive]) {
      expect(leaders?.players.every((p) => p.side === awards.winningSide)).toBe(true);
    }
    expect(awards.impact?.players.length).toBeGreaterThan(0);
  });

  it('builds towards the final totals as the replay advances', () => {
    const archive = archiveWithStoredWp();
    const half = Math.floor(archive.plays.length / 2);

    expect(awardTotals(archive.plays, nbaPlayersOnPlay, half).length).toBeLessThanOrEqual(
      awardTotals(archive.plays, nbaPlayersOnPlay, archive.plays.length - 1).length,
    );
  });
});
