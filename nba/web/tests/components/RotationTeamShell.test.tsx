/**
 * /rotations/<team> shell (NBA_analytics#298), with and without a cards file.
 * Fixtures are fed to the component directly; app code never reads them.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { render, screen, waitFor, within } from '@testing-library/react';
import { RotationTeamShell } from '@/components/rotations/RotationTeamShell';
import { ROTATION_DATA_MISSING_MESSAGE } from '@/lib/rotationsConfig';
import { ROTATION_ESTIMATES_MISSING_MESSAGE } from '@/lib/rotationEstimates';
import type { RotationCardsFile, RotationEstimatesFile, RotationMapFile } from '@/lib/types';
import nykEstimates from '../fixtures/rotations/nyk_estimates.json';
import nykCards from '../fixtures/rotations/nyk_cards.json';
import nykMap from '../fixtures/rotations/nyk_map.json';

const cards = nykCards as RotationCardsFile;
const map = nykMap as RotationMapFile;

describe('RotationTeamShell', () => {
  // The explorer fetches the stints file at runtime; the built site has none yet.
  beforeEach(() => {
    vi.stubGlobal('fetch', vi.fn(async () => ({ ok: false, status: 404, json: async () => ({}) }) as Response));
  });
  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it('shows the team name, the "as of" date from generated_at and the four slots in order', async () => {
    const { container } = render(<RotationTeamShell team="NYK" cards={cards} map={map} />);
    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('New York Knicks');
    const asOf = screen.getByTestId('rotation-as-of');
    expect(asOf).toHaveTextContent(`Updated ${cards.generated_at.slice(0, 10)}`);
    expect(asOf).toHaveTextContent('Source: ESPN play-by-play via hoopR');
    expect(asOf.querySelector('time')).toHaveAttribute('dateTime', cards.generated_at);
    expect(screen.queryByText(ROTATION_DATA_MISSING_MESSAGE)).toBeNull();

    const headings = Array.from(container.querySelectorAll('section h2')).map((h) => h.textContent);
    expect(headings).toEqual(['Rotation map', 'Insight cards', 'Ranked pairings', 'Explorer']);
    for (const name of ['Rotation map', 'Insight cards', 'Ranked pairings', 'Explorer']) {
      expect(screen.getByRole('region', { name })).toBeInTheDocument();
    }
    await screen.findByTestId('rotation-explorer-missing');
  });

  it('omits the "as of" line and shows the empty state without a cards file', async () => {
    const { container } = render(<RotationTeamShell team="LAL" cards={null} />);
    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('Los Angeles Lakers');
    expect(screen.queryByTestId('rotation-as-of')).toBeNull();
    expect(screen.queryByText(/Source:/)).toBeNull();
    // Once under the header, once each in the rotation map, insight cards and explorer slots.
    const explorer = screen.getByTestId('slot-explorer');
    expect(explorer).toHaveAttribute('id', 'explorer');
    await waitFor(() =>
      expect(within(explorer).getByTestId('rotation-explorer-missing')).toHaveTextContent(ROTATION_DATA_MISSING_MESSAGE),
    );
    expect(screen.getAllByText(ROTATION_DATA_MISSING_MESSAGE)).toHaveLength(4);
    expect(within(screen.getByTestId('slot-insight-cards')).getByText(ROTATION_DATA_MISSING_MESSAGE)).toBeInTheDocument();
    expect(container.querySelectorAll('section h2')).toHaveLength(4);
    expect(within(screen.getByTestId('slot-ranked-pairings')).getByTestId('rotation-estimates-missing')).toHaveTextContent(
      ROTATION_ESTIMATES_MISSING_MESSAGE,
    );
  });

  it('shows the ranked list from the estimates file between the cards and the explorer', async () => {
    render(<RotationTeamShell team="NYK" cards={cards} map={map} estimates={nykEstimates as RotationEstimatesFile} />);
    const slot = screen.getByTestId('slot-ranked-pairings');
    expect(within(slot).getAllByTestId('rotation-estimate-row').length).toBeGreaterThan(0);
    expect(within(screen.getByTestId('slot-insight-cards')).getByTestId('rotation-cards')).toBeInTheDocument();
    await screen.findByTestId('rotation-explorer-missing');
  });

  it('links back to the landing page', async () => {
    render(<RotationTeamShell team="NYK" cards={null} />);
    expect(screen.getByRole('link', { name: 'All teams' })).toHaveAttribute('href', '/rotations');
    await screen.findByTestId('rotation-explorer-missing');
  });
});
