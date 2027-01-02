import React from 'react';
import { describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { ClutchReliabilitySection } from '@/components/ClutchReliabilitySection';
import type { StandardScoresBlock, StandardScoreStatus } from '@/components/fo-shared/standardScores';
import type { ClutchReliabilityStat, ClutchReliabilityStudy } from '@/lib/leaderMethodologyTypes';

// Made-up figures: this checks how the table reads the study block, not the study itself.
const none = { point: null, lo: null, hi: null, share_not_reached: 1 };
const stat = (over: Partial<ClutchReliabilityStat>): ClutchReliabilityStat => ({
  label: 'Example stat', group: 'Clutch', unit: 'fga', unit_label: 'clutch field-goal attempts',
  verdict: 'hidden', ranked_minimum: null, early_read_minimum: null,
  max_r: 0.214, max_r_n: 25, last_n: 30, last_n_players: 40,
  crossings: { split_half: [{ bar: 0.5, ...none }, { bar: 0.7, ...none }], rest_of_season: [] },
  ...over,
});
const study: ClutchReliabilityStudy = {
  issue: 'x', run: 'full', run_date: '2000-01-01', n_boot: 1000, source_path: 'x', source_sha256: 'x',
  settings: { seasons: [2001, 2002], seed: 1, min_players_per_point: 30 }, halving_method: 'x',
  stats: {
    never: stat({ label: 'Never settles' }),
    early: stat({
      label: 'Early read', verdict: 'early_read', early_read_minimum: 12, max_r: 0.61,
      crossings: { split_half: [{ bar: 0.5, point: 12, lo: 9, hi: null, share_not_reached: 0.1 }, { bar: 0.7, ...none }], rest_of_season: [] },
    }),
    matchup: stat({ label: 'Matchup stat', group: 'Defense' }),
  },
  owner_decisions: [
    { key: 'early', figure: 'Example figure', date: '2001-02-03', study_status: 'early_read', study_minimum: 12, status: 'early_read', minimum: 15, reason: 'Example reason.' },
    { key: 'matchup', figure: 'Matchup figure', date: '2001-02-03', study_status: 'early_read', study_minimum: 9, status: 'hidden', minimum: null, reason: 'Other reason.' },
  ],
};

/** Only the statuses matter here. */
const blockWith = (statuses: Record<string, StandardScoreStatus>) =>
  ({ stats: Object.fromEntries(Object.entries(statuses).map(([k, status]) => [k, { status }])) }) as unknown as StandardScoresBlock;
const published = blockWith({ early: 'early_read', matchup: 'hidden' });

describe('ClutchReliabilitySection', () => {
  it('shows only its own group, with crossings as the study gives them', () => {
    render(<ClutchReliabilitySection study={study} block={published} group="Clutch" />);
    expect(within(screen.getByTestId('clutch-reliability-never')).getAllByText('not reached')).toHaveLength(2);
    expect(screen.getByTestId('clutch-reliability-never')).toHaveTextContent('0.21 at 25');
    expect(screen.getByTestId('clutch-reliability-early')).toHaveTextContent('12 [9, beyond grid]');
    expect(screen.queryByTestId('clutch-reliability-matchup')).toBeNull();
  });

  it('states the owner decisions of its group apart from the study figures', () => {
    const { unmount } = render(<ClutchReliabilitySection study={study} block={published} group="Clutch" />);
    expect(screen.getByTestId('clutch-decision-early')).toHaveTextContent(
      'Example figure is an early read from 15 clutch field-goal attempts, not 12. Example reason. Decided February 3, 2001',
    );
    expect(screen.getByTestId('clutch-reliability-early')).toHaveTextContent('12 [9, beyond grid]');
    expect(screen.queryByTestId('clutch-decision-matchup')).toBeNull();
    unmount();
    render(<ClutchReliabilitySection study={study} block={published} group="Defense" />);
    expect(screen.getByTestId('clutch-decision-matchup')).toHaveTextContent('Matchup figure is hidden. Other reason.');
  });

  it.each([
    ['ranked', 'ranked'],
    ['early_read', 'an early read'],
  ] as const)('a decided status (%s) reads as in force only once the published file carries it', (status, words) => {
    const decided: ClutchReliabilityStudy = {
      ...study,
      owner_decisions: [{ ...study.owner_decisions[0], study_status: status, status }],
    };
    const line = () => screen.getByTestId('clutch-decision-early');
    const rule = `${words} from 15 clutch field-goal attempts, not 12`;
    const { rerender } = render(<ClutchReliabilitySection study={decided} group="Clutch" block={blockWith({ early: status })} />);
    expect(line()).toHaveTextContent(`Example figure is ${rule}. Example reason.`);
    expect(line()).not.toHaveTextContent('will be');
    for (const waiting of [blockWith({ early: 'pending_335' }), null]) {
      rerender(<ClutchReliabilitySection study={decided} group="Clutch" block={waiting} />);
      expect(line()).toHaveTextContent(
        `Example figure will be ${rule}, once player sample counts are published. Example reason.`,
      );
      expect(line()).not.toHaveTextContent(`is ${words}`);
    }
  });

  it('renders nothing when the study block is missing', () => {
    const { container } = render(<ClutchReliabilitySection study={null} block={null} group="Defense" />);
    expect(container).toBeEmptyDOMElement();
  });
});
