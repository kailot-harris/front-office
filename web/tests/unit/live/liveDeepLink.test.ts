import { describe, expect, it } from 'vitest';
import { liveHref, liveParamId, withoutLiveParam } from '@/lib/live/liveDeepLink';

describe('live deep link', () => {
  it('reads the game id from ?live=', () => {
    expect(liveParamId('https://x.test/front-office/nba/matchups/?live=401937096')).toBe('401937096');
    expect(liveParamId('https://x.test/m/?a=1&live=2026_14_DET_ATL')).toBe('2026_14_DET_ATL');
  });
  it('returns null when absent, blank or unparsable', () => {
    expect(liveParamId('https://x.test/m/')).toBeNull();
    expect(liveParamId('https://x.test/m/?live=')).toBeNull();
    expect(liveParamId('not a url')).toBeNull();
  });
  it('removes only the live param', () => {
    expect(withoutLiveParam('https://x.test/m/?a=1&live=9')).toBe('https://x.test/m/?a=1');
  });
  // #305: the Live wall's tiles are links built from this helper.
  it('builds a matchups href that round-trips back through liveParamId', () => {
    expect(liveHref('2026_14_DET_ATL')).toBe('/matchups/?live=2026_14_DET_ATL');
    expect(liveParamId(`https://x.test/nfl${liveHref('2026_14_DET_ATL')}`)).toBe('2026_14_DET_ATL');
    expect(liveHref('a b/c')).toBe('/matchups/?live=a%20b%2Fc');
    expect(liveParamId(`https://x.test/nfl${liveHref('a b/c')}`)).toBe('a b/c');
  });
});
