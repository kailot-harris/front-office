import { describe, expect, it } from 'vitest';
import { nbaStatLinesAt } from '@/lib/flow/nbaReplay';
import { isBlockPlay, isStealPlay } from '@/lib/live/defensiveFields';
import { playKind } from '@/lib/live/keyMoments';

// NBA_analytics#588: steals and blocks come from `type` and the order of the athlete ids.
const STEAL_FALLBACK = /steals\)/;
const BLOCK_FALLBACK = / blocks /;
const SITE_TEXT = 'site-written sentence with no steal or block wording';

const play = (type: string, text: string, athleteIds: string[], over: Record<string, unknown> = {}) => ({
  order: 0, period: 1, clockSec: 600, homeScore: 0, awayScore: 0, type, text, athleteIds, scoring: false, side: 'away',
  nba: { shooting: false, points: 0, athleteSides: ['away', 'home'], athleteNames: ['Shooter', 'Defender'] },
  ...over,
});
const archive = (plays: unknown[]) => ({ plays, home: { id: 'H', abbr: 'HHH' }, away: { id: 'A', abbr: 'AAA' } }) as never;
const homeLine = (plays: unknown[]) => nbaStatLinesAt(archive(plays), plays.length - 1)[1].players.find((x) => x.id === 'd1');

describe('field-based steals and blocks', () => {
  it('counts a steal from the second athlete id when the description is site-written text', () => {
    const p = { type: 'Bad Pass\nTurnover', text: SITE_TEXT, athleteIds: ['o1', 'd1'] };
    expect(isStealPlay(p, STEAL_FALLBACK)).toBe(true);
    expect(playKind({ ...p, athletes: p.athleteIds, shooting: false, scoring: false }, 0)).toBe('steal');
    expect(homeLine([play(p.type, p.text, p.athleteIds)])?.stl).toBe(1);
  });

  it('counts a block from the second athlete id when the description is site-written text', () => {
    const p = { type: 'Layup Shot', text: SITE_TEXT, athleteIds: ['o1', 'd1'], shooting: true, scoring: false };
    expect(isBlockPlay(p, BLOCK_FALLBACK)).toBe(true);
    expect(playKind({ ...p, athletes: p.athleteIds }, 0)).toBe('block');
    expect(homeLine([play(p.type, p.text, p.athleteIds, { nba: { shooting: true, points: 0, athleteSides: ['away', 'home'], athleteNames: ['S', 'D'] } })])?.blk).toBe(1);
  });

  it('does not call a turnover without a second athlete a steal, nor a one-athlete miss a block, when the text agrees', () => {
    expect(isStealPlay({ type: 'Traveling', text: 'Ann traveling', athleteIds: ['o1'] }, STEAL_FALLBACK)).toBe(false);
    expect(isBlockPlay({ type: 'Jump Shot', text: 'Ann misses jumper', athleteIds: ['o1'], shooting: true, scoring: false }, BLOCK_FALLBACK)).toBe(false);
  });

  it('does not treat an offensive foul with two athletes, a made shot or a free throw as a steal or block', () => {
    expect(isStealPlay({ type: 'Offensive Foul', text: SITE_TEXT, athleteIds: ['o1', 'd1'] }, STEAL_FALLBACK)).toBe(false);
    expect(isBlockPlay({ type: 'Layup Shot', text: SITE_TEXT, athleteIds: ['o1', 'd1'], shooting: true, scoring: true }, BLOCK_FALLBACK)).toBe(false);
    expect(isBlockPlay({ type: 'Free Throw - 1 of 2', text: SITE_TEXT, athleteIds: ['o1', 'd1'], shooting: true, scoring: false }, BLOCK_FALLBACK)).toBe(false);
  });

  it('falls back to the old text pattern only when the second athlete id is absent', () => {
    expect(isStealPlay({ type: 'Bad Pass\nTurnover', text: 'Ann bad pass (Bo Ray steals)', athleteIds: [] }, STEAL_FALLBACK)).toBe(true);
    expect(isStealPlay({ type: 'Bad Pass\nTurnover', text: 'Ann bad pass (Bo Ray steals)', athleteIds: undefined }, STEAL_FALLBACK)).toBe(true);
    expect(isBlockPlay({ type: 'Layup Shot', text: "Bo Ray blocks Ann 's layup", athleteIds: ['o1'], shooting: true, scoring: false }, BLOCK_FALLBACK)).toBe(true);
    expect(isStealPlay({ type: 'Bad Pass\nTurnover', text: SITE_TEXT, athleteIds: [] }, STEAL_FALLBACK)).toBe(false);
    const nb = { shooting: true, points: 0, athleteSides: ['away'], athleteNames: ['S'] };
    const blocked = play('Layup Shot', "Bo Ray blocks Ann 's layup", ['o1'], { nba: nb });
    expect(nbaStatLinesAt(archive([blocked]), 0)[0].players[0].id).toBe('o1');
  });

  it('does not call a play that is not a shooting play a block, even with two athletes', () => {
    for (const type of ['Personal Foul', 'Substitution', 'Jumpball']) {
      const p = { type, text: SITE_TEXT, athleteIds: ['o1', 'd1'], shooting: false, scoring: false };
      expect(isBlockPlay(p, BLOCK_FALLBACK)).toBe(false);
      expect(playKind({ ...p, athletes: p.athleteIds }, 0)).not.toBe('block');
    }
  });

  it('does not call a play that is not a turnover a steal, even with two athletes', () => {
    expect(isStealPlay({ type: 'Layup Shot', text: SITE_TEXT, athleteIds: ['o1', 'd1'] }, STEAL_FALLBACK)).toBe(false);
    expect(isStealPlay({ type: 'Defensive Rebound', text: SITE_TEXT, athleteIds: ['o1', 'd1'] }, STEAL_FALLBACK)).toBe(false);
  });
});
