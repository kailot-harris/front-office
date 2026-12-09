/**
 * Run direction by rusher (front-office#340). The rusher below is a test fixture, not
 * published data. Checks the seven-lane chart (shared with #339's defence view), the tiers
 * (ranked shows a percentile, early read greyed and labelled, below-minimum lanes greyed,
 * labelled and withheld), the never-colour-only difference (sign, glyph, bar side), the
 * z-score only in tooltip and detail, the limit sentence, the runners view on /passing (the
 * quarterback view stays the default) and the player panel section.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { RusherLanePanel } from '../../components/rushing/RusherLanePanel';
import { PassingViews } from '../../components/defence/PassingViews';
import { PlayerPanelBody } from '../../components/playerDetail/PlayerPanel';
import { buildPlayerDetail, type PlayerPayloads } from '../../components/playerDetail/playerDetailData';
import { RUN_LANE_ORDER, laneSentence, type RushFigure, type RushIndex, type RusherFile } from '../../lib/rusherLanes';

const fig = (o: Partial<RushFigure>): RushFigure => ({
  tier: 'hidden',
  sample: 8,
  value: null,
  league: 4.2,
  difference: null,
  min_early_read: 40,
  min_ranked: 90,
  percentile: null,
  z: null,
  rank: null,
  ranked_rushers: null,
  ...o,
});
const ranked = (value: number, league: number) =>
  fig({ tier: 'ranked', sample: 95, value, league, difference: value - league, percentile: 81, z: 1.12, rank: 6, ranked_rushers: 30 });
const early = (value: number, league: number) => fig({ tier: 'early_read', sample: 45, value, league, difference: value - league });

const LEAGUE = {
  lanes: RUN_LANE_ORDER.map((id) => ({ id, carries: 1000, share: id === 'middle' ? 30 : 70 / 6, yards_per_carry: 4.2, success_rate: 42, epa_per_carry: -0.05 })),
  overall: { carries: 7000, yards_per_carry: 4.3, success_rate: 41, epa_per_carry: -0.04 },
};

const FILE: RusherFile = {
  schema_version: '1.0',
  generated_at: '2026-12-09T06:00:00Z',
  season: 2026,
  through_week: 13,
  issue: 'front-office#340',
  player_id: '00-0000001',
  player_name: 'Test Rusher',
  team: 'TST',
  position: 'RB',
  carries: 201,
  laned_carries: 200,
  carries_without_lane: 1,
  overall: { carries: 200, yards_per_carry: ranked(4.8, 4.3), success_rate: early(44, 41), epa_per_carry: fig({ sample: 200, league: -0.04 }) },
  lanes: RUN_LANE_ORDER.map((id) => ({
    id,
    carries: id === 'middle' ? 95 : id === 'left_guard' ? 45 : 10,
    share: id === 'middle' ? 47.5 : id === 'left_guard' ? 22.5 : 5,
    yards_per_carry: id === 'middle' ? ranked(5.0, 4.2) : id === 'left_guard' ? early(3.6, 4.2) : fig({ sample: 10 }),
    success_rate: fig({ sample: 10, league: 42 }),
    epa_per_carry: fig({ sample: 10, league: -0.05, min_early_read: null, min_ranked: null }),
  })),
  league: LEAGUE,
  limits: ['Lanes are the run direction and gap recorded in play-by-play, not field coordinates.'],
};

const INDEX: RushIndex = {
  schema_version: '1.0',
  generated_at: '2026-12-09T06:00:00Z',
  season: 2026,
  through_week: 13,
  source: 'test',
  issue: 'front-office#340',
  method: { tier_rule: { ranked_at: 0.7, early_read_at: 0.5, note: '' } },
  limits: FILE.limits,
  minimums_status: 'proposed',
  minimums: [],
  reliability_settings: {},
  league: LEAGUE,
  rushers: [
    { player_id: '00-0000002', player_name: 'Backup Rusher', team: 'TST', position: 'RB', carries: 20, laned_carries: 20, yards_per_carry: null, success_rate: null, epa_per_carry: null, overall_tier: 'hidden', lanes_shown: 0 },
    { player_id: '00-0000001', player_name: 'Test Rusher', team: 'TST', position: 'RB', carries: 201, laned_carries: 200, yards_per_carry: 4.8, success_rate: 44, epa_per_carry: null, overall_tier: 'hidden', lanes_shown: 0 },
  ],
};

function stubFetch(files: Record<string, unknown>) {
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string) => {
      const file = String(url).split('/data/')[1] ?? '';
      if (file in files) return { ok: true, json: async () => files[file] };
      const p = path.join(process.cwd(), 'public', 'data', file);
      if (file && fs.existsSync(p)) return { ok: true, json: async () => JSON.parse(fs.readFileSync(p, 'utf8')) };
      return { ok: false, json: async () => null };
    }),
  );
}
beforeEach(() => stubFetch({ 'rushing/00-0000001.json': FILE }));
afterEach(() => vi.unstubAllGlobals());

describe('RusherLanePanel', () => {
  it('draws seven lanes, left end to right end, with carries and share first', () => {
    render(<RusherLanePanel file={FILE} />);
    const lanes = screen.getAllByTestId('rush-lane');
    expect(lanes.map((l) => l.getAttribute('data-lane'))).toEqual([...RUN_LANE_ORDER]);
    expect(screen.getByTestId('rush-stat-carries')).toHaveAttribute('aria-pressed', 'true');
    const mid = lanes[3];
    expect(mid).toHaveTextContent('95');
    expect(mid).toHaveTextContent('47.5%');
    // 47.5% against a 30% league share: +17.5 pts, ▲ and a hatched bar above the line.
    expect(mid).toHaveTextContent('+17.5 pts');
    expect(mid.querySelector('[data-direction="above"]')).not.toBeNull();
  });

  it('tiers lanes: ranked with percentile, early read greyed and labelled, below the minimum withheld and labelled', () => {
    render(<RusherLanePanel file={FILE} />);
    fireEvent.click(screen.getByTestId('rush-stat-yards_per_carry'));
    const lanes = screen.getAllByTestId('rush-lane');
    const byId = (id: string) => lanes.find((l) => l.getAttribute('data-lane') === id)!;
    expect(byId('middle')).toHaveAttribute('data-tier', 'ranked');
    expect(byId('middle')).toHaveTextContent('5.0');
    expect(byId('middle')).toHaveTextContent('+0.8 yds');
    expect(byId('middle')).toHaveTextContent('81st pct.');
    expect(byId('left_guard')).toHaveAttribute('data-tier', 'early_read');
    expect(byId('left_guard')).toHaveTextContent('Early read');
    expect(byId('left_guard')).toHaveTextContent('−0.6 yds');
    expect(byId('left_guard').className).toMatch(/border-dashed/);
    expect(byId('left_guard').querySelector('[data-direction="below"]')).not.toBeNull();
    expect(byId('right_end')).toHaveAttribute('data-tier', 'hidden');
    expect(byId('right_end')).toHaveTextContent('Below the minimum');
    expect(byId('right_end').className).toMatch(/border-dotted/);
    expect(byId('right_end')).not.toHaveTextContent('yds');
    expect(byId('right_end')).toHaveTextContent('Lg 4.2');
  });

  it('keeps the z-score to the tooltip and the detail table', () => {
    render(<RusherLanePanel file={FILE} />);
    fireEvent.click(screen.getByTestId('rush-stat-yards_per_carry'));
    const mid = screen.getAllByTestId('rush-lane')[3];
    expect(mid.getAttribute('title')).toMatch(/z-score 1\.12/);
    expect(mid).not.toHaveTextContent('1.12');
    fireEvent.click(mid);
    const detail = screen.getByTestId('rush-lane-detail');
    expect(detail).toHaveTextContent('1.12');
    expect(detail).toHaveTextContent('Below the minimum: 10 of 40 carries');
    expect(detail).toHaveTextContent('No minimum reached this season (10 carries)');
  });

  it('says so when no lane has a reliable figure, and shows the overall line and limit', () => {
    render(<RusherLanePanel file={FILE} />);
    fireEvent.click(screen.getByTestId('rush-stat-epa_per_carry'));
    expect(screen.getByTestId('rush-sentence')).toHaveTextContent('No lane has enough carries');
    expect(screen.getByTestId('rush-overall')).toHaveAttribute('data-tier', 'hidden');
    expect(screen.getByTestId('rush-limits')).toHaveTextContent('not field coordinates');
  });

  it('writes plain lane sentences without causal wording', () => {
    const s = laneSentence('middle', 'yards_per_carry', ranked(5.0, 4.2));
    expect(s).toBe('Yards per carry up the middle was 5.0, 0.8 yds above the league (league 4.2).');
    expect(laneSentence('left_end', 'epa_per_carry', fig({ sample: 3 }))).toMatch(/not enough .* \(3 carries\)/);
    expect(s).not.toMatch(/because|caused|due to/);
  });
});

describe('PassingViews runners tab', () => {
  it('keeps the quarterback view as the default and opens the runners view', async () => {
    render(<PassingViews qbView={<p>qb view</p>} deterrence={null} rushing={INDEX} />);
    expect(screen.getByTestId('passing-view-qb')).toHaveAttribute('aria-pressed', 'true');
    expect(screen.getByText('qb view')).toBeInTheDocument();
    expect(screen.queryByTestId('runners-view')).toBeNull();
    fireEvent.click(screen.getByTestId('passing-view-runners'));
    expect(screen.getByTestId('runners-view')).toBeInTheDocument();
    expect(screen.getByTestId('runners-limit')).toHaveTextContent('recorded in play-by-play, not field coordinates');
    // Default rusher: most carries.
    expect(screen.getByTestId('runners-select')).toHaveValue('00-0000001');
    await waitFor(() => expect(screen.getByTestId('rush-lane-panel')).toHaveAttribute('data-player', '00-0000001'));
    expect(screen.getAllByTestId('rush-lane')).toHaveLength(7);
  });

  it('shows an unavailable note without an index', () => {
    render(<PassingViews qbView={<p>qb view</p>} deterrence={null} />);
    fireEvent.click(screen.getByTestId('passing-view-runners'));
    expect(screen.getByTestId('runners-unavailable')).toBeInTheDocument();
  });
});

describe('player panel run direction section', () => {
  const EMPTY: PlayerPayloads = { dna: null, clutch: null, qbProfiles: null, passing: null, leaders: null, seasonLines: null, qbRosters: null };

  it('adds a Run direction section for a rusher in the index, with the lane chart', async () => {
    const d = buildPlayerDetail('00-0000001', { ...EMPTY, rushing: INDEX })!;
    expect(d.name).toBe('Test Rusher');
    expect(d.rushing?.entry.carries).toBe(201);
    render(<PlayerPanelBody detail={d} />);
    const section = screen.getByTestId('player-section-rushing');
    expect(within(section).getByRole('heading', { name: 'Run direction' })).toBeInTheDocument();
    expect(section).toHaveTextContent('not field coordinates');
    await waitFor(() => expect(within(section).getByTestId('rush-lane-panel')).toBeInTheDocument());
    expect(within(section).getAllByTestId('rush-lane')).toHaveLength(7);
  });

  it('leaves the section out when the player is not in the index', () => {
    const d = buildPlayerDetail('00-0000001', { ...EMPTY, rushing: { ...INDEX, rushers: [] }, qbRosters: { teams: { TST: { qbs: [{ gsis_id: '00-0000001', name: 'Test Rusher' }] } } } })!;
    expect(d.rushing).toBeNull();
    render(<PlayerPanelBody detail={d} />);
    expect(screen.queryByTestId('player-section-rushing')).toBeNull();
  });
});
