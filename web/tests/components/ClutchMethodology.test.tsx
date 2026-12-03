import React from 'react';
import { describe, expect, it } from 'vitest';
import { fireEvent, render, screen } from '@testing-library/react';
import { ClutchMethodology } from '@/components/ClutchMethodology';
import { ClutchDefensePanel } from '@/components/ClutchDefensePanel';
import { ClutchClient } from '@/components/ClutchClient';
import { ClutchProfile, ConfidenceLevel } from '@/lib/clutchTypes';

const SAMPLE_PROFILE: ClutchProfile = {
  playerId: '5104157',
  playerName: 'Victor Wembanyama',
  team: 'SAS',
  position: 'C',
  clutchFga: 20,
  clutchGames: 7,
  qualified: true,
  qualifiedDef: true,
  clutchRank: 1,
  clutchArchetype: 'Elite Late-Game Closer & Iso Engine',
  clutchMpg: 3.4,
  clutchUsgPct: 31.2,
  clutchTsPct: 62.5,
  baseTsPct: 60.1,
  tsDelta: 2.4,
  usciScore: 84.5,
  unassistedFgmPct: 50.0,
  clutchPpp: 1.69,
  tovFragility: -4.0,
  cDwpa: 5.74,
  cDwpaHybrid: { est: 5.74, se: 1.95, ciLow: 1.92, ciHigh: 9.56 },
  cDwpaEvent: { est: 11.76, se: 3.1, ciLow: 5.68, ciHigh: 17.84 },
  cDwpaOnCourt: { est: 2.68, se: 1.2, ciLow: 0.33, ciHigh: 5.03 },
  shotBreakdown: {
    totalClutchFga: 20,
    rim: { fga: 8, fgm: 6, pct: 75.0 },
    mid: { fga: 5, fgm: 2, pct: 40.0 },
    three: { fga: 7, fgm: 3, pct: 42.9 },
  },
};

describe('ClutchMethodology', () => {
  it('renders back link and all methodology sections', () => {
    render(
      <ClutchMethodology
        seasonWindow={{ season: '2026-27', throughDate: '2026-12-01', generatedAt: '2026-12-03T00:00:00Z' }}
        minDefGames={5}
        medianTeamGames={21}
      />
    );

    const backLink = screen.getByRole('link', { name: /Back to clutch index/i });
    expect(backLink).toHaveAttribute('href', '/clutch');
    expect(screen.getByText(/1\. The clutch window and sample floors/i)).toBeInTheDocument();
    expect(screen.getByText(/3\. Three-lens Clutch Defensive WPA/i)).toBeInTheDocument();
    expect(screen.getByText(/4\. Confidence intervals/i)).toBeInTheDocument();
  });
});

describe('ClutchDefensePanel', () => {
  it('renders all three lenses and updates CI width when confidence level changes', () => {
    function Wrapper() {
      const [level, setLevel] = React.useState<ConfidenceLevel>(95);
      return (
        <ClutchDefensePanel
          profile={SAMPLE_PROFILE}
          confidenceLevel={level}
          onConfidenceLevelChange={setLevel}
          minDefGames={5}
        />
      );
    }

    render(<Wrapper />);
    expect(screen.getByText('Hybrid (50/50)')).toBeInTheDocument();
    expect(screen.getByText('Event-Credited')).toBeInTheDocument();
    expect(screen.getByText('On-Court (5-Man)')).toBeInTheDocument();
    expect(screen.getByText(/\[?\+1\.92%, \+9\.56%\]/)).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: '90%' }));
    expect(screen.getByText(/clustered 90% CI/i)).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: '99%' }));
    expect(screen.getByText(/clustered 99% CI/i)).toBeInTheDocument();
  });
});

describe('ClutchClient methodology link', () => {
  it('links to /clutch/methodology matching rotations header pattern', () => {
    render(
      <ClutchClient
        initialProfiles={[SAMPLE_PROFILE]}
        seasonWindow={{ season: '2026-27', throughDate: '2026-12-01', generatedAt: '2026-12-03T00:00:00Z' }}
        minDefGames={5}
      />
    );
    const link = screen.getByRole('link', { name: /How the clutch metrics work/i });
    expect(link).toHaveAttribute('href', '/clutch/methodology');
  });
});
