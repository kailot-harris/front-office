import { describe, it, expect } from 'vitest';
import { render, screen } from '@testing-library/react';
import { WinDistributionBoxWhisker } from '@/components/WinDistributionBoxWhisker';
import standingsData from '@/public/data/standings_projections.json';
import type { TeamStanding } from '@/lib/types';

const realTeams = standingsData.teams as TeamStanding[];

describe('WinDistributionBoxWhisker', () => {
  it('renders 0W..17W scale ticks and no hardcoded 9.5 playoff cutoff line', () => {
    render(<WinDistributionBoxWhisker teams={realTeams} />);
    expect(screen.getByText('0W')).toBeInTheDocument();
    expect(screen.getByText('17W')).toBeInTheDocument();
    expect(screen.queryByText(/Playoff Cutoff/i)).not.toBeInTheDocument();
    expect(screen.queryByTitle(/Playoff Threshold/i)).not.toBeInTheDocument();
    expect(screen.getByText(/Interquartile Range \(25th - 75th Pct\)/i)).toBeInTheDocument();
  });

  it('positions the box from wins_p25..wins_p75 and whiskers from wins_p10..wins_p90 on a 0..17 scale without 2..16 clipping', () => {
    const base = realTeams[0];
    const extremeTeam: TeamStanding = {
      ...base,
      playoff_prob: 0.85,
      projected_wins: 8.5,
      wins_p10: 1,
      wins_p25: 2,
      wins_p75: 15,
      wins_p90: 16,
    };

    const { container } = render(<WinDistributionBoxWhisker teams={[extremeTeam]} />);

    const box = screen.getByTitle('IQR (p25–p75): 2.0 to 15.0 wins (p10–p90: 1.0 to 16.0)');
    expect(box.style.left).toBe(`${(2 / 17) * 100}%`);
    expect(box.style.width).toBe(`${((15 - 2) / 17) * 100}%`);

    const whisker = container.querySelector('.bg-slate-500.rounded.z-10') as HTMLElement;
    expect(whisker).not.toBeNull();
    expect(whisker.style.left).toBe(`${(1 / 17) * 100}%`);
    expect(whisker.style.width).toBe(`${((16 - 1) / 17) * 100}%`);
  });
});
