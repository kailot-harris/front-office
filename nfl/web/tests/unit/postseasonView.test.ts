/** front-office#287: the Postseason page's view rules. */
import { describe, expect, it } from 'vitest';
import fixture from '../fixtures/postseason/in_progress.json';
import type { PostseasonDataset } from '@/lib/postseason/types';
import {
  byConference,
  forecastPick,
  formatKickoff,
  liveTrackedIds,
  nextUnsetRound,
  playedRoundsNewestFirst,
} from '@/lib/postseason/view';

const data = fixture as unknown as PostseasonDataset;
const games = data.rounds[0].games;

describe('postseason view', () => {
  it('lists only rounds with games, newest first', () => {
    const withSb: PostseasonDataset = {
      ...data,
      rounds: data.rounds.map((r) => (r.code === 'DIV' ? { ...r, games: [games[0]] } : r)),
    };
    expect(playedRoundsNewestFirst(withSb).map((r) => r.code)).toEqual(['DIV', 'WC']);
  });

  it('names the next round that has no games while the bracket is under way', () => {
    expect(nextUnsetRound(data)?.code).toBe('DIV');
    expect(nextUnsetRound({ ...data, status: 'complete' })).toBeNull();
    expect(nextUnsetRound({ ...data, status: 'not_set' })).toBeNull();
  });

  it('groups AFC, then NFC, then games with no conference', () => {
    const sb = { ...games[0], game_id: 'sb', conference: null };
    expect(byConference([games[3], sb, games[0]]).map((g) => g.label)).toEqual(['AFC', 'NFC', null]);
  });

  it('picks the favoured side, home on an exact 50%', () => {
    expect(forecastPick(games[0])).toEqual({ team: 'DEN', probability: 0.64 });
    expect(forecastPick({ ...games[0], forecast: { kind: 'pregame', home_win_probability: 0.3, generated_at: null } })?.team).toBe('KC');
    expect(forecastPick({ ...games[0], forecast: { kind: 'pregame', home_win_probability: 0.5, generated_at: null } })?.team).toBe('DEN');
    expect(forecastPick(games[2])).toBeNull();
  });

  it('polls only games that are not final and kick off within the window', () => {
    const ids = { '2026_19_GB_DET': '401', '2026_19_KC_DEN': '402' };
    const ko = Date.parse('2027-01-12T01:00:00Z');
    expect(liveTrackedIds(data, ids, ko - 2 * 3600_000)).toEqual(['401']);
    expect(liveTrackedIds(data, ids, ko - 13 * 3600_000)).toEqual([]);
    expect(liveTrackedIds(data, ids, ko + 7 * 3600_000)).toEqual([]);
    expect(liveTrackedIds(data, {}, ko)).toEqual([]);
  });

  it('formats kickoff in US Eastern time', () => {
    expect(formatKickoff('2027-01-09T21:30:00Z', '2027-01-09')).toBe('Sat, Jan 9 · 4:30 PM ET');
    expect(formatKickoff(null, '2027-01-09')).toBe('2027-01-09 · time to be announced');
  });
});
