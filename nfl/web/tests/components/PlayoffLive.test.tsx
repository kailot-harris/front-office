/**
 * Playoff games on the live wall, Live today and the live game panel (NFL_analytics#516, owner option C):
 * a live number with a note in the first four quarters, none in overtime. Regular-season games are unchanged.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import summaryFixture from '../fixtures/live/espn_summary_kc_la_final.json';
import shipped from '../../public/data/live_wp_model.json';
import { LiveWall } from '@/components/live/LiveWall';
import { LiveToday, type LiveTrackedGame } from '@/components/live/LiveToday';
import { GameDetail } from '@/components/live/GameDetail';
import { resetLiveGameCount } from '@/lib/live/liveWallCount';
import { adaptSummary, type LiveGame } from '@/lib/live/espnAdapter';
import { parseLiveWpModel } from '@/components/fo-shared/live/wp/nflSituationWp';
import { mockEspn, scoreboardEvent } from '../helpers/scoreboard';

const NOW = new Date('2027-01-12T01:30:00Z'); // 8:30 PM ET, Monday Jan 11
const ID = '2026_19_GB_DET';
const REGULAR: LiveTrackedGame = {
  game_id: ID, event_id: '501', game_date: '2027-01-11', home_team: 'DET', away_team: 'GB', predicted_margin: null, predicted_home_win_prob: 0.612,
};
const PLAYOFF = { ...REGULAR, playoff: { roundLabel: 'Wild Card', neutralSite: false } } as LiveTrackedGame;
const parsed = parseLiveWpModel(shipped);
if (!parsed.ok) throw new Error(parsed.error);
const MODEL = parsed.model;

const DET: [string, number, string] = ['DET', 24, '8'];
const GB: [string, number, string] = ['GB', 24, '9'];
const NOTE = /only been checked on regular-season games/;
const OT = /No live win probability in playoff overtime/;
const PCT = /\d+%/;

beforeEach(() => {
  resetLiveGameCount();
  sessionStorage.clear();
});
afterEach(() => {
  vi.unstubAllGlobals();
  window.history.replaceState(null, '', '/');
});

const wall = async (game: LiveTrackedGame, period: number, clock = 300) => {
  mockEspn([scoreboardEvent('501', DET, GB, { period, clock })]);
  render(<LiveWall games={[game]} sigma={12.6} now={NOW} animate={false} />);
  return waitFor(() => screen.getByTestId(`wall-tile-${ID}`));
};
const today = async (game: LiveTrackedGame, period: number, state: 'in' | 'post' = 'in') => {
  const final = state === 'post';
  mockEspn([scoreboardEvent('501', [DET[0], final ? 27 : 24, DET[2]], GB, { period, clock: final ? 0 : 300, state })]);
  render(<LiveToday games={[game]} sigma={12.6} now={NOW} />);
  return waitFor(() => {
    const card = screen.getByTestId(`live-card-${ID}`);
    expect(card).toHaveAttribute('data-card-phase');
    return card;
  });
};

describe('live wall', () => {
  it('period 4 of a playoff game: the number, the round and the note', async () => {
    const tile = await wall(PLAYOFF, 4);
    expect(tile).toHaveTextContent(PCT);
    expect(tile).toHaveTextContent('Wild Card');
    expect(tile).toHaveTextContent(NOTE);
  });

  it('period 5 of a playoff game: score and clock, no number, and why', async () => {
    const tile = await wall(PLAYOFF, 5);
    expect(tile).toHaveTextContent('24');
    expect(tile).toHaveTextContent('5:00 - OT');
    expect(tile).toHaveTextContent(OT);
    expect(tile.textContent).not.toMatch(PCT);
    expect(tile).not.toHaveTextContent(NOTE);
    expect(sessionStorage.length === 0 || !JSON.stringify({ ...sessionStorage }).includes(ID)).toBe(true);
  });

  it('a tied playoff game in overtime still ranks above a one-sided one', async () => {
    const other = { ...PLAYOFF, game_id: '2026_19_KC_DEN', event_id: '502', home_team: 'DEN', away_team: 'KC' };
    mockEspn([scoreboardEvent('502', ['DEN', 40, '7'], ['KC', 0, '12'], { period: 3 }), scoreboardEvent('501', DET, GB, { period: 5, clock: 300 })]);
    render(<LiveWall games={[other, PLAYOFF]} sigma={12.6} now={NOW} animate={false} />);
    await waitFor(() => expect(document.querySelectorAll('[data-testid^="wall-tile-"]')).toHaveLength(2));
    expect(document.querySelector('[data-testid^="wall-tile-"]')).toHaveAttribute('data-testid', `wall-tile-${ID}`);
  });

  it('period 5 of a regular-season game keeps its number and shows no playoff text', async () => {
    const tile = await wall(REGULAR, 5);
    expect(tile).toHaveTextContent(PCT);
    expect(tile.textContent).not.toMatch(/playoff|Wild Card|regular-season/i);
  });

  it('marks a neutral site', async () => {
    const tile = await wall({ ...PLAYOFF, playoff: { roundLabel: 'Super Bowl', neutralSite: true } } as LiveTrackedGame, 2);
    expect(tile).toHaveTextContent('Super Bowl');
    expect(tile).toHaveTextContent('Neutral site');
  });
});

describe('Live today', () => {
  it('period 4 of a playoff game: the number, the round and the note, and no invented margin', async () => {
    const card = await today(PLAYOFF, 4);
    expect(screen.getByTestId(`live-wp-${ID}`)).toHaveTextContent(PCT);
    expect(card).toHaveTextContent('Wild Card');
    expect(card).toHaveTextContent(NOTE);
    expect(card).toHaveTextContent('Pre-game: DET 61%');
    expect(card).not.toHaveTextContent('projected margin');
  });

  it('period 5 of a playoff game: no live number, and why', async () => {
    const card = await today(PLAYOFF, 5);
    expect(screen.queryByTestId(`live-wp-${ID}`)).toBeNull();
    expect(screen.queryByTestId(`live-wp-missing-${ID}`)).toBeNull();
    expect(card).toHaveTextContent('24');
    expect(card).toHaveTextContent(OT);
    expect(card).not.toHaveTextContent(NOTE);
    expect(card).not.toHaveTextContent('Model vs. reality');
  });

  it('period 5 of a regular-season game keeps its number and its text', async () => {
    const card = await today({ ...REGULAR, predicted_margin: 3.6 }, 5);
    expect(screen.getByTestId(`live-wp-${ID}`)).toHaveTextContent(PCT);
    expect(card).toHaveTextContent('Pre-game: DET 61% (projected margin +3.6)');
    expect(card).toHaveTextContent('Model vs. reality');
    expect(card.textContent).not.toMatch(/playoff|regular-season/i);
  });

  it('a playoff final not yet in the data shows the score and does not mention season totals', async () => {
    const card = await today(PLAYOFF, 5, 'post');
    expect(card).toHaveAttribute('data-card-phase', 'final-unpublished');
    expect(card).toHaveTextContent('27');
    expect(card).toHaveTextContent('Final, not yet in the published results');
    expect(card).not.toHaveTextContent('season totals');
  });

  it('a published playoff final decided in overtime shows its score and no number', async () => {
    const card = await today({ ...PLAYOFF, is_completed: true }, 5, 'post');
    expect(card).toHaveAttribute('data-card-phase', 'published');
    expect(card).toHaveTextContent('27');
    expect(screen.queryByTestId(`live-wp-${ID}`)).toBeNull();
    expect(screen.queryByTestId(`live-wp-missing-${ID}`)).toBeNull();
  });

  it('a playoff game with no forecast still shows its score', async () => {
    mockEspn([scoreboardEvent('501', ['DET', 13, '8'], ['GB', 10, '9'], { period: 3 })]);
    render(<LiveToday games={[{ ...PLAYOFF, predicted_home_win_prob: null }]} sigma={12.6} now={NOW} />);
    await waitFor(() => expect(screen.getByTestId(`live-card-${ID}`)).toHaveTextContent('13'));
    expect(screen.getByTestId(`live-card-${ID}`)).toHaveTextContent('No pre-game projection to start from');
  });
});

describe('live game panel', () => {
  /** The real KC @ LAR play-by-play with its last `n` plays moved to overtime, tied at the end of regulation. */
  const OT_PLAYS = 12;
  const summary = adaptSummary(summaryFixture);
  if (!summary.ok) throw new Error(summary.error);
  const lastOrders = new Set([...summary.plays].sort((a, b) => a.order - b.order).slice(-OT_PLAYS).map((p) => Number(p.seq)));
  const otSummary = JSON.parse(JSON.stringify(summaryFixture), (_k, v) =>
    v && typeof v === 'object' && v.period && v.clock && v.id != null && lastOrders.has(Number(v.sequenceNumber)) ? { ...v, period: { ...v.period, number: 5 } } : v,
  );
  const live = (period: number, state: 'in' | 'post' = 'in'): LiveGame => ({
    eventId: '501', startTime: '2027-01-12T01:00Z', state, statusName: 'X', detail: 'detail', period, clockSec: 300, displayClock: '5:00', inBreak: false,
    home: { espnId: '14', abbr: 'LAR', score: 10 }, away: { espnId: '12', abbr: 'KC', score: 17 }, situation: null, lastPlay: null,
  });
  const open = async (period: number, playoff: boolean, withModel: boolean, state: 'in' | 'post' = 'in') => {
    mockEspn([], period > 4 ? otSummary : summaryFixture);
    const extra = playoff ? { playoff: PLAYOFF.playoff } : {};
    render(<GameDetail gameId="g" live={live(period, state)} homeAbbr="LA" awayAbbr="KC" margin={4.2} sigma={12.6} situationModel={withModel} wpModel={withModel ? MODEL : null} {...extra} />);
    await waitFor(() => expect(screen.getByTestId('recent-plays').querySelectorAll('li').length).toBeGreaterThan(0));
  };
  const curvePoints = () => screen.getByRole('img', { name: /win probability over the whole game/ }).querySelector('path')!.getAttribute('d')!.split(' ').length;

  it('the planted overtime game really has overtime plays', () => {
    const s = adaptSummary(otSummary);
    expect(s.ok && s.plays.filter((p) => p.period === 5).length).toBe(OT_PLAYS);
  });

  it.each([true, false])('playoff regulation: curve, round and note (situation model %s)', async (withModel) => {
    await open(4, true, withModel);
    expect(curvePoints()).toBe(summary.plays.length);
    const panel = screen.getByTestId('live-detail-g');
    expect(panel).toHaveTextContent('Wild Card');
    expect(panel).toHaveTextContent(NOTE);
    expect(panel).not.toHaveTextContent(OT);
  });

  it.each([true, false])('playoff overtime: the curve stops at the end of regulation, and the panel says why (situation model %s)', async (withModel) => {
    await open(5, true, withModel);
    expect(curvePoints()).toBe(summary.plays.length - OT_PLAYS);
    expect(screen.getByTestId('live-detail-g')).toHaveTextContent(OT);
    fireEvent.click(screen.getByRole('tab', { name: 'Key moments' }));
    for (const li of screen.getByTestId('key-swings').querySelectorAll('li')) expect(li.textContent).not.toMatch(/\bOT\b/);
  });

  it('still says why after a playoff overtime final', async () => {
    await open(5, true, true, 'post');
    expect(screen.getByTestId('live-detail-g')).toHaveTextContent(OT);
  });

  it.each([true, false])('regular-season overtime: the whole curve and no playoff text (situation model %s)', async (withModel) => {
    await open(5, false, withModel);
    expect(curvePoints()).toBe(summary.plays.length);
    expect(screen.getByTestId('live-detail-g').textContent).not.toMatch(/playoff|Wild Card|checked on regular-season/i);
  });
});
