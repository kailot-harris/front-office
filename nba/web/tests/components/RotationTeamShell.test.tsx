/**
 * /rotations/<team> shell (NBA_analytics#298), with and without a cards file.
 * Fixtures are fed to the component directly; app code never reads them.
 */
import { describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { RotationTeamShell } from '@/components/rotations/RotationTeamShell';
import { ROTATION_DATA_MISSING_MESSAGE } from '@/lib/rotationsConfig';
import type { RotationCardsFile, RotationMapFile } from '@/lib/types';
import nykCards from '../fixtures/rotations/nyk_cards.json';
import nykMap from '../fixtures/rotations/nyk_map.json';

const cards = nykCards as RotationCardsFile;
const map = nykMap as RotationMapFile;

describe('RotationTeamShell', () => {
  it('shows the team name, the "as of" date from generated_at and the three slots in order', () => {
    const { container } = render(<RotationTeamShell team="NYK" cards={cards} map={map} />);
    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('New York Knicks');
    const asOf = screen.getByTestId('rotation-as-of');
    expect(asOf).toHaveTextContent(`Rotation data as of ${cards.generated_at.slice(0, 10)}`);
    expect(asOf.querySelector('time')).toHaveAttribute('dateTime', cards.generated_at);
    expect(screen.queryByText(ROTATION_DATA_MISSING_MESSAGE)).toBeNull();

    const headings = Array.from(container.querySelectorAll('section h2')).map((h) => h.textContent);
    expect(headings).toEqual(['Rotation map', 'Insight cards', 'Explorer']);
    for (const name of ['Rotation map', 'Insight cards', 'Explorer']) {
      expect(screen.getByRole('region', { name })).toBeInTheDocument();
    }
  });

  it('omits the "as of" line and shows the empty state without a cards file', () => {
    const { container } = render(<RotationTeamShell team="LAL" cards={null} />);
    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('Los Angeles Lakers');
    expect(screen.queryByTestId('rotation-as-of')).toBeNull();
    expect(screen.queryByText(/Rotation data as of/)).toBeNull();
    // Once under the header, once in the rotation map slot, once in the insight cards slot.
    expect(screen.getAllByText(ROTATION_DATA_MISSING_MESSAGE)).toHaveLength(3);
    expect(within(screen.getByTestId('slot-insight-cards')).getByText(ROTATION_DATA_MISSING_MESSAGE)).toBeInTheDocument();
    expect(container.querySelectorAll('section h2')).toHaveLength(3);
  });

  it('links back to the landing page', () => {
    render(<RotationTeamShell team="NYK" cards={null} />);
    expect(screen.getByRole('link', { name: 'All teams' })).toHaveAttribute('href', '/rotations');
  });
});
