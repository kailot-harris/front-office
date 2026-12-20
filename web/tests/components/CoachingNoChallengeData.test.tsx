/**
 * WNBA_analytics#407: a staff with no challenge rate shows "no data", never a number.
 *
 * build_coaching_dataset.R now publishes null for the challenge rate, the in-game
 * percentile and the Coach Impact Rating of a team with too few challenges on record.
 * The fixture below is SYNTHETIC (made-up staffs, not real figures).
 */
import React from 'react';
import { describe, it, expect } from 'vitest';
import { render, screen, within, fireEvent } from '@testing-library/react';
import { z } from 'zod';
import { CoachesClient } from '@/components/CoachesClient';
import { CoachRadarProfile } from '@/components/CoachRadarProfile';
import { CoachImpactWaterfall } from '@/components/CoachImpactWaterfall';
import { byCoachImpactRatingDesc, type CoachingStaffMetric } from '@/lib/coachingTypes';
import { CoachingStaffMetricSchema } from '../contracts/schemas';

function staff(teamAbbr: string, teamName: string, coach: string, rated: boolean, rating = 60): CoachingStaffMetric {
  return {
    season: 2026,
    teamAbbr,
    teamName,
    headCoach: {
      name: coach,
      tenureStart: 2025,
      tenureYears: 2,
      registrySeason: 2026,
      sourceCitation: 'SYNTHETIC test fixture',
      sourceVerifiedDate: '2026-11-07',
    },
    metrics: {
      coachImpactRating: rated ? rating : null,
      talentExpectedWins: 22,
      actualProjectedWins: 23,
      coachingWinsAdded: 1,
      atoOffensivePpp: 1.01,
      atoDefensivePppAllowed: 0.95,
      challengeSuccessRate: rated ? 0.5 : null,
      atoOffPossessions: 900,
      atoDefPossessions: 910,
      challengeAttempts: rated ? 40 : 0,
    },
    radarPercentiles: {
      atoMastery: 70,
      tacticalInnovation: 60,
      rotationEfficiency: 50,
      inGameWpa: rated ? 80 : null,
      playerDevelopment: 40,
    },
  };
}

const RATED_LOW = staff('ATL', 'Atlanta Dream', 'Synthetic Coach A', true, 41);
const UNRATED = staff('WSH', 'Washington Mystics', 'Synthetic Coach B', false);
const RATED_HIGH = staff('MIN', 'Minnesota Lynx', 'Synthetic Coach C', true, 77);

describe('coaching: a staff with no challenge rate (WNBA_analytics#407)', () => {
  it('the published-file schema accepts null for the three figures and still refuses a string', () => {
    expect(CoachingStaffMetricSchema.safeParse(UNRATED).success).toBe(true);
    expect(CoachingStaffMetricSchema.safeParse(RATED_LOW).success).toBe(true);
    const bad = { ...UNRATED, metrics: { ...UNRATED.metrics, challengeSuccessRate: 'NA' } };
    expect(z.array(CoachingStaffMetricSchema).safeParse([bad]).success).toBe(false);
  });

  it('an unrated staff sorts after every rated one', () => {
    const order = [UNRATED, RATED_LOW, RATED_HIGH].sort(byCoachImpactRatingDesc).map((c) => c.teamAbbr);
    expect(order).toEqual(['MIN', 'ATL', 'WSH']);
  });

  it('the radar shows "no data" for the in-game axis and draws it neither as a dot nor as a corner', () => {
    const { container } = render(<CoachRadarProfile percentiles={UNRATED.radarPercentiles} coachName="Synthetic Coach B" />);
    expect(screen.getByText('In-Game WPA', { selector: 'span' }).parentElement).toHaveTextContent('no data');
    expect(container.textContent).not.toMatch(/nullth|NaN|undefined/);
    expect(container.querySelectorAll('circle')).toHaveLength(4);
    const shape = container.querySelector('polygon[fill^="url("]');
    expect(shape?.getAttribute('points')?.trim().split(/\s+/)).toHaveLength(4);
    expect(container.innerHTML).not.toMatch(/NaN/);
  });

  it('the radar of a rated staff still has all five corners and a number on every axis', () => {
    const { container } = render(<CoachRadarProfile percentiles={RATED_LOW.radarPercentiles} coachName="Synthetic Coach A" />);
    expect(container.querySelectorAll('circle')).toHaveLength(5);
    expect(container.textContent).not.toContain('no data');
    expect(container.textContent).toContain('80th');
  });

  it('the waterfall shows "no data" for the challenge step instead of a win figure', () => {
    const { container } = render(<CoachImpactWaterfall coach={UNRATED} />);
    const row = screen.getByText('In-Game Challenge Leverage').closest('div.flex-col') as HTMLElement;
    expect(row).toHaveTextContent('no data');
    expect(row.textContent).not.toMatch(/\d W/);
    expect(container.innerHTML).not.toMatch(/NaN/);
  });

  it('the coaches page shows "no data" for the rating and the rate, keeps the real count, and says why', () => {
    const { container } = render(<CoachesClient initialData={[UNRATED, RATED_LOW, RATED_HIGH]} />);
    expect(screen.getByTestId('coaches-unrated-note')).toHaveTextContent('no Coach Impact Rating');
    fireEvent.click(screen.getAllByText('Synthetic Coach B')[0]);
    const box = screen.getByText('Challenge Overturn').parentElement as HTMLElement;
    expect(box).toHaveTextContent('no data (n= 0)'.replace('n= 0', 'n=0'));
    const score = screen.getAllByText('CIR Score').map((el) => el.parentElement?.textContent);
    expect(score).toEqual(['CIR Score77', 'CIR Score41', 'CIR Scoreno data']);
    expect(within(container).queryByText(/NaN|null%/)).toBeNull();
    expect(container.innerHTML).not.toMatch(/NaN|null%/);
  });

  it('with every staff rated the page carries no such note', () => {
    render(<CoachesClient initialData={[RATED_LOW, RATED_HIGH]} />);
    expect(screen.queryByTestId('coaches-unrated-note')).toBeNull();
  });
});
