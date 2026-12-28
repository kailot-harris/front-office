/** NFL_analytics#507: which clubs and games go in which bracket slot, and what an unset slot says. */
import { describe, expect, it } from 'vitest';
import {
  betterRecordNote, buildBracket, levelNotes, nextOutNote, possibleLowestSeeds, probText, slotKickoff,
} from '@/lib/postseason/bracket';
import { bracketSet, field, game, postseason, SEEDS } from '../helpers/bracketFixtures';

const teams = (s: ReturnType<typeof firstWildCard>) =>
  s.kind === 'game' ? [s.game.away.team, s.game.home.team] : s.kind === 'projected' ? [s.away.team, s.home.team] : [];
const firstWildCard = (b: NonNullable<ReturnType<typeof buildBracket>>) => b.conferences[0].wildCard[0];
const AFC_WC = [game('WC', 'AFC', 7, 2), game('WC', 'AFC', 6, 3), game('WC', 'AFC', 5, 4)];
const NFC_WC = [game('WC', 'NFC', 7, 2), game('WC', 'NFC', 6, 3), game('WC', 'NFC', 5, 4)];

describe('nothing scheduled', () => {
  const b = buildBracket(postseason([]), field())!;
  it('fills the Wild Card round from the projected field and nothing after it', () => {
    expect(b.title).toBe('Projected bracket');
    expect(b.conferences.map((c) => c.wildCard.map(teams))).toEqual([
      [['NE', 'DEN'], ['PIT', 'JAX'], ['KC', 'CIN']],
      [['SEA', 'CHI'], ['MIN', 'NYG'], ['DET', 'CAR']],
    ]);
    expect(b.conferences[0].bye).toMatchObject({ kind: 'bye', projected: true, club: { team: 'BUF' } });
    for (const s of [...b.conferences.flatMap((c) => [...c.divisional, c.championship]), b.superBowl]) expect(s.kind).toBe('open');
    expect(b.statuses).toEqual(['projected', 'open']);
  });
  it('does not name a projected 1 seed as host', () => {
    expect(b.conferences[0].divisional[0]).toEqual({ kind: 'open', rule: 'The 1 seed hosts the lowest seed left.', host: null });
  });
  it('dates the standings in Eastern time', () => {
    expect(b.lede).toBe('If the season ended with the standings as of December 27, these 14 clubs would be in. No playoff game is scheduled yet.');
  });
  it('draws nothing without a usable projected field', () => {
    expect(buildBracket(null, field())).toBeNull();
    expect(buildBracket(postseason([]), null)).toBeNull();
    expect(buildBracket(postseason([]), { ...field(), season: 2025 })).toBeNull();
    for (const status of ['no_games', 'not_available', 'bracket_set'] as const) {
      expect(buildBracket(postseason([]), { ...field(), status, conferences: [] })).toBeNull();
    }
  });
});

describe('partly scheduled', () => {
  it('keeps scheduled games and projections apart, by conference', () => {
    const b = buildBracket(postseason(AFC_WC), field())!;
    expect(b.lede).toBe('The AFC games are on the schedule. The NFC games are still projected.');
    expect(b.conferences[0].wildCard.every((s) => s.kind === 'game')).toBe(true);
    expect(b.conferences[1].wildCard.every((s) => s.kind === 'projected')).toBe(true);
    expect(b.conferences[0].bye).toMatchObject({ projected: false, club: { team: 'BUF' } });
    expect(b.conferences[1].bye).toMatchObject({ projected: true });
    expect(b.conferences[0].divisional[0]).toMatchObject({ rule: 'hosts the lowest seed left', host: { team: 'BUF' } });
    expect(b.projected.map((c) => c.conference)).toEqual(['NFC']);
  });
  it('replaces only the slot whose game is scheduled', () => {
    const b = buildBracket(postseason([AFC_WC[1]]), field())!;
    expect(b.conferences[0].wildCard.map((s) => s.kind)).toEqual(['projected', 'game', 'projected']);
    expect(b.conferences[0].bye).toMatchObject({ projected: true });
    expect(b.lede).toMatch(/Some Wild Card games are on the schedule\. The rest are still projected\./);
  });
  it('drops the rest of a conference projection that a scheduled game contradicts', () => {
    const clash = game('WC', 'AFC', 7, 2, { away: { team: 'CLE', name: 'Cleveland Browns', seed: 7, record: '9-8' } });
    const b = buildBracket(postseason([clash]), field())!;
    expect(b.conferences[0].wildCard.map((s) => s.kind)).toEqual(['game', 'open', 'open']);
    expect(b.conferences[0].bye.kind).toBe('open');
    expect(b.conferences[1].wildCard.every((s) => s.kind === 'projected')).toBe(true);
  });
  it('places games without seeds by the projection, else in the next free slot', () => {
    const bare = game('WC', 'AFC', 5, 4);
    bare.home = { ...bare.home, seed: null };
    bare.away = { ...bare.away, seed: null };
    expect(buildBracket(postseason([bare]), field())!.conferences[0].wildCard[2].kind).toBe('game');
    expect(buildBracket(postseason([bare]), null)!.conferences[0].wildCard.map((s) => s.kind)).toEqual(['game', 'open', 'open']);
  });
});

describe('reseeding', () => {
  // Every combination of winners: the 1 seed meets the highest seed number left.
  for (let m = 0; m < 8; m++) {
    const winners = [2, 3, 4].map((h, i) => ((m >> i) & 1 ? 9 - h : h));
    it(`winners ${winners.join(', ')}: 1 hosts ${Math.max(...winners)}, and the lines follow the scheduled games`, () => {
      const low = Math.max(...winners);
      const rest = winners.filter((s) => s !== low).sort((a, b) => a - b);
      const wc = winners.map((w, i) => game('WC', 'AFC', 7 - i, i + 2, { winnerSeed: w }));
      const before = buildBracket(postseason([...wc, ...NFC_WC]), bracketSet())!.conferences[0];
      expect(before.divisional[0]).toMatchObject({ rule: `hosts ${SEEDS.AFC[low - 1][0]}, the lowest seed left` });
      expect(before.linesExact).toBe(false);
      // Listed with the other game first, to prove order comes from the bye club and not the file.
      const div = [game('DIV', 'AFC', rest[1], rest[0]), game('DIV', 'AFC', low, 1)];
      const after = buildBracket(postseason([...wc, ...NFC_WC, ...div]), bracketSet())!.conferences[0];
      expect(after.divisional.map(teams)).toEqual([
        [SEEDS.AFC[low - 1][0], 'BUF'],
        [SEEDS.AFC[rest[1] - 1][0], SEEDS.AFC[rest[0] - 1][0]],
      ]);
      expect(after.linesExact).toBe(true);
      expect(teams(after.wildCard[0])).toContain(SEEDS.AFC[low - 1][0]);
      expect(after.wildCard).toHaveLength(3);
    });
  }
  it('lists the seeds still possible as games finish', () => {
    expect(possibleLowestSeeds([[2, 7], [3, 6], [4, 5]])).toEqual([7, 6, 5, 4]);
    expect(possibleLowestSeeds([[2, 7], [3, 6], [5]])).toEqual([7, 6, 5]);
    expect(possibleLowestSeeds([[7], [3, 6], [4, 5]])).toEqual([7]);
    const wc = [AFC_WC[0], AFC_WC[1], game('WC', 'AFC', 5, 4, { winnerSeed: 5 })];
    expect(buildBracket(postseason([...wc, ...NFC_WC]), bracketSet())!.conferences[0].divisional[0]).toMatchObject({
      rule: 'hosts the lowest seed left: NE, PIT or KC',
    });
  });
});

describe('fully scheduled', () => {
  it('ignores the projection, takes the bye clubs from the exporter, and says how far along the round is', () => {
    const b = buildBracket(postseason([...AFC_WC, ...NFC_WC.slice(0, 2), game('WC', 'NFC', 5, 4, { winnerSeed: 5 })]), bracketSet())!;
    expect(b.projected).toEqual([]);
    expect(b.statuses).toEqual(['scheduled', 'final', 'open']);
    expect(b.conferences.map((c) => c.bye.kind === 'bye' && c.bye.club.team)).toEqual(['BUF', 'SF']);
    expect(b.lede).toBe('Wild Card: 1 of 6 scheduled games are final.');
  });
  it('still draws when the bye clubs are unknown', () => {
    const c = buildBracket(postseason([...AFC_WC, ...NFC_WC]), null)!.conferences[0];
    expect(c.bye).toMatchObject({ kind: 'open' });
    expect(c.divisional[0]).toMatchObject({ rule: 'The 1 seed hosts the lowest seed left.' });
  });
  it('reads the bye club from the Divisional game when the exporter names none', () => {
    const c = buildBracket(postseason([...AFC_WC, ...NFC_WC, game('DIV', 'AFC', 5, 1)]), null)!.conferences[0];
    expect(c.bye).toMatchObject({ projected: false, club: { team: 'BUF' } });
    expect(c.divisional.map((s) => s.kind)).toEqual(['game', 'open']);
    expect(c.linesExact).toBe(false);
  });
  it('names the champion', () => {
    const sb = { ...game('SB', 'AFC', 1, 1, { winnerSeed: 1 }), conference: null, home: { ...game('WC', 'NFC', 6, 7).home } };
    const b = buildBracket(postseason([...AFC_WC, ...NFC_WC, { ...sb, winner: 'SEA', home_score: 26, away_score: 23 }]), bracketSet())!;
    expect(b.lede).toBe('The Seattle Seahawks beat the Buffalo Bills 26-23 in the Super Bowl.');
  });
});

describe('wording', () => {
  const [afc, nfc] = field().conferences;
  it('explains a standings tie', () => {
    expect(levelNotes(nfc)).toEqual(['MIN and SEA are both 10-5. NFL tiebreakers put MIN ahead.']);
    expect(levelNotes(afc)).toEqual(['NE and CLE are both 8-6. NFL tiebreakers put NE in and leave CLE out.']);
    const note = (record: string | null, in_field: string[], out: string[]) =>
      levelNotes({ ...afc, level_on_record: [{ record, in_field, out }] })[0];
    expect(note('9-6', ['A', 'B', 'C'], [])).toBe('A, B and C are all 9-6. NFL tiebreakers put them in that order.');
    expect(note('9-6', ['A', 'B'], ['C'])).toBe('A, B and C are all 9-6. NFL tiebreakers put A and B in, in that order, and leave C out.');
    expect(note(null, ['A'], ['B'])).toMatch(/^A and B are level on win percentage\./);
    expect(note('1-0', ['A'], ['B', 'C', 'D', 'E', 'F'])).toBe('A and 5 other clubs are all 1-0. NFL tiebreakers put A in and leave 5 other clubs out.');
  });
  it('explains a better record in a lower seed, only when there is one', () => {
    expect(betterRecordNote(nfc)).toBe('Division winners take seeds 1 to 4, so DET (11-3) is behind NYG (8-5-1).');
    expect(betterRecordNote(afc)).toBeNull();
  });
  it('writes probabilities without false certainty', () => {
    expect([1, 0.991, 0.973, 0.004, null].map(probText)).toEqual(['>99%', '>99%', '97%', '<1%', 'n/a']);
    expect(nextOutNote(afc)).toBe('AFC: CLE 49%.');
  });
  it('writes a kickoff, and says so when the time is not set', () => {
    expect(slotKickoff(AFC_WC[0])).toBe('Sat 4:30 PM');
    expect(slotKickoff({ ...AFC_WC[0], kickoff: null })).toBe('Sat, time not set');
  });
});
