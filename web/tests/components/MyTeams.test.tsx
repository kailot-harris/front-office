/**
 * My Teams in the MLB app (front-office#316, MT-5).
 *
 * - A visitor who follows no MLB team sees exactly what they saw before: no followed
 *   class, data-followed attribute, mark, <style> or "Your teams" option group, on the
 *   server render or after hydration (and the same when only other sports are followed).
 * - A followed team is marked in standings, the box-whisker chart and each hub's team
 *   tables, and is listed first in the team pickers.
 * - The server render never reads storage, so the static export matches first paint.
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { act } from 'react';
import { renderToString } from 'react-dom/server';
import { createRoot, type Root } from 'react-dom/client';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { FO_TEAMS_KEY, serializeMyTeams, type FollowedTeam } from '@/components/fo-shared/myTeams';
import { StandingsClient } from '@/components/StandingsClient';
import { PlayoffContendersBoxWhisker } from '@/components/PlayoffContendersBoxWhisker';
import { PostseasonOpsClient } from '@/components/PostseasonOpsClient';
import { BullpenWorkloadPanel } from '@/components/rotationBullpen/BullpenWorkloadPanel';
import { CapSheetClient } from '@/components/CapSheetClient';
import { VariantsClient } from '@/components/VariantsClient';
import { RetrospectiveClient } from '@/components/RetrospectiveClient';
import { PlayoffSeriesClient } from '@/components/PlayoffSeriesClient';
import { PlayersClient } from '@/components/PlayersClient';
import { PlayerDetailProvider } from '@/components/playerDetail/PlayerDetailContext';
import { FollowButton } from '@/components/fo-shared/FollowButton';
import { followedFirst } from '@/components/myTeams/MlbMyTeams';
import type {
  TeamProjection,
  PlayerProjection,
  PostseasonOpsData,
  ModelDiagnostics,
  ModelMetadata,
  WorldSeriesData,
} from '@/lib/types';
import type { CbtLeagueOverview } from '@/lib/cbtTypes';
import type { PlayoffMatchupsCatalog } from '@/lib/playoffTypes';

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;
// jsdom has no ResizeObserver; the standings table's scroll hint uses one.
(globalThis as { ResizeObserver?: unknown }).ResizeObserver ??= class {
  observe() {}
  unobserve() {}
  disconnect() {}
};

const dataDir = path.join(__dirname, '..', '..', 'public', 'data');
const read = <T,>(f: string) => JSON.parse(readFileSync(path.join(dataDir, f), 'utf8')) as T;

const teams = read<TeamProjection[]>('projections_season_teams.json');
const metadata = read<ModelMetadata>('projections_models_metadata.json');
const postseasonOps = read<PostseasonOpsData>('projections_postseason_ops.json');
const worldSeries = read<WorldSeriesData>('world_series.json');
const cbt = read<CbtLeagueOverview>('cbt_payroll_sheet.json');
const diagnostics = read<ModelDiagnostics>('projections_diagnostics.json');
const catalog = read<PlayoffMatchupsCatalog>('playoff_series_matchups.json');
const playersRaw = read<PlayerProjection[] | { players: PlayerProjection[] }>('projections_season_players.json');
const players = Array.isArray(playersRaw) ? playersRaw : playersRaw.players;

/** Every view this issue touches, as its page renders it. */
const VIEWS: Record<string, () => JSX.Element> = {
  'standings table': () => <StandingsClient teams={teams} mediaItems={[]} initialTab="table" />,
  'standings visualizer': () => <StandingsClient teams={teams} mediaItems={[]} initialTab="visualizer" />,
  'box-whisker chart': () => <PlayoffContendersBoxWhisker teams={teams} />,
  postseason: () => <PostseasonOpsClient data={postseasonOps} worldSeries={worldSeries} />,
  'bullpen workload': () => <BullpenWorkloadPanel rows={postseasonOps.bullpen_status} />,
  'payroll ledger': () => (
    <PlayerDetailProvider>
      <CapSheetClient overview={cbt} />
    </PlayerDetailProvider>
  ),
  variants: () => <VariantsClient teams={teams} metadata={metadata} />,
  retrospective: () => (
    <RetrospectiveClient teams={teams} diagnostics={diagnostics} postseasonOps={postseasonOps} cbtSheet={cbt} />
  ),
  'playoff simulator pickers': () => (
    <PlayerDetailProvider>
      <PlayoffSeriesClient catalog={catalog} />
    </PlayerDetailProvider>
  ),
  'players club picker': () => (
    <PlayerDetailProvider>
      <PlayersClient players={players} />
    </PlayerDetailProvider>
  ),
};

const FOLLOWED_MARKUP = [/fo-followed/, /data-followed/, /followed-mark/, /Your teams/, /fo-followed-styles/];

let host: HTMLDivElement;
let root: Root;
const renderEl = (el: JSX.Element) => {
  act(() => {
    root.render(el);
  });
  return host.innerHTML;
};
const store = (list: FollowedTeam[]) => window.localStorage.setItem(FO_TEAMS_KEY, serializeMyTeams(list));
const NYY: FollowedTeam = { sport: 'mlb', team: 'NYY' };

beforeEach(() => {
  // PlayersClient fetches its roster and score block on mount; no network in these tests.
  vi.stubGlobal('fetch', () => Promise.resolve(new Response('[]', { status: 404 })));
  window.localStorage.clear();
  host = document.createElement('div');
  document.body.appendChild(host);
  root = createRoot(host);
});

afterEach(() => {
  vi.unstubAllGlobals();
  act(() => root.unmount());
  host.remove();
  window.localStorage.clear();
});

describe('a visitor who follows no MLB team sees no change', () => {
  it.each(Object.keys(VIEWS))('%s: no followed markup with empty storage', (name) => {
    const html = renderEl(VIEWS[name]());
    for (const re of FOLLOWED_MARKUP) expect(html, `${name} ${re}`).not.toMatch(re);
  });

  it.each(Object.keys(VIEWS))('%s: same markup when only other sports are followed', (name) => {
    const empty = renderEl(VIEWS[name]());
    act(() => root.unmount());
    root = createRoot(host);
    store([
      { sport: 'nba', team: 'BOS' },
      { sport: 'nfl', team: 'KC' },
    ]);
    expect(renderEl(VIEWS[name]())).toBe(empty);
  });

  it.each(Object.keys(VIEWS))('%s: the server render ignores storage', (name) => {
    store([NYY]);
    const html = renderToString(VIEWS[name]());
    for (const re of FOLLOWED_MARKUP) expect(html, `${name} ${re}`).not.toMatch(re);
  });
});

describe('a followed MLB team is marked', () => {
  const followedRows = () => Array.from(host.querySelectorAll<HTMLElement>('[data-followed="true"]'));

  it('in the standings table: one row, with the shared class, star mark and styles', () => {
    store([NYY]);
    renderEl(VIEWS['standings table']());
    const rows = followedRows();
    expect(rows).toHaveLength(1);
    expect(rows[0].tagName).toBe('TR');
    expect(rows[0].className).toContain('fo-followed');
    expect(rows[0].textContent).toContain('New York Yankees');
    expect(rows[0].querySelector('[data-testid="followed-mark"]')?.textContent).toContain('Followed');
    expect(host.querySelectorAll('[data-testid="fo-followed-styles"]')).toHaveLength(1);
  });

  it('in the box-whisker chart: the row and a larger, ringed median mark', () => {
    const contender = [...teams].sort((a, b) => b.ensemble_mean_wins - a.ensemble_mean_wins)[0];
    store([{ sport: 'mlb', team: contender.team }]);
    renderEl(VIEWS['box-whisker chart']());
    const rows = followedRows();
    expect(rows).toHaveLength(1);
    const median = rows[0].querySelector<HTMLElement>(`[title="Median: ${contender.ensemble_p50}W"]`)!;
    expect(median.style.transform).toBe('translateX(-50%) scale(1.6)');
    expect(median.style.boxShadow).toContain('var(--fo-text)');
  });

  it.each(['postseason', 'bullpen workload', 'payroll ledger', 'variants'])('in the %s team table', (name) => {
    store([NYY]);
    renderEl(VIEWS[name]());
    const rows = followedRows();
    expect(rows.length).toBeGreaterThan(0);
    for (const r of rows) {
      expect(r.textContent).toMatch(/Yankees/);
      expect(r.querySelector('[data-testid="followed-mark"]')).not.toBeNull();
    }
  });

  it('in the retrospective payroll table', () => {
    // Follow every club, so whichever teams the table lists are all marked.
    store(teams.map((t) => ({ sport: 'mlb' as const, team: t.team })));
    renderEl(VIEWS.retrospective());
    const tab = Array.from(host.querySelectorAll('button')).find((b) => /CBT Payroll ROI/.test(b.textContent ?? ''))!;
    act(() => tab.click());
    const bodyRows = host.querySelectorAll('tbody tr');
    expect(bodyRows.length).toBeGreaterThan(0);
    expect(followedRows()).toHaveLength(bodyRows.length);
  });

  it('only for MLB follows: an NBA "BOS" does not mark the Red Sox', () => {
    store([{ sport: 'nba', team: 'BOS' }]);
    renderEl(VIEWS['standings table']());
    expect(followedRows()).toHaveLength(0);
  });
});

describe('team pickers list followed teams first', () => {
  it('playoff simulator Team A and Team B', () => {
    store([NYY, { sport: 'mlb', team: 'LAD' }]);
    renderEl(VIEWS['playoff simulator pickers']());
    for (const label of ['Team A', 'Team B']) {
      const select = host.querySelector<HTMLSelectElement>(`select[aria-label="${label}"]`)!;
      const groups = select.querySelectorAll('optgroup');
      expect(groups[0].getAttribute('label')).toBe('Your teams');
      expect(Array.from(groups[0].querySelectorAll('option')).map((o) => o.value)).toEqual(
        ['NYY', 'LAD'].filter((t) => t in catalog.teams),
      );
      expect(select.querySelectorAll('option')).toHaveLength(Object.keys(catalog.teams).length);
    }
  });

  it('players club filter keeps "All 30 Clubs" first, then the followed club', () => {
    store([NYY]);
    renderEl(VIEWS['players club picker']());
    const select = host.querySelector<HTMLSelectElement>('select[aria-label="Filter by club"]')!;
    const values = Array.from(select.querySelectorAll('option')).map((o) => o.value);
    expect(values.slice(0, 2)).toEqual(['All', 'NYY']);
    expect(values.filter((v) => v === 'NYY')).toHaveLength(1);
  });

  it('followedFirst keeps the visitor order, then the original order', () => {
    expect(followedFirst(['A', 'B', 'C', 'D'], (x) => x, ['D', 'B'])).toEqual(['D', 'B', 'A', 'C']);
    expect(followedFirst(['A', 'B'], (x) => x, [])).toEqual(['A', 'B']);
  });
});

describe('follow button on the team page', () => {
  it('names the team, toggles and stores the follow', () => {
    renderEl(<FollowButton sport="mlb" team="NYY" teamName="New York Yankees" />);
    const btn = host.querySelector<HTMLButtonElement>('[data-testid="follow-button"]')!;
    expect(btn.getAttribute('aria-label')).toBe('Follow New York Yankees');
    expect(btn.getAttribute('aria-pressed')).toBe('false');
    act(() => btn.click());
    expect(btn.getAttribute('aria-pressed')).toBe('true');
    expect(btn.getAttribute('aria-label')).toBe('Following');
    expect(window.localStorage.getItem(FO_TEAMS_KEY)).toBe('{"v":1,"teams":[{"sport":"mlb","team":"NYY"}]}');
  });
});
