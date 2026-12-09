/**
 * Coverage defenders (front-office#341, NF-3): the player panel's Coverage section.
 *
 * Fixtures cover the three tier states (ranked, early read, withheld) so each renders as the
 * owner rule says whatever this season's data holds; the real published files check that the
 * section shows for corners and safeties only, with the charting-judgement sentence.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { render, screen, waitFor, within } from '@testing-library/react';
import { CoveragePanel } from '@/components/coverage/CoveragePanel';
import {
  COVERAGE_STATS,
  coverageSentence,
  coverageTooltip,
  formatCoverageDifference,
  type CoverageFigure,
  type CoverageFile,
  type CoverageIndex,
} from '@/lib/coverageDefenders';
import { PLAYER_PAYLOADS, buildPlayerDetail, clearPlayerPayloadCache, type PlayerPayloads } from '@/components/playerDetail/playerDetailData';
import { PlayerPanelBody } from '@/components/playerDetail/PlayerPanel';

const read = (file: string) => JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', file), 'utf8'));

const fig = (over: Partial<CoverageFigure>): CoverageFigure => ({
  tier: 'hidden',
  sample: 20,
  unit: 'targets',
  value: null,
  norm: 60,
  difference: null,
  min_early_read: null,
  min_ranked: null,
  percentile: null,
  z: null,
  rank: null,
  ranked_players: null,
  ...over,
});

const FILE: CoverageFile = {
  schema_version: '1.0',
  generated_at: '2026-12-09T00:00:00Z',
  season: 2026,
  through_week: 13,
  issue: 'front-office#341',
  player_id: '00-0000001',
  pfr_player_id: 'TestXx00',
  player_name: 'Test Corner',
  team: 'KC',
  position: 'CB',
  games: 12,
  defense_snaps: 700,
  pass_snaps_estimated: 420,
  targets: 60,
  figures: {
    targets_per_100_pass_snaps: fig({
      tier: 'ranked', sample: 420, unit: 'estimated pass snaps', value: 14.3, norm: 13.8, difference: 0.5,
      min_early_read: 100, min_ranked: 300, percentile: 62, z: 0.31, rank: 30, ranked_players: 80,
    }),
    completion_rate: fig({ tier: 'early_read', sample: 60, value: 55, difference: -3.9, norm: 58.9, min_early_read: 50, min_ranked: 120 }),
    yards_per_target: fig({ tier: 'hidden', sample: 60, norm: 7.24 }),
  },
  norm: { group: 'CB', players: 194, targets_per_100_pass_snaps: 13.8, completion_rate: 58.9, yards_per_target: 7.24 },
  limits: ["Which defender a target counts against is Pro Football Reference's charting judgement, one service's call."],
};

describe('CoveragePanel', () => {
  it('renders ranked, early read and withheld figures differently, never by colour alone', () => {
    render(<CoveragePanel file={FILE} />);
    const rows = screen.getAllByTestId('coverage-figure');
    expect(rows).toHaveLength(3);
    const [ranked, early, hidden] = rows;
    expect(ranked).toHaveAttribute('data-tier', 'ranked');
    expect(ranked).toHaveTextContent('14.3');
    expect(ranked).toHaveTextContent('▲');
    expect(ranked).toHaveTextContent('+0.5 vs norm');
    expect(ranked).toHaveTextContent('62nd pct.');
    expect(ranked.getAttribute('title')).toContain('z-score 0.31');
    expect(early).toHaveAttribute('data-tier', 'early_read');
    expect(early.className).toContain('border-dashed');
    expect(within(early).getByTestId('coverage-tier-label')).toHaveTextContent('Early read, unranked (60 targets)');
    expect(early).toHaveTextContent('▼');
    expect(early).not.toHaveTextContent('pct.');
    expect(hidden).toHaveAttribute('data-tier', 'hidden');
    expect(hidden.className).toContain('border-dotted');
    expect(hidden).toHaveTextContent('Withheld');
    expect(hidden).toHaveTextContent('corners norm 7.2');
    expect(hidden).toHaveTextContent('no sample size reached the 0.5 split-half bar this season');
    expect(screen.queryByTestId('coverage-withheld-note')).toBeNull();
    expect(screen.getByTestId('coverage-limits')).toHaveTextContent('charting judgement');
  });

  it('says the measures are withheld when no figure is shown', () => {
    const all: CoverageFile = {
      ...FILE,
      figures: {
        targets_per_100_pass_snaps: fig({ unit: 'estimated pass snaps', sample: 420, norm: 13.8 }),
        completion_rate: fig({ norm: 58.9 }),
        yards_per_target: fig({ norm: 7.24 }),
      },
    };
    render(<CoveragePanel file={all} />);
    expect(screen.getByTestId('coverage-withheld-note')).toHaveTextContent('did not reach 0.5 agreement at any sample size');
    expect(screen.getAllByTestId('coverage-figure').every((r) => r.getAttribute('data-tier') === 'hidden')).toBe(true);
    expect(screen.getByTestId('coverage-sample')).toHaveTextContent('about 420 on pass plays');
  });

  it('describes without causal wording', () => {
    const text = COVERAGE_STATS.map((s) => coverageTooltip(s, FILE.figures[s], 'CB')).join(' ');
    expect(text).toContain('while he was on the field');
    expect(text).not.toMatch(/\b(because|caused|due to|forced|shut down|locked)\b/i);
    expect(coverageSentence('completion_rate', FILE.figures.completion_rate, 'CB')).toContain('(early read)');
    expect(formatCoverageDifference(-3.9, 'completion_rate')).toBe('−3.9 pts');
  });
});

describe('player panel Coverage section', () => {
  const coverage = read(PLAYER_PAYLOADS.coverage) as CoverageIndex;
  const PAYLOADS: PlayerPayloads = {
    dna: read(PLAYER_PAYLOADS.dna),
    clutch: read(PLAYER_PAYLOADS.clutch),
    qbProfiles: read(PLAYER_PAYLOADS.qbProfiles),
    passing: read(PLAYER_PAYLOADS.passing),
    leaders: read(PLAYER_PAYLOADS.leaders),
    seasonLines: read(PLAYER_PAYLOADS.seasonLines),
    qbRosters: read(PLAYER_PAYLOADS.qbRosters),
    coverage,
  };
  const corner = coverage.players.find((p) => p.position === 'CB')!;
  const qb = PAYLOADS.passing![0].player_id;

  beforeEach(() => {
    clearPlayerPayloadCache();
    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string) => {
        const file = String(url).split('/data/')[1];
        const p = path.join(process.cwd(), 'public', 'data', file ?? '');
        if (!file || !fs.existsSync(p)) return { ok: false, json: async () => null };
        return { ok: true, json: async () => JSON.parse(fs.readFileSync(p, 'utf8')) };
      }),
    );
  });
  afterEach(() => vi.unstubAllGlobals());

  it('shows for a corner, with the charting-judgement sentence and his file', async () => {
    const detail = buildPlayerDetail(corner.player_id, PAYLOADS)!;
    expect(detail.coverage?.entry.player_id).toBe(corner.player_id);
    render(<PlayerPanelBody detail={detail} />);
    const section = screen.getByTestId('player-section-coverage');
    expect(within(section).getByRole('heading', { name: 'Coverage' })).toBeInTheDocument();
    expect(within(section).getByTestId('coverage-charting-note')).toHaveTextContent("one charting service's judgement");
    await waitFor(() => expect(within(section).getAllByTestId('coverage-figure')).toHaveLength(3));
    expect(within(section).getByTestId('coverage-panel')).toHaveAttribute('data-player', corner.player_id);
  });

  it('is left out for a player who is not a coverage defender', () => {
    const detail = buildPlayerDetail(qb, PAYLOADS)!;
    expect(detail.coverage ?? null).toBeNull();
    render(<PlayerPanelBody detail={detail} />);
    expect(screen.queryByTestId('player-section-coverage')).toBeNull();
  });
});
