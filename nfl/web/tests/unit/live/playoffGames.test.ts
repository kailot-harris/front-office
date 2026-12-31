/** Playoff games as the live surfaces read them (NFL_analytics#516): postseason.json only, never the regular-season slate. */
import { describe, expect, it } from 'vitest';
import fixture from '../../fixtures/postseason/in_progress.json';
import type { PostseasonDataset, PostseasonGame } from '@/lib/postseason/types';
import { currentRound, hidesLiveNumber, isNeutralSite, playoffTrackedGames } from '@/lib/live/playoffGames';
import { pregameMargin } from '@/components/fo-shared/live/wp/nflLiveWp';

const data = fixture as unknown as PostseasonDataset;
const IDS = { '2026_19_GB_DET': '501', '2026_19_KC_DEN': '502', '2026_19_LAC_BAL': '503' };
const withRound = (code: string, games: PostseasonGame[]): PostseasonDataset => ({
  ...data,
  rounds: data.rounds.map((r) => (r.code === code ? { ...r, games } : r)),
});

describe('playoffTrackedGames', () => {
  it('lists every playoff game that has an ESPN event id, with the round label the file carries', () => {
    const games = playoffTrackedGames(data, IDS);
    expect(games.map((g) => g.game_id).sort()).toEqual(Object.keys(IDS).sort());
    expect(games.every((g) => g.playoff?.roundLabel === 'Wild Card' && g.playoff.neutralSite === false)).toBe(true);
  });

  it('starts the live number from the published win probability, with no projected margin of its own', () => {
    const g = playoffTrackedGames(data, IDS).find((x) => x.game_id === '2026_19_GB_DET')!;
    expect(g).toMatchObject({ event_id: '501', game_date: '2027-01-11', home_team: 'DET', away_team: 'GB', predicted_margin: null, predicted_home_win_prob: 0.612, is_completed: false });
    expect(pregameMargin(g, 12.6)!.margin).toBeGreaterThan(0);
  });

  it('carries a pick to grade only from a genuine pre-game forecast', () => {
    const games = playoffTrackedGames(data, IDS);
    // Current forecast (still moving): not a committed pick.
    expect(games.find((x) => x.game_id === '2026_19_GB_DET')!.predicted_winner).toBeNull();
    // Final with no pre-game row: nothing to grade, nothing to start from.
    expect(games.find((x) => x.game_id === '2026_19_LAC_BAL')).toMatchObject({ predicted_winner: null, predicted_home_win_prob: null, is_completed: true });
    const kc = data.rounds[0].games.find((x) => x.game_id === '2026_19_KC_DEN')!;
    expect(kc.forecast!.kind).toBe('pregame');
    expect(games.find((x) => x.game_id === '2026_19_KC_DEN')!.predicted_winner).toBe(kc.forecast!.home_win_probability >= 0.5 ? 'DEN' : 'KC');
  });

  it('marks the Super Bowl as neutral site even if the file does not', () => {
    const sb = { ...data.rounds[0].games[0], game_id: '2026_22_KC_DET', conference: null, neutral_site: false };
    const g = playoffTrackedGames(withRound('SB', [sb]), { '2026_22_KC_DET': '600' })[0];
    expect(g.playoff).toEqual({ roundLabel: 'Super Bowl', neutralSite: true });
    expect(isNeutralSite({ ...sb, neutral_site: true }, 'WC')).toBe(true);
    expect(isNeutralSite(sb, 'WC')).toBe(false);
  });

  it('is empty without the file', () => {
    expect(playoffTrackedGames(null, IDS)).toEqual([]);
  });
});

describe('hidesLiveNumber', () => {
  const playoff = { roundLabel: 'Wild Card', neutralSite: false };
  it('is true only for a playoff game past the fourth quarter', () => {
    expect([1, 4, 5, 6].map((p) => hidesLiveNumber(playoff, p))).toEqual([false, false, true, true]);
    expect([4, 5].map((p) => hidesLiveNumber(undefined, p))).toEqual([false, false]);
  });
});

describe('currentRound', () => {
  it('is the first round with a game still to finish, else the latest played, else none', () => {
    expect(currentRound(data)?.code).toBe('WC');
    const done = data.rounds[0].games.map((g) => ({ ...g, state: 'final' as const }));
    const next = { ...data.rounds[0].games[0], state: 'scheduled' as const };
    const wcDone = withRound('WC', done);
    expect(currentRound(wcDone)?.code).toBe('WC');
    expect(currentRound({ ...wcDone, rounds: wcDone.rounds.map((r) => (r.code === 'DIV' ? { ...r, games: [next] } : r)) })?.code).toBe('DIV');
    expect(currentRound(withRound('WC', []))).toBeNull();
    expect(currentRound(null)).toBeNull();
  });
});
