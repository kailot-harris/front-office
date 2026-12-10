/** front-office#288: the Postseason page's view rules. */
import { describe, expect, it } from 'vitest';
import fixture from '../fixtures/postseason/in_progress.json';
import type { PostseasonDataset } from '@/lib/postseason/types';
import {
  byConference,
  currentSeriesGame,
  formatTipoff,
  liveTrackedIds,
  nextUnsetRound,
  playInPick,
  playedRoundsNewestFirst,
  seriesPick,
  seriesScoreline,
} from '@/lib/postseason/view';

const data = fixture as unknown as PostseasonDataset;
const r1 = data.rounds[0].series;

describe('postseason view', () => {
  it('lists only rounds with series, newest first', () => {
    const withR2: PostseasonDataset = { ...data, rounds: data.rounds.map((r) => (r.code === 'R2' ? { ...r, series: [r1[0]] } : r)) };
    expect(playedRoundsNewestFirst(withR2).map((r) => r.code)).toEqual(['R2', 'R1']);
  });

  it('names the next round with no series while the postseason is under way', () => {
    expect(nextUnsetRound(data)?.code).toBe('R2');
    expect(nextUnsetRound({ ...data, status: 'complete' })).toBeNull();
    expect(nextUnsetRound({ ...data, status: 'not_set' })).toBeNull();
  });

  it('groups East, then West, then the Finals', () => {
    const fin = { ...r1[0], series_id: 'fin', conference: null };
    expect(byConference([r1[2], fin, r1[0]]).map((g) => g.label)).toEqual(['East', 'West', null]);
  });

  it('picks the favoured team, the home-court team on an exact 50%', () => {
    expect(seriesPick(r1[0])).toEqual({ team: 'BOS', probability: 0.71 });
    expect(seriesPick({ ...r1[0], prediction: { ...r1[0].prediction!, team_a_win_probability: 0.3 } })?.team).toBe('NYK');
    expect(seriesPick({ ...r1[0], prediction: { ...r1[0].prediction!, team_a_win_probability: 0.5 } })?.team).toBe('BOS');
    expect(seriesPick(r1[3])).toBeNull();
    expect(playInPick(data.play_in.games[0])).toEqual({ team: 'MIA', probability: 0.62 });
    expect(playInPick(data.play_in.games[1])).toBeNull();
  });

  it('describes the series score', () => {
    expect(seriesScoreline(r1[0])).toBe('BOS won 4-1');
    expect(seriesScoreline(r1[2])).toBe('OKC leads 2-1');
    expect(seriesScoreline({ ...r1[2], wins_b: 2 })).toBe('Tied 2-2');
    expect(seriesScoreline({ ...r1[2], wins_a: 0, wins_b: 0, state: 'scheduled' })).toBe('Game 1 not played yet');
  });

  it('finds the current game of a live series', () => {
    expect(currentSeriesGame(r1[2])?.game_number).toBe(4);
    expect(currentSeriesGame(r1[0])).toBeNull();
  });

  it('polls only games not final that tip off within the window', () => {
    const tip = Date.parse('2027-04-30T02:00:00Z');
    expect(liveTrackedIds(data, tip - 2 * 3600_000)).toEqual(['401900024', '401900032']);
    expect(liveTrackedIds(data, tip - 13 * 3600_000)).toEqual([]);
    expect(liveTrackedIds(data, tip + 7 * 3600_000)).toEqual([]);
  });

  it('formats tip-off in US Eastern time', () => {
    expect(formatTipoff('2027-04-18T17:00:00Z', '2027-04-18')).toBe('Sun, Apr 18 · 1:00 PM ET');
    expect(formatTipoff(null, '2027-04-18')).toBe('2027-04-18 · time to be announced');
  });
});
