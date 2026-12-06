import { describe, expect, it } from 'vitest';
import { liveParamId, withoutLiveParam } from '@/lib/live/liveDeepLink';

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
});
