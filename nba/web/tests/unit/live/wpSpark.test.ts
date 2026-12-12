// @vitest-environment jsdom
/**
 * Card win probability and its browser-collected history (front-office#352, #353).
 */
import { afterEach, describe, expect, it } from 'vitest';
import { liveHomeWp, pregameMargin } from '@/components/fo-shared/live/wp/nbaLiveWp';
import { historyKey } from '@/components/fo-shared/live/wpHistory';
import { cardHomeWp, dropPublishedFinals, recordPoll, wpHistoryFor, WP_SPORT } from '@/lib/live/wpSpark';
import { closeness, scoreWallGame } from '@/lib/live/wallRank';
import { keyMoments, playWps } from '@/lib/live/keyMoments';
import type { LiveGame, LivePlay } from '@/lib/live/espnAdapter';

const SIGMA = 11.8;
const tracked = { predicted_margin: 1.02, predicted_home_win_prob: 0.5341 };
const live = (over: Partial<LiveGame> = {}): LiveGame =>
  ({
    eventId: 'g1',
    state: 'in',
    period: 3,
    clockSec: 300,
    detail: '5:00 - 3rd',
    home: { score: 70, espnId: '1', abbr: 'ATL' },
    away: { score: 64, espnId: '2', abbr: 'PHI' },
    ...over,
  }) as unknown as LiveGame;

afterEach(() => sessionStorage.clear());

describe('cardHomeWp', () => {
  it('is the shared model on the scoreboard state (score only)', () => {
    const pm = pregameMargin(tracked, SIGMA)!;
    expect(cardHomeWp(tracked, live(), SIGMA)).toBe(
      liveHomeWp({ state: 'in', lead: 6, period: 3, clockSec: 300, margin: pm.margin, sigma: SIGMA }),
    );
  });
  it('is null with no projection or no sigma', () => {
    expect(cardHomeWp({ predicted_margin: null, predicted_home_win_prob: null }, live(), SIGMA)).toBeNull();
    expect(cardHomeWp(tracked, live(), null)).toBeNull();
  });
});

describe('history store', () => {
  it('records one point per poll and nothing for a null probability', () => {
    const t = Date.now();
    recordPoll('g1', 0.6, t - 60_000);
    recordPoll('g1', null, t - 30_000);
    recordPoll('g1', 0.65, t);
    expect(wpHistoryFor('g1').map((p) => p.wp)).toEqual([0.6, 0.65]);
    expect(sessionStorage.getItem(historyKey(WP_SPORT, 'g1'))).not.toBeNull();
  });
  it('drops a game once the published data has it as final, and only then', () => {
    recordPoll('g1', 0.6, Date.now());
    recordPoll('g2', 0.4, Date.now());
    dropPublishedFinals([
      { game_id: 'g1', home_team: 'ATL', away_team: 'PHI', is_completed: true },
      { game_id: 'g2', home_team: 'DAL', away_team: 'SAS', is_completed: false },
    ]);
    expect(wpHistoryFor('g1')).toEqual([]);
    expect(wpHistoryFor('g2')).toHaveLength(1);
  });
});

describe('null-safe consumers', () => {
  it('the wall ranks a game with no figure on time and clutch only', () => {
    expect(closeness(null)).toBe(0);
    const s = scoreWallGame({ gameId: 'g', state: 'in', period: 4, clockSec: 100, homeWp: null, lead: 2, excitement: null });
    expect(s.closeness).toBe(0);
    expect(s.clutch).toBe(true);
  });
  it('key moments without a margin keep the score-only moments and list no swings', () => {
    const plays = [
      { seq: '1', order: 0, period: 1, clockSec: 700, homeScore: 2, awayScore: 0, type: 'Jump Shot', text: 'A makes 2', teamId: '1', scoring: true, shooting: true, points: 2, athletes: [] },
      { seq: '2', order: 1, period: 1, clockSec: 680, homeScore: 2, awayScore: 3, type: 'Jump Shot', text: 'B makes 3', teamId: '2', scoring: true, shooting: true, points: 3, athletes: [] },
    ] as unknown as LivePlay[];
    expect(playWps(plays, null, SIGMA)).toBeNull();
    const km = keyMoments(plays, null, SIGMA);
    expect(km.swings).toEqual([]);
    expect(km.defensive).toEqual([]);
    expect(km.leadChanges).toBe(1);
    expect(playWps(plays, 0, SIGMA)!.wps).toHaveLength(2);
  });
});
