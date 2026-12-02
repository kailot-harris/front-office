/**
 * /rotations landing tiles (NBA_analytics#298). The test-only fixture index is
 * fed to the component directly; app code never reads tests/fixtures.
 */
import { describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { RotationsLanding } from '@/components/rotations/RotationsLanding';
import { pilotSlugsFromIndex } from '@/lib/rotationsData';
import { ROTATION_DATA_MISSING_MESSAGE, ROTATION_PILOT_TEAM_SLUGS_FALLBACK } from '@/lib/rotationsConfig';
import { NBA_TEAMS_METADATA } from '@/lib/teams';
import type { RotationIndex } from '@/lib/types';
import fixtureIndex from '../fixtures/rotations/index.json';

const index = fixtureIndex as RotationIndex;

function tiles() {
  return screen.getAllByTestId('rotation-team-tile');
}

describe('RotationsLanding', () => {
  it('renders 30 team tiles; only pilot-active teams link to their page', () => {
    render(<RotationsLanding pilotSlugs={pilotSlugsFromIndex(index)} dataPublished />);
    expect(tiles()).toHaveLength(30);
    expect(tiles()).toHaveLength(Object.keys(NBA_TEAMS_METADATA).length);

    const nyk = tiles().find((t) => t.dataset.team === 'NYK')!;
    const lal = tiles().find((t) => t.dataset.team === 'LAL')!;
    expect(within(nyk).getByRole('link')).toHaveAttribute('href', '/rotations/nyk');
    expect(within(lal).getByRole('link')).toHaveAttribute('href', '/rotations/lal');

    const others = tiles().filter((t) => t.dataset.team !== 'NYK' && t.dataset.team !== 'LAL');
    expect(others).toHaveLength(28);
    for (const tile of others) {
      expect(within(tile).queryByRole('link')).toBeNull();
      expect(tile).toHaveTextContent('pilot: coming later');
    }
    expect(screen.queryByText(ROTATION_DATA_MISSING_MESSAGE)).toBeNull();
  });

  it('links to the methodology page', () => {
    render(<RotationsLanding pilotSlugs={[]} dataPublished />);
    expect(screen.getByRole('link', { name: 'How the rotation analysis works' })).toHaveAttribute(
      'href',
      '/rotations/methodology',
    );
  });

  it('falls back to the pilot constant and shows the empty state when index.json is missing', () => {
    expect(pilotSlugsFromIndex(null)).toEqual([...ROTATION_PILOT_TEAM_SLUGS_FALLBACK]);
    expect(ROTATION_PILOT_TEAM_SLUGS_FALLBACK).toEqual(['nyk', 'lal']);
    render(<RotationsLanding pilotSlugs={pilotSlugsFromIndex(null)} dataPublished={false} />);
    expect(screen.getByText(ROTATION_DATA_MISSING_MESSAGE)).toBeInTheDocument();
    const linked = tiles().filter((t) => within(t).queryByRole('link'));
    expect(linked.map((t) => t.dataset.team).sort()).toEqual(['LAL', 'NYK']);
  });
});
