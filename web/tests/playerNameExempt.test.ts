// MLB-Analytics#322: unit tests for the player-name exemption used by the
// offseason_monitor.json zero-betting contract check. Names are invented and
// the short words are read from the R guard at run time; no banned word is
// written in this file.
import { describe, it, expect } from 'vitest';
import { collectPlayerNames, maskPlayerNames, shortWholeWordTerms, zeroBettingHits } from './helpers/playerNameExempt';

const cap = (w: string) => w[0].toUpperCase() + w.slice(1);

describe('player-name exemption (offseason monitor contract)', () => {
  const words = shortWholeWordTerms();

  it('reads exactly the single-word \\b...\\b terms from the R guard', () => {
    expect(words.length).toBe(2);
    words.forEach((w) => expect(w).toMatch(/^[a-z]+$/));
  });

  it('only that rule picks terms: phrases and brands are never picked', () => {
    const fake = 'FORBIDDEN_BETTING_TERMS <- c("brandname", "two words", "\\\\bone word\\\\b", "\\\\bsolo\\\\b", "x/y")';
    expect(shortWholeWordTerms(fake)).toEqual(['solo']);
  });

  words.forEach((w) => {
    const name = `Invented ${cap(w)}`;
    const data = { editions: [{ confirmedChanges: [{ playerId: 'P_900001', playerName: name }] }], memo: `${name} declared free agency.` };
    const names = collectPlayerNames(data);
    const raw = JSON.stringify(data).toLowerCase();

    it('ignores the word inside a listed name', () => {
      expect(raw).toContain(w);
      expect(maskPlayerNames(raw, names, w)).not.toContain(w);
    });

    it('keeps the word outside the name', () => {
      expect(maskPlayerNames(`${raw} ${w}`, names, w)).toContain(w);
    });

    it('needs a whole-word name occurrence (a longer name around it does not count)', () => {
      const other = `Fred${name.toLowerCase()} x`;
      expect(maskPlayerNames(other, new Set([name]), w)).toContain(w);
    });

    it('does nothing without names, or for a name not holding the word as a whole word', () => {
      expect(maskPlayerNames(raw, new Set(), w)).toContain(w);
      expect(maskPlayerNames(`${w}il invented`, new Set([`${cap(w)}il Invented`]), w)).toContain(w);
    });

    it('treats a dotted name literally', () => {
      const dotted = `J.R. ${cap(w)}`;
      expect(maskPlayerNames(`jxry ${w}`, new Set([dotted]), w)).toContain(w);
      expect(maskPlayerNames(`j.r. ${w}`, new Set([dotted]), w)).not.toContain(w);
    });

    it('needs the name to end where the word ends (the word first, text running past the name)', () => {
      const nm = `${cap(w)} Ed`;
      expect(maskPlayerNames(`${w} edgar signed.`, new Set([nm]), w)).toContain(w);
      expect(maskPlayerNames(`${w} ed signed.`, new Set([nm]), w)).not.toContain(w);
    });

    it('never exempts a one-word name, or a name made only of the word', () => {
      // each name occurs in its text; only the rule keeps the word
      const cases: [string, string][] = [
        [cap(w), `${w} signed.`],
        [`Ed-${cap(w)}`, `ed-${w} signed.`],
        [`${cap(w)} ${cap(w)}`, `${w} ${w} signed.`],
      ];
      for (const [nm, text] of cases) {
        expect(maskPlayerNames(text, new Set([nm]), w), nm).toContain(w);
      }
    });

    it('collects names only from confirmedChanges rows with a real player id', () => {
      const row = (playerId?: string) => (playerId === undefined ? { playerName: name } : { playerId, playerName: name });
      expect(collectPlayerNames({ editions: [{ confirmedChanges: [row('P_900001')] }] })).toEqual(new Set([name]));
      expect(collectPlayerNames({ editions: [{ confirmedChanges: [row('B_900002')] }] })).toEqual(new Set([name]));
      for (const id of ['TEAM_ZZZ', 'DEPTH_ZZZ', 'p900001', 'P_123abc', 'X_P_1', undefined]) {
        expect(collectPlayerNames({ editions: [{ confirmedChanges: [row(id)] }] }).size).toBe(0);
      }
      expect(collectPlayerNames({ winterLeagueNotes: [{ playerId: 'P_900001', playerName: name }] }).size).toBe(0);
      expect(collectPlayerNames({ editions: [{ reportedClaims: [row('P_900001')] }] }).size).toBe(0);
    });
  });

  it('a name made only of exemptable words, even two different ones, never exempts', () => {
    expect(words.length).toBeGreaterThanOrEqual(2);
    const exemptable = new Set(words);
    const nm = `${cap(words[0])} ${cap(words[1])}`;
    const file = (n: string) =>
      JSON.stringify({ editions: [{ confirmedChanges: [{ playerId: 'P_900001', playerName: n }] }], memo: `${n} signed.` });
    expect(zeroBettingHits(file(nm), words, exemptable).sort()).toEqual([...words].sort());
    expect(zeroBettingHits(file(`Invented ${nm}`), words, exemptable)).toEqual([]);
  });

  it('whole-file check: name-held words pass, words outside a name or in unparseable text are found', () => {
    const exemptable = new Set(words);
    words.forEach((w) => {
      const name = `Invented ${cap(w)}`;
      const ok = JSON.stringify({ editions: [{ confirmedChanges: [{ playerId: 'P_900001', playerName: name }] }], memo: `${name} signed.` });
      expect(zeroBettingHits(ok, words, exemptable)).toEqual([]);
      const bad = JSON.stringify({ editions: [{ confirmedChanges: [{ playerId: 'P_900001', playerName: name }] }], memo: `Invented note ${w}.` });
      expect(zeroBettingHits(bad, words, exemptable)).toEqual([w]);
      expect(zeroBettingHits(`${ok} not json`, words, exemptable)).toEqual([w]);
      // a word not in the exemptable set is never masked
      expect(zeroBettingHits(ok, words, new Set())).toEqual([w]);
    });
  });
});
