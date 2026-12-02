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
  it('renders 30 team tiles; active teams link to their page, the rest say "Not published yet"', () => {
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
      expect(tile).toHaveTextContent('Not published yet');
    }
    expect(nyk).toHaveTextContent('View rotations');
    expect(lal).toHaveTextContent('View rotations');
    expect(screen.queryByText(ROTATION_DATA_MISSING_MESSAGE)).toBeNull();
  });

  it('links to the methodology page', () => {
    render(<RotationsLanding pilotSlugs={[]} dataPublished />);
    expect(screen.getByRole('link', { name: 'How the rotation analysis works' })).toHaveAttribute(
      'href',
      '/rotations/methodology',
    );
  });

  it('links every team when all 30 are active', () => {
    const all: RotationIndex = { ...index, teams: index.teams.map((t) => ({ ...t, pilot_active: true })) };
    render(<RotationsLanding pilotSlugs={pilotSlugsFromIndex(all)} dataPublished />);
    for (const tile of tiles()) {
      expect(within(tile).getByRole('link')).toHaveAttribute('href', `/rotations/${tile.dataset.team!.toLowerCase()}`);
      expect(tile).toHaveTextContent('View rotations');
    }
    expect(screen.queryByText('Not published yet')).toBeNull();
  });

  it('shows a neutral line, with no link, for a team that is not active', () => {
    const one: RotationIndex = { ...index, teams: index.teams.map((t) => ({ ...t, pilot_active: t.team !== 'BOS' })) };
    render(<RotationsLanding pilotSlugs={pilotSlugsFromIndex(one)} dataPublished />);
    const bos = tiles().find((t) => t.dataset.team === 'BOS')!;
    expect(within(bos).queryByRole('link')).toBeNull();
    expect(bos).toHaveTextContent('Not published yet');
    expect(tiles().filter((t) => within(t).queryByRole('link'))).toHaveLength(29);
  });

  it('has no pilot wording anywhere on the page', () => {
    const { container } = render(<RotationsLanding pilotSlugs={pilotSlugsFromIndex(index)} dataPublished />);
    expect(container).not.toHaveTextContent(/pilot/i);
  });

  it('falls back to all 30 teams and shows the empty state when index.json is missing', () => {
    expect(pilotSlugsFromIndex(null)).toEqual([...ROTATION_PILOT_TEAM_SLUGS_FALLBACK]);
    expect(new Set(ROTATION_PILOT_TEAM_SLUGS_FALLBACK)).toEqual(
      new Set(Object.keys(NBA_TEAMS_METADATA).map((abbr) => abbr.toLowerCase())),
    );
    expect(ROTATION_PILOT_TEAM_SLUGS_FALLBACK).toHaveLength(30);
    render(<RotationsLanding pilotSlugs={pilotSlugsFromIndex(null)} dataPublished={false} />);
    expect(screen.getByText(ROTATION_DATA_MISSING_MESSAGE)).toBeInTheDocument();
    expect(tiles().filter((t) => within(t).queryByRole('link'))).toHaveLength(30);
  });
});
