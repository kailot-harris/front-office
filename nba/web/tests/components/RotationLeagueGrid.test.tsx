/**
 * League summary grid component tests (NBA_analytics#294, Phase 2):
 * 3x3 cell order (plus mobile order classes), direction cues (including flipped
 * lower-is-better stats), partial/empty states, shared ?min= selector +
 * history.replaceState preserving basePath, row links, neutral Style shifters
 * diverging chart, missing-teams note, methodology#ranked link, and null state.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { RotationLeagueGrid } from '@/components/rotations/RotationLeagueGrid';
import { RotationsLanding } from '@/components/rotations/RotationsLanding';
import { ROTATION_LEAGUE_ESTIMATES_MISSING_MESSAGE } from '@/lib/rotationLeagueGrid';
import { ROTATION_PILOT_TEAM_SLUGS_FALLBACK, ROTATION_STAT_META } from '@/lib/rotationsConfig';
import { NBA_TEAMS_METADATA } from '@/lib/teams';
import type {
  RotationLeagueEstimateRow,
  RotationLeagueEstimatesFile,
  RotationLeagueStatBucket,
  RotationStatKey,
} from '@/lib/types';

const { mockUseSearchParams } = vi.hoisted(() => ({
  mockUseSearchParams: vi.fn(() => new URLSearchParams()),
}));

vi.mock('next/navigation', () => ({
  usePathname: () => '/rotations',
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: mockUseSearchParams,
}));

const makeRow = (
  team: string,
  stat: RotationStatKey,
  adjusted: number,
  low: number,
  high: number,
  opts: Partial<RotationLeagueEstimateRow> = {},
): RotationLeagueEstimateRow => {
  const cat = ROTATION_STAT_META[stat].category;
  return {
    team,
    player_a_id: '9000001',
    player_a_name: 'Test Guard One',
    player_b_id: '9000002',
    player_b_name: 'Test Wing Two',
    stat,
    stat_category: cat,
    raw: adjusted * 1.2,
    adjusted,
    interval_low: low,
    interval_high: high,
    se: 1.5,
    p_value: 0.002,
    p_adjusted: cat === 'impact' ? 0.01 : null,
    clear_of_zero: true,
    strong: cat === 'impact',
    minutes: 420,
    possessions: 860,
    ...opts,
  };
};

const emptyStats = (): Record<RotationStatKey, RotationLeagueStatBucket> => ({
  net_rating: { total_clear: 0, rows: [] },
  off_rating: { total_clear: 0, rows: [] },
  def_rating: { total_clear: 0, rows: [] },
  ast_rate: { total_clear: 0, rows: [] },
  ts_pct: { total_clear: 0, rows: [] },
  shot_mix: { total_clear: 0, rows: [] },
  tov_rate: { total_clear: 0, rows: [] },
  oreb_rate: { total_clear: 0, rows: [] },
  dreb_rate: { total_clear: 0, rows: [] },
  usage: { total_clear: 0, rows: [] },
  opp_efg_pct: { total_clear: 0, rows: [] },
});

function buildLeagueFixture(): RotationLeagueEstimatesFile {
  const stats250 = emptyStats();
  // 8 rows for net_rating (full state, mix of beneficial + detrimental, includes name collision)
  stats250.net_rating = {
    total_clear: 12,
    rows: [
      makeRow('NYK', 'net_rating', 6.2, 1.4, 11.0, {
        player_a_id: '9000101',
        player_a_name: 'Miles Bridges',
        player_b_id: '9000102',
        player_b_name: 'Shai Gilgeous-Alexander',
        minutes: 640.5,
        strong: true,
      }),
      makeRow('BOS', 'net_rating', -4.8, -8.5, -1.1, {
        player_a_id: '9000103',
        player_a_name: 'Mikal Bridges',
        player_b_id: '9000104',
        player_b_name: 'Test Center Four',
        minutes: 380,
        strong: false,
      }),
      makeRow('DEN', 'net_rating', 4.5, 0.9, 8.1, { player_a_id: '9000005', player_b_id: '9000006' }),
      makeRow('OKC', 'net_rating', 4.1, 0.7, 7.5, { player_a_id: '9000007', player_b_id: '9000008' }),
      makeRow('CLE', 'net_rating', 3.8, 0.5, 7.1, { player_a_id: '9000009', player_b_id: '9000010' }),
      makeRow('LAL', 'net_rating', -3.5, -6.4, -0.6, { player_a_id: '9000011', player_b_id: '9000012', strong: false }),
      makeRow('MIA', 'net_rating', 3.2, 0.4, 6.0, { player_a_id: '9000013', player_b_id: '9000014' }),
      makeRow('SAS', 'net_rating', 2.9, 0.3, 5.5, { player_a_id: '9000015', player_b_id: '9000016' }),
    ],
  };
  // Partial (1 row) for off_rating
  stats250.off_rating = {
    total_clear: 1,
    rows: [makeRow('IND', 'off_rating', 3.4, 0.5, 6.3)],
  };
  // Flipped lower-is-better stats: negative = beneficial (green ▲), positive = detrimental (red ▼)
  stats250.def_rating = {
    total_clear: 2,
    rows: [
      makeRow('ORL', 'def_rating', -4.5, -8.2, -0.9, { player_a_id: '9000021', player_b_id: '9000022', strong: true }),
      makeRow('CHI', 'def_rating', 3.9, 0.6, 7.2, { player_a_id: '9000023', player_b_id: '9000024', strong: false }),
    ],
  };
  stats250.tov_rate = {
    total_clear: 2,
    rows: [
      makeRow('BOS', 'tov_rate', -2.1, -3.6, -0.6, { player_a_id: '9000031', player_b_id: '9000032' }),
      makeRow('DET', 'tov_rate', 1.8, 0.2, 3.4, { player_a_id: '9000033', player_b_id: '9000034' }),
    ],
  };
  stats250.opp_efg_pct = {
    total_clear: 1,
    rows: [makeRow('MIN', 'opp_efg_pct', -2.8, -5.0, -0.6)],
  };
  // oreb_rate stays empty (0 rows)
  stats250.ts_pct = {
    total_clear: 1,
    rows: [makeRow('PHX', 'ts_pct', 3.1, 0.6, 5.7)],
  };
  stats250.dreb_rate = {
    total_clear: 1,
    rows: [makeRow('MIL', 'dreb_rate', 2.6, 0.3, 4.9)],
  };
  // Style stats (neutral, symmetric axis; 6 rows in ast_rate to exercise top-4 drawer)
  stats250.ast_rate = {
    total_clear: 6,
    rows: [
      makeRow('DEN', 'ast_rate', 4.2, 1.0, 7.4, { player_a_id: '9000041', player_b_id: '9000042' }),
      makeRow('LAL', 'ast_rate', -3.1, -5.8, -0.4, { player_a_id: '9000043', player_b_id: '9000044' }),
      makeRow('OKC', 'ast_rate', 2.9, 0.5, 5.3, { player_a_id: '9000045', player_b_id: '9000046' }),
      makeRow('MIA', 'ast_rate', -2.6, -4.9, -0.3, { player_a_id: '9000047', player_b_id: '9000048' }),
      makeRow('BOS', 'ast_rate', 2.3, 0.2, 4.4, { player_a_id: '9000049', player_b_id: '9000050' }),
      makeRow('PHX', 'ast_rate', -2.1, -4.0, -0.2, { player_a_id: '9000051', player_b_id: '9000052' }),
    ],
  };
  stats250.shot_mix = {
    total_clear: 1,
    rows: [makeRow('BOS', 'shot_mix', 5.0, 1.2, 8.8)],
  };
  // usage stays empty at 250

  const stats450 = emptyStats();
  stats450.net_rating = {
    total_clear: 1,
    rows: [makeRow('NYK', 'net_rating', 5.8, 1.2, 10.4, { minutes: 520, strong: true })],
  };

  const stats100 = emptyStats();
  stats100.net_rating = {
    total_clear: 1,
    rows: [makeRow('ATL', 'net_rating', 7.4, 2.1, 12.7, { minutes: 145, strong: false })],
  };

  return {
    generated_at: '2026-12-01T12:00:00Z',
    season: '2026-27',
    top_n: 8,
    minutes_options: [100, 250, 450],
    minutes_default: 250,
    missing_teams: ['CHA', 'WAS'],
    options: [
      { min_minutes: 100, stats: stats100 },
      { min_minutes: 250, stats: stats250 },
      { min_minutes: 450, stats: stats450 },
    ],
  };
}

describe('RotationLeagueGrid', () => {
  let replaceSpy: ReturnType<typeof vi.spyOn>;

  beforeEach(() => {
    mockUseSearchParams.mockReturnValue(new URLSearchParams());
    replaceSpy = vi.spyOn(window.history, 'replaceState');
  });

  afterEach(() => {
    replaceSpy.mockRestore();
    window.history.replaceState(null, '', '/');
  });

  it('renders 9 cells in 3x3 DOM order with mobile order classes putting Style shifters 4th', () => {
    const file = buildLeagueFixture();
    render(<RotationLeagueGrid leagueEstimates={file} />);

    const grid = screen.getByTestId('league-grid');
    expect(grid.className).toContain('grid-cols-1');
    expect(grid.className).toContain('lg:grid-cols-3');
    expect(grid.className).toContain('lg:items-start');

    const cells = Array.from(grid.children) as HTMLElement[];
    expect(cells.map((el) => el.dataset.stat)).toEqual([
      'net_rating',
      'off_rating',
      'def_rating',
      'ts_pct',
      'style',
      'tov_rate',
      'oreb_rate',
      'dreb_rate',
      'opp_efg_pct',
    ]);

    expect(screen.getByTestId('league-cell-net_rating').className).toContain('order-1');
    expect(screen.getByTestId('league-cell-off_rating').className).toContain('order-2');
    expect(screen.getByTestId('league-cell-def_rating').className).toContain('order-3');
    expect(screen.getByTestId('league-cell-style').className).toContain('order-4');
    expect(screen.getByTestId('league-cell-style').className).toContain('lg:order-none');
    expect(screen.getByTestId('league-cell-ts_pct').className).toContain('order-5');
    expect(screen.getByTestId('league-cell-tov_rate').className).toContain('order-6');
    expect(screen.getByTestId('league-cell-oreb_rate').className).toContain('order-7');
    expect(screen.getByTestId('league-cell-dreb_rate').className).toContain('order-8');
    expect(screen.getByTestId('league-cell-opp_efg_pct').className).toContain('order-9');
  });

  it('renders top 4 Impact rows with collapsible drawer, two-line unique names, bars, Strong badge, links, and direction cues', async () => {
    const file = buildLeagueFixture();
    const user = userEvent.setup();
    render(<RotationLeagueGrid leagueEstimates={file} />);

    const netCell = screen.getByTestId('league-cell-net_rating');
    // Top 4 visible by default; remaining 4 behind collapsible drawer
    let netRows = within(netCell).getAllByTestId('league-impact-row');
    expect(netRows).toHaveLength(4);
    expect(screen.queryByTestId('league-cell-status-net_rating')).toBeNull();

    const toggle = within(netCell).getByTestId('league-cell-toggle-net_rating');
    expect(toggle).toHaveTextContent('Show 4 more');
    expect(toggle).toHaveAttribute('aria-expanded', 'false');

    // First net_rating row (+6.2 -> beneficial green ▲) with disambiguated 2-line player names
    const first = netRows[0];
    expect(first).toHaveAttribute('href', '/rotations/nyk?stat=net_rating&min=250');
    expect(first).toHaveAttribute('data-direction', 'beneficial');
    expect(within(first).getByTestId('league-impact-effect')).toHaveTextContent('+6.2 (+1.4 to +11.0)');
    expect(first).toHaveTextContent('NYK');
    const firstNames = within(first).getByTestId('league-pair-names');
    expect(Array.from(firstNames.children).map((el) => el.textContent)).toEqual([
      'Mil. Bridges',
      'S. Gilgeous-Alexander',
    ]);
    expect(firstNames).toHaveAttribute('title', 'Miles Bridges and Shai Gilgeous-Alexander');
    expect(first).toHaveTextContent('641 min');
    expect(within(first).getByTestId('league-row-strong')).toHaveTextContent('Strong');
    const firstCue = within(first).getByTestId('league-direction-cue');
    expect(firstCue).toHaveTextContent('▲');
    expect(firstCue).toHaveAttribute('aria-label', 'beneficial');
    expect(firstCue.className).toContain('text-emerald-400');
    expect(within(first).getByTestId('league-impact-bar')).toHaveAttribute('aria-hidden', 'true');
    expect(within(first).getByTestId('league-impact-zero')).toBeInTheDocument();

    // Second net_rating row (-4.8 -> detrimental red ▼, no Strong badge, colliding Mikal Bridges -> Mik. Bridges)
    const second = netRows[1];
    expect(second).toHaveAttribute('href', '/rotations/bos?stat=net_rating&min=250');
    expect(second).toHaveAttribute('data-direction', 'detrimental');
    expect(within(second).queryByTestId('league-row-strong')).toBeNull();
    const secondNames = within(second).getByTestId('league-pair-names');
    expect(Array.from(secondNames.children).map((el) => el.textContent)).toEqual([
      'Mik. Bridges',
      'T. Center Four',
    ]);
    const secondCue = within(second).getByTestId('league-direction-cue');
    expect(secondCue).toHaveTextContent('▼');
    expect(secondCue).toHaveAttribute('aria-label', 'detrimental');
    expect(secondCue.className).toContain('text-red-400');

    // Expanding the drawer reveals all 8 rows; collapsing returns to 4
    await user.click(toggle);
    expect(toggle).toHaveTextContent('Show fewer');
    expect(toggle).toHaveAttribute('aria-expanded', 'true');
    netRows = within(netCell).getAllByTestId('league-impact-row');
    expect(netRows).toHaveLength(8);

    await user.click(toggle);
    expect(within(netCell).getAllByTestId('league-impact-row')).toHaveLength(4);

    // Lower-is-better flipped stats: def_rating (-4.5 beneficial ▲, +3.9 detrimental ▼); <= 4 rows has no drawer toggle
    const defCell = screen.getByTestId('league-cell-def_rating');
    expect(within(defCell).queryByTestId('league-cell-toggle-def_rating')).toBeNull();
    const defRows = within(defCell).getAllByTestId('league-impact-row');
    expect(defRows[0]).toHaveAttribute('data-direction', 'beneficial');
    expect(defRows[0]).toHaveAttribute('href', '/rotations/orl?stat=def_rating&min=250');
    expect(within(defRows[0]).getByTestId('league-direction-cue')).toHaveTextContent('▲');
    expect(within(defRows[0]).getByTestId('league-direction-cue').className).toContain('text-emerald-400');

    expect(defRows[1]).toHaveAttribute('data-direction', 'detrimental');
    expect(within(defRows[1]).getByTestId('league-direction-cue')).toHaveTextContent('▼');
    expect(within(defRows[1]).getByTestId('league-direction-cue').className).toContain('text-red-400');

    // tov_rate & opp_efg_pct flipped checks
    const tovRows = within(screen.getByTestId('league-cell-tov_rate')).getAllByTestId('league-impact-row');
    expect(tovRows[0]).toHaveAttribute('data-direction', 'beneficial');
    expect(tovRows[1]).toHaveAttribute('data-direction', 'detrimental');

    const oppRows = within(screen.getByTestId('league-cell-opp_efg_pct')).getAllByTestId('league-impact-row');
    expect(oppRows[0]).toHaveAttribute('data-direction', 'beneficial');
  });

  it('shows partial and empty state counts accurately without padding rows', () => {
    const file = buildLeagueFixture();
    render(<RotationLeagueGrid leagueEstimates={file} />);

    expect(screen.getByTestId('league-cell-status-off_rating')).toHaveTextContent(
      'Only 1 pairing clears zero at 250 minutes',
    );
    expect(within(screen.getByTestId('league-cell-off_rating')).getAllByTestId('league-impact-row')).toHaveLength(1);

    expect(screen.getByTestId('league-cell-status-def_rating')).toHaveTextContent(
      'Only 2 pairings clear zero at 250 minutes',
    );

    expect(screen.getByTestId('league-cell-status-oreb_rate')).toHaveTextContent(
      'No pairings clear zero at 250 minutes',
    );
    expect(within(screen.getByTestId('league-cell-oreb_rate')).queryAllByTestId('league-impact-row')).toHaveLength(0);
  });

  it('renders tabbed Style shifters with top-4 drawer, symmetric zero axes, team colors, no direction colors/cues, and links', async () => {
    const file = buildLeagueFixture();
    const user = userEvent.setup();
    render(<RotationLeagueGrid leagueEstimates={file} />);

    const styleCell = screen.getByTestId('league-cell-style');
    expect(styleCell).toHaveTextContent('Style shifters');
    // No green/red direction classes or ▲/▼ cues inside Style shifters
    expect(styleCell.innerHTML).not.toMatch(/emerald|text-red|bg-red|▲|▼/);

    // Tabs render with Assist rate active by default
    const astTab = within(styleCell).getByTestId('league-style-tab-ast_rate');
    const shotTab = within(styleCell).getByTestId('league-style-tab-shot_mix');
    const usageTab = within(styleCell).getByTestId('league-style-tab-usage');
    expect(astTab).toHaveAttribute('aria-selected', 'true');
    expect(shotTab).toHaveAttribute('aria-selected', 'false');
    expect(usageTab).toHaveAttribute('aria-selected', 'false');

    const astBand = within(styleCell).getByTestId('league-style-stat-ast_rate');
    expect(within(styleCell).queryByTestId('league-style-stat-shot_mix')).toBeNull();
    expect(within(styleCell).queryByTestId('league-style-stat-usage')).toBeNull();

    const chart = within(astBand).getByTestId('league-style-chart-ast_rate');
    expect(chart).toHaveAttribute('aria-hidden', 'true');
    expect(within(chart).getByTestId('league-style-zero').style.left).toBe('50%');

    // Top 4 visible in both chart and list, with 2 more behind drawer
    expect(within(chart).getAllByTestId('league-style-dot')).toHaveLength(4);
    const dots = within(chart).getAllByTestId('league-style-dot');
    expect(dots[0]).toHaveAttribute('data-team', 'DEN');
    expect(dots[0]).toHaveAttribute('data-color', NBA_TEAMS_METADATA.DEN.colors.onDark);
    expect(dots[1]).toHaveAttribute('data-team', 'LAL');
    expect(dots[1]).toHaveAttribute('data-color', NBA_TEAMS_METADATA.LAL.colors.onDark);

    const styleLinks = within(astBand).getAllByTestId('league-style-row');
    expect(styleLinks).toHaveLength(4);
    expect(styleLinks[0]).toHaveAttribute('href', '/rotations/den?stat=ast_rate&min=250');
    expect(styleLinks[0]).toHaveTextContent('+4.2 (+1.0 to +7.4)');
    expect(styleLinks[1]).toHaveAttribute('href', '/rotations/lal?stat=ast_rate&min=250');
    const firstStyleNames = within(styleLinks[0]).getByTestId('league-pair-names');
    expect(firstStyleNames.children).toHaveLength(2);

    const styleToggle = within(astBand).getByTestId('league-style-toggle-ast_rate');
    expect(styleToggle).toHaveTextContent('Show 2 more');
    await user.click(styleToggle);
    expect(within(astBand).getAllByTestId('league-style-row')).toHaveLength(6);
    expect(within(chart).getAllByTestId('league-style-dot')).toHaveLength(6);

    expect(within(styleCell).getByTestId('league-style-status-ast_rate')).toHaveTextContent(
      'Only 6 pairings clear zero at 250 minutes',
    );

    // Switching tabs shows Shot mix and Usage cleanly without direction colors
    await user.click(shotTab);
    expect(shotTab).toHaveAttribute('aria-selected', 'true');
    expect(within(styleCell).getByTestId('league-style-status-shot_mix')).toHaveTextContent(
      'Only 1 pairing clears zero at 250 minutes',
    );

    await user.click(usageTab);
    expect(usageTab).toHaveAttribute('aria-selected', 'true');
    expect(within(styleCell).getByTestId('league-style-status-usage')).toHaveTextContent(
      'No pairings clear zero at 250 minutes',
    );
    expect(styleCell.innerHTML).not.toMatch(/emerald|text-red|bg-red|▲|▼/);
  });

  it('updates ?min= via history.replaceState preserving basePath, other params, and hash', async () => {
    window.history.replaceState(null, '', '/front-office/nba/rotations?foo=bar#top');
    const file = buildLeagueFixture();
    const user = userEvent.setup();
    render(<RotationLeagueGrid leagueEstimates={file} />);

    const select = screen.getByTestId('league-grid-min');
    expect(within(select).getAllByRole('option').map((o) => o.textContent)).toEqual(['100', '250', '450+']);
    expect(select).toHaveValue('250');

    await user.selectOptions(select, '450');
    expect(String(replaceSpy.mock.calls.at(-1)?.[2])).toBe('/front-office/nba/rotations?foo=bar&min=450#top');
    const netRow450 = within(screen.getByTestId('league-cell-net_rating')).getByTestId('league-impact-row');
    expect(netRow450).toHaveAttribute('href', '/rotations/nyk?stat=net_rating&min=450');

    // Switching back to default (250) omits ?min=
    await user.selectOptions(select, '250');
    expect(String(replaceSpy.mock.calls.at(-1)?.[2])).toBe('/front-office/nba/rotations?foo=bar#top');
  });

  it('restores valid ?min= from URL and falls back to default for invalid values', () => {
    const file = buildLeagueFixture();
    mockUseSearchParams.mockReturnValue(new URLSearchParams('min=100'));
    const { rerender } = render(<RotationLeagueGrid leagueEstimates={file} />);
    expect(screen.getByTestId('league-grid-min')).toHaveValue('100');
    expect(within(screen.getByTestId('league-cell-net_rating')).getByTestId('league-impact-row')).toHaveAttribute(
      'href',
      '/rotations/atl?stat=net_rating&min=100',
    );

    mockUseSearchParams.mockReturnValue(new URLSearchParams('min=999'));
    rerender(<RotationLeagueGrid leagueEstimates={file} />);
    expect(screen.getByTestId('league-grid-min')).toHaveValue('250');
  });

  it('shows missing-teams note when non-empty and renders methodology#ranked footer link', () => {
    const file = buildLeagueFixture();
    const { rerender } = render(<RotationLeagueGrid leagueEstimates={file} />);

    expect(screen.getByTestId('league-grid-missing-teams')).toHaveTextContent('CHA, WAS');
    const footer = screen.getByTestId('league-grid-footer');
    expect(footer).toHaveTextContent('clear of zero');
    expect(footer).toHaveTextContent('250 minutes together');
    expect(footer).toHaveTextContent('effect size');
    expect(footer).toHaveTextContent('Strong');
    expect(within(footer).getByRole('link', { name: 'How the ranked list works' })).toHaveAttribute(
      'href',
      '/rotations/methodology#ranked',
    );

    rerender(<RotationLeagueGrid leagueEstimates={{ ...file, missing_teams: [] }} />);
    expect(screen.queryByTestId('league-grid-missing-teams')).toBeNull();
  });

  it('shows the missing-file message when null while keeping all 30 team tiles rendered', () => {
    render(
      <>
        <RotationsLanding pilotSlugs={ROTATION_PILOT_TEAM_SLUGS_FALLBACK} dataPublished />
        <RotationLeagueGrid leagueEstimates={null} />
      </>,
    );
    expect(screen.getAllByTestId('rotation-team-tile')).toHaveLength(30);
    expect(screen.getByTestId('rotation-league-grid-missing')).toHaveTextContent(
      ROTATION_LEAGUE_ESTIMATES_MISSING_MESSAGE,
    );
    expect(screen.queryByTestId('league-grid')).toBeNull();
  });
});
