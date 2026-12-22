/**
 * Structured NFL play fields (NFL_analytics#463, lib/flow/nflPlayFields.ts).
 *
 * Every sentence, team code and name below is invented for the test; none is
 * a provider's play text. Teams: home "HHH", away "AWY"; an alternate sentence
 * code "HHX" stands for the home team where the sentence uses another code.
 */
import { describe, expect, it } from 'vitest';
import {
  FOUL_VALUES,
  KICK_RESULT_VALUES,
  PlayFieldError,
  SENTENCE_TEAM_ALIASES,
  assertInTables,
  gameNameIndex,
  REVERSED_FROM_UPHELD,
  buildPlayFields,
  buildRosterIndex,
  emptyPlayFieldStats,
  gameClauseSides,
  liftPenaltyClauses,
  structuredFromSummaryPlay,
  type FieldParticipant,
  type PlayFieldInput,
  type StructuredPlay,
} from '@/lib/flow/nflPlayFields';
import { NflPlayBlockSchema } from '@/lib/flow/archiveSchema';
import { summaryToArchive } from '@/lib/flow/nflArchive';
import regFixture from '../../fixtures/flow/espn_summary_car_tb_final.json';
import inventorySummary from '../../fixtures/live/espn_inventory/summary_401873080_final.json';

const roster = buildRosterIndex(
  {
    players: [
      { espn: '9001', name: 'Quill Ramsey', team: 'HHN', short: ['Q.Ramsey'] },
      { espn: '9002', name: 'Otto Brask', team: 'AWN', short: ['O.Brask'] },
      { espn: '9003', name: 'Dov Kettle', team: 'HHN', short: ['D.Kettle'] },
      { espn: '9004', name: 'Dan Kettle', team: 'HHN', short: ['D.Kettle'] },
      { espn: '9005', name: 'Lars Venn', team: 'AWN', short: ['L.Venn'] },
    ],
  },
  { teams: [{ espn_abbr: 'HHH', nflverse_abbr: 'HHN' }, { espn_abbr: 'AWY', nflverse_abbr: 'AWN' }] },
);

function input(text: string, over: Partial<PlayFieldInput> = {}): PlayFieldInput {
  return {
    type: 'Penalty',
    text,
    penaltyFlag: true,
    structured: null,
    participants: [],
    gameNames: new Map(),
    homeAbbr: 'HHH',
    awayAbbr: 'AWY',
    clauseSides: new Map([['HHH', 'home'], ['AWY', 'away']]),
    roster: null,
    ...over,
  };
}
const pen = (athleteId: string, side: 'home' | 'away' | null = null): FieldParticipant => ({ athleteId, role: 'penalized', name: null, side });
const sp = (foul: string | null, yards: number | null, status: 'accepted' | 'declined' | 'offsetting' | null = 'accepted'): StructuredPlay => ({
  penalty: { foul, yards, status },
  review: null,
});

describe('penalties[] and noPlay', () => {
  it('a penalty that wipes out the play: spot enforcement, yards, noPlay', () => {
    const f = buildPlayFields(input('(1:00) Z.Arno pass short left to P.Mott. PENALTY on HHH-Q.Ramsey, Offensive Holding, 10 yards, enforced at HHH 30 - No Play.', { type: 'Pass Reception', participants: [pen('9001', 'home')] }));
    expect(f.noPlay).toBe(true);
    expect(f.penalties).toEqual([{ teamSide: 'home', athleteId: '9001', foul: 'offensive_holding', yards: 10, enforcement: 'spot', declined: false, offsetting: false }]);
  });

  it('a declined penalty: enforcement none, declined, no yards, no noPlay', () => {
    const f = buildPlayFields(input('Z.Arno up the middle to AWY 40 for 3 yards. PENALTY on HHH-Q.Ramsey, Defensive Offside, declined.', { type: 'Rush' }));
    expect(f.noPlay).toBeUndefined();
    expect(f.penalties).toEqual([{ teamSide: 'home', athleteId: null, foul: 'defensive_offside', enforcement: 'none', declined: true, offsetting: false }]);
  });

  it('offsetting penalties: one with a spot, one plain', () => {
    const f = buildPlayFields(input('Kick. PENALTY on HHH-Q.Ramsey, Face Mask, offsetting, 15 yards, enforced at AWY 20. PENALTY on AWY-O.Brask, Unnecessary Roughness, offsetting.'));
    expect(f.penalties).toEqual([
      { teamSide: 'home', athleteId: null, foul: 'face_mask', yards: 15, enforcement: 'spot', declined: false, offsetting: true },
      { teamSide: 'away', athleteId: null, foul: 'unnecessary_roughness', enforcement: 'none', declined: false, offsetting: true },
    ]);
  });

  it('a play with two penalties keeps both, in order, each with its own team', () => {
    const f = buildPlayFields(input('Pass. PENALTY on AWY-O.Brask, Defensive Holding, 5 yards, enforced at AWY 25 - No Play. PENALTY on HHH, Delay of Game, 5 yards, enforced between downs.'));
    expect(f.penalties?.map((e) => [e.teamSide, e.foul, e.yards, e.enforcement])).toEqual([
      ['away', 'defensive_holding', 5, 'spot'],
      ['home', 'delay_of_game', 5, 'between_downs'],
    ]);
    expect(f.penalties?.[1].athleteId).toBeNull();
  });

  it('placed and superseded are their own enforcement values', () => {
    expect(liftPenaltyClauses('Kickoff. PENALTY on HHH-Q.Ramsey, Kickoff Out of Bounds, placed at AWY 40.')[0].enforcement).toBe('placed');
    const s = liftPenaltyClauses('Penalty. PENALTY on AWY-O.Brask, Illegal Touch Pass, superseded.')[0];
    expect([s.enforcement, s.yards, s.declined, s.offsetting]).toEqual(['superseded', null, false, false]);
  });

  describe('NFL_analytics#470: omitOutOfTable leaves out, marks and counts instead of throwing', () => {
    const lenient = (text: string, over: Partial<PlayFieldInput> = {}) => {
      const stats = emptyPlayFieldStats();
      return { f: buildPlayFields(input(text, { omitOutOfTable: true, ...over }), stats), stats };
    };
    it('an unknown enforcement shape: that entry out, the other kept, the play marked', () => {
      const { f, stats } = lenient('Run. PENALTY on HHH-Q.Ramsey, False Start, rebroadcast pending. PENALTY on AWY-O.Brask, Face Mask, 15 yards, enforced at AWY 20.');
      expect(f.penaltyOmitted).toBe(true);
      expect(f.penalties).toEqual([expect.objectContaining({ foul: 'face_mask', yards: 15, teamSide: 'away' })]);
      expect(stats.omitted).toEqual({ clauseShape: 1, clauseYards: 0, structured: 0, kick: 0 });
      expect(stats.penaltyClauses).toBe(2);
    });
    it('yards over 49 in the sentence: that entry out, other facts kept', () => {
      const { f, stats } = lenient('Pass. PENALTY on AWY-O.Brask, Defensive Pass Interference, 60 yards, enforced at AWY 1 - No Play.');
      expect(f).toEqual({ penaltyOmitted: true, noPlay: true });
      expect(stats.omitted.clauseYards).toBe(1);
    });
    it('bad structured yards tied to one clause: that entry out; not tied to one: object dropped, clauses kept', () => {
      const one = lenient('Pass. PENALTY on AWY-O.Brask, Defensive Pass Interference, 10 yards, enforced at AWY 1 - No Play.', { structured: sp('defensive_pass_interference', 60) });
      expect(one.f.penalties).toBeUndefined();
      expect(one.f.penaltyOmitted).toBe(true);
      expect(one.stats.omitted.structured).toBe(1);
      const two = lenient('Pass. PENALTY on AWY-O.Brask, Face Mask, 15 yards, enforced at AWY 20. PENALTY on HHH-Q.Ramsey, Offensive Holding, 10 yards, enforced at HHH 30.', { structured: sp(null, 60) });
      expect(two.f.penalties).toHaveLength(2);
      expect(two.f.penaltyOmitted).toBe(true);
      expect(two.stats.structuredCompared).toBe(0);
      expect(two.stats.structuredUnattributed).toBe(0);
    });
    it('a kick length outside 0-99: kickYards and kickResult out, the play marked', () => {
      const { f, stats } = lenient('Q.Ramsey punts 100 yards to AWY 0, Touchback.', { type: 'Punt', penaltyFlag: false });
      expect(f).toEqual({ kickOmitted: true });
      expect(stats.omitted.kick).toBe(1);
    });
    it('a clean play is unchanged and unmarked', () => {
      const t = 'Pass. PENALTY on AWY-O.Brask, Face Mask, 15 yards, enforced at AWY 20.';
      expect(lenient(t).f).toEqual(buildPlayFields(input(t)));
      expect(lenient(t).f.penaltyOmitted).toBeUndefined();
    });
    it('the schema accepts the marks only as true', () => {
      expect(assertInTables({ penaltyOmitted: true, kickOmitted: true })).toEqual({ penaltyOmitted: true, kickOmitted: true });
      expect(() => assertInTables({ penaltyOmitted: false })).toThrow(PlayFieldError);
    });
  });

  it('an enforcement shape outside the table fails closed', () => {
    expect(() => buildPlayFields(input('Penalty. PENALTY on HHH-Q.Ramsey, False Start, rebroadcast pending.'))).toThrow(PlayFieldError);
  });

  it('yards are capped at 49: 49 is stored, 50 fails, from the sentence or the structured object', () => {
    expect(buildPlayFields(input('Pass. PENALTY on AWY-O.Brask, Defensive Pass Interference, 49 yards, enforced at AWY 1 - No Play.')).penalties?.[0].yards).toBe(49);
    expect(() => buildPlayFields(input('Pass. PENALTY on AWY-O.Brask, Defensive Pass Interference, 50 yards, enforced at AWY 1 - No Play.'))).toThrow(/50 yards/);
    expect(() =>
      buildPlayFields(input('Pass. PENALTY on AWY-O.Brask, Defensive Pass Interference, enforced at AWY 1 - No Play.', { structured: sp('defensive_pass_interference', 50) })),
    ).toThrow(/50 yards/);
    // also when the object cannot be tied to a clause
    expect(() => buildPlayFields(input('Pass incomplete.', { type: 'Pass Incompletion', structured: sp('false_start', 50) }))).toThrow(/50 yards/);
  });

  it('a foul not on the list is stored as other and counted', () => {
    const stats = emptyPlayFieldStats();
    const f = buildPlayFields(input('Penalty. PENALTY on HHH, Invented Infraction, 5 yards, enforced at HHH 20 - No Play.'), stats);
    expect(f.penalties?.[0].foul).toBe('other');
    expect(stats.foulOther).toEqual({ invented_infraction: 1 });
  });

  it('every listed foul is accepted by the schema; an unlisted key is not', () => {
    expect(FOUL_VALUES).toHaveLength(51);
    const block = (foul: string) => NflPlayBlockSchema.shape.penalties.safeParse([{ teamSide: null, athleteId: null, foul, enforcement: 'spot', declined: false, offsetting: false }]);
    for (const f of FOUL_VALUES) expect(block(f).success).toBe(true);
    expect(block('invented_infraction').success).toBe(false);
  });
});

describe('team side: the sentence may use another code for a team', () => {
  it('places a code by the structured side of single-clause penalized players, only when unanimous', () => {
    const plays = [
      { text: 'PENALTY on HHX-Q.Ramsey, False Start, 5 yards, enforced at HHX 30 - No Play.', participants: [pen('9001', 'home')] },
      { text: 'PENALTY on AWZ-O.Brask, Encroachment, 5 yards, enforced at HHX 30 - No Play.', participants: [pen('9002', 'away')] },
      { text: 'PENALTY on AWZ-L.Venn, Encroachment, 5 yards, enforced at HHX 30 - No Play.', participants: [pen('9005', 'home')] },
    ];
    const m = gameClauseSides(plays, 'HHH', 'AWY');
    expect(m.get('HHX')).toBe('home');
    expect(m.has('AWZ')).toBe(false); // the two votes disagree: no side
  });
});

describe('penalized player id: archive participants first, then the roster (one match or null)', () => {
  const twoClauses = 'Pass. PENALTY on HHH-Q.Ramsey, Illegal Shift, 5 yards, enforced at HHH 30 - No Play. PENALTY on AWY-O.Brask, Defensive Offside, offsetting.';
  it('the only penalized participant of a one-clause play (structured)', () => {
    const f = buildPlayFields(input('PENALTY on HHH-Q.Ramsey, False Start, 5 yards, enforced at HHH 30 - No Play.', { participants: [pen('7777', 'home')], roster }));
    expect(f.penalties?.[0].athleteId).toBe('7777');
  });
  it("the game's own named participants beat the roster", () => {
    const f = buildPlayFields(input(twoClauses, { gameNames: new Map([['qramsey', new Map([['8888', 'home' as const]])]]), roster }));
    expect(f.penalties?.[0].athleteId).toBe('8888');
  });
  it('roster: exactly one match on the clause team resolves', () => {
    const stats = emptyPlayFieldStats();
    const f = buildPlayFields(input(twoClauses, { roster }), stats);
    expect(f.penalties?.map((e) => e.athleteId)).toEqual(['9001', '9002']);
    expect(stats.athlete.roster).toBe(2);
  });
  it('roster: a match on the other team stays null', () => {
    const stats = emptyPlayFieldStats();
    const f = buildPlayFields(input('PENALTY on HHH-O.Brask, False Start, 5 yards, enforced at HHH 30 - No Play.', { roster }), stats);
    expect(f.penalties?.[0].athleteId).toBeNull();
    expect(stats.athlete.rosterWrongTeam).toBe(1);
  });
  it('roster: two matches on the team stay null', () => {
    const stats = emptyPlayFieldStats();
    const f = buildPlayFields(input('PENALTY on HHH-D.Kettle, False Start, 5 yards, enforced at HHH 30 - No Play.', { roster }), stats);
    expect(f.penalties?.[0].athleteId).toBeNull();
    expect(stats.athlete.rosterAmbiguous).toBe(1);
  });
  it('roster: reached through the side when the sentence code is not the structured code', () => {
    const f = buildPlayFields(input('PENALTY on HHX-Q.Ramsey, False Start, 5 yards, enforced at HHX 30 - No Play.', {
      clauseSides: new Map([['HHH', 'home'], ['AWY', 'away'], ['HHX', 'home']]),
      roster,
    }));
    expect(f.penalties?.[0]).toMatchObject({ teamSide: 'home', athleteId: '9001' });
  });
});

describe('structured penalty object first; disagreement stores neither value (open question Q2)', () => {
  const text = 'Pass. PENALTY on AWY-O.Brask, Defensive Pass Interference, 17 yards, enforced at AWY 30 - No Play.';
  it('agreement stores the value', () => {
    const f = buildPlayFields(input(text, { structured: sp('defensive_pass_interference', 17) }));
    expect(f.penalties?.[0]).toMatchObject({ foul: 'defensive_pass_interference', yards: 17 });
  });
  it('a foul disagreement leaves foul out and is counted', () => {
    const stats = emptyPlayFieldStats();
    const f = buildPlayFields(input(text, { structured: sp('defensive_holding', 17) }), stats);
    expect(f.penalties?.[0].foul).toBeUndefined();
    expect(f.penalties?.[0].yards).toBe(17);
    expect(stats.disagreeFoul).toBe(1);
  });
  it('a yards disagreement leaves yards out and is counted', () => {
    const stats = emptyPlayFieldStats();
    const f = buildPlayFields(input(text, { structured: sp('defensive_pass_interference', 12) }), stats);
    expect(f.penalties?.[0].yards).toBeUndefined();
    expect(f.penalties?.[0].foul).toBe('defensive_pass_interference');
    expect(stats.disagreeYards).toBe(1);
  });
  it('structured yards fill what the sentence lacks; structured status is used', () => {
    const f = buildPlayFields(input('Rush. PENALTY on AWY-O.Brask, Defensive Holding, declined.', { structured: sp('defensive_holding', 5, 'declined') }));
    expect(f.penalties?.[0]).toMatchObject({ yards: 5, declined: true, enforcement: 'none' });
  });
  it('with two clauses the object is tied to the one clause of the same foul, else counted as unattributed', () => {
    const two = 'Pass. PENALTY on AWY-O.Brask, Defensive Holding, 5 yards, enforced at AWY 25 - No Play. PENALTY on HHH, Delay of Game, 5 yards, enforced between downs.';
    const stats = emptyPlayFieldStats();
    const f = buildPlayFields(input(two, { structured: sp('delay_of_game', 3) }), stats);
    expect(f.penalties?.[1].yards).toBeUndefined();
    expect(stats.disagreeYards).toBe(1);
    const s2 = emptyPlayFieldStats();
    buildPlayFields(input(two, { structured: sp('face_mask', 15) }), s2);
    expect(s2.structuredUnattributed).toBe(1);
  });
  it('a structured object with no clause in the sentence stores nothing and is counted', () => {
    const stats = emptyPlayFieldStats();
    expect(buildPlayFields(input('Pass incomplete.', { type: 'Pass Incompletion', structured: sp('false_start', 5) }), stats).penalties).toBeUndefined();
    expect(stats.structuredOnly).toBe(1);
  });
  it('reads the summary play objects', () => {
    expect(structuredFromSummaryPlay({ penalty: { yards: 5, type: { slug: 'false-start' }, status: { slug: 'Declined' } }, review: { upheld: false } })).toEqual({
      penalty: { foul: 'false_start', yards: 5, status: 'declined' },
      review: { upheld: false },
    });
    expect(structuredFromSummaryPlay({ penalty: { status: { slug: 'unheard-of' } } }).penalty?.status).toBeNull();
    expect(structuredFromSummaryPlay({})).toEqual({ penalty: null, review: null });
  });
});

describe('pass, run and kick fields', () => {
  it('pass depth and side; none on a spike', () => {
    expect(buildPlayFields(input('Z.Arno pass deep right to P.Mott to AWY 10 for 30 yards.', { type: 'Pass Reception', penaltyFlag: false }))).toEqual({ passDepth: 'deep', passSide: 'right' });
    expect(buildPlayFields(input('Z.Arno pass incomplete short middle.', { type: 'Pass Incompletion', penaltyFlag: false }))).toEqual({ passDepth: 'short', passSide: 'middle' });
    const s = buildPlayFields(input('Z.Arno spiked the ball to stop the clock, pass short.', { type: 'Pass Incompletion', penaltyFlag: false }));
    expect(s).toEqual({ spike: true });
  });
  it('run gap; none on a kneel or a scramble', () => {
    expect(buildPlayFields(input('P.Mott left guard to AWY 30 for 4 yards.', { type: 'Rush', penaltyFlag: false })).runGap).toBe('left_guard');
    expect(buildPlayFields(input('Z.Arno kneels up the middle to HHH 20 for -1 yards.', { type: 'Rush', penaltyFlag: false }))).toEqual({ kneel: true });
    expect(buildPlayFields(input('Z.Arno scrambles right end ran ob at AWY 30 for 6 yards.', { type: 'Rush', penaltyFlag: false }))).toEqual({ scramble: true, outOfBounds: true });
  });
  it('kick length 0-99; 100 fails closed', () => {
    expect(buildPlayFields(input('Q.Ramsey punts 44 yards to AWY 20, fair catch by L.Venn.', { type: 'Punt', penaltyFlag: false }))).toEqual({ kickYards: 44, kickResult: 'fair_catch' });
    expect(() => buildPlayFields(input('Q.Ramsey punts 100 yards to AWY 0, Touchback.', { type: 'Punt', penaltyFlag: false }))).toThrow(PlayFieldError);
  });
  it('kick result precedence: short_of_zone, no_advance, existing results, onside, other', () => {
    const k = (t: string) => buildPlayFields(input(t, { type: 'Kickoff', penaltyFlag: false })).kickResult;
    expect(k('Q.Ramsey kicks 50 yards. L.Venn to AWY 30 for 12 yards. PENALTY on HHH-Q.Ramsey, Kickoff Short of Landing Zone, placed at AWY 40.')).toBe('short_of_zone');
    expect(k("Q.Ramsey kicks onside 12 yards, recovered by AWY-L.Venn. L.Venn didn't try to advance. L.Venn to HHH 47 for no gain.")).toBe('no_advance');
    expect(k('Q.Ramsey kicks onside 11 yards, recovered by AWY-L.Venn. L.Venn to HHH 46 for 2 yards.')).toBe('returned');
    expect(k('Q.Ramsey kicks onside 10 yards, recovered by HHH-D.Kettle.')).toBe('onside');
    expect(k('Q.Ramsey kicks 65 yards from HHH 35 to end zone, Touchback.')).toBe('touchback');
    expect(k('Q.Ramsey kicks 40 yards, something new happens.')).toBe('other');
    expect(KICK_RESULT_VALUES).toContain('no_advance');
  });
});

describe('flags; reversed is not taken from the review object (open question Q3)', () => {
  it('reviewed from the structured review object or the sentence; reversed only from the sentence', () => {
    expect(REVERSED_FROM_UPHELD).toBe(false);
    const stats = emptyPlayFieldStats();
    const f = buildPlayFields(input('Z.Arno pass short left to P.Mott for 5 yards.', { type: 'Pass Reception', penaltyFlag: false, structured: { penalty: null, review: { upheld: false } } }), stats);
    expect(f.reviewed).toBe(true);
    expect(f.reversed).toBeUndefined();
    expect(stats.upheld.false).toBe(1);
    const g = buildPlayFields(input('Z.Arno pass short left to P.Mott for 5 yards. The Replay Official reviewed the catch, and the play was REVERSED.', { type: 'Pass Reception', penaltyFlag: false }));
    expect(g).toMatchObject({ reviewed: true, reversed: true });
  });
});

describe('archive contract and archiver', () => {
  it('an NFL play block is valid with and without the new fields; values outside the lists fail', () => {
    const base = NflPlayBlockSchema.parse(
      summaryToArchive(regFixture, new Date('2026-12-05T12:00:00Z')).ok
        ? (summaryToArchive(regFixture, new Date('2026-12-05T12:00:00Z')) as { archive: { plays: { nfl: unknown }[] } }).archive.plays[0].nfl
        : null,
    );
    const { penalties, noPlay, passDepth, passSide, runGap, kickYards, kickResult, reviewed, reversed, kneel, spike, scramble, outOfBounds, ...old } = base;
    void [penalties, noPlay, passDepth, passSide, runGap, kickYards, kickResult, reviewed, reversed, kneel, spike, scramble, outOfBounds];
    expect(NflPlayBlockSchema.safeParse(old).success).toBe(true);
    expect(NflPlayBlockSchema.safeParse({ ...old, runGap: 'off_tackle' }).success).toBe(false);
    expect(NflPlayBlockSchema.safeParse({ ...old, kickResult: 'returned', kickYards: 100 }).success).toBe(false);
    expect(NflPlayBlockSchema.safeParse({ ...old, kneel: false }).success).toBe(false);
    expect(NflPlayBlockSchema.safeParse({ ...old, penalties: [{ teamSide: null, athleteId: null, foul: 'false_start', yards: 50, enforcement: 'spot', declined: false, offsetting: false }] }).success).toBe(false);
    expect(NflPlayBlockSchema.safeParse({ ...old, penalties: [{ teamSide: null, athleteId: null, foul: 'false_start', enforcement: 'retaken', declined: false, offsetting: false }] }).success).toBe(false);
  });

  it('text is unchanged and the new fields are added on a captured game with structured penalty objects', () => {
    const r = summaryToArchive(inventorySummary, new Date('2026-12-05T12:00:00Z'));
    if (!r.ok) throw new Error(r.error);
    const raw = (inventorySummary as { drives: { previous: { plays: { text: string }[] }[] } }).drives.previous.flatMap((d) => d.plays.map((p) => p.text));
    expect(r.archive.plays.every((p) => raw.includes(p.text))).toBe(true);
    expect(r.archive.plays.filter((p) => p.nfl?.penalties).length).toBeGreaterThan(0);
    expect(r.fieldStats.structuredCompared).toBe(19);
    expect(r.fieldStats.disagreeFoul + r.fieldStats.disagreeYards).toBe(0);
  });

  it('NFL_analytics#470: a clause outside the tables leaves the game written, that entry out, the play marked and counted', () => {
    const raw = JSON.parse(JSON.stringify(regFixture)) as { drives: { previous: { plays: { text: string }[] }[] } };
    const t = 'Kick. PENALTY on HHH-Q.Ramsey, False Start, 60 yards, enforced at HHH 30 - No Play.';
    raw.drives.previous[0].plays[0].text = t;
    const r = summaryToArchive(raw, new Date('2026-12-05T12:00:00Z'));
    if (!r.ok) throw new Error(r.error);
    const play = r.archive.plays.find((p) => p.text === t)!;
    expect(play.nfl).toMatchObject({ penaltyOmitted: true, noPlay: true });
    expect(play.nfl?.penalties).toBeUndefined();
    expect(r.fieldStats.omitted).toEqual({ clauseShape: 0, clauseYards: 1, structured: 0, kick: 0 });
  });

  it('fills a missing participant name from the roster by ESPN id, never a present one', () => {
    const raw = JSON.parse(JSON.stringify(regFixture)) as { drives: { previous: { plays: { id: string }[] }[] } };
    const id = raw.drives.previous[0].plays[0].id;
    const r = summaryToArchive(raw, new Date('2026-12-05T12:00:00Z'), null, new Map([[id, [{ athleteId: '9003', role: 'other' }]]]), roster);
    if (!r.ok) throw new Error(r.error);
    expect(r.archive.plays[0].nfl?.participants[0]).toMatchObject({ athleteId: '9003', name: 'Dov Kettle' });
    expect(r.fieldStats.namesFilled).toBe(1);
  });
});

describe('review fixes (kailot-harris/NFL_analytics#469)', () => {
  const k = (t: string, type = 'Punt') => buildPlayFields(input(t, { type, penaltyFlag: false })).kickResult;

  it('S1: penalty clauses never set the kick result', () => {
    expect(k('Q.Ramsey punts 40 yards to AWY 20. L.Venn to AWY 31 for 11 yards. PENALTY on HHH-D.Kettle, Player Out of Bounds on Kick, 5 yards, enforced at HHH 30.')).toBe('returned');
    expect(k('Q.Ramsey punts 40 yards to AWY 20. L.Venn to AWY 25 for 5 yards. PENALTY on HHH-D.Kettle, Fair Catch Interference, 15 yards, enforced at AWY 25.')).toBe('returned');
  });
  it('S1: a return for a touchdown and a return to midfield are returned; a blocked kick run back stays blocked', () => {
    expect(k('Q.Ramsey punts 45 yards to AWY 15. L.Venn for 85 yards, TOUCHDOWN.')).toBe('returned');
    expect(k('Q.Ramsey kicks onside 12 yards from HHH 35 to HHH 47. L.Venn for 47 yards, TOUCHDOWN.', 'Kickoff Return Touchdown')).toBe('returned');
    expect(k('Q.Ramsey punts 40 yards to AWY 30. L.Venn to 50 for 20 yards.')).toBe('returned');
    expect(k('Q.Ramsey punt is BLOCKED by L.Venn, recovered by AWY-O.Brask. O.Brask for 20 yards, TOUCHDOWN.', 'Blocked Punt Touchdown')).toBe('blocked');
  });
  it('S1: pass depth, run gap and out of bounds come from the play part only', () => {
    const f = buildPlayFields(input('P.Mott up the middle to AWY 30 for 4 yards. PENALTY on AWY-O.Brask, Illegal Contact, 5 yards, enforced at AWY 30, ran ob at AWY 2.', { type: 'Rush' }));
    expect(f.outOfBounds).toBeUndefined();
    expect(f.runGap).toBe('up_the_middle');
  });

  it('S3: a reversed play takes penalties, depth and out of bounds from the final ruling', () => {
    const t =
      'Z.Arno pass deep left to P.Mott pushed ob at AWY 5 for 30 yards. PENALTY on AWY-O.Brask, Defensive Holding, 5 yards, enforced at AWY 35. The Replay Official reviewed the catch, and the play was REVERSED. Z.Arno pass short right incomplete to P.Mott. PENALTY on AWY-O.Brask, Defensive Holding, 5 yards, enforced at AWY 35 - No Play.';
    const f = buildPlayFields(input(t, { type: 'Pass Incompletion' }));
    expect(f).toMatchObject({ reviewed: true, reversed: true, passDepth: 'short', passSide: 'right', noPlay: true });
    expect(f.outOfBounds).toBeUndefined();
    expect(f.penalties).toHaveLength(1);
  });
  it('S3: noPlay comes from the final ruling only', () => {
    const t = 'P.Mott left end to AWY 30 for 6 yards. PENALTY on HHH-Q.Ramsey, Offensive Holding, 10 yards, enforced at HHH 30 - No Play. The Replay Official reviewed the runner, and the play was REVERSED. P.Mott left end to AWY 30 for 6 yards. PENALTY on HHH-Q.Ramsey, Offensive Holding, 10 yards, enforced at AWY 30.';
    expect(buildPlayFields(input(t, { type: 'Rush' })).noPlay).toBeUndefined();
  });
  it('S3: the run gap comes from the final ruling only', () => {
    const t = 'P.Mott left end to AWY 30 for 6 yards. The Replay Official reviewed the runner, and the play was REVERSED. P.Mott right guard to AWY 34 for 2 yards.';
    expect(buildPlayFields(input(t, { type: 'Rush', penaltyFlag: false })).runGap).toBe('right_guard');
  });
  it('kick result follows what happened to the kick first', () => {
    const k = (t: string) => buildPlayFields(input(t, { type: 'Punt', penaltyFlag: false })).kickResult;
    expect(k('Q.Ramsey punts 44 yards to AWY 20, L.Venn to AWY 31 for 11 yards. FUMBLES, ball out of bounds at AWY 31.')).toBe('returned');
    expect(k('Q.Ramsey punts 44 yards to AWY 20, L.Venn MUFFS catch, ball out of bounds at AWY 18.')).toBe('muffed');
    expect(k('Q.Ramsey punts 44 yards to AWY 20, L.Venn MUFFS catch, recovered by AWY-L.Venn at AWY 20. L.Venn to AWY 28 for 8 yards.')).toBe('muffed');
    expect(k('Q.Ramsey punts 44 yards to AWY 20, out of bounds.')).toBe('out_of_bounds');
  });
  it('S3: when nothing follows the reversal marker, no text fact is stored and it is counted', () => {
    const stats = emptyPlayFieldStats();
    const f = buildPlayFields(input('Z.Arno pass deep left to P.Mott ran ob at AWY 5 for 30 yards. PENALTY on AWY-O.Brask, Face Mask, 15 yards, enforced at AWY 5. The ruling was REVERSED.', { type: 'Pass Reception' }), stats);
    expect(f).toEqual({ reversed: true });
    expect(stats.reversalUnseparated).toBe(1);
  });

  it('S4: a structured status that disagrees stores none of declined, offsetting, enforcement and yards', () => {
    const stats = emptyPlayFieldStats();
    const f = buildPlayFields(input('Pass. PENALTY on AWY-O.Brask, Defensive Holding, 5 yards, enforced at AWY 25 - No Play.', { structured: sp('defensive_holding', 5, 'declined') }), stats);
    expect(f.penalties?.[0]).toEqual({ teamSide: 'away', athleteId: null, foul: 'defensive_holding' });
    expect(stats.disagreeStatus).toBe(1);
  });
  it('S4: a status that agrees keeps the whole ruling', () => {
    const f = buildPlayFields(input('Pass. PENALTY on AWY-O.Brask, Defensive Holding, 5 yards, enforced at AWY 25 - No Play.', { structured: sp('defensive_holding', 5, 'accepted') }));
    expect(f.penalties?.[0]).toMatchObject({ yards: 5, enforcement: 'spot', declined: false, offsetting: false });
  });

  it("L1: a game-name match on the other side is not used", () => {
    const stats = emptyPlayFieldStats();
    const two = 'Pass. PENALTY on HHH-Q.Ramsey, Illegal Shift, 5 yards, enforced at HHH 30 - No Play. PENALTY on AWY-O.Brask, Defensive Offside, offsetting.';
    const f = buildPlayFields(input(two, { gameNames: new Map([['qramsey', new Map([['8888', 'away' as const]])]]) }), stats);
    expect(f.penalties?.[0].athleteId).toBeNull();
    expect(stats.athlete.gameNameWrongSide).toBe(1);
  });
  it('L2: the fixed alias list places the six sentence codes', () => {
    expect(Object.keys(SENTENCE_TEAM_ALIASES).sort()).toEqual(['ARZ', 'BLT', 'CLV', 'HST', 'LA', 'WAS']);
    const m = gameClauseSides([], 'BAL', 'LAR');
    expect([m.get('BLT'), m.get('LA'), m.get('HST')]).toEqual(['home', 'away', undefined]);
  });

  it('L3: an ambiguous game name (two ids) is not used', () => {
    const two = 'Pass. PENALTY on HHH-Q.Ramsey, Illegal Shift, 5 yards, enforced at HHH 30 - No Play. PENALTY on AWY-O.Brask, Defensive Offside, offsetting.';
    const f = buildPlayFields(input(two, { gameNames: new Map([['qramsey', new Map<string, 'home' | 'away' | null>([['8888', 'home'], ['8889', 'home']])]]) }));
    expect(f.penalties?.[0].athleteId).toBeNull();
  });
  it('L3: the penalized participant is not used on a play with two clauses', () => {
    const two = 'Pass. PENALTY on HHH-Q.Ramsey, Illegal Shift, 5 yards, enforced at HHH 30 - No Play. PENALTY on AWY-O.Brask, Defensive Offside, offsetting.';
    const f = buildPlayFields(input(two, { participants: [pen('7777', 'home')] }));
    expect(f.penalties?.map((e) => e.athleteId)).toEqual([null, null]);
  });
  it("L3: team side falls back to the resolved player's side", () => {
    const f = buildPlayFields(input('PENALTY on QQQ-Q.Ramsey, False Start, 5 yards, enforced at QQQ 30 - No Play.', { participants: [pen('7777', 'away')] }));
    expect(f.penalties?.[0]).toMatchObject({ teamSide: 'away', athleteId: '7777' });
  });
  it('L3: the nullified marker sets noPlay', () => {
    expect(buildPlayFields(input('P.Mott for 80 yards, TOUCHDOWN NULLIFIED by Penalty. PENALTY on HHH-Q.Ramsey, Offensive Holding, 10 yards, enforced at HHH 20.', { type: 'Rush' })).noPlay).toBe(true);
  });
  it('L3: the final schema guard rejects anything outside the tables', () => {
    expect(() => assertInTables({ runGap: 'off_tackle' })).toThrow(PlayFieldError);
    expect(() => assertInTables({ kneel: false })).toThrow(PlayFieldError);
    expect(assertInTables({ runGap: 'left_end' })).toEqual({ runGap: 'left_end' });
  });
  it('L3: the cap applies per clause even when the sources disagree on yards', () => {
    expect(() =>
      buildPlayFields(input('Pass. PENALTY on AWY-O.Brask, Defensive Pass Interference, 60 yards, enforced at AWY 1 - No Play.', { structured: sp('defensive_pass_interference', 10) })),
    ).toThrow(/60 yards/);
  });
  it('L3: gameNameIndex keeps each id with its side', () => {
    const idx = gameNameIndex([{ participants: [{ athleteId: '1', role: 'rusher', name: 'Pat Mott', side: 'home' }] }]);
    expect(idx.get('pmott')).toEqual(new Map([['1', 'home']]));
  });
  it('L3: the roster never overwrites a name the box score gave', () => {
    const raw = JSON.parse(JSON.stringify(regFixture)) as { drives: { previous: { plays: { id: string }[] }[] } };
    const id = raw.drives.previous[0].plays[0].id;
    const named = summaryToArchive(raw, new Date('2026-12-05T12:00:00Z'), null, new Map([[id, [{ athleteId: '4685720', role: 'passer' }]]]), {
      ...roster,
      nameByEspn: new Map([['4685720', 'Invented Name']]),
    });
    if (!named.ok) throw new Error(named.error);
    expect(named.archive.plays[0].nfl?.participants[0].name).not.toBe('Invented Name');
    expect(named.fieldStats.namesFilled).toBe(0);
  });
});
