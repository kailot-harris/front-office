import { afterEach, describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import fixture from '../fixtures/live/espn_summary_kc_la_final.json';
import { LiveToday, type LiveTrackedGame } from '@/components/live/LiveToday';
import { DETAIL_TABS } from '@/components/live/GameDetail';
import rostersFile from '../../public/data/live_qb_rosters.json';
import { parseLiveQbRosters } from '@/lib/live/qbChange';
import synthetic from '../fixtures/live/wp_model_synthetic.json';
import { parseLiveWpModel, type LiveWpModel } from '@/components/fo-shared/live/wp/nflSituationWp';
import type { AccountabilityGameInput } from '@/lib/live/accountability';

const NOW = new Date('2026-12-06T19:30:00Z'); // 2:30 PM ET, Sunday Dec 6
const games: LiveTrackedGame[] = [
  { game_id: '2026_13_DET_ATL', event_id: '401873098', game_date: '2026-12-06', home_team: 'ATL', away_team: 'DET', predicted_margin: -6.8, predicted_home_win_prob: 0.295 },
  { game_id: '2026_13_GB_NO', event_id: '401873099', game_date: '2026-12-06', home_team: 'NO', away_team: 'GB', predicted_margin: -0.3, predicted_home_win_prob: 0.49 },
  { game_id: '2026_13_DAL_SEA', event_id: '401873100', game_date: '2026-12-07', home_team: 'SEA', away_team: 'DAL', predicted_margin: 7.8, predicted_home_win_prob: 0.731 },
];

function ev(id: string, home: [string, string, string], away: [string, string, string], period: number, clock: number, state: string, name: string, extra: object = {}) {
  return {
    id,
    date: '2026-12-06T18:00Z',
    status: { clock, displayClock: `${Math.floor(clock / 60)}:${String(clock % 60).padStart(2, '0')}`, period, type: { name, state, completed: state === 'post', shortDetail: name } },
    competitions: [{
      competitors: [
        { homeAway: 'home', score: home[1], team: { id: home[2], abbreviation: home[0] } },
        { homeAway: 'away', score: away[1], team: { id: away[2], abbreviation: away[0] } },
      ],
      ...extra,
    }],
  };
}

function mockFetch(scoreboard: unknown, summary: unknown = {}) {
  const fn = vi.fn(async (url: string) => ({ ok: true, status: 200, json: async () => (String(url).includes('/summary') ? summary : scoreboard) }));
  vi.stubGlobal('fetch', fn);
  return fn;
}

/** The followed game's panel state is the URL (?game=); an unmounted view leaves it behind. */
const closePanelUrl = () => window.history.replaceState(null, '', '/');

/** The published roster file with the KC and LA quarterbacks fixed to those in the frozen box score. */
function fixedRosters() {
  const published = parseLiveQbRosters(rostersFile)!;
  const qb = (gsis_id: string, name: string, short: string) => ({ gsis_id, name, short, espn_short: [short] });
  return {
    ...published,
    teams: {
      ...published.teams,
      KC: { starter: 'P.Mahomes', qbs: [qb('00-0033873', 'Patrick Mahomes', 'P.Mahomes'), qb('00-0036945', 'Justin Fields', 'J.Fields')] },
      LA: { starter: 'M.Stafford', qbs: [qb('00-0026498', 'Matthew Stafford', 'M.Stafford')] },
    },
  };
}

afterEach(() => {
  vi.unstubAllGlobals();
  closePanelUrl();
});

describe('LiveToday (NFL)', () => {
  it('renders nothing when no game is today', () => {
    mockFetch({ events: [] });
    const { container } = render(<LiveToday games={[games[2]]} sigma={12.6} now={NOW} />);
    expect(container.innerHTML).toBe('');
  });

  it('reads the feed by ESPN event id and shows live probability, situation and badges for today only', async () => {
    const fetchFn = mockFetch({
      events: [
        ev('401873098', ['ATL', '17', '1'], ['DET', '14', '8'], 4, 120, 'in', 'STATUS_IN_PROGRESS', {
          situation: { down: 2, distance: 6, possession: '8', shortDownDistanceText: '2nd & 6', possessionText: 'ATL 41', isRedZone: false },
        }),
        ev('401873099', ['NO', '20', '18'], ['GB', '27', '9'], 4, 0, 'post', 'STATUS_FINAL'),
      ],
    });
    render(<LiveToday games={games} sigma={12.6} now={NOW} />);
    expect(screen.getByText(/Live today/)).toBeInTheDocument();
    await waitFor(() => expect(screen.getByText(/Clutch time/)).toBeInTheDocument());
    expect(screen.getByText(/Upset watch: ATL now favored/)).toBeInTheDocument();
    expect(screen.getByTestId('live-situation-2026_13_DET_ATL').textContent).toContain('DET 2nd & 6 at ATL 41');
    expect(screen.queryByTestId('live-card-2026_13_DAL_SEA')).toBeNull();
    // A final ESPN has but the published data does not: ESPN's score and the label (front-office#351).
    expect(screen.getByTestId('live-card-2026_13_GB_NO')).toHaveAttribute('data-card-phase', 'final-unpublished');
    expect(screen.getByTestId('live-card-unpublished-2026_13_GB_NO')).toHaveTextContent('Final, not yet in season totals');
    expect(screen.getByTestId('live-card-2026_13_DET_ATL')).toHaveAttribute('data-card-phase', 'live');
    const [url, init] = fetchFn.mock.calls[0] as unknown as [string, RequestInit];
    expect(url).toMatch(/\/football\/nfl\/scoreboard\?dates=\d{8}$/);
    expect(init?.headers).toBeUndefined();
  });

  it('grades a final on screen against the committed pick, never a tie, and leaves published games alone', async () => {
    mockFetch({
      events: [
        ev('401873098', ['ATL', '17', '1'], ['DET', '24', '8'], 4, 0, 'post', 'STATUS_FINAL'),
        ev('401873099', ['NO', '20', '18'], ['GB', '20', '9'], 5, 0, 'post', 'STATUS_FINAL'),
      ],
    });
    const picked: LiveTrackedGame[] = [
      { ...games[0], predicted_winner: 'DET' },
      { ...games[1], predicted_winner: 'GB' },
    ];
    render(<LiveToday games={picked} sigma={12.6} now={NOW} />);
    await waitFor(() => expect(screen.getByTestId('live-card-grade-2026_13_DET_ATL')).toHaveTextContent('Pick correct (picked DET)'));
    expect(screen.queryByTestId('live-card-grade-2026_13_GB_NO')).toBeNull();
    expect(screen.getByTestId('live-card-unpublished-2026_13_GB_NO')).toBeInTheDocument();
  });

  it('keeps the published card once the committed data has the result', async () => {
    mockFetch({ events: [ev('401873098', ['ATL', '17', '1'], ['DET', '24', '8'], 4, 0, 'post', 'STATUS_FINAL')] });
    render(<LiveToday games={[{ ...games[0], predicted_winner: 'DET', is_completed: true }]} sigma={12.6} now={NOW} />);
    await waitFor(() => expect(screen.getByTestId('live-card-2026_13_DET_ATL')).toHaveAttribute('data-card-phase', 'published'));
    expect(screen.queryByTestId('live-card-unpublished-2026_13_DET_ATL')).toBeNull();
  });

  it('says live data is unavailable when a tracked game fails the schema', async () => {
    mockFetch({ events: [{ id: '401873098', status: { period: 'x' } }] });
    render(<LiveToday games={[games[0]]} sigma={12.6} now={NOW} />);
    await waitFor(() => expect(screen.getByText(/Live data unavailable/)).toBeInTheDocument());
  });

  it('opens the five game-detail tabs and renders each from a real summary', async () => {
    // The fixture is a real finished game (KC 17 @ LAR 10); the card here is just the vehicle.
    const kcLa: LiveTrackedGame = { game_id: '2026_13_KC_LA', event_id: '401873096', game_date: '2026-12-06', home_team: 'LA', away_team: 'KC', predicted_margin: 4.2, predicted_home_win_prob: 0.631 };
    mockFetch({ events: [ev('401873096', ['LAR', '10', '14'], ['KC', '17', '12'], 4, 0, 'post', 'STATUS_FINAL')] }, fixture);
    render(<LiveToday games={[kcLa]} sigma={12.6} now={NOW} />);
    fireEvent.click(await screen.findByRole('button', { name: /Follow this game/ }));
    const tabs = screen.getAllByRole('tab');
    expect(tabs.map((t) => t.textContent)).toEqual(DETAIL_TABS.map((t) => t.label));
    expect(tabs.map((t) => t.textContent)).toEqual(['Game flow', 'Box score', 'Team stats', 'Drives', 'Key moments', 'Hot & cold']);
    expect(tabs[0]).toHaveAttribute('aria-selected', 'true');
    await waitFor(() => expect(screen.getByTestId('recent-plays').querySelectorAll('li').length).toBeGreaterThan(0));

    fireEvent.click(screen.getByRole('tab', { name: 'Box score' }));
    const kc = screen.getByTestId('box-KC');
    expect(within(kc).getByTestId('box-KC-passing')).toBeInTheDocument();
    // Away team first.
    expect(kc.compareDocumentPosition(screen.getByTestId('box-LAR')) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();

    fireEvent.click(screen.getByRole('tab', { name: 'Team stats' }));
    expect(within(screen.getByTestId('team-stats')).getByText('Total yards')).toBeInTheDocument();

    fireEvent.click(screen.getByRole('tab', { name: 'Drives' }));
    expect(screen.getByTestId('drives').querySelectorAll('tbody tr').length).toBe(18);

    fireEvent.click(screen.getByRole('tab', { name: 'Key moments' }));
    expect(screen.getByText(/Lead changes:/)).toBeInTheDocument();
    expect(screen.getByTestId('key-swings').querySelectorAll('li').length).toBeGreaterThan(0);
  });

  it('says the box score is not ready when the summary has drives but no box', async () => {
    mockFetch(
      { events: [ev('401873098', ['ATL', '0', '1'], ['DET', '7', '8'], 1, 600, 'in', 'STATUS_IN_PROGRESS')] },
      { drives: { previous: (fixture as { drives: { previous: unknown[] } }).drives.previous.slice(0, 2) } },
    );
    render(<LiveToday games={[games[0]]} sigma={12.6} now={NOW} />);
    fireEvent.click(await screen.findByRole('button', { name: /Follow this game/ }));
    await waitFor(() => expect(screen.queryByText(/Loading play-by-play/)).toBeNull());
    fireEvent.click(screen.getByRole('tab', { name: 'Box score' }));
    expect(screen.getByText('Box score not available yet.')).toBeInTheDocument();
  });
});

describe('LiveToday with the situation-aware model (NFL_analytics#281)', () => {
  const load = (patch: object = {}): LiveWpModel => {
    const r = parseLiveWpModel({ ...synthetic.model, ...patch });
    if (!r.ok) throw new Error(r.error);
    return r.model;
  };
  const logistic = (z: number) => 1 / (1 + Math.exp(-z));
  // ATL (home, id 1) 17, DET 14; Q4 14:24 left is 864 s -> frac_left 0.24, lead_scaled 3/0.5 = 6.
  // ATL ball at DET 40 (yardline_100 40), 1st & 10. EP from the synthetic table, down 1, ydstogo 10
  // (row [5, -3]), yardline weight 39/98: 5*59/98 - 3*39/98 = 178/98. Pre-game margin -6.8 passes the kickoff gate.
  const situation = { down: 1, distance: 10, possession: '1', shortDownDistanceText: '1st & 10', possessionText: 'DET 40', isRedZone: false };
  const zNoTimeouts = 0.1 + 0.05 * 6 + 0.2 * 1 + 0.1 * (178 / 98) + 0.08 * (-6.8 * 0.24);
  const zFull = zNoTimeouts + 0.15 * (2 - 1);
  const scoreboard = (sit: object) => ({ events: [ev('401873098', ['ATL', '17', '1'], ['DET', '14', '8'], 4, 864, 'in', 'STATUS_IN_PROGRESS', { situation: sit })] });
  const pctOf = (p: number) => `${Math.round(p * 100)}%`;
  const OLD_BADGE = 'Beta: in-game injuries not counted';
  const NEW_WORDS = /score, possession and clock/;

  it('shows the situation-aware number and the new wording with a shipped model', async () => {
    mockFetch(scoreboard({ ...situation, homeTimeouts: 2, awayTimeouts: 1 }));
    render(<LiveToday games={[games[0]]} sigma={12.6} wpModel={load()} now={NOW} />);
    await screen.findByLabelText(`ATL win probability ${pctOf(logistic(zFull))}`);
    expect(screen.getByText('Beta: situation-aware; in-game injuries not counted')).toBeInTheDocument();
    expect(screen.getByTestId('live-wp-caption').textContent).toMatch(NEW_WORDS);
  });

  it('uses the no_timeouts variant when the feed has no timeouts', async () => {
    expect(pctOf(logistic(zNoTimeouts))).not.toBe(pctOf(logistic(zFull)));
    mockFetch(scoreboard({ ...situation, homeTimeouts: 2 }));
    render(<LiveToday games={[games[0]]} sigma={12.6} wpModel={load()} now={NOW} />);
    await screen.findByLabelText(`ATL win probability ${pctOf(logistic(zNoTimeouts))}`);
  });

  it("keeps today's number and wording with a not-shipped model or none", async () => {
    // Today's formula: Phi((3 - 6.8*0.24) / (12.6*sqrt(0.24))) is about 59%, distinct from both model numbers.
    for (const wpModel of [load({ status: 'not_shipped' }), null, undefined]) {
      mockFetch(scoreboard({ ...situation, homeTimeouts: 2, awayTimeouts: 1 }));
      const { unmount } = render(<LiveToday games={[games[0]]} sigma={12.6} wpModel={wpModel} now={NOW} />);
      await screen.findByLabelText('ATL win probability 59%');
      expect(screen.getByText(OLD_BADGE)).toBeInTheDocument();
      expect(screen.getByTestId('live-wp-caption').textContent).toMatch(/update with the score and clock/);
      expect(screen.getByTestId('live-wp-caption').textContent).not.toMatch(NEW_WORDS);
      unmount();
    }
  });

  it("falls back to today's number for a poll without down and distance", async () => {
    mockFetch(scoreboard({ possession: '1', possessionText: 'DET 40' }));
    render(<LiveToday games={[games[0]]} sigma={12.6} wpModel={load()} now={NOW} />);
    await screen.findByLabelText('ATL win probability 59%');
  });

  it('passes the model to the followed game, whose curve and key moments then use it', async () => {
    const kcLa: LiveTrackedGame = { game_id: '2026_13_KC_LA', event_id: '401873096', game_date: '2026-12-06', home_team: 'LA', away_team: 'KC', predicted_margin: 4.2, predicted_home_win_prob: 0.631 };
    mockFetch({ events: [ev('401873096', ['LAR', '10', '14'], ['KC', '17', '12'], 4, 0, 'post', 'STATUS_FINAL')] }, fixture);
    render(<LiveToday games={[kcLa]} sigma={12.6} wpModel={load()} now={NOW} />);
    fireEvent.click(await screen.findByRole('button', { name: /Follow this game/ }));
    await waitFor(() => expect(screen.getByTestId('recent-plays').querySelectorAll('li').length).toBeGreaterThan(0));
    expect(screen.getByTestId('flow-curve-note').textContent).toMatch(/down, distance, field position and possession at each snap/);
    fireEvent.click(screen.getByRole('tab', { name: 'Key moments' }));
    expect(screen.getByText('Defensive plays')).toBeInTheDocument();
  });

  it('shows a QB-change badge in the followed game only when a backup has taken over', async () => {
    const kcLa: LiveTrackedGame = { game_id: '2026_13_KC_LA', event_id: '401873096', game_date: '2026-12-06', home_team: 'LA', away_team: 'KC', predicted_margin: 4.2, predicted_home_win_prob: 0.631 };
    expect(parseLiveQbRosters(rostersFile)).not.toBeNull();
    const real = fixedRosters();
    // Mahomes and Stafford are the listed starters, so no change.
    mockFetch({ events: [ev('401873096', ['LAR', '10', '14'], ['KC', '17', '12'], 4, 0, 'post', 'STATUS_FINAL')] }, fixture);
    const { unmount } = render(<LiveToday games={[kcLa]} sigma={12.6} now={NOW} qbRosters={real} />);
    fireEvent.click(await screen.findByRole('button', { name: /Follow this game/ }));
    await waitFor(() => expect(screen.getByTestId('recent-plays').querySelectorAll('li').length).toBeGreaterThan(0));
    expect(screen.queryByTestId('qb-change-KC')).toBeNull();
    expect(screen.queryByTestId('qb-change-LA')).toBeNull();
    unmount();
    closePanelUrl();

    // Same plays, but a roster that names another KC quarterback as the starter: Mahomes' passes read as a backup taking over.
    const swapped = { ...real, teams: { ...real.teams, KC: { ...real.teams.KC, starter: 'J.Fields' } } };
    mockFetch({ events: [ev('401873096', ['LAR', '10', '14'], ['KC', '17', '12'], 4, 0, 'post', 'STATUS_FINAL')] }, fixture);
    render(<LiveToday games={[kcLa]} sigma={12.6} now={NOW} qbRosters={swapped} />);
    fireEvent.click(await screen.findByRole('button', { name: /Follow this game/ }));
    await waitFor(() => expect(screen.getByTestId('qb-change-KC').textContent).toBe('KC QB change: Patrick Mahomes in for Justin Fields'));
    expect(screen.queryByTestId('qb-change-LA')).toBeNull();
  });

  it('applies the fitted QB-change shift to the followed game when the roster file ships one', async () => {
    const kcLa: LiveTrackedGame = { game_id: '2026_13_KC_LA', event_id: '401873096', game_date: '2026-12-06', home_team: 'LA', away_team: 'KC', predicted_margin: 4.2, predicted_home_win_prob: 0.631 };
    const real = fixedRosters();
    const inPlay = () => ({ events: [ev('401873096', ['LAR', '10', '14'], ['KC', '10', '12'], 3, 600, 'in', 'STATUS_IN_PROGRESS')] });
    const homePct = () => Number(/LA (\d+)%/.exec(screen.getByTestId('live-card-2026_13_KC_LA').textContent ?? '')![1]);
    const follow = async (rosters: typeof real) => {
      mockFetch(inPlay(), fixture);
      const view = render(<LiveToday games={[kcLa]} sigma={12.6} now={NOW} qbRosters={rosters} />);
      fireEvent.click(await screen.findByRole('button', { name: /Follow this game/ }));
      await waitFor(() => expect(screen.getByTestId('recent-plays').querySelectorAll('li').length).toBeGreaterThan(0));
      return view;
    };
    // KC's listed starter is someone else, so Mahomes' passes read as a backup taking over (KC is away).
    const swapped = (pts: number, status: 'shipped' | 'not_shipped') => ({
      ...real, status, qb_change: { ...real.qb_change, margin_shift_pts: pts }, teams: { ...real.teams, KC: { ...real.teams.KC, starter: 'J.Fields' } },
    });

    // No change detected: no note, the unshifted number.
    let view = await follow(real);
    const base = homePct();
    expect(screen.queryByTestId('qb-shift-2026_13_KC_LA')).toBeNull();
    view.unmount();
    closePanelUrl();

    // A large synthetic shift makes the move visible: an away change raises the home margin by the shift.
    view = await follow(swapped(7, 'shipped'));
    await waitFor(() => expect(screen.getByTestId('qb-shift-2026_13_KC_LA').textContent).toContain('KC'));
    expect(homePct()).toBeGreaterThan(base);
    expect(screen.getByTestId('live-wp-caption').textContent).toContain('backup quarterback takes over');
    view.unmount();
    closePanelUrl();

    // Not shipped: the badge still shows, the number does not move.
    view = await follow(swapped(7, 'not_shipped'));
    await waitFor(() => expect(screen.getByTestId('qb-change-KC')).toBeTruthy());
    expect(screen.queryByTestId('qb-shift-2026_13_KC_LA')).toBeNull();
    expect(homePct()).toBe(base);
    view.unmount();
  });

  // #306: the accountability bar. It is fed by live_accountability.json, which only ever
  // holds logged pre-game forecasts, and renders above the cards whenever anything is graded.
  it('shows the model record, Brier score and biggest upset, and hides the bar with nothing graded', async () => {
    mockFetch({ events: [ev('401873098', ['ATL', '17', '1'], ['DET', '14', '8'], 4, 120, 'in', 'STATUS_IN_PROGRESS')] });
    const graded = (over: Partial<AccountabilityGameInput>): AccountabilityGameInput => ({
      game_id: '2026_11_KC_BUF', game_date: '2026-11-23', home_team: 'BUF', away_team: 'KC', is_completed: true,
      projection_basis: 'logged_pregame', predicted_winner: 'BUF', home_win_prob: 0.6,
      actual_winner: 'BUF', correct: true, ...over,
    });
    const rows = [
      graded({ game_id: '2026_11_KC_BUF' }),
      graded({ game_id: '2026_11_NYJ_MIA', home_team: 'MIA', away_team: 'NYJ', home_win_prob: 0.8, predicted_winner: 'MIA', actual_winner: 'NYJ', correct: false }),
      // A back-test row must never be counted, even if one reaches the browser.
      graded({ game_id: '2026_11_LV_DEN', projection_basis: 'backtest_preweek' }),
    ];
    const view = render(<LiveToday games={[games[0]]} sigma={12.6} accountabilityGames={rows} accountabilityStartDate="2026-11-16" now={NOW} />);
    const bar = await screen.findByTestId('live-accountability-bar');
    expect(bar.textContent).toContain('logged since 2026-11-16');
    expect(bar.textContent).toContain('1/2');     // the back-test row is not graded
    expect(bar.textContent).toContain('(50.0%)');
    expect(bar.textContent).toContain('Brier 0.400');
    expect(bar.textContent).toContain('Upsets 1');
    expect(bar.textContent).toContain('NYJ over MIA at 20%');
    view.unmount();

    render(<LiveToday games={[games[0]]} sigma={12.6} now={NOW} />);
    await waitFor(() => expect(screen.getByTestId('live-card-2026_13_DET_ATL')).toBeTruthy());
    expect(screen.queryByTestId('live-accountability-bar')).toBeNull();
  });
});
