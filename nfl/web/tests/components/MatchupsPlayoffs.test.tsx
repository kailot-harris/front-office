/** Playoff rounds on Matchups (NFL_analytics#516): the ribbon after Week 18, the round's games, and the game panel. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import fixture from '../fixtures/postseason/in_progress.json';
import { MatchupsClient } from '@/components/MatchupsClient';
import { MatchupsDetailProvider } from '@/components/live/LivePanelContext';
import type { PostseasonDataset } from '@/lib/postseason/types';
import { matchups } from '../helpers/datasets';
import { mockEspn } from '../helpers/scoreboard';

vi.mock('next/navigation', () => ({
  usePathname: () => '/matchups',
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: () => new URLSearchParams(window.location.search),
}));

const dataset = matchups();
const data = fixture as unknown as PostseasonDataset;
const notSet: PostseasonDataset = { ...data, status: 'not_set', rounds: data.rounds.map((r) => ({ ...r, games: [] })) };
const goto = (search: string) => window.history.replaceState(null, '', `/matchups${search}`);
const show = (postseason: PostseasonDataset | null | undefined) =>
  render(
    <MatchupsDetailProvider>
      <MatchupsClient dataset={dataset} eventIds={{}} postseason={postseason} />
    </MatchupsDetailProvider>,
  );
const weekTabs = () => within(screen.getAllByRole('tablist')[0]).getAllByRole('tab').map((t) => t.textContent);

beforeEach(() => {
  mockEspn([]);
  goto('');
});
afterEach(() => {
  vi.unstubAllGlobals();
  goto('');
});

describe('playoff rounds in the week ribbon', () => {
  it('adds the rounds that have games after the last week, and opens on the round being played', () => {
    show(data);
    expect(weekTabs().at(-1)).toContain('Wild Card');
    expect(weekTabs()).toHaveLength(dataset.available_weeks.length + 1);
    expect(screen.getByRole('tab', { name: /Wild Card/ })).toHaveAttribute('aria-selected', 'true');
    expect(screen.getAllByTestId('postseason-game')).toHaveLength(4);
  });

  it('shows the regular-season weeks as before once one is picked', () => {
    show(data);
    fireEvent.click(screen.getByRole('tab', { name: new RegExp(`^Week ${dataset.active_week}(?!\\d)`) }));
    expect(screen.queryByTestId('postseason-game')).toBeNull();
    expect(screen.getByRole('tab', { name: /Wild Card/ })).toHaveAttribute('aria-selected', 'false');
  });

  it.each([['a bracket that is not set', notSet], ['no file', null], ['no prop', undefined]])('changes nothing with %s', (_n, post) => {
    show(post);
    expect(weekTabs()).toHaveLength(dataset.available_weeks.length);
    expect(screen.getByRole('tab', { name: new RegExp(`^Week ${dataset.active_week}(?!\\d)`) })).toHaveAttribute('aria-selected', 'true');
  });
});

describe('a playoff game in the panel', () => {
  it.each(['live', 'game'])('opens from a ?%s= link', async (param) => {
    goto(`?${param}=2026_19_GB_DET`);
    show(data);
    const panel = await waitFor(() => screen.getByTestId('playoff-game-panel'));
    expect(panel).toHaveTextContent('Wild Card');
    expect(panel).toHaveTextContent('Mon, Jan 11');
    expect(panel).toHaveTextContent('DET 61%');
    expect(screen.getByRole('dialog')).toBeInTheDocument();
  });

  it('opens from its card, and a final shows its score', async () => {
    show(data);
    fireEvent.click(screen.getByRole('button', { name: /Open KC at DEN/ }));
    const panel = await waitFor(() => screen.getByTestId('playoff-game-panel'));
    expect(panel).toHaveTextContent('Final');
    expect(panel).toHaveTextContent('13');
    expect(panel).toHaveTextContent('27');
  });
});
