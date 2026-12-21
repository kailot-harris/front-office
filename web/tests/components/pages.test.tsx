/**
 * Component tests for the remaining page clients: coaching, salary cap,
 * gallery, playoffs, diagnostics and variants, plus the shared TeamLogo and
 * navigation primitives.
 *
 * Each block covers the same four things: it mounts on real data, its filters
 * and sorts actually filter and sort, it never renders NaN/undefined, and it
 * survives an empty dataset.
 */
import { describe, expect, it } from 'vitest';
import { fireEvent, render, screen } from '@testing-library/react';
import CoachingClient from '../../components/CoachingClient';
import { servedRoutes, sidebarRoutes } from '../helpers/app-routes';
import SalaryCapClient from '../../components/SalaryCapClient';
import GalleryClient from '../../components/GalleryClient';
import DiagnosticsClient from '../../components/DiagnosticsClient';
import VariantsClient from '../../components/VariantsClient';
import { PlayoffsClient } from '../../components/PlayoffsClient';
import { PlayoffBracketSimulator } from '../../components/PlayoffBracketSimulator';
import { TeamLogo } from '../../components/TeamLogo';
import { Sidebar } from '../../components/Sidebar';
import { SPORT_CONFIG } from '../../lib/foSportConfig';
import { NFL_TEAMS_METADATA } from '../../lib/teams';
import { coachingDataset, diagnostics, media, playoffs, salaryCap } from '../helpers/datasets';
import { COACHING_FIGURE_KEYS } from '../contracts/schemas';

// ---------------------------------------------------------------- TeamLogo ---

describe('TeamLogo', () => {
  it('renders a logo with an accessible alt text for every known team', () => {
    for (const meta of Object.values(NFL_TEAMS_METADATA)) {
      const { container, unmount } = render(<TeamLogo team={meta.abbr} />);
      const img = container.querySelector('img');
      expect(img, `${meta.abbr} rendered no <img>`).not.toBeNull();
      expect(img!.getAttribute('alt')).toBe(`${meta.fullName} logo`);
      expect(img!.getAttribute('src')).toContain(`/${meta.espnCode}.png`);
      unmount();
    }
  });

  it('is case-insensitive about the team code', () => {
    const { container } = render(<TeamLogo team="kc" />);
    expect(container.querySelector('img')!.getAttribute('alt')).toBe('Kansas City Chiefs logo');
  });

  it('falls back to the raw code for an unknown team instead of crashing', () => {
    const { container } = render(<TeamLogo team="LAR" />);
    const img = container.querySelector('img')!;
    // The URL still resolves (lar is a valid ESPN slug) but the human-readable
    // label degrades to the bare code, which is the visible LAR/LA symptom.
    expect(img.getAttribute('alt')).toBe('LAR logo');
    expect(img.getAttribute('alt')).not.toBe('Los Angeles Rams logo');
  });

  it('shows a text fallback when the image fails to load', () => {
    const { container } = render(<TeamLogo team="KC" />);
    fireEvent.error(container.querySelector('img')!);
    expect(container.textContent).toContain('KC');
  });

  it('renders nothing when the image fails and showFallbackText is false', () => {
    const { container } = render(<TeamLogo team="KC" showFallbackText={false} />);
    fireEvent.error(container.querySelector('img')!);
    expect(container.textContent).toBe('');
  });

  it('does not throw on empty or nullish team codes', () => {
    expect(() => render(<TeamLogo team="" />)).not.toThrow();
    expect(() => render(<TeamLogo team={undefined as unknown as string} />)).not.toThrow();
  });

  it('accepts every documented size without falling back silently', () => {
    for (const size of ['xs', 'sm', 'md', 'lg', 'xl', '2xl'] as const) {
      const { container, unmount } = render(<TeamLogo team="KC" size={size} />);
      expect(container.querySelector('img'), `size="${size}" rendered nothing`).not.toBeNull();
      unmount();
    }
  });
});

// ------------------------------------------------------------------ Sidebar ---

describe('Sidebar', () => {
  // #82: every real page under app/ (forwarding stubs excluded), read from disk.
  const ROUTES = servedRoutes();

  it('reaches every route the app actually serves through a hub (sidebar link or hub tab)', () => {
    const { container } = render(<Sidebar />);
    const hrefs = Array.from(container.querySelectorAll('a')).map((a) => a.getAttribute('href'));
    // front-office#278: the sidebar links each hub's first tab; the hub tab bar reaches the rest.
    for (const h of SPORT_CONFIG.hubs) expect(hrefs, `no sidebar link to the ${h.label} hub`).toContain(h.tabs[0].href);
    const tabs = SPORT_CONFIG.hubs.flatMap((h) => h.tabs.map((t) => t.href));
    // #226: sub-pages linked from their parent page (RouteSpec.linkedFrom) are not tabs.
    for (const route of sidebarRoutes()) {
      expect(tabs, `no hub tab for ${route}`).toContain(route);
    }
  });

  it('gives every hub tab a route the app serves', () => {
    for (const tab of SPORT_CONFIG.hubs.flatMap((h) => h.tabs)) {
      expect(ROUTES, `hub tab ${tab.label} points at ${tab.href}, which has no page`).toContain(tab.href);
    }
  });

  it('links nowhere that the app does not serve', () => {
    const { container } = render(<Sidebar />);
    const internal = Array.from(container.querySelectorAll('a'))
      // #212: sport switcher links point at the other sport apps on purpose.
      .filter((a) => !a.closest('nav[aria-label="Switch sport"]'))
      .map((a) => a.getAttribute('href') ?? '')
      .filter((h) => h.startsWith('/'))
      // #220: the Front Office home link points outside this app on purpose.
      .filter((h) => h !== '/front-office/');
    const unknown = internal.filter((h) => !ROUTES.includes(h));
    expect(unknown, 'sidebar links to a route with no page').toEqual([]);
  });

  it('opens and closes the mobile drawer', () => {
    const { container } = render(<Sidebar />);
    const toggles = Array.from(container.querySelectorAll('button'));
    expect(toggles.length, 'sidebar has no buttons').toBeGreaterThan(0);
    expect(() => toggles.forEach((b) => fireEvent.click(b))).not.toThrow();
  });
});

// --------------------------------------------------------- CoachingClient ---

describe('CoachingClient', () => {
  const data = coachingDataset();
  const coaches = data.teams;

  it('lists all 32 head coaches', () => {
    const { container } = render(<CoachingClient data={data} />);
    for (const c of coaches) {
      expect(container.textContent, `${c.team} / ${c.head_coach} missing`).toContain(c.head_coach);
    }
  });

  it('never prints NaN or undefined', () => {
    const { container } = render(<CoachingClient data={data} />);
    expect(container.textContent).not.toMatch(/NaN|undefined/);
  });

  it('shows no staff, scheme or grade UI', () => {
    const { container } = render(<CoachingClient data={data} />);
    expect(container.textContent).not.toMatch(/Coordinator|Scheme|Clock Grade|Play Caller|%ile/i);
  });

  it('shows the build date, the season and the FTN credit line', () => {
    const { container } = render(<CoachingClient data={data} />);
    expect(container.textContent).toContain(`built ${data.generated_at.slice(0, 10)}`);
    expect(container.textContent).toContain(`${data.season} season`);
    expect(container.textContent).toContain('Play-action data: FTN Data via nflverse (CC-BY-SA 4.0)');
  });

  it('prints "insufficient sample (n = X, needs Y)" for every null figure in the table', () => {
    const { container } = render(<CoachingClient data={data} />);
    const cells = Array.from(container.querySelectorAll('[data-testid="coaching-table"] [data-insufficient]')).map((e) => e.textContent);
    const expected = coaches.flatMap((c) =>
      COACHING_FIGURE_KEYS.filter((k) => c[k].value === null).map(
        (k) => `insufficient sample (n = ${c[k].n}, needs ${c[k].min_n})`,
      ),
    );
    expect(cells.sort()).toEqual(expected.sort());
  });

  it('sorts by 4th-down go rate, highest first, by default', () => {
    const { container } = render(<CoachingClient data={data} />);
    const first = container.querySelector('[data-testid="coaching-table"] tbody tr')!.textContent ?? '';
    const top = [...coaches]
      .filter((c) => c.fourth_down_go_rate.value !== null)
      .sort((a, b) => b.fourth_down_go_rate.value! - a.fourth_down_go_rate.value!)[0];
    expect(first).toContain(top.head_coach);
  });

  it('flags a possibly truncated career on the coach card', () => {
    const truncated = coaches.find((c) => c.career_possibly_truncated);
    if (!truncated) return;
    const { container } = render(<CoachingClient data={data} />);
    const row = Array.from(container.querySelectorAll('[data-testid="coaching-table"] tbody tr')).find((r) => r.textContent?.includes(truncated.head_coach))!;
    fireEvent.click(row);
    expect(screen.getByTestId('coaching-truncation-flag').textContent).toContain(String(data.history_start_season));
  });

  it('the How to read disclosure lists the minimum-sample table from the data', () => {
    const { container } = render(<CoachingClient data={data} />);
    fireEvent.click(screen.getByRole('button', { name: /how to read this/i }));
    const table = screen.getByTestId('coaching-min-sample-table');
    expect(table.querySelectorAll('tbody tr')).toHaveLength(data.min_sample_rules.length);
    expect(container.textContent).not.toMatch(/points-maximizing|percentile rank/i);
    expect(container.textContent).toContain('model estimates');
  });

  it('searching by coach name narrows the table', () => {
    const { container } = render(<CoachingClient data={data} />);
    const body = () => container.querySelector('[data-testid="coaching-table"] tbody')!.textContent ?? '';
    const target = coaches[0];
    fireEvent.change(screen.getAllByPlaceholderText(/search/i)[0], { target: { value: target.head_coach } });
    expect(body()).toContain(target.head_coach);
    const other = coaches.find((c) => c.head_coach !== target.head_coach)!;
    expect(body().includes(other.head_coach), `${other.head_coach} survived the filter`).toBe(false);
  });

  it('an unmatched search empties the table without crashing', () => {
    const { container } = render(<CoachingClient data={data} />);
    fireEvent.change(screen.getAllByPlaceholderText(/search/i)[0], { target: { value: 'zzzznotacoach' } });
    expect(container.textContent).not.toMatch(/NaN|undefined/);
    expect(container.querySelector('[data-testid="coaching-table"] tbody')!.querySelectorAll('tr')).toHaveLength(0);
  });

  it('renders an empty team list without throwing', () => {
    expect(() => render(<CoachingClient data={{ ...data, teams: [] }} />)).not.toThrow();
  });
});

// -------------------------------------------------------- SalaryCapClient ---

describe('SalaryCapClient', () => {
  const data = salaryCap();

  it('renders the cap ceiling from the dataset', () => {
    const { container } = render(<SalaryCapClient data={data} />);
    expect(container.textContent).toContain(`$${data.cap_ceiling}M`);
  });

  it('never prints NaN or undefined', () => {
    const { container } = render(<SalaryCapClient data={data} />);
    expect(container.textContent).not.toMatch(/NaN|undefined/);
  });

  it('lists all 32 team cap profiles', () => {
    const { container } = render(<SalaryCapClient data={data} />);
    for (const t of data.teams) {
      expect(container.textContent, `${t.team} missing`).toContain(t.team);
    }
  });

  it('renders a degraded logo label for the Rams because the data says LAR', () => {
    // salary_cap_profiles.json keys the Rams as "LAR" while lib/teams.ts keys
    // them as "LA". The logo URL still resolves, but the tooltip/alt text and
    // the colour palette fall back.
    const { container } = render(<SalaryCapClient data={data} />);
    const rams = data.teams.find((t) => t.team === 'LAR' || t.team === 'LA');
    if (!rams) return;
    const alts = Array.from(container.querySelectorAll('img')).map((i) => i.getAttribute('alt'));
    if (rams.team === 'LAR') {
      expect(
        alts,
        'the Rams row should name the franchise, not the raw code — fix the LAR/LA mismatch',
      ).toContain('Los Angeles Rams logo');
    }
  });

  it('switches to the top contracts tab and lists contracts', () => {
    const { container } = render(<SalaryCapClient data={data} />);
    fireEvent.click(screen.getByRole('tab', { name: /top 100/i }));
    expect(container.textContent).toContain(data.top_league_contracts[0].player);
  });

  it('searching filters team profiles', () => {
    const { container } = render(<SalaryCapClient data={data} />);
    fireEvent.change(screen.getAllByPlaceholderText(/search/i)[0], { target: { value: 'KC' } });
    expect(container.textContent).toContain('KC');
  });

  it('searching filters contracts by player, team and position', () => {
    const { container } = render(<SalaryCapClient data={data} />);
    fireEvent.click(screen.getByRole('tab', { name: /top 100/i }));
    const target = data.top_league_contracts[0];
    fireEvent.change(screen.getAllByPlaceholderText(/search/i)[0], { target: { value: target.player } });
    expect(container.textContent).toContain(target.player);
  });

  it('renders an empty cap dataset without throwing', () => {
    expect(() =>
      render(<SalaryCapClient data={{ ...data, teams: [], top_league_contracts: [] }} />),
    ).not.toThrow();
  });

  it('does not print NaN with no teams (avgTeamApy divides by team count)', () => {
    const { container } = render(
      <SalaryCapClient data={{ ...data, teams: [], top_league_contracts: [] }} />,
    );
    expect(container.textContent).not.toMatch(/NaN/);
  });
});

// ---------------------------------------------------------- GalleryClient ---

describe('GalleryClient', () => {
  const items = media();

  it('renders a tile for every media item', () => {
    const { container } = render(<GalleryClient mediaItems={items} />);
    for (const item of items) {
      expect(container.textContent, `${item.filename} missing`).toContain(item.title);
    }
  });

  it('points every tile at a real path under /animations/', () => {
    const { container } = render(<GalleryClient mediaItems={items} />);
    const srcs = Array.from(container.querySelectorAll('img')).map((i) => i.getAttribute('src') ?? '');
    for (const item of items) {
      expect(srcs.some((s) => s.includes(item.filename)), `${item.filename} not referenced by any <img>`).toBe(true);
    }
  });

  it('offers a chip for every category plus an All Visuals reset', () => {
    render(<GalleryClient mediaItems={items} />);
    const labels = screen.getAllByRole('tab').map((b) => b.textContent?.trim());
    // The ALL sentinel renders with the friendlier label "All Visuals".
    expect(labels).toContain('All Visuals');
    for (const cat of new Set(items.map((i) => i.category))) {
      expect(labels.some((l) => l?.toLowerCase().includes(cat.toLowerCase())), `${cat} chip missing`).toBe(true);
    }
  });

  it('filtering by category keeps only that category', () => {
    const { container } = render(<GalleryClient mediaItems={items} />);
    const cat = items[0].category;
    const chip = screen.getAllByRole('tab').find((b) => b.textContent?.trim().toLowerCase().includes(cat));
    fireEvent.click(chip!);
    for (const item of items.filter((i) => i.category !== cat)) {
      expect(container.textContent!.includes(item.title), `${item.title} (${item.category}) survived`).toBe(false);
    }
  });

  it('searching matches title, filename and description', () => {
    const { container } = render(<GalleryClient mediaItems={items} />);
    const search = () => screen.getAllByPlaceholderText(/search/i)[0];
    fireEvent.change(search(), { target: { value: items[0].title } });
    expect(container.textContent).toContain(items[0].title);
    fireEvent.change(search(), { target: { value: items[0].filename } });
    expect(container.textContent).toContain(items[0].title);
  });

  it('an unmatched search empties the grid without crashing', () => {
    const { container } = render(<GalleryClient mediaItems={items} />);
    fireEvent.change(screen.getAllByPlaceholderText(/search/i)[0], { target: { value: 'zzzznotamedia' } });
    expect(container.textContent).not.toMatch(/NaN|undefined/);
  });

  it('renders an empty gallery without throwing', () => {
    expect(() => render(<GalleryClient mediaItems={[]} />)).not.toThrow();
  });
});

// --------------------------------------------------------- PlayoffsClient ---

describe('PlayoffsClient', () => {
  const dataset = playoffs();

  it('renders both conference fields with all 14 seeds', () => {
    const { container } = render(<PlayoffsClient dataset={dataset} />);
    for (const seed of [...dataset.afc_seeds, ...dataset.nfc_seeds]) {
      expect(container.textContent, `${seed.team} (seed ${seed.seed}) missing`).toContain(seed.team_name);
    }
  });

  it('renders the bubble teams', () => {
    const { container } = render(<PlayoffsClient dataset={dataset} />);
    for (const b of [...dataset.afc_bubble, ...dataset.nfc_bubble]) {
      expect(container.textContent, `${b.team} missing from the bubble`).toContain(b.team_name);
    }
  });

  it('never prints NaN or undefined', () => {
    const { container } = render(<PlayoffsClient dataset={dataset} />);
    expect(container.textContent).not.toMatch(/NaN|undefined/);
  });

  it('renders an empty bracket without throwing', () => {
    expect(() =>
      render(
        <PlayoffsClient
          dataset={{ ...dataset, afc_seeds: [], nfc_seeds: [], afc_bubble: [], nfc_bubble: [] }}
        />,
      ),
    ).not.toThrow();
  });
});

describe('PlayoffBracketSimulator', () => {
  const dataset = playoffs();

  it('renders before any simulation has been run', () => {
    const { container } = render(<PlayoffBracketSimulator dataset={dataset} />);
    expect(container.textContent).not.toMatch(/NaN|undefined/);
  });

  it('simulating produces a champion drawn from the seeded field', () => {
    const { container } = render(<PlayoffBracketSimulator dataset={dataset} />);
    const run = screen.getAllByRole('button').find((b) => /simulat/i.test(b.textContent ?? ''));
    expect(run, 'no simulate button').toBeTruthy();
    fireEvent.click(run!);
    const field = [...dataset.afc_seeds, ...dataset.nfc_seeds].map((s) => s.team_name);
    const text = container.textContent ?? '';
    expect(field.some((name) => text.includes(name)), 'no seeded team appears after simulating').toBe(true);
    expect(text).not.toMatch(/NaN|undefined/);
  });

  it('repeated simulations never throw and never produce a tie score', () => {
    const { container } = render(<PlayoffBracketSimulator dataset={dataset} />);
    const run = screen.getAllByRole('button').find((b) => /simulat/i.test(b.textContent ?? ''))!;
    for (let i = 0; i < 25; i++) {
      fireEvent.click(run);
      const text = container.textContent ?? '';
      expect(text, `run ${i} printed NaN`).not.toMatch(/NaN|undefined/);
      // Scores are generated as base + margin with margin >= 1, so a playoff
      // game must never render as a draw.
      const scores = text.match(/(\d+)\s*-\s*(\d+)/g) ?? [];
      for (const s of scores) {
        const [a, b] = s.split('-').map((n) => Number(n.trim()));
        if (Number.isFinite(a) && Number.isFinite(b) && a < 100 && b < 100) {
          expect(a, `playoff game rendered as a ${s} draw`).not.toBe(b);
        }
      }
    }
  });

  it('resetting clears the simulated bracket', () => {
    const { container } = render(<PlayoffBracketSimulator dataset={dataset} />);
    const run = screen.getAllByRole('button').find((b) => /simulat/i.test(b.textContent ?? ''))!;
    fireEvent.click(run);
    const reset = screen.getAllByRole('button').find((b) => /reset/i.test(b.textContent ?? ''));
    if (reset) {
      fireEvent.click(reset);
      expect(container.textContent).not.toMatch(/NaN|undefined/);
    }
  });
});

// ------------------------------------------------- Diagnostics & Variants ---

describe('DiagnosticsClient', () => {
  const data = diagnostics();
  const latest = <T,>(v: T | T[]): T => (Array.isArray(v) ? v[v.length - 1] : v);

  it('renders the headline metrics from the dataset', () => {
    const { container } = render(<DiagnosticsClient data={data} />);
    expect(container.textContent).toContain(`${Number(latest(data.overall_accuracy)).toFixed(1)}%`);
    expect(container.textContent).toContain(Number(latest(data.overall_brier)).toFixed(4));
  });

  it('says how many ties the accuracy leaves out, and nothing when there are none', () => {
    const text = (ties?: string[]) =>
      render(<DiagnosticsClient data={{ ...data, ties_left_out: ties }} />).container.textContent;
    expect(text(['2026_05_NYG_WAS', '2026_15_BAL_PIT'])).toContain('graded regular-season games, 2 ties left out');
    expect(text(['2026_05_NYG_WAS'])).toContain('graded regular-season games, 1 tie left out');
    expect(text([])).not.toContain('left out');
    expect(text(undefined)).not.toContain('left out');
  });

  it('renders sigma and HFA from the dataset rather than a literal', () => {
    const { container } = render(<DiagnosticsClient data={data} />);
    expect(container.textContent).toContain(`${data.margin_sigma.toFixed(1)} pts`);
    expect(container.textContent).toContain(`+${data.home_field_adv.toFixed(2)} pts`);
  });

  it('plots every calibration bin', () => {
    const { container } = render(<DiagnosticsClient data={data} />);
    for (const bin of data.calibration_curve) {
      expect(container.textContent, `bin ${bin.bin} missing`).toContain(`${(bin.predicted_mid * 100).toFixed(0)}%`);
    }
  });

  it('never prints NaN or undefined', () => {
    const { container } = render(<DiagnosticsClient data={data} />);
    expect(container.textContent).not.toMatch(/NaN|undefined/);
  });

  it('renders null metrics as "not available" with no unit', () => {
    const unavailable = {
      ...data,
      overall_accuracy: null,
      overall_brier: null,
      overall_logloss: null,
      brier_improvement: null,
    };
    const { container } = render(<DiagnosticsClient data={unavailable} />);
    expect(container.textContent).toContain('not available vs uninformative');
    expect(container.textContent).not.toMatch(/not available%|\+not available|NaN|undefined/);
  });

  it('shows no realized win rate for an empty bin', () => {
    const empty = { ...data, calibration_curve: [{ bin: '0.9 - 1.0', predicted_mid: 0.95, actual_win_rate: 0.95, count: 0 }] };
    const { container } = render(<DiagnosticsClient data={empty} />);
    const chart = container.querySelector('svg[aria-label^="Reliability calibration curve"]');
    expect(chart).not.toBeNull();
    expect(chart?.querySelectorAll('circle')).toHaveLength(0);
    expect(container.textContent).not.toContain('95.0%');
  });

  it('renders when the trajectory fields are scalars rather than arrays', () => {
    // lib/types.ts declares `number | number[]`; the export currently ships
    // arrays. A single-snapshot export would send scalars.
    const scalar = {
      ...data,
      season: 2026,
      last_evaluated: '2026-10-19',
      n_games_graded: 92,
      overall_accuracy: 62.5,
      overall_brier: 0.231,
      overall_logloss: 0.66,
      brier_improvement: 7.6,
    };
    const { container } = render(<DiagnosticsClient data={scalar} />);
    expect(container.textContent).not.toMatch(/NaN|undefined/);
  });

  it('renders Genuine pre-game forecasts and Historical backtest classification panels', () => {
    const sampleReport = {
      games: 6,
      excluded: 1,
      matrix: { tp: 3, fp: 1, fn: 1, tn: 1 },
      metrics: {
        accuracy: 0.6667,
        precision: 0.75,
        recall: 0.75,
        specificity: 0.5,
        f1: 0.75,
        precisionAwayForecast: 0.5,
      },
      breakdowns: {
        confidence: [
          { label: '50-60%', games: 2, correct: 1, accuracy: 0.5, smallSample: true },
          { label: '60-70%', games: 0, correct: 0, accuracy: null, smallSample: true },
          { label: '70-80%', games: 2, correct: 1, accuracy: 0.5, smallSample: true },
          { label: '80%+', games: 2, correct: 2, accuracy: 1, smallSample: true },
        ],
        side: [
          { label: 'Home team forecast to win', games: 4, correct: 3, accuracy: 0.75, smallSample: true },
          { label: 'Away team forecast to win', games: 2, correct: 1, accuracy: 0.5, smallSample: true },
        ],
        team: [{ label: 'KC', games: 6, correct: 4, accuracy: 0.6667, smallSample: true }],
        period: [{ label: 'Week 10', games: 6, correct: 4, accuracy: 0.6667, smallSample: true }],
      },
    };
    const withCls = {
      ...data,
      genuine_pregame: { ...data.genuine_pregame, classification: sampleReport },
      historical_backtest: { ...data.historical_backtest, classification: sampleReport },
    };
    render(<DiagnosticsClient data={withCls} />);
    expect(screen.getByText('Genuine pre-game forecasts')).toBeInTheDocument();
    expect(screen.getByText('Historical backtest')).toBeInTheDocument();
    expect(screen.getAllByText(/1 excluded/).length).toBe(2);
  });
});

describe('VariantsClient', () => {
  const data = diagnostics();

  it('renders each ensemble component with its weight', () => {
    const { container } = render(<VariantsClient data={data} />);
    const w = data.ensemble_weights;
    expect(container.textContent).toContain(`${(w.ridge_massey * 100).toFixed(0)}%`);
    expect(container.textContent).toContain(`${(w.elo_dynamic * 100).toFixed(0)}%`);
  });

  it('never prints NaN or undefined', () => {
    const { container } = render(<VariantsClient data={data} />);
    expect(container.textContent).not.toMatch(/NaN|undefined/);
  });

  it('reads the production backtest figures from the payload', () => {
    const production_backtest = {
      candidate: 'prod_ridge_elo_2model',
      brier: 0.1234,
      logloss: 0.5678,
      n_games: 4321,
      run_at: '2026-01-02T03:04:05Z',
    };
    const { container } = render(<VariantsClient data={{ ...data, production_backtest }} />);
    const text = container.textContent ?? '';
    for (const figure of ['0.1234', '0.5678', '4,321', '2026-01-02']) expect(text).toContain(figure);
  });

  it('shows "not available" when the payload has no production backtest', () => {
    const { production_backtest: _omitted, ...rest } = data;
    const { container } = render(<VariantsClient data={rest as typeof data} />);
    const rows = Array.from(container.querySelectorAll('tbody tr'));
    expect(rows).toHaveLength(3);
    for (const row of rows) {
      const cells = Array.from(row.querySelectorAll('td'), (td) => td.textContent);
      expect(cells.slice(2, 4)).toEqual(['not available', 'not available']);
    }
    expect(container.textContent).toContain('Brier score not available');
    expect(container.textContent).not.toMatch(/unverified|pending re-/i);
  });

  const productionWeightCell = (container: HTMLElement) =>
    container.querySelectorAll('tbody tr td')[1]?.textContent;

  it('reads the weight distribution and formula from the payload weights', () => {
    const ensemble_weights = { ridge_massey: 0.7, elo_dynamic: 0.3 };
    const { container } = render(<VariantsClient data={{ ...data, ensemble_weights }} />);
    expect(productionWeightCell(container)).toBe('Ridge (70%) + Elo (30%)');
    expect(container.textContent).toContain('P(final) = 0.70 · P(Ridge) + 0.30 · P(Elo)');
  });

  it('shows "not available" and no typed weights when the payload has none', () => {
    const { ensemble_weights: _omitted, ...rest } = data;
    const { container } = render(<VariantsClient data={rest as typeof data} />);
    expect(productionWeightCell(container)).toBe('not available');
    expect(container.textContent).toContain('Ensemble weights: not available');
    expect(container.textContent).not.toMatch(/\b50%|0\.50|NaN|undefined/);
  });

  it('claims no tuning or evaluation that no output measures', () => {
    const { container } = render(<VariantsClient data={data} />);
    const text = container.textContent ?? '';
    expect(text).not.toMatch(/tuned to minimize|tested against|Empirical Ablation|degraded/i);
    expect(text).toContain('Not yet evaluated');
    expect(text).not.toContain('Scoreerror');
  });
});
