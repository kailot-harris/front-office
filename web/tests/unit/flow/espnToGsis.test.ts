import { describe, expect, it } from 'vitest';
import { espnToGsisFromPlayerNames, gsisForEspn } from '@/lib/flow/espnToGsis';
import { playerNamesFromJson, fullNameForGsis, gsisForEspnId } from '@/lib/playerNames';

const row = (id: string, name: string, espn: unknown, extra: Record<string, unknown> = {}) => ({ id, name, espn, ...extra });
const file = (...players: unknown[]) => ({ players });

describe('ESPN to GSIS lookup from the player names table (NFL_analytics#427, #433)', () => {
  it('maps each ESPN athlete id to its GSIS id', () => {
    const m = espnToGsisFromPlayerNames(
      playerNamesFromJson(file(row('00-0023459', 'Aaron Rodgers', '8439'), row('00-0026158', 'Joe Flacco', 11252))),
    );
    expect(gsisForEspn(m, '8439')).toBe('00-0023459');
    expect(gsisForEspn(m, '11252')).toBe('00-0026158');
    expect(m.size).toBe(2);
  });

  it('leaves out a row with no ESPN id, so an unmapped player stays plain text', () => {
    const m = espnToGsisFromPlayerNames(playerNamesFromJson(file(row('00-0000001', 'A One', '1'), row('00-0000002', 'B Two', null))));
    expect([...m.keys()]).toEqual(['1']);
    expect(gsisForEspn(m, '999')).toBeNull();
  });

  it('drops an ESPN id that names two different GSIS ids rather than guess', () => {
    const m = espnToGsisFromPlayerNames(
      playerNamesFromJson(file(row('00-0000005', 'A', '5'), row('00-0000055', 'B', '5'), row('00-0000006', 'C', '6'))),
    );
    expect(gsisForEspn(m, '5')).toBeNull();
    expect(gsisForEspn(m, '6')).toBe('00-0000006');
  });

  it('gives an empty map for wrong-shaped input and null for a missing map or id', () => {
    for (const bad of [null, undefined, {}, { players: 'x' }, 'x']) {
      expect(playerNamesFromJson(bad).rows.length).toBe(0);
    }
    expect(espnToGsisFromPlayerNames(null).size).toBe(0);
    expect(gsisForEspn(null, '1')).toBeNull();
    expect(gsisForEspn(new Map([['1', 'g']]), null)).toBeNull();
  });
});

describe('player names table lookups (NFL_analytics#433)', () => {
  const t = playerNamesFromJson(file(row('00-0036971', 'Trevor Lawrence', '4360310', { short: ['T.Lawrence'] }), row('x', '', '1')));
  it('returns the full name by GSIS id and skips a row with no name', () => {
    expect(fullNameForGsis(t, '00-0036971')).toBe('Trevor Lawrence');
    expect(fullNameForGsis(t, 'x')).toBeNull();
    expect(fullNameForGsis(null, '00-0036971')).toBeNull();
    expect(t.rows[0].short).toEqual(['T.Lawrence']);
  });
  it('crosswalks an ESPN id', () => {
    expect(gsisForEspnId(t, '4360310')).toBe('00-0036971');
    expect(gsisForEspnId(t, undefined)).toBeNull();
  });
  it('keeps the first row when a GSIS id repeats', () => {
    const d = playerNamesFromJson(file(row('g', 'First Name', '1'), row('g', 'Second Name', '2')));
    expect(fullNameForGsis(d, 'g')).toBe('First Name');
  });
});
