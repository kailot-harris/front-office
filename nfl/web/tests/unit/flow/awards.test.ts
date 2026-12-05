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
  type PlayersOnPlay,
  type TeamSide,
} from '@/lib/flow/awards';
import { nflGameAwards, nflPlayersOnPlay, nflRoleIsCredited } from '@/lib/flow/nflAwards';
import type { FlowArchive, FlowPlay } from '@/lib/flow/archiveSchema';
import { parseCorePlays, summaryToArchive } from '@/lib/flow/nflArchive';
import regFixture from '../../fixtures/flow/espn_summary_car_tb_final.json';
import coreFixture from '../../fixtures/flow/espn_core_plays_car_tb_final.json';

/**
 * Who each test athlete plays for. A null side is a player the archive could not
 * place on either team, who must be left out rather than assigned one.
 */
const SIDES: Record<string, TeamSide | null> = {
  qb: 'home',
  wr: 'home',
  rb: 'home',
  lb: 'away',
  cb: 'away',
  star: 'away',
  unplaced: null,
};

const NAMES: Record<string, string> = {
  qb: 'Home Passer',
  wr: 'Home Receiver',
  rb: 'Home Runner',
  lb: 'Away Rusher',
  cb: 'Away Back',
  star: 'Away Star',
  unplaced: 'Unplaced',
};

/**
 * Stands in for the sport resolver in the tests of the shared method, which
 * takes the resolver as a parameter. The NFL resolver itself is exercised
 * against the real participant shape further down.
 */
const testPlayersOn: PlayersOnPlay = (play) =>
  play.athleteIds.flatMap((id) => {
    const side = SIDES[id] ?? null;
    return side == null ? [] : [{ id, name: NAMES[id] ?? id, side }];
  });

function play(
  order: number,
  homeWp: number | null,
  side: TeamSide | null,
  athleteIds: string[],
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
    athleteIds,
    homeWp,
  };
}

function archiveWith(plays: FlowPlay[], homeScore = 27, awayScore = 20): FlowArchive {
  const hasWp = plays.some((p) => p.homeWp != null);
  return {
    schemaVersion: 1,
    sport: 'nfl',
    gameId: '401700000',
    season: 2026,
    date: '2026-12-04',
    generatedAt: '2026-12-05T12:00:00.000Z',
    status: 'final',
    home: { id: '1', abbr: 'HOM', name: 'Home', score: homeScore },
    away: { id: '2', abbr: 'AWY', name: 'Away', score: awayScore },
    periods: 4,
    wpInputs: hasWp ? { margin: 2.5, sigma: 13 } : { margin: null, sigma: null },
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
    const plays = [play(0, 0.5, 'home', []), play(1, 0.6, 'home', ['qb', 'wr'])];
    const totals = awardTotals(plays, testPlayersOn, 1);

    expect(totals).toHaveLength(2);
    expect(netOf(totals, 'qb')).toBeCloseTo(0.05, 12);
    expect(netOf(totals, 'wr')).toBeCloseTo(0.05, 12);
  });

  it('splits the same amount as a loss among the conceding team players on the play', () => {
    const plays = [play(0, 0.5, 'home', []), play(1, 0.6, 'home', ['qb', 'lb', 'cb'])];
    const totals = awardTotals(plays, testPlayersOn, 1);

    expect(netOf(totals, 'qb')).toBeCloseTo(0.1, 12);
    expect(netOf(totals, 'lb')).toBeCloseTo(-0.05, 12);
    expect(netOf(totals, 'cb')).toBeCloseTo(-0.05, 12);
  });

  it('leaves out a player the archive could not place on either team', () => {
    const plays = [play(0, 0.5, 'home', []), play(1, 0.6, 'home', ['unplaced'])];
    expect(awardTotals(plays, testPlayersOn, 1)).toEqual([]);
  });
});

describe('net totals: gains minus losses', () => {
  it('debits a player for a play that moved win probability against their team', () => {
    const plays = [
      play(0, 0.5, 'home', []),
      play(1, 0.6, 'home', ['qb']),
      play(2, 0.55, 'home', ['qb']),
    ];

    // +0.10 on the first play, then -0.05 on the second: net +0.05, not +0.15.
    expect(netOf(awardTotals(plays, testPlayersOn, 2), 'qb')).toBeCloseTo(0.05, 12);
  });

  it('can leave a player net negative', () => {
    const plays = [play(0, 0.5, 'home', []), play(1, 0.4, 'home', ['qb'])];
    expect(netOf(awardTotals(plays, testPlayersOn, 1), 'qb')).toBeCloseTo(-0.1, 12);
  });
});

describe('offense and defense assignment', () => {
  it('books the possession team credit as offense and the other team as defense', () => {
    // Home has the ball and loses win probability: a sack, interception or
    // forced fumble. The defender gains, the passer is debited.
    const plays = [play(0, 0.5, 'home', []), play(1, 0.44, 'home', ['qb', 'lb'])];
    const totals = awardTotals(plays, testPlayersOn, 1);

    const passer = rowOf(totals, 'qb');
    expect(passer.offense).toBeCloseTo(-0.06, 12);
    expect(passer.defense).toBe(0);

    const rusher = rowOf(totals, 'lb');
    expect(rusher.defense).toBeCloseTo(0.06, 12);
    expect(rusher.offense).toBe(0);
  });

  it('counts a play with no recorded possession towards net only', () => {
    const plays = [play(0, 0.5, null, []), play(1, 0.6, null, ['qb'])];
    const row = rowOf(awardTotals(plays, testPlayersOn, 1), 'qb');

    expect(row.net).toBeCloseTo(0.1, 12);
    expect(row.offense).toBe(0);
    expect(row.defense).toBe(0);
  });
});

describe('winning-team filter', () => {
  const plays = [
    play(0, 0.5, 'home', []),
    play(1, 0.56, 'home', ['qb']),
    play(2, 0.3, 'away', ['star']),
  ];

  it('names the offensive and defensive winners from the winning team only', () => {
    // Away leads every net total, but home won the game.
    const awards = computeGameAwards(archiveWith(plays, 27, 20), testPlayersOn, 2);

    expect(awards.winningSide).toBe('home');
    expect(awards.offensive?.players.map((p) => p.id)).toEqual(['qb']);
    expect(awards.defensive?.players.every((p) => p.side === 'home')).toBe(true);
  });

  it('names the impact player from either team', () => {
    const awards = computeGameAwards(archiveWith(plays, 27, 20), testPlayersOn, 2);

    expect(awards.impact?.players.map((p) => p.id)).toEqual(['star']);
    expect(awards.impact?.value).toBeCloseTo(0.26, 12);
  });

  it('leaves the winning-team awards unset when the archived final score is level', () => {
    // The NFL regular season allows a tie, so this is a real archived outcome.
    const level = archiveWith(plays, 20, 20);

    expect(winningSide(level)).toBeNull();
    const awards = computeGameAwards(level, testPlayersOn, 2);
    expect(awards.offensive).toBeNull();
    expect(awards.defensive).toBeNull();
    expect(awards.impact).not.toBeNull();
  });
});

describe('ties', () => {
  it('shows every tied player', () => {
    const plays = [play(0, 0.5, 'home', []), play(1, 0.6, 'home', ['qb', 'wr'])];
    const awards = computeGameAwards(archiveWith(plays), testPlayersOn, 1);

    // Tied leaders are listed by name: Home Passer before Home Receiver.
    expect(awards.offensive?.players.map((p) => p.id)).toEqual(['qb', 'wr']);
    expect(awards.offensive?.value).toBeCloseTo(0.05, 12);
    expect(awards.impact?.players).toHaveLength(2);
  });

  it('treats totals reached by different arithmetic as tied within the tolerance', () => {
    // 0.3 - 0.1 and 0.2 are the same total but not the same float.
    const plays = [
      play(0, 0.5, 'home', []),
      play(1, 0.8, 'home', ['qb']),
      play(2, 0.7, 'home', ['qb']),
      play(3, 0.9, 'home', ['wr']),
    ];
    const totals = awardTotals(plays, testPlayersOn, 3);

    expect(netOf(totals, 'qb')).not.toBe(netOf(totals, 'wr'));
    const awards = computeGameAwards(archiveWith(plays), testPlayersOn, 3);
    expect(awards.offensive?.players.map((p) => p.id)).toEqual(['qb', 'wr']);
  });
});

describe('hidden until the second half', () => {
  it('starts at the third quarter', () => {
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
    const plays = [play(0, null, 'home', ['qb']), play(1, null, 'home', ['qb'])];
    const awards = computeGameAwards(archiveWith(plays), testPlayersOn, 1);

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

/** A participant as the archive stores it: id, ESPN's role verbatim, name and the team they play for. */
type P = { athleteId: string; role: string; name: string | null; side: TeamSide | null };

const who = (athleteId: string, role: string, side: TeamSide | null, name: string | null = null): P => ({ athleteId, role, name, side });

/** A play's `nfl` block carrying `participants`. Only the fields the awards read matter here. */
function nflBlock(order: number, participants: P[], turnover = false): NonNullable<FlowPlay['nfl']> {
  return {
    seq: order,
    driveIndex: 0,
    driveId: 'd1',
    teamId: '1',
    down: 1,
    distance: 10,
    yardLine: 25,
    yardsToEndzone: 75,
    downDistance: '1st & 10',
    ballOn: 'HOM 25',
    yards: 6,
    turnover,
    penalty: false,
    driveTeamId: '1',
    driveResult: 'Touchdown',
    driveIsScore: true,
    driveStartText: 'HOM 25',
    driveYards: 75,
    driveOffensivePlays: 8,
    driveTime: '4:01',
    participants,
  };
}

/** A play with participants, at `homeWp`, with `side` holding the ball. */
function nflPlay(
  order: number,
  homeWp: number | null,
  side: TeamSide | null,
  participants: P[],
  turnover = false,
  type = 'test',
): FlowPlay {
  return {
    ...play(order, homeWp, side, [...new Set(participants.map((p) => p.athleteId))]),
    type,
    nfl: nflBlock(order, participants, turnover),
  };
}

/** ESPN's own participant list on a real touchdown play, which also carries the point-after. */
const REAL_TOUCHDOWN_PARTICIPANTS: P[] = [
  who('4241416', 'rusher', 'away', 'Chuba Hubbard'),
  who('4241416', 'scorer', 'away', 'Chuba Hubbard'),
  who('4568263', 'kicker', 'away', 'Ryan Fitzgerald'),
  who('4568263', 'patScorer', 'away', 'Ryan Fitzgerald'),
];

describe('the NFL resolver', () => {
  it('reads the team and name the archive stored, inferring nothing from the role', () => {
    const p = nflPlay(1, 0.6, 'home', [who('qb', 'passer', 'home', 'Home Passer'), who('lb', 'tackler', 'away', 'Away Rusher')]);

    expect(nflPlayersOnPlay(p)).toEqual([
      { id: 'qb', name: 'Home Passer', side: 'home' },
      { id: 'lb', name: 'Away Rusher', side: 'away' },
    ]);
  });

  it('places a tackler on whichever team the archive says, not on the defending team', () => {
    // The point of storing the side: on a return the tackler is the team that
    // just had the ball, and the same role means the opposite thing.
    const snap = nflPlay(1, 0.6, 'home', [who('lb', 'tackler', 'away')]);
    const ret = nflPlay(2, 0.6, 'home', [who('lb', 'tackler', 'home')]);

    expect(nflPlayersOnPlay(snap)).toEqual([{ id: 'lb', name: 'lb', side: 'away' }]);
    expect(nflPlayersOnPlay(ret)).toEqual([{ id: 'lb', name: 'lb', side: 'home' }]);
  });

  it('falls back to the athlete id when the box score listed no name', () => {
    expect(nflPlayersOnPlay(nflPlay(1, 0.6, 'home', [who('qb', 'passer', 'home', null)]))).toEqual([
      { id: 'qb', name: 'qb', side: 'home' },
    ]);
  });

  it('scores a kick return, crediting the returner and the coverage tackler', () => {
    // Nothing is excluded for being special teams: the kicking team has
    // possession, so coverage is offense and the return is defense.
    const p = nflPlay(1, 0.6, 'home', [who('k', 'kicker', 'home'), who('ret', 'returner', 'away'), who('cov', 'tackler', 'home')]);

    expect(nflPlayersOnPlay(p).map((x) => [x.id, x.side])).toEqual([
      ['k', 'home'],
      ['ret', 'away'],
      ['cov', 'home'],
    ]);
  });

  it('scores a turnover return, where the tackler is on the team that threw it', () => {
    const p = nflPlay(1, 0.42, 'home', [who('qb', 'passer', 'home'), who('cb', 'passDefender', 'away'), who('ol', 'tackler', 'home')], true);

    expect(nflPlayersOnPlay(p).map((x) => [x.id, x.side])).toEqual([
      ['qb', 'home'],
      ['cb', 'away'],
      ['ol', 'home'],
    ]);
  });

  it('does not credit a long snapper or a player flagged for a penalty', () => {
    const p = nflPlay(1, 0.6, 'home', [who('p', 'punter', 'home'), who('ls', 'snapper', 'home'), who('g', 'penalized', 'home')]);

    expect(nflRoleIsCredited('snapper')).toBe(false);
    expect(nflRoleIsCredited('penalized')).toBe(false);
    expect(nflRoleIsCredited('tackler')).toBe(true);
    expect(nflPlayersOnPlay(p)).toEqual([{ id: 'p', name: 'p', side: 'home' }]);
  });

  it('keeps a play whose only unresolved player is an uncredited role', () => {
    // The real case the two exclusions exist for: a snapper the box score
    // never lists must not cost the whole punt its credit.
    const p = nflPlay(1, 0.6, 'home', [who('p', 'punter', 'home'), who('ls', 'snapper', null)]);

    expect(nflPlayersOnPlay(p)).toEqual([{ id: 'p', name: 'p', side: 'home' }]);
  });

  it('takes the whole play out when a credited player has no team', () => {
    // Crediting the other three would split the play's value three ways
    // instead of four, which is a wrong answer rather than a partial one.
    const p = nflPlay(1, 0.6, 'home', [who('qb', 'passer', 'home'), who('wr', 'receiver', 'home'), who('lb', 'tackler', null)]);

    expect(nflPlayersOnPlay(p)).toEqual([]);
  });

  it('does not credit the point-after crew with the touchdown it is bundled into', () => {
    // ESPN files the touchdown and the extra point as one play, listing the
    // kicker alongside the back who scored. An even split would pay the kicker
    // half of the touchdown's swing.
    const td = nflPlay(1, 0.7, 'away', REAL_TOUCHDOWN_PARTICIPANTS, false, 'Rushing Touchdown');

    expect(nflPlayersOnPlay(td)).toEqual([{ id: '4241416', name: 'Chuba Hubbard', side: 'away' }]);
  });

  it('credits the kicker in full on a field goal, which carries no point-after', () => {
    const fg = nflPlay(1, 0.55, 'home', [who('k', 'kicker', 'home', 'Home Kicker'), who('h', 'holder', 'home')], false, 'Field Goal Good');

    expect(nflPlayersOnPlay(fg).map((x) => x.id)).toEqual(['k', 'h']);
  });

  it('leaves out the kicker who converted, not the one who kicked off, on a return touchdown', () => {
    // A kickoff returned for a score. Both kickers hold the bare `kicker` role,
    // so only their teams separate them: the one who kicked off stays on the
    // play, the one who converted afterwards does not.
    const p = nflPlay(1, 0.4, 'home', [who('k', 'kicker', 'home'), who('ret', 'returner', 'away'), who('k2', 'patScorer', 'away')], false, 'Kickoff Return Touchdown');

    expect(nflPlayersOnPlay(p).map((x) => x.id)).toEqual(['k', 'ret']);
  });

  it('leaves out the two-point conversion crew as well, as the conversion is also bundled in', () => {
    // `patPasser` covers the two-point conversion too, so a player who only
    // converted is left out of the touchdown's credit along with the kicker.
    // Deliberate: the conversion is worth a fraction of the touchdown, and a
    // player who converted after also scoring is credited through that role.
    const p = nflPlay(1, 0.62, 'home', [who('qb', 'passer', 'home'), who('wr', 'receiver', 'home'), who('qb2', 'patPasser', 'home')], false, 'Passing Touchdown');

    expect(nflPlayersOnPlay(p).map((x) => x.id)).toEqual(['qb', 'wr']);
  });

  it('credits a player listed in two roles once', () => {
    const p = nflPlay(1, 0.6, 'home', [who('rb', 'rusher', 'home'), who('rb', 'receiver', 'home')]);
    expect(nflPlayersOnPlay(p)).toEqual([{ id: 'rb', name: 'rb', side: 'home' }]);
  });

  it('credits nobody on a play that records no participants', () => {
    expect(nflPlayersOnPlay(nflPlay(1, 0.6, 'home', []))).toEqual([]);
    expect(nflPlayersOnPlay(play(1, 0.6, 'home', ['qb']))).toEqual([]);
  });
});

describe('the NFL awards over a game', () => {
  it('names the winners, counting scrimmage, special-teams and return plays alike', () => {
    const plays = [
      nflPlay(0, 0.5, 'home', [who('qb', 'passer', 'home', 'Home Passer')]),
      // Home gains 10 pp, split between its passer and receiver; the away tackler is debited.
      nflPlay(1, 0.6, 'home', [who('qb', 'passer', 'home', 'Home Passer'), who('wr', 'receiver', 'home', 'Home Receiver'), who('lb', 'tackler', 'away', 'Away Rusher')]),
      // A punt: home has the ball, so its coverage tackler is offense and the away returner is defense.
      nflPlay(2, 0.5, 'home', [who('p', 'punter', 'home', 'Home Punter'), who('ret', 'returner', 'away', 'Away Returner'), who('cov', 'tackler', 'home', 'Home Cover')]),
    ];
    const awards = nflGameAwards(archiveWith(plays, 24, 17), 2);

    expect(awards.available).toBe(true);
    expect(awards.winningSide).toBe('home');
    // Passer and receiver split the +10 pp evenly and are tied on offense.
    expect(awards.offensive?.players.map((p) => p.name)).toEqual(['Home Passer', 'Home Receiver']);
    expect(awards.offensive?.value).toBeCloseTo(0.05, 12);
    // The punt cost home 10 pp, all of which the away returner is credited with:
    // the biggest single swing in the game, so a special-teams player wins impact.
    expect(awards.impact?.players.map((p) => p.name)).toEqual(['Away Returner']);
    expect(awards.impact?.value).toBeCloseTo(0.1, 12);
    // Punter and coverage tackler split that loss, as offense, since home had the ball.
    expect(awards.offensive?.players.some((p) => p.name === 'Home Punter')).toBe(false);
  });

  it('credits the return team on a play that changed possession', () => {
    const plays = [
      nflPlay(0, 0.5, 'home', [who('qb', 'passer', 'home', 'Home Passer')]),
      // An interception returned for a score: home loses 20 pp on its own snap.
      nflPlay(1, 0.3, 'home', [who('qb', 'passer', 'home', 'Home Passer'), who('cb', 'passDefender', 'away', 'Away Back')], true),
    ];
    const awards = nflGameAwards(archiveWith(plays, 17, 24), 1);

    expect(awards.winningSide).toBe('away');
    // Away had no possession on the play, so the interception books as defense.
    expect(awards.defensive?.players.map((p) => p.name)).toEqual(['Away Back']);
    expect(awards.defensive?.value).toBeCloseTo(0.2, 12);
    expect(awards.impact?.players.map((p) => p.name)).toEqual(['Away Back']);
  });

  it('reports the awards unavailable when no play records a placeable player', () => {
    const plays = [
      nflPlay(0, 0.5, 'home', [who('a', 'tackler', null)]),
      nflPlay(1, 0.6, 'home', [who('b', 'tackler', null)]),
    ];
    const awards = nflGameAwards(archiveWith(plays, 24, 17), 1);

    expect(awards.available).toBe(false);
    expect(AWARDS_UNAVAILABLE_MESSAGE).toBe('Awards unavailable for this game.');
  });
});

describe('the NFL awards on the captured game (CAR 38 at TB 20, event 401873094)', () => {
  const archive = (() => {
    const cp = parseCorePlays(coreFixture);
    if (!cp.ok) throw new Error(cp.error);
    const r = summaryToArchive(regFixture, new Date('2026-12-05T12:00:00Z'), { margin: -2.5, sigma: 13, model: null }, cp.byPlay);
    if (!r.ok) throw new Error(r.error);
    return r.archive;
  })();
  const awards = nflGameAwards(archive, archive.plays.length - 1);

  it('names real players from the real feed, with no participant left unplaced', () => {
    expect(awards.available).toBe(true);
    // Carolina won on the road, so the two winning-team awards name its players.
    expect(awards.winningSide).toBe('away');
    expect(awards.offensive?.players.map((p) => p.name)).toEqual(['Chuba Hubbard']);
    expect(formatNetPoints(awards.offensive!.value)).toBe('+45.6 pp');
    expect(awards.impact?.players.map((p) => p.name)).toEqual(['Chuba Hubbard']);
    expect(awards.impact?.value).toBe(awards.offensive?.value);
    // Defensive credit is structurally small under this method: a defense's
    // gains come from plays it stopped, which move win probability far less
    // than a score does. The leader is still a real, named player.
    expect(awards.defensive?.players.map((p) => p.name)).toEqual(['Zakee Wheatley']);
    expect(awards.defensive!.value).toBeGreaterThan(0);
  });

  it('scores every play that records a credited, placeable participant', () => {
    const withParticipants = archive.plays.filter((p) => (p.nfl?.participants.length ?? 0) > 0);
    const scored = archive.plays.filter((p) => nflPlayersOnPlay(p).length > 0);
    expect(withParticipants.length).toBe(158);
    // The six it leaves out are plays whose only participants hold an
    // uncredited role, or a touchdown listing nobody but the kicking crew.
    expect(scored.length).toBe(152);
  });

  it('does not make the kicker the offensive player of the game', () => {
    // The artifact this rule exists for: ESPN bundles the point-after into the
    // touchdown, and an even split made the kicker the leader at +32.2 pp. He
    // keeps his field goals, which is a fraction of that.
    const totals = awardTotals(archive.plays, nflPlayersOnPlay, archive.plays.length - 1);
    const kicker = totals.find((t) => t.name === 'Ryan Fitzgerald')!;
    expect(formatNetPoints(kicker.net)).toBe('+4.9 pp');
    expect(kicker.net).toBeLessThan(awards.offensive!.value);
  });
});
