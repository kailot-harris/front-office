/**
 * Rotation explorer (NBA_analytics#304): loading, missing and error states,
 * the season selector, URL parameter pre-selection and sync, the sample tiers,
 * the floors fallback, and the Impact / Style row groups (NBA_analytics#317). The filled explorer is fed the real NYK 2025-26
 * parity subset through a stubbed fetch; app code never reads test fixtures.
 */
import React from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import {
  RotationExplorer,
  RotationExplorerFallback,
  directionWord,
  rotationStintsUrl,
} from '@/components/rotations/RotationExplorer';
import { BASE_PATH } from '@/lib/basePath';
import { ROTATION_DATA_MISSING_MESSAGE } from '@/lib/rotationsConfig';
import { ROTATION_STAT_ORDER, computeSplit } from '@/lib/rotationSplits';
import type { RotationFloors, RotationStintsFile } from '@/lib/types';
import nykSubset from '../fixtures/rotations/parity/nyk_stints_subset.json';

const { mockUseSearchParams } = vi.hoisted(() => ({
  mockUseSearchParams: vi.fn(() => new URLSearchParams()),
}));

vi.mock('next/navigation', () => ({
  usePathname: () => '/rotations/nyk',
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: mockUseSearchParams,
}));

const file = nykSubset as RotationStintsFile;
const SEASONS = ['2026-27', '2025-26'];
// Real NYK 2025-26 players in the subset (see tests/fixtures/rotations/parity/expected.json).
const A = '3147657';
const B = '3136195'; // A + B: 337.8 split minutes
const C = '3934672'; // A + C: 323.4 split minutes
const D = '2528426'; // A + D: 93.4 split minutes (under 100)

const floorsAll = (v: number): RotationFloors =>
  Object.fromEntries(ROTATION_STAT_ORDER.map((k) => [k, v])) as RotationFloors;

type Responder = (url: string) => { ok: boolean; status: number; body?: unknown } | 'throw';
let fetchMock: ReturnType<typeof vi.fn>;
function stubFetch(responder: Responder) {
  fetchMock = vi.fn(async (input: RequestInfo | URL) => {
    const url = String(input);
    const r = responder(url);
    if (r === 'throw') throw new TypeError('network down');
    return { ok: r.ok, status: r.status, json: async () => r.body } as Response;
  });
  vi.stubGlobal('fetch', fetchMock);
}
const serve2025: Responder = (url) =>
  url.endsWith('nyk_stints_2025-26.json') ? { ok: true, status: 200, body: file } : { ok: false, status: 404 };

const withParams = (q: string) => mockUseSearchParams.mockImplementation(() => new URLSearchParams(q));
const rows = () => screen.getAllByTestId('rotation-explorer-row');
const row = (stat: string) => rows().find((r) => r.getAttribute('data-stat') === stat)!;

let replaceSpy: ReturnType<typeof vi.spyOn>;
beforeEach(() => {
  mockUseSearchParams.mockImplementation(() => new URLSearchParams());
  replaceSpy = vi.spyOn(window.history, 'replaceState');
});
afterEach(() => {
  vi.unstubAllGlobals();
  replaceSpy.mockRestore();
});

describe('RotationExplorer loading states', () => {
  it('fetches the stints file through the basePath and shows a loading state first', async () => {
    stubFetch(serve2025);
    withParams('season=2025-26');
    render(<RotationExplorer team="NYK" seasons={SEASONS} />);
    expect(screen.getByTestId('rotation-explorer-loading')).toHaveTextContent('Loading 2025-26');
    await screen.findByTestId('rotation-explorer-roster');
    expect(fetchMock).toHaveBeenCalledWith(`${BASE_PATH}/data/rotations/nyk_stints_2025-26.json`);
    expect(rotationStintsUrl('LAL', '2026-27')).toBe(`${BASE_PATH}/data/rotations/lal_stints_2026-27.json`);
    expect(screen.getByTestId('rotation-explorer-prompt')).toBeInTheDocument();
  });

  it('shows the not-published message when the file is missing', async () => {
    stubFetch(() => ({ ok: false, status: 404 }));
    render(<RotationExplorer team="NYK" seasons={SEASONS} />);
    expect(await screen.findByTestId('rotation-explorer-missing')).toHaveTextContent(ROTATION_DATA_MISSING_MESSAGE);
    expect(screen.queryByTestId('rotation-explorer-roster')).toBeNull();
  });

  it('shows an error on a failed request or a network error', async () => {
    stubFetch(() => ({ ok: false, status: 500 }));
    const { unmount } = render(<RotationExplorer team="NYK" seasons={SEASONS} />);
    expect(await screen.findByRole('alert')).toHaveTextContent('could not be loaded');
    unmount();
    stubFetch(() => 'throw');
    render(<RotationExplorer team="NYK" seasons={SEASONS} />);
    expect(await screen.findByTestId('rotation-explorer-error')).toBeInTheDocument();
  });
});

describe('RotationExplorer published seasons (checked at build time)', () => {
  it('shows the not-published message for an unpublished season without a request, and fetches a published one', async () => {
    stubFetch(serve2025);
    render(<RotationExplorer team="NYK" seasons={SEASONS} publishedSeasons={['2025-26']} />);
    expect(screen.getByTestId('rotation-explorer-missing')).toHaveTextContent(ROTATION_DATA_MISSING_MESSAGE);
    expect(fetchMock).not.toHaveBeenCalled();
    fireEvent.change(screen.getByTestId('rotation-explorer-season'), { target: { value: '2025-26' } });
    await screen.findByTestId('rotation-explorer-roster');
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it('renders the static fallback as the missing message when nothing was published, else as loading', () => {
    const { unmount } = render(<RotationExplorerFallback published={[]} />);
    expect(screen.getByTestId('rotation-explorer-missing')).toHaveTextContent(ROTATION_DATA_MISSING_MESSAGE);
    unmount();
    render(<RotationExplorerFallback published={['2026-27']} />);
    expect(screen.getByTestId('rotation-explorer-loading')).toBeInTheDocument();
  });
});

describe('RotationExplorer season selector', () => {
  it('lists the seasons newest first, defaults to the first and loads the chosen season', async () => {
    stubFetch(serve2025);
    render(<RotationExplorer team="NYK" seasons={SEASONS} />);
    const select = screen.getByTestId('rotation-explorer-season') as HTMLSelectElement;
    expect(Array.from(select.options).map((o) => o.value)).toEqual(SEASONS);
    expect(select.value).toBe('2026-27');
    await screen.findByTestId('rotation-explorer-missing'); // 2026-27 not served here
    fireEvent.change(select, { target: { value: '2025-26' } });
    const roster = await screen.findByTestId('rotation-explorer-roster');
    expect(screen.getByRole('heading', { name: '2025-26 roster' })).toBeInTheDocument();
    // Every player in the season's stints file is listed, once.
    expect(within(roster).getAllByRole('group')).toHaveLength(file.players.length);
    expect(fetchMock).toHaveBeenCalledWith(`${BASE_PATH}/data/rotations/nyk_stints_2025-26.json`);
    expect(String(replaceSpy.mock.calls.at(-1)?.[2])).toContain('season=2025-26');
  });

  it('falls back to the current season only, shown as a label, without index.json seasons', async () => {
    stubFetch(() => ({ ok: false, status: 404 }));
    render(<RotationExplorer team="NYK" />);
    expect(screen.queryByRole('combobox')).toBeNull();
    expect(screen.getByTestId('rotation-explorer-season')).toHaveTextContent('2026-27');
    await screen.findByTestId('rotation-explorer-missing');
    expect(fetchMock).toHaveBeenCalledWith(`${BASE_PATH}/data/rotations/nyk_stints_2026-27.json`);
  });
});

describe('RotationExplorer with one published season', () => {
  it('shows the season as a plain label with no season choice', async () => {
    stubFetch(() => ({ ok: false, status: 404 }));
    render(<RotationExplorer team="NYK" seasons={['2026-27']} publishedSeasons={['2026-27']} />);
    const label = screen.getByTestId('rotation-explorer-season');
    expect(label.tagName).toBe('P');
    expect(label).toHaveTextContent('2026-27');
    expect(screen.queryByRole('combobox')).toBeNull();
    expect(screen.queryByLabelText('Season')).toBeNull();
    await screen.findByTestId('rotation-explorer-missing');
  });

  it('an old ?season=2025-26 link falls back to the current season without an error', async () => {
    stubFetch(() => ({ ok: false, status: 404 }));
    withParams(`season=2025-26&on=${A},${B}`);
    render(<RotationExplorer team="NYK" seasons={['2026-27']} publishedSeasons={['2026-27']} />);
    expect(screen.getByTestId('rotation-explorer-season')).toHaveTextContent('2026-27');
    expect(screen.getByTestId('rotation-explorer-loading')).toHaveTextContent('Loading 2026-27');
    await screen.findByTestId('rotation-explorer-missing');
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(fetchMock).toHaveBeenCalledWith(`${BASE_PATH}/data/rotations/nyk_stints_2026-27.json`);
    expect(fetchMock).not.toHaveBeenCalledWith(`${BASE_PATH}/data/rotations/nyk_stints_2025-26.json`);
    expect(screen.queryByRole('alert')).toBeNull();
    expect(screen.queryByTestId('rotation-explorer-error')).toBeNull();
  });
});

describe('RotationExplorer URL parameters', () => {
  it('pre-selects season, on and off from the URL and shows the split', async () => {
    stubFetch(serve2025);
    withParams(`season=2025-26&on=${A},${B}&off=${C}`);
    render(<RotationExplorer team="NYK" seasons={SEASONS} />);
    await screen.findByTestId('rotation-explorer-table');
    expect((screen.getByTestId('rotation-explorer-season') as HTMLSelectElement).value).toBe('2025-26');
    const name = (id: string) => file.players.find((p) => p.player_id === id)!.player_name;
    const group = (id: string) => screen.getByRole('group', { name: name(id) });
    expect(within(group(A)).getByRole('radio', { name: 'On' })).toBeChecked();
    expect(within(group(B)).getByRole('radio', { name: 'On' })).toBeChecked();
    expect(within(group(C)).getByRole('radio', { name: 'Off' })).toBeChecked();
    expect(within(group(D)).getByRole('radio', { name: 'Either' })).toBeChecked();

    const want = computeSplit(file, { on: [A, B], off: [C] });
    expect(screen.getByTestId('rotation-explorer-summary')).toHaveTextContent(
      `${want.splitMinutes.toFixed(1)} minutes`,
    );
    expect(rows()).toHaveLength(11);
    const net = want.stats.net_rating!;
    expect(within(row('net_rating')).getByTestId('rotation-explorer-diff').textContent).toContain(
      `${net.difference! > 0 ? '+' : '-'}${Math.abs(net.difference!).toFixed(1)}`,
    );
    expect(screen.getAllByText(/unadjusted/i).length).toBeGreaterThan(0);
    expect(screen.getByRole('columnheader', { name: 'Approximate 95% interval, unadjusted' })).toBeInTheDocument();
  });

  it('keeps the URL in sync when a player is set on or off', async () => {
    stubFetch(serve2025);
    withParams(`season=2025-26&on=${A}`);
    render(<RotationExplorer team="NYK" seasons={SEASONS} />);
    await screen.findByTestId('rotation-explorer-table');
    const name = file.players.find((p) => p.player_id === B)!.player_name;
    fireEvent.click(within(screen.getByRole('group', { name })).getByRole('radio', { name: 'Off' }));
    const url = String(replaceSpy.mock.calls.at(-1)?.[2]);
    expect(url).toContain(`season=2025-26&on=${A}&off=${B}`);
    expect(url).toMatch(/#explorer$/);
  });

  it('notes ids that are not on the season roster and leaves them out', async () => {
    stubFetch(serve2025);
    withParams(`season=2025-26&on=${A},99999999`);
    render(<RotationExplorer team="NYK" seasons={SEASONS} />);
    expect(await screen.findByTestId('rotation-explorer-ignored')).toHaveTextContent('99999999');
    const want = computeSplit(file, { on: [A], off: [] });
    expect(screen.getByTestId('rotation-explorer-summary')).toHaveTextContent(`${want.splitMinutes.toFixed(1)} minutes`);
  });
});

describe('RotationExplorer sample tiers', () => {
  it('greys a split under 100 minutes as "very small sample: mostly noise" with no colour', async () => {
    stubFetch(serve2025);
    withParams(`season=2025-26&on=${A},${D}`);
    render(<RotationExplorer team="NYK" seasons={SEASONS} />);
    await screen.findByTestId('rotation-explorer-table');
    expect(screen.getByTestId('rotation-explorer-noise-note')).toBeInTheDocument();
    for (const r of rows()) {
      expect(r).toHaveAttribute('data-tier', 'noise');
      expect(r.className).toContain('text-slate-400');
      expect(within(r).getByTestId('rotation-explorer-tier')).toHaveTextContent('very small sample: mostly noise');
      expect(r.innerHTML).not.toMatch(/text-(emerald|rose)-/);
      expect(r.textContent).not.toMatch(/\((better|worse)\)/);
    }
  });

  it('tags splits from 100 minutes up to the stat floor as "small sample", using the cards file floors', async () => {
    stubFetch(serve2025);
    withParams(`season=2025-26&on=${A},${B}`);
    // 337.8 split minutes: under a 400 floor for ts_pct, over a 300 floor elsewhere.
    const floors = { ...floorsAll(300), ts_pct: 400 };
    render(<RotationExplorer team="NYK" seasons={SEASONS} floors={floors} />);
    await screen.findByTestId('rotation-explorer-table');
    expect(row('ts_pct')).toHaveAttribute('data-tier', 'small');
    expect(within(row('ts_pct')).getByTestId('rotation-explorer-tier')).toHaveTextContent('small sample');
    expect(row('net_rating')).toHaveAttribute('data-tier', 'normal');
    expect(within(row('net_rating')).getByTestId('rotation-explorer-tier')).toHaveTextContent('enough minutes');
  });

  it('shows rows at or above the floor normally, with a text label wherever colour is used', async () => {
    stubFetch(serve2025);
    withParams(`season=2025-26&on=${A},${B}`);
    render(<RotationExplorer team="NYK" seasons={SEASONS} floors={floorsAll(300)} />);
    await screen.findByTestId('rotation-explorer-table');
    for (const r of rows()) {
      expect(r).toHaveAttribute('data-tier', 'normal');
      const diff = within(r).getByTestId('rotation-explorer-diff');
      if (/text-(emerald|rose)-/.test(diff.className)) expect(diff.textContent).toMatch(/\((better|worse)\)/);
    }
  });

  it('falls back to a 300-minute floor for every stat without a cards file', async () => {
    stubFetch(serve2025);
    withParams(`season=2025-26&on=${A},${C}`); // 323.4 minutes
    const { unmount } = render(<RotationExplorer team="NYK" seasons={SEASONS} floors={null} />);
    await screen.findByTestId('rotation-explorer-table');
    expect(rows().every((r) => r.getAttribute('data-tier') === 'normal')).toBe(true);
    unmount();
    // The same split under a 350-minute floor from a cards file is a small sample.
    render(<RotationExplorer team="NYK" seasons={SEASONS} floors={floorsAll(350)} />);
    await screen.findByTestId('rotation-explorer-table');
    expect(rows().every((r) => r.getAttribute('data-tier') === 'small')).toBe(true);
  });
});

describe('RotationExplorer Impact and Style rows (#317)', () => {
  const STYLE = ['ast_rate', 'shot_mix', 'usage'];

  it('groups the rows under an Impact heading and then a Style heading', async () => {
    stubFetch(serve2025);
    withParams(`season=2025-26&on=${A},${B}`);
    render(<RotationExplorer team="NYK" seasons={SEASONS} floors={floorsAll(300)} />);
    await screen.findByTestId('rotation-explorer-table');
    const headings = screen.getAllByTestId('rotation-explorer-group-heading');
    expect(headings.map((h) => h.textContent)).toEqual(['Impact', 'StyleNeither direction is better or worse.']);
    expect(headings.every((h) => h.getAttribute('scope') === 'rowgroup')).toBe(true);
    const impactRows = within(screen.getByTestId('rotation-explorer-group-impact')).getAllByTestId('rotation-explorer-row');
    const styleRows = within(screen.getByTestId('rotation-explorer-group-style')).getAllByTestId('rotation-explorer-row');
    expect(impactRows.map((r) => r.getAttribute('data-stat'))).toEqual(
      ROTATION_STAT_ORDER.filter((k) => !STYLE.includes(k)),
    );
    expect(styleRows.map((r) => r.getAttribute('data-stat'))).toEqual(['ast_rate', 'shot_mix', 'usage']);
    expect(rows()).toHaveLength(11);
  });

  it('shows Style rows with no colour and no verdict, and Impact rows with both', async () => {
    stubFetch(serve2025);
    withParams(`season=2025-26&on=${A},${B}`);
    render(<RotationExplorer team="NYK" seasons={SEASONS} floors={floorsAll(300)} />);
    await screen.findByTestId('rotation-explorer-table');
    const want = computeSplit(file, { on: [A, B], off: [] });
    for (const stat of STYLE) {
      const r = row(stat);
      expect(r).toHaveAttribute('data-category', 'style');
      expect(r).toHaveAttribute('data-tier', 'normal');
      const diff = within(r).getByTestId('rotation-explorer-diff');
      // A real, non-zero difference, shown plainly.
      expect(Math.abs(want.stats[stat as keyof typeof want.stats]!.difference!)).toBeGreaterThan(0.05);
      expect(diff.className).not.toMatch(/text-(emerald|rose)-/);
      expect(diff.textContent).not.toMatch(/better|worse/);
      expect(diff.textContent).toMatch(/^[+-]\d+\.\d$/);
    }
    const impactRows = rows().filter((r) => r.getAttribute('data-category') === 'impact');
    expect(impactRows).toHaveLength(8);
    const marked = impactRows.filter((r) => /\((better|worse)\)/.test(r.textContent ?? ''));
    expect(marked.length).toBeGreaterThan(0);
    for (const r of marked) expect(within(r).getByTestId('rotation-explorer-diff').className).toMatch(/text-(emerald|rose)-/);
  });

  it('directionWord gives a verdict only for Impact stats', () => {
    expect(directionWord('net_rating', 2)).toBe('better');
    expect(directionWord('def_rating', 2)).toBe('worse');
    for (const stat of ['ast_rate', 'shot_mix', 'usage'] as const) {
      expect(directionWord(stat, 5)).toBeNull();
      expect(directionWord(stat, -5)).toBeNull();
    }
  });
});

describe('RotationExplorer usage', () => {
  it('does not show usage when no player is set on', async () => {
    stubFetch(serve2025);
    withParams(`season=2025-26&off=${A}`);
    render(<RotationExplorer team="NYK" seasons={SEASONS} />);
    await screen.findByTestId('rotation-explorer-table');
    expect(row('usage')).toHaveTextContent('Shown when at least one player is set on');
    expect(within(row('usage')).queryByTestId('rotation-explorer-diff')).toBeNull();
  });
});
