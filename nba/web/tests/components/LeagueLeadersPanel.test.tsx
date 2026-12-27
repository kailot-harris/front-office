/**
 * League leaders panel (NBA_analytics#254), against the real player_leaders.json
 * plus a hand-made empty card: grouped cards, top 3 expanding to top 10, the
 * position filter, through dates, noise notes, "Not enough games yet", and no
 * link to the (not yet built) methodology page.
 */
import React, { Suspense } from 'react';
import fs from 'fs';
import path from 'path';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { act, fireEvent, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { LeagueLeadersPanel, LeagueLeadersPanelStatic, formatLeaderValue } from '@/components/LeagueLeadersPanel';
import type { LeaderCard, LeaderWindow, PlayerLeadersPayload } from '@/lib/playerLeadersTypes';
import { viewRows } from '@/lib/playerLeadersViews';
import {
  leaderCardReliability,
  type LeaderRowWithScores,
  type PlayerLeadersWithScores,
} from '@/lib/standardScoreDisplay';
import { standardScoreLines, zTypeWords, type StandardScoreData } from '@/components/fo-shared/standardScores';
import { ScoreViewProvider, type ScoreView } from '@/components/fo-shared/ScoreViewContext';

// ?window= in the URL: a per-test search string and a router.replace spy.
const nav = vi.hoisted(() => ({ search: '', replace: (() => undefined) as (url: string, opts?: unknown) => void, pending: null as Promise<void> | null }));
vi.mock('next/navigation', () => ({
  usePathname: () => '/players',
  useRouter: () => ({ replace: (url: string, opts?: unknown) => nav.replace(url, opts), push: () => undefined, prefetch: () => undefined, back: () => undefined }),
  // A pending promise suspends whoever reads the URL: stands in for the static export, where
  // that subtree is left to the client and shows its Suspense fallback until then.
  useSearchParams: () => {
    if (nav.pending) throw nav.pending;
    return new URLSearchParams(nav.search);
  },
}));
afterEach(() => {
  nav.search = '';
  nav.replace = () => undefined;
  nav.pending = null;
});

// PLAYER_LEADERS_FILE: run against another written file (e.g. a schema-2 build in a temp folder).
const DATA: PlayerLeadersPayload = JSON.parse(
  fs.readFileSync(process.env.PLAYER_LEADERS_FILE ?? path.join(process.cwd(), 'public', 'data', 'player_leaders.json'), 'utf8'),
);
/** The panel under the page's score-view provider, starting in the given view. */
const renderIn = (view: ScoreView, data: PlayerLeadersPayload | null = DATA) =>
  render(
    <ScoreViewProvider initialView={view}>
      <LeagueLeadersPanel data={data} />
    </ScoreViewProvider>,
  );
const card = (key: string) => screen.getByTestId(`leader-card-${key}`);
const names = (key: string) => within(card(key)).queryAllByTestId('leader-row').map((li) => li.textContent ?? '');

describe('LeagueLeadersPanel', () => {
  it('renders the six groups and one card per stat', () => {
    render(<LeagueLeadersPanel data={DATA} />);
    for (const g of DATA.groups) expect(screen.getByTestId(`leader-group-${g.key}`)).toBeInTheDocument();
    for (const c of DATA.cards) expect(card(c.key)).toBeInTheDocument();
  });

  it('shows the top 3 and expands to the top 10', async () => {
    const pts = DATA.cards.find((c) => c.key === 'pts')!;
    render(<LeagueLeadersPanel data={DATA} />);
    expect(names('pts')).toHaveLength(Math.min(3, pts.leaders.all.length));
    await userEvent.click(within(card('pts')).getByRole('button', { name: /Show top 10/ }));
    expect(names('pts')).toHaveLength(Math.min(10, pts.leaders.all.length));
    expect(names('pts')[0]).toContain(pts.leaders.all[0].player);
    await userEvent.click(within(card('pts')).getByRole('button', { name: 'Show top 3' }));
    expect(names('pts')).toHaveLength(3);
  });

  it('position filter switches every card to that position list', async () => {
    render(<LeagueLeadersPanel data={DATA} />);
    await userEvent.click(screen.getByTestId('leader-filter-C'));
    expect(screen.getByTestId('leader-filter-C')).toHaveAttribute('aria-pressed', 'true');
    const reb = DATA.cards.find((c) => c.key === 'reb')!;
    expect(names('reb')[0]).toContain(reb.leaders.C[0].player);
    const blk = DATA.cards.find((c) => c.key === 'blk')!;
    expect(names('blk')[0]).toContain(blk.leaders.C[0].player);
  });

  it('cards with a through date show it; noise-note cards carry the note unless hidden', () => {
    render(<LeagueLeadersPanel data={DATA} />);
    const block = (DATA as PlayerLeadersWithScores).standard_scores ?? null;
    for (const c of DATA.cards) {
      if (c.through_date) {
        expect(within(card(c.key)).getByTestId('leader-through')).toHaveTextContent(`Through ${c.through_date}`);
      } else {
        expect(within(card(c.key)).queryByTestId('leader-through')).toBeNull();
      }
      const hidden = leaderCardReliability(c, block) === 'hidden';
      expect(within(card(c.key)).queryByTestId('leader-noise-note') !== null, c.key).toBe(c.noise_note && !hidden);
    }
    expect(screen.getByTestId('league-leaders')).not.toHaveTextContent(/date unavailable/i);
  });

  it('a card with no through date shows no date corner and never says "unavailable" (front-office#450)', () => {
    const rapm = DATA.cards.filter((c) => c.kind === 'rapm').map((c) => ({
      ...c,
      through_date: null,
      through_date_null_reason: 'cache/rapm_ratings_leaders.rds carries no through date.',
    }));
    const withDate = { ...rapm[0], key: 'dated_rapm', through_date: '2026-12-08', through_date_null_reason: null };
    render(<LeagueLeadersPanel data={{ ...DATA, cards: [...rapm, withDate] }} />);
    for (const c of rapm) {
      expect(within(card(c.key)).queryByTestId('leader-through')).toBeNull();
      expect(card(c.key)).not.toHaveTextContent(/unavailable/i);
    }
    expect(within(card('dated_rapm')).getByTestId('leader-through')).toHaveTextContent('Through 2026-12-08');
  });

  it('an empty card shows "Not enough games yet" and its reason', () => {
    const empty = { ...DATA.cards[0], key: 'empty_test', status: 'not_enough_games' as const,
      null_reason: 'No player has reached the scaled minimum yet.', leaders: { all: [], G: [], F: [], C: [] },
      qualified_count: { all: 0, G: 0, F: 0, C: 0 } };
    render(<LeagueLeadersPanel data={{ ...DATA, cards: [empty] }} />);
    expect(within(card('empty_test')).getByTestId('leader-empty')).toHaveTextContent('Not enough games yet');
    expect(within(card('empty_test')).getByTestId('leader-empty')).toHaveTextContent('scaled minimum');
  });

  it('per-game cards state the NBA 70% rule; other cards the scaled full-season bar', () => {
    render(<LeagueLeadersPanel data={DATA} />);
    expect(within(card('pts')).getByTestId('leader-minimum')).toHaveTextContent('Minimum: played in 70% of team games');
    expect(within(card('pts')).getByTestId('leader-minimum')).not.toHaveTextContent('full season');
    expect(within(card('tov')).getByTestId('leader-minimum')).toHaveTextContent(
      'played in 70% of team games and 1,000 minutes over a full season, scaled',
    );
    expect(within(card('ft_pct')).getByTestId('leader-minimum')).toHaveTextContent(
      'Minimum: 250 free throw attempts over a full season, scaled',
    );
  });

  it('methods note states the scaling and traded-player rule and links to the methodology page', () => {
    render(<LeagueLeadersPanel data={DATA} />);
    const methods = screen.getByTestId('leader-methods');
    expect(methods).toHaveTextContent('team games played / 82');
    expect(methods).toHaveTextContent('70% of team games');
    expect(methods).toHaveTextContent('70% of team games (58 of 82)');
    expect(methods).toHaveTextContent('traded player');
    const link = within(methods).getByRole('link', { name: /Full methodology/ });
    expect(link).toHaveAttribute('href', '/players/leaders/methodology');
  });

  it('formats values by card format', () => {
    expect(formatLeaderValue(0.4123, 'pct')).toBe('41.2%');
    expect(formatLeaderValue(27.31, 'rate')).toBe('27.3%');
    expect(formatLeaderValue(1.234, 'rapm')).toBe('+1.23');
    expect(formatLeaderValue(-0.1, 'rapm')).toBe('-0.10');
    expect(formatLeaderValue(31.06, 'per_game')).toBe('31.1');
  });

  it('a row and its tooltip round a value the same way (front-office#451: 1.95 steals, 1.9 vs 2.0)', () => {
    // The tooltip's first line is standardScoreLines() with the leader digits (1; RAPM 2).
    const tipValue = (v: number, digits: number) => standardScoreLines({ value: v, digits } as unknown as StandardScoreData)[0];
    for (const v of [1.95, 0.05, 2.25, 10.45, 31.06, 7.5]) {
      expect(tipValue(v, 1).startsWith(formatLeaderValue(v, 'per_game')), String(v)).toBe(true);
      expect(tipValue(v, 1).startsWith(formatLeaderValue(v, 'rate').replace('%', '')), String(v)).toBe(true);
    }
    expect(formatLeaderValue(1.95, 'per_game')).toBe('2.0');
    for (const v of [0.4125, 0.3335, 0.505]) expect(tipValue(v * 100, 1).startsWith(formatLeaderValue(v, 'pct').replace('%', ''))).toBe(true);
    for (const v of [2.125, -1.005, 0.335]) expect(tipValue(v, 2).startsWith(formatLeaderValue(v, 'rapm').replace('+', ''))).toBe(true);
  });

  // Every card is expanded and every row read: the most DOM work in this file. It runs one card at
  // a time, each rendered on its own, with the cheap queries (a role query rebuilds the
  // accessibility tree on each call; userEvent simulates a whole pointer sequence). Before this, one
  // test did all 21 cards and timed out at 15 s on a slow CI host (2026-12-23 and 2026-12-24). The
  // 'Show top' button's role, name and userEvent behaviour are covered by the expand/collapse test.
  let tooltipRows = 0;
  it.each(DATA.cards.map((c) => [c.key, c] as const))('every rendered tooltip shows the same value as its row: %s (front-office#451)', (_key, c) => {
    renderIn('percentile', { ...DATA, cards: [c] });
    const el = card(c.key);
    const more = within(el).queryByText(/^Show top \d+$/, { selector: 'button' });
    if (more) fireEvent.click(more);
    for (const row of within(el).queryAllByTestId('leader-row')) {
      const tip = within(row).queryByTestId('leader-score-tooltip');
      if (!tip) continue;
      const shown = (within(row).getByTestId('leader-value').textContent ?? '').replace(/^\+/, '').replace(/%$/, '');
      const first = (tip.textContent ?? '').match(/^-?[\d,]+(\.\d+)?/)?.[0];
      expect(first, `${c.key}: ${row.textContent}`).toBe(shown);
      tooltipRows++;
    }
  });
  it('the per-card tooltip tests checked some rows (front-office#451)', () => {
    expect(tooltipRows).toBeGreaterThan(0);
  });

  it('ranked cards show the position percentile beside the unchanged value, with the shared marker for outliers', () => {
    renderIn('percentile');
    const block = (DATA as PlayerLeadersWithScores).standard_scores!;
    expect(block.stats.pts.status).toBe('ranked');
    const pts = DATA.cards.find((c) => c.key === 'pts')!;
    const top = pts.leaders.all[0] as LeaderRowWithScores;
    const row = within(card('pts')).getAllByTestId('leader-row')[0];
    expect(within(row).getByTestId('leader-value')).toHaveTextContent(new RegExp(`^${formatLeaderValue(top.value, 'per_game')}$`));
    expect(within(row).getByTestId('leader-percentile')).toHaveTextContent(
      // Whole-number ordinal, clamped to 1-99 (mid-rank never gives 0 or 100).
      `${Math.min(99, Math.max(1, Math.round(top.percentile_position!)))}`,
    );
    const tip = within(row).getByTestId('leader-score-tooltip');
    expect(tip).toHaveTextContent(/^\d+\.\d points per game/);
    expect(tip).toHaveTextContent(`League: `);
    if (Math.abs(top.z_position!) >= block.outlier_abs_z) {
      expect(within(row).getByRole('img', { name: /^Outlier: .* other guards$/ })).toBeInTheDocument();
    }
    expect(card('pts')).toHaveAttribute('data-score-status', 'ranked');
  });

  it('lower-is-better cards say "fewest" in the tooltip', () => {
    renderIn('percentile');
    const tips = within(card('tov')).getAllByTestId('leader-score-tooltip');
    expect(tips[0]).toHaveTextContent('turnovers per game, fewest leads');
    expect(tips[0]).toHaveTextContent('Lower is better for this stat');
  });

  it('early-read cards grey the value, say "early read" and give the reason, with no percentile', () => {
    renderIn('percentile');
    const block = (DATA as PlayerLeadersWithScores).standard_scores!;
    const early = DATA.cards.filter((c) => block.stats[c.key]?.status === 'early_read');
    expect(early.length).toBeGreaterThan(0);
    for (const c of early) {
      const el = card(c.key);
      expect(el).toHaveAttribute('data-score-status', 'early_read');
      const row = within(el).getAllByTestId('leader-row')[0];
      expect(within(row).getByTestId('leader-value')).toHaveClass('text-fo-muted');
      expect(within(row).getByTestId('leader-early-read')).toHaveTextContent('early read');
      expect(within(row).getByTestId('leader-score-tooltip')).toHaveTextContent('Early read. Not ranked yet:');
      expect(within(el).queryAllByTestId('leader-percentile')).toHaveLength(0);
      expect(within(el).queryAllByTestId('outlier-marker')).toHaveLength(0);
    }
  });

  it('hidden box-score cards keep their raw values and show no percentile UI', () => {
    render(<LeagueLeadersPanel data={DATA} />);
    const block = (DATA as PlayerLeadersWithScores).standard_scores!;
    // RAPM cards follow the reliability rule instead (next test).
    const hidden = DATA.cards.filter((c) => c.kind !== 'rapm' && block.stats[c.key]?.status === 'hidden');
    expect(hidden.length).toBeGreaterThan(0);
    for (const c of hidden) {
      const el = card(c.key);
      const rows = within(el).getAllByTestId('leader-row');
      expect(within(rows[0]).getByTestId('leader-value')).toHaveTextContent(formatLeaderValue(c.leaders.all[0].value, c.format));
      expect(within(el).queryAllByRole('button', { name: /percentile|early read/ })).toHaveLength(0);
      expect(within(el).queryAllByTestId('leader-score-button')).toHaveLength(0);
    }
  });

  it('RAPM cards follow the reliability rule: early read unranked with the sample, hidden below 0.5 (front-office#451)', () => {
    renderIn('raw');
    const block = (DATA as PlayerLeadersWithScores).standard_scores!;
    const rapm = DATA.cards.filter((c) => c.kind === 'rapm');
    expect(rapm.map((c) => c.key).sort()).toEqual(['drapm', 'orapm', 'total_rapm']);
    for (const c of rapm) {
      const el = card(c.key);
      const state = leaderCardReliability(c, block);
      expect(state, c.key).not.toBeNull();
      if (state === 'ranked') continue;
      // Never a rank number below the bar.
      for (const r of within(el).queryAllByTestId('leader-rank')) expect(r).toHaveTextContent(/^–unranked$/);
      expect(within(el).getByTestId('leader-reliability-note')).not.toHaveTextContent(/^$/);
      if (state === 'early_read') {
        const rows = within(el).getAllByTestId('leader-row');
        const first = c.leaders.all[0];
        expect(within(rows[0]).getByTestId('leader-value')).toHaveClass('text-fo-muted');
        expect(within(rows[0]).getByTestId('leader-early-read')).toHaveTextContent('early read');
        expect(within(rows[0]).getByTestId('leader-early-read-sample')).toHaveTextContent(first.sample.toLocaleString('en-US'));
        expect(within(el).queryAllByTestId('outlier-marker')).toHaveLength(0);
      } else {
        expect(within(el).queryAllByTestId('leader-row')).toHaveLength(0);
        expect(within(el).getByTestId('leader-hidden')).toHaveTextContent('below the reliability bar');
        expect(within(el).queryByTestId('leader-noise-note')).toBeNull();
        expect(within(el).queryByRole('button', { name: /Show top/ })).toBeNull();
      }
    }
    // Study figures (leader_methodology.json): defensive and total RAPM stay below 0.5.
    expect(leaderCardReliability(rapm.find((c) => c.key === 'drapm')!, block)).toBe('hidden');
    expect(leaderCardReliability(rapm.find((c) => c.key === 'total_rapm')!, block)).toBe('hidden');
  });

  it('a RAPM card is ranked only when its stat is ranked; no figure counts as below the bar', () => {
    const block = (DATA as PlayerLeadersWithScores).standard_scores!;
    const base = DATA.cards.find((c) => c.key === 'orapm')!;
    const rows = [
      { ...base.leaders.all[0], rank: 1 },
      { ...(base.leaders.all[1] ?? base.leaders.all[0]), player_id: 'second', rank: 2 },
    ];
    const mk = (key: string, status: LeaderCard['reliability_status']): LeaderCard => ({
      ...base, key, reliability_status: status, reliability_note: null,
      leaders: { all: rows, G: [], F: [], C: [] }, qualified_count: { all: 2, G: 0, F: 0, C: 0 },
    });
    const ranked = { ...block.stats.orapm, status: 'ranked' as const, split_half_agreement: 0.71 };
    const stats = { ...block.stats, ranked_rapm: ranked, early_rapm: { ...ranked, status: 'early_read' as const } };
    const data = {
      ...DATA,
      standard_scores: { ...block, stats },
      cards: [mk('ranked_rapm', 'ranked'), mk('early_rapm', 'early_read'), mk('nofig_rapm', null)],
    } as PlayerLeadersWithScores;
    render(<LeagueLeadersPanel data={data} />);
    expect(within(card('ranked_rapm')).getAllByTestId('leader-rank').map((r) => r.textContent)).toEqual(['1', '2']);
    expect(within(card('early_rapm')).getAllByTestId('leader-rank').map((r) => r.textContent)).toEqual(['–unranked', '–unranked']);
    expect(within(card('nofig_rapm')).queryAllByTestId('leader-row')).toHaveLength(0);
    expect(within(card('nofig_rapm')).getByTestId('leader-hidden')).toBeInTheDocument();
  });

  it('without a standard_scores block the cards look as before', () => {
    // eslint-disable-next-line @typescript-eslint/no-unused-vars
    const { standard_scores, ...rest } = DATA as PlayerLeadersWithScores;
    render(<LeagueLeadersPanel data={rest} />);
    expect(screen.queryAllByTestId('leader-score-button')).toHaveLength(0);
    expect(screen.queryByTestId('leader-percentile-note')).toBeNull();
  });

  it('raw view (default): values as before, the marker for outliers, "early read" without a tooltip, no percentile', () => {
    renderIn('raw');
    const block = (DATA as PlayerLeadersWithScores).standard_scores!;
    expect(screen.queryAllByTestId('leader-score-button')).toHaveLength(0);
    expect(screen.queryAllByTestId('leader-percentile')).toHaveLength(0);
    expect(screen.queryAllByTestId('leader-z')).toHaveLength(0);
    expect(document.querySelectorAll('[role="tooltip"]')).toHaveLength(0);
    const pts = DATA.cards.find((c) => c.key === 'pts')!;
    const top = pts.leaders.all[0] as LeaderRowWithScores;
    const row = within(card('pts')).getAllByTestId('leader-row')[0];
    expect(within(row).getByTestId('leader-value')).toHaveTextContent(new RegExp(`^${formatLeaderValue(top.value, 'per_game')}$`));
    expect(within(row).getByTestId('leader-value')).toHaveClass('text-orange-300');
    // Every marker on the cards is a ranked per-position outlier.
    for (const c of DATA.cards) {
      const shown = c.leaders.all.slice(0, 3) as LeaderRowWithScores[];
      const expected = block.stats[c.key]?.status === 'ranked'
        ? shown.filter((r) => typeof r.z_position === 'number' && typeof r.percentile_position === 'number' && Math.abs(Math.round(r.z_position * 100) / 100) >= block.outlier_abs_z).length
        : 0;
      expect(within(card(c.key)).queryAllByTestId('outlier-marker'), c.key).toHaveLength(expected);
    }
    const early = DATA.cards.find((c) => block.stats[c.key]?.status === 'early_read')!;
    const earlyRow = within(card(early.key)).getAllByTestId('leader-row')[0];
    expect(within(earlyRow).getByTestId('leader-value')).toHaveClass('text-fo-muted');
    expect(within(earlyRow).getByTestId('leader-early-read')).toHaveTextContent('early read');
    // The marker CSS is on the page once (the provider), never per marker.
    expect(document.querySelectorAll('style')).toHaveLength(1);
  });

  it('z view: the value, then its position z with the shared tooltip', () => {
    renderIn('z');
    const pts = DATA.cards.find((c) => c.key === 'pts')!;
    const top = pts.leaders.all[0] as LeaderRowWithScores;
    const row = within(card('pts')).getAllByTestId('leader-row')[0];
    expect(within(row).getByTestId('leader-value')).toHaveTextContent(formatLeaderValue(top.value, 'per_game'));
    const sign = top.z_position! > 0 ? '+' : top.z_position! < 0 ? '−' : '';
    expect(within(row).getByTestId('leader-z')).toHaveTextContent(`z ${sign}${Math.abs(top.z_position!).toFixed(2)}`);
    expect(within(row).queryByTestId('leader-percentile')).toBeNull();
    expect(within(row).getByTestId('leader-score-tooltip')).toHaveTextContent(/^\d+\.\d points per game/);
  });


  // Needs a schema-2 file (windows and the player table). The committed file can
  // be schema 1 until the 09:00 build writes schema 2; then this block is skipped,
  // as the contract's content-gated blocks are.
  describe.skipIf(!DATA.windows || !DATA.players)('game windows and filters (leaders windows)', () => {
    const WINDOW_STATS = ['pts', 'fg3m', 'ast', 'reb', 'stl', 'blk'];
    const w9 = DATA.windows?.find((w) => w.games === 9) as NonNullable<PlayerLeadersPayload['windows']>[number];

    it('default render: All season pressed, cards equal today\'s output', () => {
      render(<LeagueLeadersPanel data={DATA} />);
      expect(screen.getByTestId('league-leaders')).toHaveAttribute('id', 'leaders');
      expect(screen.getByTestId('leader-window-season')).toHaveAttribute('aria-pressed', 'true');
      for (const k of [5, 9, 18]) expect(screen.getByTestId(`leader-window-${k}`)).toHaveAttribute('aria-pressed', 'false');
      expect(screen.getByTestId('leader-conf-all')).toHaveAttribute('aria-pressed', 'true');
      expect(screen.getByTestId('leader-players-all')).toHaveAttribute('aria-pressed', 'true');
      for (const c of DATA.cards) {
        const shown = names(c.key);
        const block = (DATA as PlayerLeadersWithScores).standard_scores ?? null;
        const expected = leaderCardReliability(c, block) === 'hidden' ? [] : c.leaders.all.slice(0, 3);
        expect(shown, c.key).toHaveLength(expected.length);
        expected.forEach((r, i) => expect(shown[i], c.key).toContain(r.player));
      }
      expect(screen.queryAllByTestId('leader-season-only')).toHaveLength(0);
      expect(screen.queryAllByTestId('leader-short-list')).toHaveLength(0);
      expect(screen.queryAllByTestId('leader-window-subtitle')).toHaveLength(0);
    });

    it('Last 9 shows window rows for the six stats and "All season only" on the other cards', async () => {
      const replace = vi.fn();
      nav.replace = replace;
      render(<LeagueLeadersPanel data={DATA} />);
      await userEvent.click(screen.getByTestId('leader-window-9'));
      expect(screen.getByTestId('leader-window-9')).toHaveAttribute('aria-pressed', 'true');
      expect(replace).toHaveBeenCalledWith('/players?window=9', { scroll: false });
      for (const c of DATA.cards) {
        const el = card(c.key);
        if (WINDOW_STATS.includes(c.key)) {
          const wc = w9.cards![c.key];
          expect(within(el).queryByTestId('leader-season-only'), c.key).toBeNull();
          expect(within(el).getByTestId('leader-window-subtitle')).toHaveTextContent(`Last 9 games, through ${w9.through_date}`);
          if (wc.reliability_status === 'hidden') continue;
          const expected = viewRows(DATA, wc, 'all', 'all', 'all').slice(0, 3);
          const shown = names(c.key);
          expect(shown, c.key).toHaveLength(expected.length);
          expected.forEach((r, i) => expect(shown[i], c.key).toContain(r.player));
        } else {
          expect(within(el).getByTestId('leader-season-only'), c.key).toHaveTextContent('All season only');
          expect(within(el).queryByTestId('leader-window-subtitle')).toBeNull();
        }
      }
      // A ranked window card ranks; back to All season restores the season rows.
      expect(within(card('pts')).getAllByTestId('leader-rank')[0]).toHaveTextContent('1');
      await userEvent.click(screen.getByTestId('leader-window-season'));
      expect(replace).toHaveBeenLastCalledWith('/players', { scroll: false });
      expect(names('pts')[0]).toContain(DATA.cards.find((c) => c.key === 'pts')!.leaders.all[0].player);
    });

    it('East + Rookies shows the East.rookies.all rows, with "N qualify" on a short list', async () => {
      render(<LeagueLeadersPanel data={DATA} />);
      await userEvent.click(screen.getByTestId('leader-conf-East'));
      await userEvent.click(screen.getByTestId('leader-players-rookies'));
      expect(screen.getByTestId('leader-conf-East')).toHaveAttribute('aria-pressed', 'true');
      expect(screen.getByTestId('leader-players-rookies')).toHaveAttribute('aria-pressed', 'true');
      let short = 0;
      for (const key of ['pts', 'reb', 'fg3_pct', 'tov']) {
        const c = DATA.cards.find((x) => x.key === key)!;
        const view = c.views!['East.rookies.all']!;
        const expected = viewRows(DATA, c, 'East', 'rookies', 'all').slice(0, 3);
        const shown = names(key);
        expect(shown, key).toHaveLength(expected.length);
        expected.forEach((r, i) => expect(shown[i], key).toContain(r.player));
        const note = within(card(key)).queryByTestId('leader-short-list');
        if (view.count < 10) {
          expect(note, key).toHaveTextContent(`${view.count} qualify`);
          short++;
        } else expect(note, key).toBeNull();
      }
      expect(short).toBeGreaterThan(0);
    });

    it('filters apply in a window view too', async () => {
      render(<LeagueLeadersPanel data={DATA} />);
      await userEvent.click(screen.getByTestId('leader-window-9'));
      await userEvent.click(screen.getByTestId('leader-conf-West'));
      const expected = viewRows(DATA, w9.cards!.pts, 'West', 'all', 'all').slice(0, 3);
      expect(expected.length).toBeGreaterThan(0);
      const shown = names('pts');
      expected.forEach((r, i) => expect(shown[i]).toContain(r.player));
    });

    it('a waiting window shows "Opens after 150 league games"', async () => {
      const waiting: LeaderWindow = { games: 5, status: 'waiting', league_games: 40, opens_after_league_games: 150, through_date: null };
      const data = { ...DATA, windows: [waiting, ...DATA.windows!.filter((w) => w.games !== 5)] };
      render(<LeagueLeadersPanel data={data} />);
      await userEvent.click(screen.getByTestId('leader-window-5'));
      expect(screen.getByTestId('leader-window-waiting')).toHaveTextContent('Opens after 150 league games');
      // Cards keep their season rows meanwhile.
      expect(names('pts')[0]).toContain(DATA.cards.find((c) => c.key === 'pts')!.leaders.all[0].player);
    });

    it('?window=7 renders All season with no console error; ?window=18 opens Last 18', () => {
      const err = vi.spyOn(console, 'error');
      nav.search = 'window=7';
      const { unmount } = render(<LeagueLeadersPanel data={DATA} />);
      expect(screen.getByTestId('leader-window-season')).toHaveAttribute('aria-pressed', 'true');
      expect(screen.queryAllByTestId('leader-window-subtitle')).toHaveLength(0);
      expect(err).not.toHaveBeenCalled();
      err.mockRestore();
      unmount();
      nav.search = 'window=18';
      render(<LeagueLeadersPanel data={DATA} />);
      expect(screen.getByTestId('leader-window-18')).toHaveAttribute('aria-pressed', 'true');
    });

    it('an early-read window card greys its rows, shows no ranks and its note; a hidden one says why', async () => {
      render(<LeagueLeadersPanel data={DATA} />);
      await userEvent.click(screen.getByTestId('leader-window-5'));
      const w5 = DATA.windows!.find((w) => w.games === 5)!;
      const early = Object.values(w5.cards!).filter((c) => c.reliability_status === 'early_read');
      const hidden = Object.values(w5.cards!).filter((c) => c.reliability_status === 'hidden');
      expect(early.length).toBeGreaterThan(0);
      for (const wc of early) {
        const el = card(wc.key);
        const rows = within(el).getAllByTestId('leader-row');
        expect(rows.length).toBeGreaterThan(0);
        for (const r of within(el).getAllByTestId('leader-rank')) expect(r).toHaveTextContent(/^–unranked$/);
        expect(within(rows[0]).getByTestId('leader-value')).toHaveClass('text-fo-muted');
        expect(within(el).getByTestId('leader-reliability-note')).toHaveTextContent(wc.note!);
      }
      for (const wc of hidden) {
        const el = card(wc.key);
        expect(within(el).queryAllByTestId('leader-row')).toHaveLength(0);
        expect(within(el).getByTestId('leader-hidden')).toHaveTextContent('Not stable enough over the last 5 games');
      }
    });

    it('score views use the window rows\' own percentile', async () => {
      renderIn('percentile');
      await userEvent.click(screen.getByTestId('leader-window-9'));
      const top = viewRows(DATA, w9.cards!.pts, 'all', 'all', 'all')[0] as LeaderRowWithScores;
      const row = within(card('pts')).getAllByTestId('leader-row')[0];
      expect(within(row).getByTestId('leader-percentile')).toHaveTextContent(
        `${Math.min(99, Math.max(1, Math.round(top.percentile_position!)))}`,
      );
    });

    it('window tooltips describe the window: its label and peer count, never the season\'s or the season minimum', async () => {
      renderIn('percentile');
      await userEvent.click(screen.getByTestId('leader-window-9'));
      const block = (DATA as PlayerLeadersWithScores).standard_scores!;
      const wc = w9.cards!.pts;
      const top = viewRows(DATA, wc, 'all', 'all', 'all')[0];
      const pos = top.position_group!;
      const windowCount = wc.views![`all.all.${pos}`]!.count;
      const seasonCount = block.stats.pts.peer_groups.position![pos];
      expect(windowCount).not.toBe(seasonCount);
      const tip = within(within(card('pts')).getAllByTestId('leader-row')[0]).getByTestId('leader-score-tooltip');
      const text = tip.textContent ?? '';
      expect(text).toContain(`(${windowCount.toLocaleString('en-US')} qualified, last 9 games)`);
      expect(text).not.toContain(block.season);
      expect(text).not.toContain(`${seasonCount.toLocaleString('en-US')} qualified`);
      expect(text).not.toMatch(/minimum/i);
      expect(text).toContain('Sample: 9 games');
      // The z line names the window's own scale (the season's pts scale differs).
      expect(wc.z_type).toBeTruthy();
      expect(text).toContain(`(${zTypeWords(wc.z_type)})`);
      // A season-only card keeps its season wording.
      const ft = within(within(card('ft_pct')).getAllByTestId('leader-row')[0]).queryByTestId('leader-score-tooltip');
      if (ft) expect(ft.textContent).toContain(block.season);
    });

    it('window tooltips leave out the z line and the league z when the window card has no z_type', async () => {
      const cards = Object.fromEntries(Object.entries(w9.cards!).map(([k, c]) => [k, { ...c, z_type: null }]));
      const data = { ...DATA, windows: DATA.windows!.map((w) => (w.games === 9 ? { ...w, cards } : w)) };
      renderIn('percentile', data);
      await userEvent.click(screen.getByTestId('leader-window-9'));
      const tip = within(within(card('pts')).getAllByTestId('leader-row')[0]).getByTestId('leader-score-tooltip');
      const text = tip.textContent ?? '';
      expect(text).toContain('last 9 games');
      expect(text).not.toMatch(/z = /);
      expect(text).not.toMatch(/\((standard|square-root scale|log scale|log-odds scale|rank-based)\)/);
    });

    it('window cards show the qualifying line from methods.windows; season cards keep their minimum', async () => {
      const mw = DATA.methods.windows!;
      expect(mw).toBeTruthy();
      const first = render(<LeagueLeadersPanel data={DATA} />);
      expect(screen.queryAllByTestId('leader-window-qualifying')).toHaveLength(0);
      await userEvent.click(screen.getByTestId('leader-window-9'));
      expect(within(card('pts')).getByTestId('leader-window-qualifying')).toHaveTextContent(
        `Qualifying: 9+ games, ${mw.min_minutes_per_game}+ minutes a game over the last 9 and a game in the last ${mw.active_days} days`,
      );
      expect(within(card('pts')).queryByTestId('leader-minimum')).toBeNull();
      // A season-only card in a window view keeps its season minimum and no window line.
      expect(within(card('ft_pct')).queryByTestId('leader-window-qualifying')).toBeNull();
      expect(within(card('ft_pct')).getByTestId('leader-minimum')).toBeInTheDocument();
      first.unmount();
      // No window rules in the file: no qualifying line.
      const { windows: _w, ...methods } = DATA.methods;
      void _w;
      render(<LeagueLeadersPanel data={{ ...DATA, methods }} />);
      await userEvent.click(screen.getByTestId('leader-window-9'));
      expect(within(card('pts')).getByTestId('leader-window-subtitle')).toBeInTheDocument();
      expect(screen.queryAllByTestId('leader-window-qualifying')).toHaveLength(0);
    });

    it('an early-read window card with no note uses the game-window study text, not the season one', async () => {
      const w5 = DATA.windows!.find((w) => w.games === 5)!;
      const earlyKey = Object.values(w5.cards!).find((c) => c.reliability_status === 'early_read')!.key;
      const cards = { ...w5.cards!, [earlyKey]: { ...w5.cards![earlyKey], note: null } };
      const data = { ...DATA, windows: DATA.windows!.map((w) => (w.games === 5 ? { ...w, cards } : w)) };
      render(<LeagueLeadersPanel data={data} />);
      await userEvent.click(screen.getByTestId('leader-window-5'));
      const note = within(card(earlyKey)).getByTestId('leader-reliability-note');
      expect(note).toHaveTextContent(DATA.methods.windows!.early_read_text!);
      expect(note).not.toHaveTextContent(/season/i);
      const seasonCard = DATA.cards.find((c) => c.key === earlyKey)!;
      if (seasonCard.reliability_note) expect(note).not.toHaveTextContent(seasonCard.reliability_note);
    });

    it('the score note names the window in a window view, and the season otherwise', async () => {
      const block = (DATA as PlayerLeadersWithScores).standard_scores!;
      for (const v of ['percentile', 'z'] as const) {
        const { unmount } = renderIn(v);
        expect(screen.getByTestId('leader-percentile-note')).toHaveTextContent(block.season);
        expect(screen.getByTestId('leader-percentile-note')).not.toHaveTextContent('last 9 games');
        await userEvent.click(screen.getByTestId('leader-window-9'));
        const note = screen.getByTestId('leader-percentile-note');
        expect(note, v).toHaveTextContent('over the last 9 games');
        expect(note, v).not.toHaveTextContent(`(G, F or C), ${block.season}`);
        expect(note, v).toHaveTextContent('All season only');
        unmount();
      }
    });

    it('a hidden window card with no note says "Not stable enough" once', async () => {
      const w5 = DATA.windows!.find((w) => w.games === 5)!;
      const hiddenKey = Object.values(w5.cards!).find((c) => c.reliability_status === 'hidden')!.key;
      const cards = { ...w5.cards!, [hiddenKey]: { ...w5.cards![hiddenKey], note: null } };
      const data = { ...DATA, windows: DATA.windows!.map((w) => (w.games === 5 ? { ...w, cards } : w)) };
      render(<LeagueLeadersPanel data={data} />);
      await userEvent.click(screen.getByTestId('leader-window-5'));
      const text = card(hiddenKey).textContent ?? '';
      expect(text.split('Not stable enough over the last 5 games').length - 1).toBe(1);
      // No note: no note paragraph repeating the box.
      expect(within(card(hiddenKey)).queryByTestId('leader-reliability-note')).toBeNull();
    });

    it('schema-1 data (no windows, views or player table) renders All season and hides the new controls', () => {
      const { windows, players, filters, default_window, team_conferences, recent_games, ...rest } = DATA;
      void windows; void players; void filters; void default_window; void team_conferences; void recent_games;
      const v1 = { ...rest, schema_version: 1, cards: DATA.cards.map(({ views, ...c }) => (void views, c)) } as PlayerLeadersPayload;
      nav.search = 'window=9';
      render(<LeagueLeadersPanel data={v1} />);
      expect(screen.queryByTestId('leader-window-season')).toBeNull();
      expect(screen.queryByTestId('leader-window-9')).toBeNull();
      expect(screen.queryByTestId('leader-conf-all')).toBeNull();
      expect(screen.queryByTestId('leader-players-all')).toBeNull();
      expect(screen.getByTestId('leader-filter-all')).toBeInTheDocument();
      expect(names('pts')[0]).toContain(DATA.cards.find((c) => c.key === 'pts')!.leaders.all[0].player);
      expect(screen.queryAllByTestId('leader-season-only')).toHaveLength(0);
    });

    it('no betting or "hot"/"predict"/"trend" wording in any view', async () => {
      render(<LeagueLeadersPanel data={DATA} />);
      for (const k of [5, 9, 18]) {
        await userEvent.click(screen.getByTestId(`leader-window-${k}`));
        const text = screen.getByTestId('league-leaders').textContent ?? '';
        expect(text).not.toMatch(/\b(hot|predict\w*|trend\w*|bets?|betting|wagers?)\b/i);
      }
    });
  });

  it('missing file renders an unavailable note', () => {
    render(<LeagueLeadersPanel data={null} />);
    expect(screen.getByTestId('league-leaders')).toHaveTextContent('unavailable');
  });
});

// NBA_analytics#634: the page wraps the panel in Suspense with the static stand-in as
// fallback. Reading the URL must not swap the panel, or an open note snaps shut.
describe('LeagueLeadersPanel while the URL is still unread', () => {
  it('keeps the same panel, and an open methods note, when the URL arrives', async () => {
    let arrive!: () => void;
    nav.pending = new Promise<void>((resolve) => (arrive = resolve));
    nav.search = 'window=9';
    render(
      <Suspense fallback={<LeagueLeadersPanelStatic data={DATA} />}>
        <LeagueLeadersPanel data={DATA} />
      </Suspense>,
    );
    const methods = screen.getByTestId('leader-methods') as HTMLDetailsElement;
    methods.open = true;
    await act(async () => {
      nav.pending = null;
      arrive();
    });
    if (DATA.windows?.length) expect(screen.getByTestId('leader-window-9')).toHaveAttribute('aria-pressed', 'true');
    expect(screen.getByTestId('leader-methods')).toBe(methods);
    expect(methods.open).toBe(true);
  });
});
