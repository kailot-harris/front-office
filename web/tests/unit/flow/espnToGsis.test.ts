import { describe, expect, it } from 'vitest';
import { espnToGsisFromSeasonLines, gsisForEspn } from '@/lib/flow/espnToGsis';

const file = (espn: unknown[], gsis: unknown[]) => ({ players: { espn_athlete_id: espn, gsis_id: gsis } });

describe('ESPN to GSIS lookup (NFL_analytics#427)', () => {
  it('maps each ESPN athlete id to its GSIS id from the two parallel columns', () => {
    const m = espnToGsisFromSeasonLines(file(['8439', 11252], ['00-0023459', '00-0026158']));
    expect(gsisForEspn(m, '8439')).toBe('00-0023459');
    expect(gsisForEspn(m, '11252')).toBe('00-0026158');
    expect(m.size).toBe(2);
  });

  it('leaves out a row missing either id, so an unmapped player stays plain text', () => {
    const m = espnToGsisFromSeasonLines(file(['1', '2', '', '3'], ['00-0000001', null, '00-0000003', '']));
    expect([...m.keys()]).toEqual(['1']);
    expect(gsisForEspn(m, '2')).toBeNull();
    expect(gsisForEspn(m, '999')).toBeNull();
  });

  it('drops an ESPN id that names two different GSIS ids rather than guess', () => {
    const m = espnToGsisFromSeasonLines(file(['5', '5', '6', '6'], ['00-0000005', '00-0000055', '00-0000006', '00-0000006']));
    expect(gsisForEspn(m, '5')).toBeNull();
    expect(gsisForEspn(m, '6')).toBe('00-0000006');
  });

  it('gives an empty map for wrong-shaped input and null for a missing map or id', () => {
    for (const bad of [null, undefined, {}, { players: {} }, { players: { espn_athlete_id: ['1'] } }, 'x']) {
      expect(espnToGsisFromSeasonLines(bad).size).toBe(0);
    }
    expect(gsisForEspn(null, '1')).toBeNull();
    expect(gsisForEspn(new Map([['1', 'g']]), null)).toBeNull();
  });
});
