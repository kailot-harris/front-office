/**
 * Game panel beside the rotation map (NBA_analytics#294, Part 2), on real
 * files: CHI and ATL rotation maps, the published detail file for game
 * 401909299 (ATL at CHI, 2026-11-13, OT) and the game_flow fixture from #339
 * (the committed detail file predates game_flow, so tests merge the two).
 * Covers opening/closing, ?game=&tab= URL state with the basePath kept, the
 * five tabs, the game flow chart from each team's side, the linked timeline in
 * both directions, box-score player highlight, and the failed-fetch state.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { clearFlowArchiveCache } from '@/components/rotations/RotationGamePanel';
import { RotationGameArea } from '@/components/rotations/RotationGameArea';
import { BASE_PATH } from '@/lib/basePath';
import type { RotationMapFile } from '@/lib/types';
import type { GameDetailEnvelope, GameFlowPayload } from '@/lib/gameDetailTypes';
import chiMapJson from '../fixtures/rotations/chi_map.json';
import atlMapJson from '../fixtures/rotations/atl_map.json';
import detailJson from '../fixtures/rotations/game_detail_401909299.json';
import archiveJson from '../../public/data/flow/401909299.json';
import flowJson from '../fixtures/game_flow_401909299.json';

const { mockUseSearchParams } = vi.hoisted(() => ({
  mockUseSearchParams: vi.fn(() => new URLSearchParams()),
}));

vi.mock('next/navigation', () => ({
  usePathname: () => '/rotations/chi',
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: mockUseSearchParams,
}));

const GAME = '401909299';
const chiMap = chiMapJson as RotationMapFile;
const atlMap = atlMapJson as RotationMapFile;
const withFlow = (flow: GameFlowPayload | null): GameDetailEnvelope => {
  const env = detailJson as unknown as GameDetailEnvelope;
  return { ...env, data: { ...env.data, game_flow: flow } };
};
const FLOW = flowJson as GameFlowPayload;

/** The detail file answers games/<id>.json; flow/<id>.json answers with `archive` (default: 404, no archive). */
function mockFetch(body: unknown, ok = true, status = 200, archive?: { ok: boolean; status: number; body?: unknown } | 'reject') {
  const fn = vi.fn<typeof fetch>().mockImplementation(async (input) => {
    if (String(input).includes('/data/flow/')) {
      if (archive === 'reject') throw new Error('network down');
      const a = archive ?? { ok: false, status: 404 };
      return { ok: a.ok, status: a.status, json: async () => a.body } as Response;
    }
    return { ok, status, json: async () => body } as Response;
  });
  vi.stubGlobal('fetch', fn);
  return fn;
}

const picker = () => screen.getByLabelText('Show');
const panel = () => screen.getByTestId('rotation-game-panel');
const markedMapCells = () =>
  Array.from(screen.getByTestId('rotation-map-table').querySelectorAll('tbody td[data-marker="true"]'));

describe('RotationGameArea', () => {
  let replace: ReturnType<typeof vi.spyOn>;
  beforeEach(() => {
    clearFlowArchiveCache();
    mockUseSearchParams.mockReturnValue(new URLSearchParams());
    window.history.replaceState(null, '', '/front-office/nba/rotations/chi?stat=net_rating#top');
    replace = vi.spyOn(window.history, 'replaceState');
  });
  afterEach(() => {
    replace.mockRestore();
    vi.unstubAllGlobals();
    window.history.replaceState(null, '', '/');
  });

  it('opens the panel beside the map when a game is chosen, writes ?game=&tab= keeping basePath, params and hash, and closes on the season view', async () => {
    const fetchMock = mockFetch(withFlow(FLOW));
    const user = userEvent.setup();
    render(<RotationGameArea map={chiMap} />);
    expect(screen.queryByTestId('rotation-game-panel')).toBeNull();
    expect(fetchMock).not.toHaveBeenCalled();

    await user.selectOptions(picker(), GAME);
    expect(panel()).toBeInTheDocument();
    const area = screen.getByTestId('rotation-game-area');
    expect(area).toHaveAttribute('data-panel', 'open');
    // Stacked by default (narrow), side by side from the lg breakpoint.
    expect(area.className).toContain('flex-col');
    expect(area.className).toContain('lg:flex-row');
    expect(replace).toHaveBeenLastCalledWith(
      null,
      '',
      `/front-office/nba/rotations/chi?stat=net_rating&game=${GAME}&tab=flow#top`,
    );
    await screen.findByTestId('game-flow-chart');
    // Only the chosen game's two files are fetched: its detail file and its flow archive.
    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(fetchMock).toHaveBeenCalledWith(`${BASE_PATH}/data/games/${GAME}.json`);
    expect(fetchMock).toHaveBeenCalledWith(`${BASE_PATH}/data/flow/${GAME}.json`);

    await user.selectOptions(picker(), 'season');
    expect(screen.queryByTestId('rotation-game-panel')).toBeNull();
    expect(screen.getByTestId('rotation-game-area')).toHaveAttribute('data-panel', 'closed');
    expect(replace).toHaveBeenLastCalledWith(null, '', '/front-office/nba/rotations/chi?stat=net_rating#top');
  });

  it('restores game and tab from the URL, with season view for an unknown game and flow for a bad tab', async () => {
    mockFetch(withFlow(FLOW));
    mockUseSearchParams.mockReturnValue(new URLSearchParams(`game=${GAME}&tab=box`));
    const { unmount } = render(<RotationGameArea map={chiMap} />);
    expect(picker()).toHaveValue(GAME);
    expect(screen.getByRole('tab', { name: 'Box score' })).toHaveAttribute('aria-selected', 'true');
    unmount();

    mockUseSearchParams.mockReturnValue(new URLSearchParams(`game=${GAME}&tab=bogus`));
    const second = render(<RotationGameArea map={chiMap} />);
    expect(screen.getByRole('tab', { name: 'Game flow' })).toHaveAttribute('aria-selected', 'true');
    second.unmount();

    mockUseSearchParams.mockReturnValue(new URLSearchParams('game=999&tab=box'));
    render(<RotationGameArea map={chiMap} />);
    expect(picker()).toHaveValue('season');
    expect(screen.queryByTestId('rotation-game-panel')).toBeNull();
  });

  it('has five tabs in the ARIA tabs pattern, Game flow by default, with arrow-key navigation and shared sections', async () => {
    mockFetch(withFlow(FLOW));
    const user = userEvent.setup();
    render(<RotationGameArea map={chiMap} />);
    await user.selectOptions(picker(), GAME);
    const tabs = within(panel()).getAllByRole('tab');
    expect(tabs.map((t) => t.textContent)).toEqual(['Game flow', 'Box score', 'Efficiency', 'Context', 'Model']);
    expect(tabs[0]).toHaveAttribute('aria-selected', 'true');
    expect(tabs[0]).toHaveAttribute('tabindex', '0');
    expect(tabs[1]).toHaveAttribute('tabindex', '-1');
    const tabpanel = within(panel()).getByRole('tabpanel');
    expect(tabpanel).toHaveAttribute('aria-labelledby', tabs[0].id);
    await screen.findByTestId('game-flow-chart');

    tabs[0].focus();
    await user.keyboard('{ArrowRight}');
    expect(screen.getByRole('tab', { name: 'Box score' })).toHaveAttribute('aria-selected', 'true');
    expect(screen.getByRole('tab', { name: 'Box score' })).toHaveFocus();
    expect(replace).toHaveBeenLastCalledWith(null, '', expect.stringContaining('tab=box'));

    await user.click(screen.getByRole('tab', { name: 'Efficiency' }));
    expect(within(panel()).getByText(/Efficiency & Four Factors/)).toBeInTheDocument();
    await user.click(screen.getByRole('tab', { name: 'Context' }));
    expect(within(panel()).getByText(/Play-Style & Context Splits/)).toBeInTheDocument();
    await user.click(screen.getByRole('tab', { name: 'Model' }));
    expect(within(panel()).getAllByText(/Primary Ensemble/i).length).toBeGreaterThan(0);
  });

  it("draws the game flow from CHI's side (home) with the summary and linescore", async () => {
    mockFetch(withFlow(FLOW));
    const user = userEvent.setup();
    render(<RotationGameArea map={chiMap} />);
    await user.selectOptions(picker(), GAME);
    const chart = await screen.findByTestId('game-flow-chart');
    expect(chart).toHaveTextContent('CHI lead');
    expect(chart).toHaveTextContent('ATL lead');
    expect(within(chart).getByTestId('game-flow-zero')).toBeInTheDocument();
    expect(within(chart).getAllByTestId('game-flow-period').map((g) => g.textContent)).toEqual(['Q1', 'Q2', 'Q3', 'Q4', 'OT1']);
    // Final point: CHI +8 at 3172.6 s, then held to the end of OT1 (3180 s, x = 592).
    expect(within(chart).getByTestId('game-flow-line').getAttribute('d')).toMatch(/H592\.0$/);
    const summary = screen.getByTestId('game-flow-summary');
    expect(summary).toHaveTextContent('Largest CHI lead: 18');
    expect(summary).toHaveTextContent('Largest ATL lead: 2');
    expect(summary).toHaveTextContent('Lead changes: 5');
    expect(summary).toHaveTextContent('Times tied: 8');
    const rows = within(screen.getByTestId('game-flow-linescore')).getAllByRole('row');
    expect(rows[1]).toHaveTextContent(/CHI\s*3327242615125/);
    expect(rows[2]).toHaveTextContent(/ATL\s*242930277117/);
    expect(screen.getByTestId('rotation-game-panel-score')).toHaveTextContent('Final: CHI 125, ATL 117');
  });

  it("draws the same game from ATL's side (away): margins flip", async () => {
    mockFetch(withFlow(FLOW));
    const user = userEvent.setup();
    render(<RotationGameArea map={atlMap} />);
    await user.selectOptions(picker(), GAME);
    const chart = await screen.findByTestId('game-flow-chart');
    expect(screen.getByTestId('game-flow-summary')).toHaveTextContent('Largest ATL lead: 2');
    expect(screen.getByTestId('game-flow-summary')).toHaveTextContent('Largest CHI lead: 18');
    chart.focus();
    fireEvent.keyDown(chart, { key: 'ArrowRight' });
    fireEvent.keyDown(chart, { key: 'ArrowRight' });
    fireEvent.keyDown(chart, { key: 'ArrowRight' });
    fireEvent.keyDown(chart, { key: 'ArrowRight' });
    fireEvent.keyDown(chart, { key: 'ArrowRight' });
    expect(screen.getByTestId('game-flow-live')).toHaveTextContent('Q1 7:00 left: ATL 9, CHI 14 (ATL -5)');
  });

  it('shows the not-available note for a null game_flow, turns the link off, and keeps the other tabs working', async () => {
    mockFetch(withFlow(null));
    const user = userEvent.setup();
    render(<RotationGameArea map={chiMap} />);
    await user.selectOptions(picker(), GAME);
    expect(await screen.findByTestId('game-flow-unavailable')).toHaveTextContent("Game flow isn't available for this game");
    const cell = screen.getByTestId('rotation-map-table').querySelector('tbody td[data-minute="5"]')!;
    fireEvent.mouseEnter(cell);
    expect(markedMapCells()).toHaveLength(0);
    await user.click(screen.getByRole('tab', { name: 'Box score' }));
    expect(within(panel()).getByText('Player Box Score')).toBeInTheDocument();
  });

  it('links map hover to the chart: a marker on the line plus the score at that moment', async () => {
    mockFetch(withFlow(FLOW));
    const user = userEvent.setup();
    render(<RotationGameArea map={chiMap} />);
    await user.selectOptions(picker(), GAME);
    await screen.findByTestId('game-flow-chart');
    const cell = screen.getByTestId('rotation-map-table').querySelector('tbody td[data-minute="5"]')!;
    fireEvent.mouseEnter(cell);
    const marker = screen.getByTestId('game-flow-marker');
    expect(marker.querySelector('circle')).not.toBeNull();
    expect(marker).toHaveTextContent('CHI 14-9 ATL');
    expect(screen.getByTestId('game-flow-live')).toHaveTextContent('Q1 7:00 left: CHI 14, ATL 9 (CHI +5)');
    fireEvent.mouseLeave(screen.getByTestId('rotation-map-table'));
    expect(screen.queryByTestId('game-flow-marker')).toBeNull();
    expect(screen.getByTestId('game-flow-live')).toHaveTextContent('');
  });

  it('links chart hover to the map: a vertical marker across the player rows at the matching minute, cleared on leave', async () => {
    mockFetch(withFlow(FLOW));
    const user = userEvent.setup();
    render(<RotationGameArea map={chiMap} />);
    await user.selectOptions(picker(), GAME);
    const chart = await screen.findByTestId('game-flow-chart');
    vi.spyOn(chart, 'getBoundingClientRect').mockReturnValue({
      left: 0, top: 0, width: 600, height: 220, right: 600, bottom: 220, x: 0, y: 0, toJSON: () => ({}),
    } as DOMRect);
    // x = 44 + (590 s / 3180 s) * 548 -> 590 s -> minute 10.
    fireEvent.mouseMove(chart, { clientX: 44 + (590 / 3180) * 548, clientY: 50 });
    const marked = markedMapCells();
    const rowCount = screen.getAllByTestId('rotation-map-row').length;
    expect(marked).toHaveLength(rowCount);
    expect(marked.every((c) => c.getAttribute('data-minute') === '10')).toBe(true);
    expect(screen.getByTestId('rotation-map-marker-head')).toBeInTheDocument();
    expect(screen.getByTestId('game-flow-live')).toHaveTextContent('Q1 2:10 left: CHI 28, ATL 16 (CHI +12)');
    fireEvent.mouseLeave(chart);
    expect(markedMapCells()).toHaveLength(0);
  });

  it('steps the marker with arrow keys and reads the score in an aria-live line', async () => {
    mockFetch(withFlow(FLOW));
    const user = userEvent.setup();
    render(<RotationGameArea map={chiMap} />);
    await user.selectOptions(picker(), GAME);
    const chart = await screen.findByTestId('game-flow-chart');
    expect(chart).toHaveAttribute('tabindex', '0');
    act(() => chart.focus());
    await user.keyboard('{ArrowRight}{ArrowRight}{ArrowRight}');
    const live = screen.getByTestId('game-flow-live');
    expect(live).toHaveAttribute('aria-live', 'polite');
    expect(live).toHaveTextContent('Q1 9:00 left: CHI 6, ATL 7 (CHI -1)');
    expect(markedMapCells().every((c) => c.getAttribute('data-minute') === '3')).toBe(true);
    await user.keyboard('{ArrowLeft}');
    expect(markedMapCells().every((c) => c.getAttribute('data-minute') === '2')).toBe(true);
    await user.keyboard('{End}');
    expect(live).toHaveTextContent('end of OT1: CHI 125, ATL 117 (CHI +8)');
  });

  it("puts the page's team first in the box score and highlights the hovered player's map row by ESPN id", async () => {
    mockFetch(withFlow(FLOW));
    const user = userEvent.setup();
    render(<RotationGameArea map={chiMap} />);
    await user.selectOptions(picker(), GAME);
    await screen.findByTestId('game-flow-chart');
    await user.click(screen.getByRole('tab', { name: 'Box score' }));
    const teamTabs = within(screen.getByRole('tablist', { name: 'Team box score' })).getAllByRole('tab');
    expect(teamTabs[0]).toHaveTextContent(/^CHI/);
    expect(teamTabs[0]).toHaveAttribute('aria-selected', 'true');
    expect(teamTabs[1]).toHaveTextContent(/^ATL/);

    const boxRow = panel().querySelector('tr[data-player-id="2595516"]')!;
    expect(boxRow).toHaveTextContent('Norman Powell');
    fireEvent.mouseEnter(boxRow);
    const mapRow = screen.getByTestId('rotation-map-table').querySelector('tr[data-player-id="2595516"]')!;
    expect(mapRow).toHaveAttribute('data-highlighted', 'true');
    expect(mapRow).toHaveTextContent('highlighted from the box score');
    fireEvent.mouseLeave(boxRow);
    expect(mapRow).not.toHaveAttribute('data-highlighted');
  });

  it('shows a message and Retry on a failed fetch while the map keeps working', async () => {
    const fetchMock = mockFetch({}, false, 404);
    const user = userEvent.setup();
    render(<RotationGameArea map={chiMap} />);
    await user.selectOptions(picker(), GAME);
    const alert = await screen.findByTestId('rotation-game-panel-error');
    expect(alert).toHaveTextContent("Couldn't load this game's detail");
    expect(screen.getAllByTestId('rotation-map-row').length).toBeGreaterThan(0);
    expect(screen.getByTestId('rotation-map-table')).toHaveAttribute('data-view', 'game');

    fetchMock.mockResolvedValue({ ok: true, status: 200, json: async () => withFlow(FLOW) } as Response);
    await user.click(within(alert).getByRole('button', { name: 'Retry' }));
    await screen.findByTestId('game-flow-chart');
    // Detail: first try plus Retry. The flow archive: one fetch, not repeated by the detail Retry.
    const urls = fetchMock.mock.calls.map(([u]) => String(u));
    expect(urls.filter((u) => u === `${BASE_PATH}/data/games/${GAME}.json`)).toHaveLength(2);
    expect(urls.filter((u) => u === `${BASE_PATH}/data/flow/${GAME}.json`)).toHaveLength(1);
    expect(urls).toHaveLength(3);

    await user.selectOptions(picker(), 'season');
    await waitFor(() => expect(screen.getByTestId('rotation-map-table')).toHaveAttribute('data-view', 'season'));
  });

  it('shows the 09:00 rotation map trail note only when detail.generated_at is newer than map.generated_at', async () => {
    const newerDetail = {
      ...withFlow(FLOW),
      generated_at: '2026-12-03T18:00:00Z',
    };
    const fetchMock = mockFetch(newerDetail);
    const user = userEvent.setup();
    render(<RotationGameArea map={chiMap} />);
    await user.selectOptions(picker(), GAME);
    const note = await screen.findByTestId('rotation-map-trail-note');
    expect(note).toHaveTextContent('The rotation map updates in the 09:00 run.');

    // Equal timestamp -> hidden.
    fetchMock.mockResolvedValue({
      ok: true,
      status: 200,
      json: async () => ({ ...withFlow(FLOW), generated_at: chiMap.generated_at }),
    } as Response);
    await user.selectOptions(picker(), 'season');
    await user.selectOptions(picker(), GAME);
    await screen.findByTestId('game-flow-chart');
    expect(screen.queryByTestId('rotation-map-trail-note')).toBeNull();

    // Older timestamp (fixture default) -> hidden.
    fetchMock.mockResolvedValue({
      ok: true,
      status: 200,
      json: async () => withFlow(FLOW),
    } as Response);
    await user.selectOptions(picker(), 'season');
    await user.selectOptions(picker(), GAME);
    await screen.findByTestId('game-flow-chart');
    expect(screen.queryByTestId('rotation-map-trail-note')).toBeNull();
  });

  describe('game flow sources', () => {
    const ARCHIVE = { ok: true, status: 200, body: archiveJson };

    it('draws the chart from the saved archive when it exists, even if the detail file has no game_flow', async () => {
      mockFetch(withFlow(null), true, 200, ARCHIVE);
      const user = userEvent.setup();
      render(<RotationGameArea map={chiMap} />);
      await user.selectOptions(picker(), GAME);
      const chart = await screen.findByTestId('game-flow-chart');
      expect(screen.queryByTestId('game-flow-unavailable')).toBeNull();
      expect(within(chart).getAllByTestId('game-flow-period').map((g) => g.textContent)).toEqual(['Q1', 'Q2', 'Q3', 'Q4', 'OT1']);
      // The archive's final score is the linescore total.
      const rows = within(screen.getByTestId('game-flow-linescore')).getAllByRole('row');
      expect(rows).toHaveLength(3);
    });

    it('still links the map and the archive chart in both directions', async () => {
      mockFetch(withFlow(null), true, 200, ARCHIVE);
      const user = userEvent.setup();
      render(<RotationGameArea map={chiMap} />);
      await user.selectOptions(picker(), GAME);
      const chart = await screen.findByTestId('game-flow-chart');
      const cell = screen.getByTestId('rotation-map-table').querySelector('tbody td[data-minute="5"]')!;
      fireEvent.mouseEnter(cell);
      expect(screen.getByTestId('game-flow-marker')).toBeInTheDocument();
      expect(screen.getByTestId('game-flow-live')).toHaveTextContent(/^Q1 7:00 left: CHI \d+, ATL \d+/);
      fireEvent.mouseLeave(cell);
      expect(screen.queryByTestId('game-flow-marker')).toBeNull();
      fireEvent.keyDown(chart, { key: 'ArrowRight' });
      expect(markedMapCells().length).toBeGreaterThan(0);
    });

    it('falls back to the detail file game_flow when there is no archive', async () => {
      mockFetch(withFlow(FLOW));
      const user = userEvent.setup();
      render(<RotationGameArea map={chiMap} />);
      await user.selectOptions(picker(), GAME);
      await screen.findByTestId('game-flow-chart');
      expect(screen.getByTestId('game-flow-summary')).toHaveTextContent('Largest ATL lead: 2');
    });

    it('shows the unavailable note only when there is neither an archive nor a detail game_flow', async () => {
      mockFetch(withFlow(null));
      const user = userEvent.setup();
      render(<RotationGameArea map={chiMap} />);
      await user.selectOptions(picker(), GAME);
      expect(await screen.findByTestId('game-flow-unavailable')).toBeInTheDocument();
    });

    it('says a failed archive fetch failed (with Retry), not that the flow is unavailable, and recovers on retry', async () => {
      const fetchMock = mockFetch(withFlow(null), true, 200, 'reject');
      const user = userEvent.setup();
      render(<RotationGameArea map={chiMap} />);
      await user.selectOptions(picker(), GAME);
      const alert = await screen.findByTestId('rotation-game-panel-error');
      expect(alert).toHaveTextContent("Couldn't load this game's flow (network down)");
      expect(screen.queryByTestId('game-flow-unavailable')).toBeNull();
      fetchMock.mockImplementation(async (input) =>
        String(input).includes('/data/flow/')
          ? ({ ok: true, status: 200, json: async () => archiveJson } as Response)
          : ({ ok: true, status: 200, json: async () => withFlow(null) } as Response),
      );
      await user.click(within(alert).getByRole('button', { name: 'Retry' }));
      await screen.findByTestId('game-flow-chart');
    });

    it('shows a loading status, not the unavailable note, while the archive is in flight', async () => {
      let release: (r: Response) => void = () => {};
      const pending = new Promise<Response>((r) => {
        release = r;
      });
      vi.stubGlobal(
        'fetch',
        vi.fn<typeof fetch>().mockImplementation((input) =>
          String(input).includes('/data/flow/') ? pending : Promise.resolve({ ok: true, status: 200, json: async () => withFlow(null) } as Response),
        ),
      );
      const user = userEvent.setup();
      render(<RotationGameArea map={chiMap} />);
      await user.selectOptions(picker(), GAME);
      expect(await screen.findByText('Loading game flow.')).toBeInTheDocument();
      expect(screen.queryByTestId('game-flow-unavailable')).toBeNull();
      await act(async () => {
        release({ ok: true, status: 200, json: async () => archiveJson } as Response);
      });
      await screen.findByTestId('game-flow-chart');
    });
  });
});
