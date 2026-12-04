/**
 * The "League Baselines" block on /passing is computed from the published
 * `league_averages` zones: pooled completions over pooled attempts per depth.
 * The metadata below is a test fixture, not published data.
 */
import React from 'react';
import { describe, expect, it } from 'vitest';
import { render, screen } from '@testing-library/react';
import PassingExplorerClient from '../../components/PassingExplorerClient';
import type { PassingMetadata, PassingZoneMetric } from '../../lib/types';

const zone = (name: string, attempts: number, completions: number): PassingZoneMetric => ({
  zone: name,
  attempts,
  completions,
  comp_pct: attempts > 0 ? completions / attempts : 0,
  avg_cpoe: 0,
  avg_epa: 0,
  pct_of_passes: 0,
});

const fixture = (zones: PassingZoneMetric[]): PassingMetadata => ({
  updated_at: '2000-01-01T00:00:00Z',
  season: 2000,
  total_passes_sampled: zones.reduce((sum, z) => sum + z.attempts, 0),
  zones: zones.map((z) => z.zone),
  league_averages: zones,
});

const baseline = (label: string) => screen.getByText(label).nextElementSibling?.textContent;

describe('PassingExplorerClient league baselines', () => {
  it('pools completions over attempts across the three zones of each depth', () => {
    render(
      <PassingExplorerClient
        catalog={[]}
        metadata={fixture([
          zone('Deep Left', 10, 1),
          zone('Deep Middle', 10, 9),
          zone('Deep Right', 100, 30),
          zone('Intermediate Left', 4, 1),
          zone('Intermediate Middle', 4, 2),
          zone('Intermediate Right', 8, 3),
          zone('Short Left', 3, 2),
          zone('Short Middle', 3, 2),
          zone('Short Right', 3, 3),
          zone('Behind LOS Left', 5, 5),
          zone('Behind LOS Middle', 5, 4),
          zone('Behind LOS Right', 10, 6),
        ])}
      />
    );

    expect(baseline('Deep (20+) Comp %:')).toBe('33.3%');
    expect(baseline('Intermediate Comp %:')).toBe('37.5%');
    expect(baseline('Short (0-10) Comp %:')).toBe('77.8%');
    expect(baseline('Behind LOS Comp %:')).toBe('75.0%');
  });

  it('reads "not available" for a depth with zero attempts or no zones', () => {
    render(
      <PassingExplorerClient
        catalog={[]}
        metadata={fixture([
          zone('Deep Left', 0, 0),
          zone('Deep Middle', 0, 0),
          zone('Deep Right', 0, 0),
          zone('Short Left', 8, 2),
          zone('Short Middle', 0, 0),
          zone('Short Right', 0, 0),
        ])}
      />
    );

    expect(baseline('Deep (20+) Comp %:')).toBe('not available');
    expect(baseline('Intermediate Comp %:')).toBe('not available');
    expect(baseline('Short (0-10) Comp %:')).toBe('25.0%');
    expect(baseline('Behind LOS Comp %:')).toBe('not available');
  });
});
