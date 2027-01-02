/**
 * Raw / Percentile / z-score views on the Clutch and Defense pages (front-office#383).
 *
 * Reads the published files under public/data, so the checks follow whatever the pipeline
 * last published: Raw is the page as before (no score text), the other views add the
 * position percentile or z to ranked stats only, the note names each stat's status, and
 * the methodology rows follow the block.
 */
import fs from 'fs';
import path from 'path';
import React from 'react';
import { afterEach, describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { DefenseClient } from '@/components/DefenseClient';
import { ClutchClient } from '@/components/ClutchClient';
import { SCORE_VIEW_STORAGE_KEY, ScoreViewProvider, StaticScoreText } from '@/components/fo-shared/ScoreViewContext';
import { PageScoreControls } from '@/components/PageScoreControls';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';
import type { DefensiveProfile } from '@/lib/defenseTypes';
import type { ClutchProfile } from '@/lib/clutchTypes';
import type { ClutchReliabilityStudy } from '@/lib/leaderMethodologyTypes';
import {
  CLUTCH_SCORE_STATS,
  DEFENSE_SCORE_STATS,
  AWAITING_SAMPLES_TEXT,
  pageStandardScoreMethodRows,
  pageStatScore,
  pageStatusGroups,
} from '@/lib/standardScoreDisplay';

const DATA = path.join(__dirname, '..', '..', 'public', 'data');
const read = (f: string) => JSON.parse(fs.readFileSync(path.join(DATA, f), 'utf8'));
const defenseFile = read('defensive_metrics.json') as { profiles: DefensiveProfile[]; standard_scores: StandardScoresBlock };
const clutchFile = read('clutch_leverage_metrics.json') as { profiles: ClutchProfile[]; standard_scores: StandardScoresBlock };
const defenseBlock = defenseFile.standard_scores;
const clutchBlock = clutchFile.standard_scores;
const RIM = DEFENSE_SCORE_STATS.find((s) => s.key === 'rimDeterrenceIndex')!;

/**
 * A ranked defender. The published rim shift is hidden for every player this season
 * (front-office#336: its split-half never reaches 0.5), so the helper checks use a ranked
 * copy of the first profile and of the block's rim entry.
 */
const ranked: DefensiveProfile = {
  ...defenseFile.profiles[0],
  rimDeterrenceIndex: -2.4,
  rimDeterrenceIndexStatus: 'ranked',
  rimDeterrenceIndexPercentilePosition: 31.5,
  rimDeterrenceIndexZPosition: -0.62,
  rimDeterrenceIndexPercentileLeague: 28.2,
  rimDeterrenceIndexZLeague: -0.7,
};
const rankedBlock: StandardScoresBlock = {
  ...defenseBlock,
  stats: { ...defenseBlock.stats, rimDeterrenceIndex: { ...defenseBlock.stats.rimDeterrenceIndex, status: 'ranked', sample_minimum: 1000 } },
};

afterEach(() => window.localStorage.clear());

describe('page score helpers', () => {
  it('reads the position percentile and z, with the league line second', () => {
    const d = pageStatScore(ranked, rankedBlock, RIM, ranked.position);
    expect(d.value).toBe(ranked.rimDeterrenceIndex);
    expect(d.percentile).toBe(ranked.rimDeterrenceIndexPercentilePosition);
    expect(d.z).toBe(ranked.rimDeterrenceIndexZPosition);
    expect(d.leaguePercentile).toBe(ranked.rimDeterrenceIndexPercentileLeague);
    expect(d.status).toBe('ranked');
    expect(d.lowerIsBetter).toBe(defenseBlock.stats.rimDeterrenceIndex.lower_is_better);
  });

  it('groups every page stat by its published status', () => {
    for (const [stats, block] of [
      [DEFENSE_SCORE_STATS, defenseBlock],
      [CLUTCH_SCORE_STATS, clutchBlock],
    ] as const) {
      const g = pageStatusGroups(stats, block);
      expect(g.ranked.length + g.earlyRead.length + g.hidden.length + g.pending.length).toBe(stats.length);
      for (const s of g.ranked) expect(block.stats[s.key].status).toBe('ranked');
      for (const s of g.hidden) expect(block.stats[s.key].status).toBe('hidden');
    }
  });

  it('builds one methodology row per page stat in the block, in page order', () => {
    const rows = pageStandardScoreMethodRows(DEFENSE_SCORE_STATS, defenseBlock);
    expect(rows.map((r) => r.key)).toEqual(DEFENSE_SCORE_STATS.map((s) => s.key).filter((k) => k in defenseBlock.stats));
    expect(pageStandardScoreMethodRows(DEFENSE_SCORE_STATS, null)).toEqual([]);
  });

  it('a pending stat the study settled shows its minimum, not "no reliability curve yet"', () => {
    const study = (
      JSON.parse(fs.readFileSync(path.join(DATA, 'leader_methodology.json'), 'utf8')) as { clutch: ClutchReliabilityStudy }
    ).clutch;
    const block = {
      ...defenseBlock,
      stats: {
        ...defenseBlock.stats,
        poaNavigation: { ...defenseBlock.stats.poaNavigation, status: 'pending_335' as const, sample_minimum: null },
      },
    };
    const nav = (s?: ClutchReliabilityStudy) =>
      pageStandardScoreMethodRows(DEFENSE_SCORE_STATS, block, s).find((r) => r.key === 'poaNavigation');
    const decided = study.owner_decisions.find((d) => d.key === 'poaNavigation')?.minimum;
    expect(nav(study)).toMatchObject({ statusText: AWAITING_SAMPLES_TEXT, minimumText: `${decided} matchup events` });
    expect(nav({ ...study, owner_decisions: [] })?.minimumText).toBe(
      `${study.stats.poaNavigation.ranked_minimum} matchup events`,
    );
    expect(nav()).toMatchObject({ statusText: 'Pending: no reliability curve yet', minimumText: 'Not set yet' });
  });
});

describe('StaticScoreText', () => {
  const data = pageStatScore(ranked, rankedBlock, RIM, ranked.position);

  it('raw view: the page text only', () => {
    const { container } = render(<StaticScoreText data={data} view="raw" testId="t" valueText="-1.3%" />);
    expect(container.textContent).toBe('-1.3%');
    expect(container.querySelector('.fo-ss-cell')).toBeNull();
  });

  it('percentile and z views add the ordinal or the z, with no button', () => {
    const p = render(<StaticScoreText data={data} view="percentile" testId="t" valueText="x" />);
    if (data.status === 'ranked') expect(p.getByTestId('t-score').textContent).toMatch(/^\d+(st|nd|rd|th) percentile$/);
    expect(p.container.querySelector('button')).toBeNull();
    p.unmount();
    const z = render(<StaticScoreText data={data} view="z" testId="t" valueText="x" />);
    if (data.status === 'ranked') expect(z.getByTestId('t-score').textContent).toMatch(/^· z [+−]?\d\.\d\d$/);
  });

  it('a stat that is not ranked shows the value alone in every view', () => {
    const pending = { ...data, status: 'pending_335' as const };
    const { container } = render(<StaticScoreText data={pending} view="percentile" testId="t" valueText="62.5" />);
    expect(container.textContent).toBe('62.5');
  });
});

describe('PageScoreControls', () => {
  it('raw: the switcher and no note', () => {
    render(
      <ScoreViewProvider>
        <PageScoreControls stats={CLUTCH_SCORE_STATS} block={clutchBlock} testId="c" />
      </ScoreViewProvider>,
    );
    expect(screen.getByRole('group', { name: 'Show' })).toBeInTheDocument();
    expect(screen.queryByTestId('c-note')).toBeNull();
  });

  it('percentile: the note names the ranked stats and the ones not ranked yet', () => {
    render(
      <ScoreViewProvider initialView="percentile">
        <PageScoreControls stats={DEFENSE_SCORE_STATS} block={defenseBlock} testId="d" />
      </ScoreViewProvider>,
    );
    const note = screen.getByTestId('d-note').textContent ?? '';
    const g = pageStatusGroups(DEFENSE_SCORE_STATS, defenseBlock);
    for (const s of g.ranked) expect(note).toContain(s.label);
    for (const s of g.pending) expect(note).toContain(s.label);
    if (g.hidden.length) expect(note).toMatch(/below 0\.5 split-half agreement/);
  });
});

describe('Defense and Clutch pages', () => {
  it('Defense, raw by default: list values as before, no score text', () => {
    render(<DefenseClient initialProfiles={defenseFile.profiles} seasonWindow={null} standardScores={defenseBlock} />);
    expect(screen.getByRole('radio', { name: 'Raw' })).toBeChecked();
    expect(document.querySelector('[data-testid="defense-list-score"]')).toBeNull();
  });

  it('Defense, percentile view sorted by rim share: hidden rows read "Not enough data yet this season", shown rows keep their score', async () => {
    window.localStorage.setItem(SCORE_VIEW_STORAGE_KEY, 'percentile');
    render(<DefenseClient initialProfiles={defenseFile.profiles} seasonWindow={null} standardScores={defenseBlock} />);
    expect(await screen.findByRole('radio', { name: 'Percentile' })).toBeChecked();
    within(screen.getByRole('tablist', { name: 'Sort key' })).getByRole('tab', { name: 'Rim share' }).click();
    const hidden = await screen.findAllByTestId('defense-list-hidden').catch(() => []);
    const shown = screen.queryAllByTestId('defense-list-score');
    expect(hidden.length + shown.length).toBe(Math.min(50, defenseFile.profiles.length));
    for (const h of hidden) expect(h).toHaveTextContent('Not enough data yet this season');
    if (defenseBlock.stats.rimDeterrenceIndex.status === 'ranked') {
      expect(screen.getAllByTestId('defense-list-score-score').length).toBeGreaterThan(0);
    }
  });

  it('Clutch, z view: the note says which stats are not ranked yet', async () => {
    window.localStorage.setItem(SCORE_VIEW_STORAGE_KEY, 'z');
    render(<ClutchClient initialProfiles={clutchFile.profiles} seasonWindow={null} standardScores={clutchBlock} />);
    const note = await screen.findByTestId('clutch-score-controls-note');
    const g = pageStatusGroups(CLUTCH_SCORE_STATS, clutchBlock);
    if (g.ranked.length === 0) expect(note.textContent).toMatch(/No stat on this page is ranked yet/);
  });
});
