import { describe, expect, it } from 'vitest';
import { render, screen } from '@testing-library/react';
import { CoachImpactProfile } from '@/components/CoachImpactProfile';
import { loadAllDatasets } from '../helpers/datasets';

const { coaches } = loadAllDatasets();

/**
 * Issue #14: the old "Talent-to-Wins Bridge" drew four tactical rows as waterfall
 * steps under a headline gap they were never calibrated against, so the visual
 * asserted `baseline + sum(deltas) = final` when that held for no coach.
 *
 * These tests lock in the replacement contract: the gap is described as a model
 * residual between two projection variants, and the tactical rows are explicitly
 * NOT a decomposition of it.
 */
describe('CoachImpactProfile', () => {
  it('frames the headline as a projection gap between two model variants', () => {
    const coach = coaches[0];
    render(<CoachImpactProfile coach={coach} />);

    expect(
      screen.getByRole('heading', { name: `Coaching Impact Profile: ${coach.teamName}` }),
    ).toBeInTheDocument();
    // front-office#286: the team name links to the team's page.
    expect(screen.getByRole('link', { name: coach.teamName })).toHaveAttribute(
      'href',
      `/teams/${coach.teamAbbr}`,
    );
    expect(screen.getByText(/Projection gap/)).toBeInTheDocument();
    // getAllBy*, not getBy*: the two variants are independent projections of
    // the same team and may land on the same win total, in which case a
    // single-match query throws on its own success. A zero gap is a legitimate
    // reading of the model, not a rendering bug, so this asserts each figure is
    // present rather than that the two differ.
    expect(
      screen.getAllByText(`${coach.metrics.talentExpectedWins} W`).length,
    ).toBeGreaterThanOrEqual(1);
    expect(
      screen.getAllByText(`${coach.metrics.actualProjectedWins} W`).length,
    ).toBeGreaterThanOrEqual(1);
  });

  it('states that the tactical indicators do not sum to the gap', () => {
    const coach = coaches[0];
    render(<CoachImpactProfile coach={coach} />);

    expect(
      screen.getByText(/do not sum to the projection gap/i),
    ).toBeInTheDocument();
    expect(screen.getByText(/not a decomposition/i)).toBeInTheDocument();
    expect(screen.getByText(/no tactical sub-metric is added/i)).toBeInTheDocument();
  });

  it('never restores the old waterfall bridge copy', () => {
    const coach = coaches[0];
    render(<CoachImpactProfile coach={coach} />);

    expect(screen.queryByText(/Talent-to-Wins/i)).toBeNull();
    expect(screen.queryByText(/Wins Added/i)).toBeNull();
    expect(screen.queryByText(/Wins Lost/i)).toBeNull();
    expect(screen.queryByText(/Decomposing roster baseline/i)).toBeNull();
  });

  it('surfaces per-field provenance with zero synthetic bands', () => {
    const coach = coaches[0];
    render(<CoachImpactProfile coach={coach} />);

    expect(screen.getAllByText('Observed PBP').length).toBeGreaterThan(0);
    expect(screen.getAllByText('Model residual').length).toBeGreaterThan(0);
    expect(screen.queryByText('Synthetic band')).toBeNull();
  });

  it('reports the ATO and challenge values from the dataset verbatim', () => {
    const coach = coaches[0];
    const { metrics } = coach;
    render(<CoachImpactProfile coach={coach} />);

    expect(
      screen.getByText(
        `${metrics.atoOffensivePpp!.toFixed(3)} for / ${metrics.atoDefensivePppAllowed!.toFixed(3)} allowed`,
      ),
    ).toBeInTheDocument();
    expect(
      screen.getByText(
        new RegExp(`${(metrics.challengeSuccessRate! * 100).toFixed(1)}% success`),
      ),
    ).toBeInTheDocument();
  });

  it('shows insufficient sample instead of a default when ATO or challenge metrics are null', () => {
    const base = coaches[0];
    const unobservedCoach = {
      ...base,
      metrics: {
        ...base.metrics,
        coachImpactRating: null,
        atoOffensivePpp: null,
        atoDefensivePppAllowed: null,
        challengeSuccessRate: null,
        atoOffPossessions: 0,
        atoDefPossessions: 0,
        challengeAttempts: 0,
      },
      radarPercentiles: {
        ...base.radarPercentiles,
        atoMastery: null,
        inGameWpa: null,
      },
      provenance: {
        ...base.provenance,
        atoMetrics: 'unobserved' as const,
        challengeMetrics: 'unobserved' as const,
      },
    };
    render(<CoachImpactProfile coach={unobservedCoach} />);
    expect(screen.getAllByText('insufficient sample (n = 0, needs 1)').length).toBe(3);
  });
});
