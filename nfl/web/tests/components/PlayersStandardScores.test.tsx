/**
 * NFL Players hub percentiles and z-scores (front-office#386). Card definitions, stat
 * metadata and the QB table come from the published player_leaders.json,
 * player_qb_profiles.json and their blocks. Each stat's status and the leader rows are
 * fixed here, because both change with the season and the reliability study (#503):
 * - the raw view (default, and every view before the launch date) is the page as before:
 *   no figure, no "early read", no marker, same markup;
 * - percentile and z views show the published figures, "early read" on early-read cards,
 *   nothing on hidden or pending cards, and the marker at |z_position| >= 2;
 * - the switcher, the panel's leader list, the QB table and the methodology table.
 */
import React from 'react';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { cleanup, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { LeagueLeadersPanel } from '../../components/LeagueLeadersPanel';
import {
  SCORE_VIEW_LAUNCH,
  SCORE_VIEW_STORAGE_KEY,
  ScoreViewProvider,
  scoreViewLaunched,
  type ScoreView,
} from '@/components/fo-shared/ScoreViewContext';
import { ScoreViewSwitcher } from '@/components/fo-shared/ScoreViewSwitcher';
import PlayersClient from '../../components/PlayersClient';
import { StandardScoresMethodology } from '../../components/StandardScoresMethodology';
import { formatZ, percentileOrdinal, type StandardScoresBlock } from '../../components/fo-shared';
import {
  leaderScore,
  positionPeerLabel,
  qbScore,
  standardScoreMethodRows,
  type LeaderRowWithScores,
  type PlayerLeadersWithScores,
} from '../../lib/standardScoreDisplay';
import type { QbProfile } from '../../lib/types';
import { loadRaw } from '../helpers/datasets';

const PUBLISHED = loadRaw('player_leaders.json') as PlayerLeadersWithScores;
const PUBLISHED_BLOCK = PUBLISHED.standard_scores as StandardScoresBlock;
const QBS = loadRaw('player_qb_profiles.json') as QbProfile[];
const PUBLISHED_QB_BLOCK = (loadRaw('player_qb_profiles.standard_scores.json') as { standard_scores: StandardScoresBlock })
  .standard_scores;

// Stats not named here are 'hidden'.
const FIXED_STATUS: Record<string, 'ranked' | 'early_read' | 'pending_335'> = {
  pass_ypg: 'ranked',
  rush_ypg: 'ranked',
  rec_ypg: 'ranked',
  pass_succ: 'early_read',
  sack_rate: 'early_read',
  catch_rate: 'early_read',
  pass_td: 'pending_335',
  off_epa_roll: 'pending_335',
  off_cpoe_roll: 'pending_335',
};
const fixedBlock = (block: StandardScoresBlock): StandardScoresBlock => ({
  ...block,
  stats: Object.fromEntries(
    Object.entries(block.stats).map(([key, meta]) => {
      const status = FIXED_STATUS[key] ?? 'hidden';
      return [key, { ...meta, status, sample_minimum: status === 'pending_335' ? null : meta.sample_minimum }];
    }),
  ),
});

// Three rows per card: an outlier, a row inside the threshold and a row with no figures.
const fixedRow = (n: number, value: number, percentile: number | null, z: number | null): LeaderRowWithScores => ({
  rank: n,
  player_id: `fixed-${n}`,
  player: `Fixed Player ${n}`,
  team: 'GB',
  position: 'QB',
  position_group: 'QB',
  value,
  sample: 100,
  required: 50,
  team_games_played: 10,
  percentile_position: percentile,
  z_position: z,
  percentile_league: percentile,
  z_league: z,
});
const FIXED_ROWS = [fixedRow(1, 0.75, 99.4, 2.51), fixedRow(2, 0.6, 71.2, 0.55), fixedRow(3, 0.5, null, null)];

const BLOCK = fixedBlock(PUBLISHED_BLOCK);
const QB_BLOCK = fixedBlock(PUBLISHED_QB_BLOCK);
const DATA: PlayerLeadersWithScores = {
  ...PUBLISHED,
  standard_scores: BLOCK,
  cards: PUBLISHED.cards.map((c) => ({ ...c, status: 'ok', leaders: FIXED_ROWS })),
};
const statusOf = (k: string) => BLOCK.stats[k].status;
const cardsWith = (s: string) => DATA.cards.filter((c) => statusOf(c.key) === s && c.leaders.length > 0);

function renderPanel(view: ScoreView | 'none', launch: string | null = null) {
  if (view === 'none') return render(<LeagueLeadersPanel data={DATA} />);
  return render(
    <ScoreViewProvider initialView={view} launch={launch}>
      <ScoreViewSwitcher />
      <LeagueLeadersPanel data={DATA} />
    </ScoreViewProvider>,
  );
}
const panelHtml = () => screen.getByTestId('league-leaders').outerHTML;

beforeEach(() => window.localStorage.clear());
afterEach(() => cleanup());

describe('the data the views read', () => {
  it('has ranked, early-read and pending cards to show', () => {
    expect(cardsWith('ranked').map((c) => c.key)).toEqual(['pass_ypg', 'rush_ypg', 'rec_ypg']);
    expect(cardsWith('early_read').map((c) => c.key)).toEqual(['pass_succ', 'sack_rate', 'catch_rate']);
    expect(cardsWith('pending_335').map((c) => c.key)).toEqual(['pass_td']);
  });

  it('peer labels name the NFL position groups', () => {
    expect(positionPeerLabel('DL')).toBe('defensive linemen');
    expect(positionPeerLabel('LB')).toBe('linebackers');
    expect(positionPeerLabel('DB')).toBe('defensive backs');
    expect(positionPeerLabel(null)).toMatch(/same position group/);
  });

  it('leaderScore reads the position figure and the league line, value on the card scale', () => {
    const card = DATA.cards.find((c) => c.key === 'pass_ypg')!;
    const row = card.leaders[0] as LeaderRowWithScores;
    const d = leaderScore(row, card, BLOCK);
    expect(d.status).toBe('ranked');
    expect(d.percentile).toBe(row.percentile_position);
    expect(d.z).toBe(row.z_position);
    expect(d.leaguePercentile).toBe(row.percentile_league);
    expect(d.peerLabel).toBe('quarterbacks');
    expect(d.sampleMinimum).toBe(BLOCK.stats.pass_ypg.sample_minimum);
    const pct = DATA.cards.find((c) => c.key === 'catch_rate')!;
    const prow = pct.leaders[0] as LeaderRowWithScores;
    expect(leaderScore(prow, pct, BLOCK).value).toBeCloseTo(prow.value * 100, 9);
  });

  it('qbScore reads the QB table fields (a pending stat: status pending_335, no figure)', () => {
    const row = { ...QBS[0], off_epa_roll_percentile_position: null, off_epa_roll_z_position: null };
    const d = qbScore(row, QB_BLOCK, 'off_epa_roll');
    expect(d.status).toBe('pending_335');
    expect(d.percentile).toBeNull();
    expect(d.peerLabel).toBe('quarterbacks');
  });
});

describe('raw view: the panel as before', () => {
  it('shows no figure, no early read, no marker and no tooltip', () => {
    renderPanel('raw');
    const root = screen.getByTestId('league-leaders');
    for (const id of ['leader-percentile', 'leader-z', 'leader-early-read', 'leader-score', 'leader-score-static', 'leader-percentile-note'])
      expect(within(root).queryAllByTestId(id)).toHaveLength(0);
    expect(root.querySelectorAll('.fo-outlier')).toHaveLength(0);
  });

  it('renders the same markup as the panel with no provider', () => {
    renderPanel('none');
    const before = panelHtml();
    cleanup();
    renderPanel('raw');
    expect(panelHtml()).toBe(before);
  });

  it('with a future launch date: no switcher, and a stored view is ignored', () => {
    window.localStorage.setItem(SCORE_VIEW_STORAGE_KEY, 'percentile');
    renderPanel('none');
    const before = panelHtml();
    cleanup();
    render(
      <ScoreViewProvider launch="2999-01-01T00:00:00Z">
        <ScoreViewSwitcher />
        <LeagueLeadersPanel data={DATA} />
      </ScoreViewProvider>,
    );
    expect(screen.queryByTestId('score-view-switcher')).toBeNull();
    expect(panelHtml()).toBe(before);
  });

  it('there is no launch date: the views are live now', () => {
    expect(SCORE_VIEW_LAUNCH).toBeNull();
    expect(scoreViewLaunched(0)).toBe(true);
    const launch = '2026-12-16T00:00:00-05:00';
    expect(scoreViewLaunched(Date.parse('2026-12-15T23:59:00-05:00'), launch)).toBe(false);
    expect(scoreViewLaunched(Date.parse(launch), launch)).toBe(true);
    expect(scoreViewLaunched(0, null)).toBe(true);
  });
});

describe('percentile and z views', () => {
  it('percentile view: the published ordinal on ranked rows, greyed early reads, nothing on pending cards', () => {
    renderPanel('percentile');
    for (const c of cardsWith('ranked')) {
      const got = within(screen.getByTestId(`leader-card-${c.key}`)).getAllByTestId('leader-percentile').map((e) => e.textContent);
      const want = c.leaders
        .slice(0, 3)
        .map((r) => (r as LeaderRowWithScores).percentile_position)
        .filter((p): p is number => p !== null && p !== undefined)
        .map((p) => `${percentileOrdinal(p)} percentile`);
      expect(got, c.key).toEqual(want);
    }
    for (const c of cardsWith('early_read')) {
      expect(within(screen.getByTestId(`leader-card-${c.key}`)).getAllByTestId('leader-early-read').length, c.key).toBe(
        Math.min(3, c.leaders.length),
      );
    }
    for (const c of [...cardsWith('pending_335'), ...cardsWith('hidden')]) {
      const el = screen.getByTestId(`leader-card-${c.key}`);
      expect(within(el).queryAllByTestId('leader-percentile'), c.key).toHaveLength(0);
      expect(within(el).queryAllByTestId('leader-early-read'), c.key).toHaveLength(0);
    }
    expect(screen.getByTestId('leader-percentile-note')).toHaveTextContent('DL, LB, DB');
  });

  it('z view: "z +2.47" from the published position z, and the marker at |z| >= 2', () => {
    renderPanel('z');
    const c = cardsWith('ranked')[0];
    const el = screen.getByTestId(`leader-card-${c.key}`);
    const top = c.leaders.slice(0, 3) as LeaderRowWithScores[];
    expect(within(el).getAllByTestId('leader-z').map((e) => e.textContent)).toEqual(
      top.filter((r) => r.z_position != null).map((r) => `z ${formatZ(r.z_position as number)}`),
    );
    const outliers = top.filter((r) => r.z_position != null && Math.abs(Math.round((r.z_position as number) * 100) / 100) >= 2);
    expect(el.querySelectorAll('.fo-outlier').length).toBe(outliers.length);
  });
});

describe('switcher', () => {
  it('three labelled radios; choosing one shows that view and stores it', async () => {
    renderPanel('raw');
    const sw = screen.getByTestId('score-view-switcher');
    expect(within(sw).getAllByRole('radio')).toHaveLength(3);
    await userEvent.click(within(sw).getByLabelText('Percentile'));
    expect(window.localStorage.getItem(SCORE_VIEW_STORAGE_KEY)).toBe('percentile');
    expect(screen.getAllByTestId('leader-percentile').length).toBeGreaterThan(0);
    await userEvent.click(within(sw).getByLabelText('Raw'));
    expect(screen.queryAllByTestId('leader-percentile')).toHaveLength(0);
  });
});

describe('QB table', () => {
  it('pending stats: the percentile view renders the same table as the raw view', () => {
    const qbs = QBS.slice(0, 20);
    render(
      <ScoreViewProvider initialView="raw" launch={null}>
        <PlayersClient initialQbs={qbs} qbScores={QB_BLOCK} />
      </ScoreViewProvider>,
    );
    const raw = document.querySelector('table')!.outerHTML;
    cleanup();
    render(
      <ScoreViewProvider initialView="percentile" launch={null}>
        <PlayersClient initialQbs={qbs} qbScores={QB_BLOCK} />
      </ScoreViewProvider>,
    );
    expect(document.querySelector('table')!.outerHTML).toBe(raw);
  });

  it('a ranked QB figure shows the shared cell in the percentile view', () => {
    const block: StandardScoresBlock = {
      ...QB_BLOCK,
      stats: { ...QB_BLOCK.stats, off_epa_roll: { ...QB_BLOCK.stats.off_epa_roll, status: 'ranked', sample_minimum: 1 } },
    };
    const qbs = QBS.filter((q) => q.off_epa_roll !== null).slice(0, 1).map((q) => ({
      ...q,
      off_epa_roll_percentile_position: 88.4,
      off_epa_roll_z_position: 1.2,
    }));
    render(
      <ScoreViewProvider initialView="percentile" launch={null}>
        <PlayersClient initialQbs={qbs} qbScores={block} />
      </ScoreViewProvider>,
    );
    expect(screen.getByTestId('qb-off_epa_roll-score')).toHaveTextContent('88th');
  });
});

describe('methodology table', () => {
  it('one row per published stat, with the mapping table', () => {
    const others = [{ source: 'player_qb_profiles.json', block: QB_BLOCK }];
    const rows = standardScoreMethodRows({ cards: DATA.cards, block: BLOCK }, others);
    expect(rows).toHaveLength(Object.keys(BLOCK.stats).length + Object.keys(QB_BLOCK.stats).length);
    expect(rows.find((r) => r.key === 'pass_ypg')!.statusText).toBe('Ranked');
    expect(rows.find((r) => r.key === 'pass_td')!.minimumText).toBe('Not set yet');
    render(
      <StandardScoresMethodology
        leaders={{ cards: DATA.cards, block: BLOCK }}
        others={others}
        mapping={DATA.methods.position_groups!.mapping}
      />,
    );
    const map = screen.getByTestId('standard-scores-position-groups');
    expect(within(map).getByText(/Linebackers/).closest('tr')).toHaveTextContent('OLB');
    expect(screen.getByTestId('standard-scores-row-pass_succ')).toHaveAttribute('data-status', 'early_read');
  });
});
