/**
 * League leaders panel (NBA_analytics#254), against the real player_leaders.json
 * plus a hand-made empty card: grouped cards, top 3 expanding to top 10, the
 * position filter, through dates, noise notes, "Not enough games yet", and no
 * link to the (not yet built) methodology page.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { LeagueLeadersPanel, formatLeaderValue } from '@/components/LeagueLeadersPanel';
import type { LeaderCard, PlayerLeadersPayload } from '@/lib/playerLeadersTypes';
import {
  leaderCardReliability,
  type LeaderRowWithScores,
  type PlayerLeadersWithScores,
} from '@/lib/standardScoreDisplay';
import { standardScoreLines, type StandardScoreData } from '@/components/fo-shared/standardScores';
import { ScoreViewProvider, type ScoreView } from '@/components/fo-shared/ScoreViewContext';

const DATA: PlayerLeadersPayload = JSON.parse(
  fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'player_leaders.json'), 'utf8'),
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

  it('every rendered tooltip shows the same value as its row (front-office#451)', async () => {
    renderIn('percentile');
    let checked = 0;
    for (const c of DATA.cards) {
      const el = card(c.key);
      const more = within(el).queryByRole('button', { name: /Show top/ });
      if (more) await userEvent.click(more);
      for (const row of within(el).queryAllByTestId('leader-row')) {
        const tip = within(row).queryByTestId('leader-score-tooltip');
        if (!tip) continue;
        const shown = (within(row).getByTestId('leader-value').textContent ?? '').replace(/^\+/, '').replace(/%$/, '');
        const first = (tip.textContent ?? '').match(/^-?[\d,]+(\.\d+)?/)?.[0];
        expect(first, `${c.key}: ${row.textContent}`).toBe(shown);
        checked++;
      }
    }
    expect(checked).toBeGreaterThan(0);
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

  it('missing file renders an unavailable note', () => {
    render(<LeagueLeadersPanel data={null} />);
    expect(screen.getByTestId('league-leaders')).toHaveTextContent('unavailable');
  });
});
