/**
 * The live game view in the shared detail panel on /matchups (front-office#283, spec
 * decision 6): the Live today tile, a ?live= deep link and a ?game= deep link all open the
 * one panel; a game that has kicked off shows the six live tabs there, a game that has not
 * keeps the archived tabs; nothing renders the live view inline; team names link to the
 * team pages without nesting a link in a button (front-office#286).
 *
 * The play-by-play is the real KC @ LAR summary; the scoreboard is built per test.
 */
import React from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import fixture from '../fixtures/live/espn_summary_kc_la_final.json';
import seasonFile from '../../public/data/live_season_lines.json';
import { LiveToday, type LiveTrackedGame } from '@/components/live/LiveToday';
import { DETAIL_TABS } from '@/components/live/GameDetail';
import { MatchupsDetailProvider, normaliseLiveParam } from '@/components/live/LivePanelContext';
import { MatchupsClient } from '@/components/MatchupsClient';
import { seasonLinesFromExport } from '@/lib/live/hotCold';
import type { MatchupGame, MatchupsDataset } from '@/lib/types';

vi.mock('next/navigation', () => ({
  usePathname: () => '/matchups',
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: () => new URLSearchParams(typeof window !== 'undefined' ? window.location.search : ''),
}));

const NOW = new Date('2026-12-06T19:30:00Z');
const GAME_ID = '2026_13_KC_LA';
const EVENT_ID = '401873096';
const OTHER_ID = '2026_13_DET_ATL';
const OTHER_EVENT = '401873098';

function matchup(over: Partial<MatchupGame>): MatchupGame {
  return {
    game_id: GAME_ID, season: 2026, week: 13, gameday: '2026-12-06', weekday: 'Sunday', gametime: '16:25',
    home_team: 'LA', home_team_name: 'Los Angeles Rams', away_team: 'KC', away_team_name: 'Kansas City Chiefs',
    home_power_rating: 1, away_power_rating: 2, has_projection: true, projected_margin: 4.2, home_win_prob: 0.631, away_win_prob: 0.369,
    home_rest_days: 7, away_rest_days: 7, rest_diff: 0, home_travel_miles: 0, away_travel_miles: 1400,
    is_completed: false, has_box_score: false, has_game_detail: false, home_score: null, away_score: null,
    actual_winner: null, prediction_correct: null,
    ...over,
  } as MatchupGame;
}

const MATCHUPS = [
  matchup({}),
  matchup({ game_id: OTHER_ID, home_team: 'ATL', home_team_name: 'Atlanta Falcons', away_team: 'DET', away_team_name: 'Detroit Lions', projected_margin: -6.8, home_win_prob: 0.295, away_win_prob: 0.705 }),
];
const DATASET: MatchupsDataset = { generated_at: '2026-12-06T00:00:00Z', active_week: 13, available_weeks: [13], total_games: 2, matchups: MATCHUPS };
const TRACKED: LiveTrackedGame[] = [
  { game_id: GAME_ID, event_id: EVENT_ID, game_date: '2026-12-06', home_team: 'LA', away_team: 'KC', predicted_margin: 4.2, predicted_home_win_prob: 0.631 },
  { game_id: OTHER_ID, event_id: OTHER_EVENT, game_date: '2026-12-06', home_team: 'ATL', away_team: 'DET', predicted_margin: -6.8, predicted_home_win_prob: 0.295 },
];
const SEASON = seasonLinesFromExport(seasonFile);

function ev(id: string, home: [string, string, string], away: [string, string, string], state: 'pre' | 'in' | 'post') {
  return {
    id,
    date: '2026-12-06T21:25Z',
    status: { clock: 600, displayClock: '10:00', period: state === 'pre' ? 0 : 3, type: { name: state === 'in' ? 'STATUS_IN_PROGRESS' : state === 'post' ? 'STATUS_FINAL' : 'STATUS_SCHEDULED', state, completed: state === 'post', shortDetail: state } },
    competitions: [{
      competitors: [
        { homeAway: 'home', score: home[1], team: { id: home[2], abbreviation: home[0] } },
        { homeAway: 'away', score: away[1], team: { id: away[2], abbreviation: away[0] } },
      ],
    }],
  };
}

/** KC @ LAR in progress; DET @ ATL not started. Summary: the real KC @ LAR play-by-play. Archived game files: not found. */
function mockFeeds(kcState: 'pre' | 'in' | 'post' = 'in') {
  const scoreboard = { events: [ev(EVENT_ID, ['LAR', '10', '14'], ['KC', '10', '12'], kcState), ev(OTHER_EVENT, ['ATL', '0', '1'], ['DET', '0', '8'], 'pre')] };
  const fn = vi.fn(async (input: RequestInfo | URL) => {
    const url = String(input);
    if (url.includes('/summary')) return { ok: true, status: 200, json: async () => fixture };
    if (url.includes('/scoreboard')) return { ok: true, status: 200, json: async () => scoreboard };
    return { ok: false, status: 404, json: async () => ({}) };
  });
  vi.stubGlobal('fetch', fn);
  return fn;
}

/** The /matchups composition: one provider around Live today and the matchups grid. */
function renderPage() {
  return render(
    <MatchupsDetailProvider>
      <LiveToday games={TRACKED} sigma={12.6} now={NOW} seasonLines={SEASON} />
      <MatchupsClient dataset={DATASET} />
    </MatchupsDetailProvider>,
  );
}

const setUrl = (search: string) => window.history.replaceState(null, '', `/matchups/${search}`);
const query = (k: string) => new URLSearchParams(window.location.search).get(k);
const panel = () => screen.getByTestId('detail-panel');

afterEach(() => {
  vi.unstubAllGlobals();
  setUrl('');
});

describe('live game in the shared detail panel (front-office#283)', () => {
  it('the Live today tile opens the panel with the six live tabs, and nothing renders inline', async () => {
    mockFeeds('in');
    setUrl('');
    renderPage();
    fireEvent.click(await screen.findByRole('button', { name: /Follow this game/ }));

    await waitFor(() => expect(panel()).toHaveAttribute('data-detail-id', GAME_ID));
    expect(query('game')).toBe(GAME_ID);
    const p = panel();
    const tabs = within(p).getAllByRole('tab');
    expect(tabs.map((t) => t.textContent)).toEqual(DETAIL_TABS.map((t) => t.label));
    expect(within(p).getByTestId(`live-detail-${GAME_ID}`)).toHaveAttribute('data-variant', 'panel');
    // The only live view on the page is the one in the panel.
    expect(document.querySelectorAll('[data-testid^="live-detail-"]')).toHaveLength(1);
    // The archived tabs are not shown for a live game.
    expect(within(p).queryByRole('tab', { name: /Model Attribution/ })).toBeNull();

    await waitFor(() => expect(within(p).getByTestId('recent-plays').querySelectorAll('li').length).toBeGreaterThan(0));
    fireEvent.click(within(p).getByRole('tab', { name: 'Hot & cold' }));
    expect(within(p).getByTestId('hotcold-KC')).toBeInTheDocument();
    expect(within(p).getByTestId('hotcold-LA')).toBeInTheDocument();
  });

  it('a ?live=<id> deep link opens the panel for that game, live view included, as ?game=<id>', async () => {
    mockFeeds('in');
    setUrl(`?live=${GAME_ID}`);
    renderPage();
    await waitFor(() => expect(panel()).toHaveAttribute('data-detail-id', GAME_ID));
    expect(query('game')).toBe(GAME_ID);
    expect(query('live')).toBeNull();
    await waitFor(() => expect(within(panel()).getByTestId(`live-detail-${GAME_ID}`)).toBeInTheDocument());

    // Closing clears the query.
    fireEvent.click(screen.getByTestId('detail-panel-close'));
    await waitFor(() => expect(screen.queryByTestId('detail-panel')).toBeNull());
    expect(query('game')).toBeNull();
    expect(query('live')).toBeNull();
  });

  it('the live wall link (?game=<id>&live=<id>) opens one panel, with no inline view', async () => {
    mockFeeds('in');
    setUrl(`?game=${GAME_ID}&live=${GAME_ID}`);
    renderPage();
    await waitFor(() => expect(within(panel()).getByTestId(`live-detail-${GAME_ID}`)).toBeInTheDocument());
    expect(query('live')).toBeNull();
    expect(screen.getAllByTestId('detail-panel')).toHaveLength(1);
    expect(document.querySelectorAll('[data-testid^="live-detail-"]')).toHaveLength(1);
  });

  it('a game that has not kicked off keeps the archived tabs', async () => {
    mockFeeds('in');
    setUrl(`?game=${OTHER_ID}`);
    renderPage();
    await waitFor(() => expect(panel()).toHaveAttribute('data-detail-id', OTHER_ID));
    // Wait for the scoreboard to land, then check the panel did not switch.
    await waitFor(() => expect(screen.getByTestId(`live-card-${GAME_ID}`).textContent).toMatch(/Live win probability/));
    expect(within(panel()).getByRole('tab', { name: /Model Attribution/ })).toBeInTheDocument();
    expect(within(panel()).queryByRole('tab', { name: 'Hot & cold' })).toBeNull();
    expect(screen.getByTestId('game-panel')).not.toHaveAttribute('data-live');
  });

  it('a game finished today still shows its live tabs, as the inline view did', async () => {
    mockFeeds('post');
    setUrl(`?game=${GAME_ID}`);
    renderPage();
    await waitFor(() => expect(within(panel()).getByTestId(`live-detail-${GAME_ID}`)).toBeInTheDocument());
    expect(within(panel()).getAllByRole('tab').map((t) => t.textContent)).toEqual(DETAIL_TABS.map((t) => t.label));
  });

  it('team names in the live view and the Live today cards link to team pages, never inside a button or link', async () => {
    mockFeeds('in');
    setUrl(`?game=${GAME_ID}`);
    const { container } = renderPage();
    await waitFor(() => expect(within(panel()).getByTestId(`live-detail-${GAME_ID}`)).toBeInTheDocument());
    const p = panel();
    const head = within(p).getByTestId(`live-detail-${GAME_ID}`).querySelectorAll('a[data-team-link]');
    expect(Array.from(head).map((a) => a.getAttribute('href'))).toEqual(expect.arrayContaining(['/teams/KC', '/teams/LA']));
    const card = screen.getByTestId(`live-card-${GAME_ID}`);
    expect(Array.from(card.querySelectorAll('a[data-team-link]')).map((a) => a.getAttribute('data-team-link'))).toEqual(['KC', 'LA']);

    await waitFor(() => expect(within(p).getByTestId('recent-plays').querySelectorAll('li').length).toBeGreaterThan(0));
    for (const name of ['Box score', 'Team stats', 'Drives', 'Key moments', 'Hot & cold']) {
      fireEvent.click(within(p).getByRole('tab', { name }));
      expect(p.querySelectorAll('a[data-team-link]').length).toBeGreaterThan(0);
    }
    expect(container.ownerDocument.querySelectorAll('button a, a a, button [data-team-link], a [data-team-link]')).toHaveLength(0);
  });
});

describe('normaliseLiveParam', () => {
  afterEach(() => setUrl(''));

  it('turns ?live=<id> into ?game=<id>, keeps other params, and lets an existing ?game= win', () => {
    setUrl('?live=a&season=2026');
    expect(normaliseLiveParam()).toBe('a');
    expect(window.location.search).toBe('?season=2026&game=a');
    setUrl('?game=b&live=a');
    normaliseLiveParam();
    expect(window.location.search).toBe('?game=b');
    setUrl('?season=2026');
    expect(normaliseLiveParam()).toBeNull();
    expect(window.location.search).toBe('?season=2026');
  });
});
