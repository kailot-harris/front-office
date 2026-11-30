/**
 * Issue #283: a variant, position or tactical rating with no real input is
 * published as null (or flagged as a fill) and the page says "not available"
 * with the reason, instead of showing a number.
 */
import { describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { VariantsClient, VariantWinsCell } from '@/components/VariantsClient';
import { PlayersClient } from '@/components/PlayersClient';
import { TacticalFillNotice } from '@/components/PlayoffSeriesClient';
import { loadAllDatasets } from '../helpers/datasets';
import type { ModelMetadata, PlayerProjection, TeamProjection } from '@/lib/types';

const { teams, players, metadata } = loadAllDatasets();

const RAPM_REASON = 'only 3 RAPM-rated player(s) on the team in rapm_ratings.rds; 5 needed';

function withRapmMissing(team: string): { teams: TeamProjection[]; metadata: ModelMetadata } {
  const t2 = teams.map((t) =>
    t.team === team
      ? {
          ...t,
          variant_rapm_mean_wins: null,
          variant_rapm_median_wins: null,
          variant_rapm_sd_wins: null,
          variant_rapm_p10: null,
          variant_rapm_p25: null,
          variant_rapm_p50: null,
          variant_rapm_p75: null,
          variant_rapm_p90: null,
          variant_rapm_playoff_prob: null,
          variant_rapm_title_prob: null,
          variant_rapm_unavailable_reason: RAPM_REASON,
        }
      : t,
  );
  const m2: ModelMetadata = {
    ...metadata,
    models: {
      ...metadata.models,
      variant_rapm: {
        ...metadata.models.variant_rapm,
        teams_available: 29,
        teams_unavailable: [team],
        unavailable_reason: RAPM_REASON,
      },
    },
  };
  return { teams: t2, metadata: m2 };
}

describe('VariantWinsCell', () => {
  it('shows "not available" and the reason for a null variant', () => {
    render(<VariantWinsCell value={null} ens={41} reason={RAPM_REASON} />);
    expect(screen.getByText(/not available/i)).toBeInTheDocument();
    expect(screen.getByText(RAPM_REASON)).toBeInTheDocument();
  });

  it('shows the number when the variant has a value', () => {
    render(<VariantWinsCell value={44.2} ens={41} reason={null} />);
    expect(screen.getByText('44.2')).toBeInTheDocument();
  });
});

describe('VariantsClient with a variant missing for one team', () => {
  it('renders "not available" with the reason in that team row instead of a number', () => {
    const team = teams[0];
    const { teams: t2, metadata: m2 } = withRapmMissing(team.team);
    render(<VariantsClient teams={t2} metadata={m2} />);
    const row = screen.getByText(team.team_name).closest('tr') as HTMLElement;
    expect(row).not.toBeNull();
    expect(within(row).getByText(/not available/i)).toBeInTheDocument();
    expect(within(row).getByText(RAPM_REASON)).toBeInTheDocument();
  });
});

describe('PlayersClient with a player not matched to the roster cache', () => {
  it('shows "not available" for a null position and still renders the row', () => {
    const p0 = players[0];
    const unmatched: PlayerProjection = { ...p0, player_id: null, position: null };
    render(<PlayersClient players={[unmatched, ...players.slice(1, 5)]} />);
    const row = screen.getAllByText(p0.player_name)[0].closest('tr') as HTMLElement;
    expect(within(row).getByTitle(/Position not available: player not matched to the roster cache/i)).toBeInTheDocument();
  });
});

describe('TacticalFillNotice', () => {
  it('names each filled tactical rating and how it was filled', () => {
    render(
      <TacticalFillNotice
        profiles={[
          { teamAbbr: 'BOS', tacticalInputsFilled: { clutchExecution: 'league_median' } },
          { teamAbbr: 'NYK', tacticalInputsFilled: {} },
        ]}
      />,
    );
    expect(screen.getByRole('note')).toHaveTextContent(/Not measured/i);
    expect(screen.getByText(/BOS clutchExecution: league median/i)).toBeInTheDocument();
  });

  it('renders nothing when every rating was measured', () => {
    const { container } = render(
      <TacticalFillNotice profiles={[{ teamAbbr: 'BOS', tacticalInputsFilled: {} }]} />,
    );
    expect(container).toBeEmptyDOMElement();
  });
});
