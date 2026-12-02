/**
 * Explorer URL helper and parser (NBA_analytics#301): rotationExplorerHref
 * builds the link a card opens; parseRotationExplorerParams (used by the
 * explorer, #304) reads it back. They must round-trip.
 */
import { describe, expect, it } from 'vitest';
import { parseRotationExplorerParams, rotationExplorerHref } from '@/lib/rotationsConfig';

const queryOf = (href: string): string => href.split('?')[1].split('#')[0];

describe('rotationExplorerHref', () => {
  it('builds the documented format with a lower-case slug and literal commas', () => {
    expect(rotationExplorerHref('NYK', { season: '2026-27', on: ['9000001', '9000002'], off: [] })).toBe(
      '/rotations/nyk?season=2026-27&on=9000001,9000002#explorer',
    );
    expect(
      rotationExplorerHref('LAL', { season: '2025-26', on: ['1'], off: ['2', '3'] }),
    ).toBe('/rotations/lal?season=2025-26&on=1&off=2,3#explorer');
  });

  it('drops malformed and duplicate ids, and ids in both lists stay in on only', () => {
    expect(
      rotationExplorerHref('NYK', { season: '2026-27', on: ['1', '1', 'x&y'], off: ['1', '2'] }),
    ).toBe('/rotations/nyk?season=2026-27&on=1&off=2#explorer');
  });
});

describe('parseRotationExplorerParams', () => {
  const cases = [
    { season: '2026-27', on: ['9000001', '9000002'], off: [] as string[] },
    { season: '2025-26', on: ['1'], off: ['2', '3', '4'] },
    { season: '2026-27', on: [] as string[], off: ['5'] },
  ];

  for (const link of cases) {
    it(`round-trips ${JSON.stringify(link)} through every input shape`, () => {
      const href = rotationExplorerHref('NYK', link);
      const query = queryOf(href);
      expect(parseRotationExplorerParams(query)).toEqual(link);
      expect(parseRotationExplorerParams(`?${query}`)).toEqual(link);
      expect(parseRotationExplorerParams(new URLSearchParams(query))).toEqual(link);
      const record = Object.fromEntries(new URLSearchParams(query).entries());
      expect(parseRotationExplorerParams(record)).toEqual(link);
      // A full URL with basePath and trailing slash, as the browser sees it.
      const url = new URL(`https://example.test/front-office/nba${href.replace('?', '/?')}`);
      expect(parseRotationExplorerParams(url.searchParams)).toEqual(link);
      expect(url.hash).toBe('#explorer');
    });
  }

  it('accepts encoded commas and array values from a Next searchParams record', () => {
    expect(parseRotationExplorerParams('season=2026-27&on=1%2C2&off=3')).toEqual({
      season: '2026-27',
      on: ['1', '2'],
      off: ['3'],
    });
    expect(parseRotationExplorerParams({ season: ['2026-27', '2025-26'], on: '1,2' })).toEqual({
      season: '2026-27',
      on: ['1', '2'],
      off: [],
    });
  });

  it('returns a null season and empty lists for missing or malformed input', () => {
    expect(parseRotationExplorerParams('')).toEqual({ season: null, on: [], off: [] });
    expect(parseRotationExplorerParams('season=2026&on=a,,2,2&off=2,%25')).toEqual({
      season: null,
      on: ['2'],
      off: [],
    });
  });
});
