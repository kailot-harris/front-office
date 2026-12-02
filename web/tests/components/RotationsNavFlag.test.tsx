/**
 * ROTATIONS_NAV_ENABLED (NBA_analytics#298): the Rotations sidebar entry and the
 * /teams standings-table link render only when the flag is on.
 */
import { describe, expect, it, vi, beforeEach } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { Sidebar } from '@/components/Sidebar';
import { StandingsClient } from '@/components/StandingsClient';
import { ROTATIONS_NAV_ENABLED } from '@/lib/rotationsConfig';
import { loadAllDatasets } from '../helpers/datasets';

let mockPathname = '/';
vi.mock('next/navigation', () => ({
  usePathname: () => mockPathname,
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: () => new URLSearchParams(),
}));

const { teams, metadata } = loadAllDatasets();

describe('Rotations launch flag', () => {
  beforeEach(() => {
    mockPathname = '/';
    window.localStorage.clear();
  });

  it('is off until the pilot launches', () => {
    expect(ROTATIONS_NAV_ENABLED).toBe(false);
  });

  it('flag off (default): no Rotations sidebar entry', () => {
    mockPathname = '/clutch/';
    const { container } = render(<Sidebar seasonState="regular" />);
    const aside = container.querySelector('aside')!;
    expect(within(aside).queryByRole('link', { name: /Rotations/ })).toBeNull();
    expect(container.querySelector('a[href="/rotations"]')).toBeNull();
  });

  it('flag on: Rotations sits in the Player group straight after True Clutch Index', () => {
    mockPathname = '/clutch/';
    const { container } = render(<Sidebar seasonState="regular" rotationsNavEnabled />);
    const aside = container.querySelector('aside')!;
    const labels = within(aside)
      .getAllByRole('link')
      .map((a) => a.querySelector('.font-semibold')?.textContent)
      .filter(Boolean);
    const at = labels.indexOf('True Clutch Index');
    expect(at).toBeGreaterThan(-1);
    expect(labels[at + 1]).toBe('Rotations');
    expect(within(aside).getByRole('link', { name: /Rotations/ })).toHaveAttribute('href', '/rotations');
  });

  it('flag on: the entry is marked current on the rotations page and opens its group', () => {
    mockPathname = '/rotations/';
    const { container } = render(<Sidebar seasonState="regular" rotationsNavEnabled />);
    const aside = container.querySelector('aside')!;
    expect(within(aside).getByRole('link', { name: /Rotations/ })).toHaveAttribute('aria-current', 'page');
    expect(within(aside).getByRole('button', { name: /Player/i })).toHaveAttribute('aria-expanded', 'true');
  });

  it('flag off (default): the standings table has no rotations link', () => {
    render(<StandingsClient teams={teams} metadata={metadata} initialTab="table" />);
    expect(screen.queryByRole('link', { name: 'Rotation analysis by team' })).toBeNull();
  });

  it('flag on: the standings table links to /rotations', () => {
    render(<StandingsClient teams={teams} metadata={metadata} initialTab="table" rotationsLinkEnabled />);
    expect(screen.getByRole('link', { name: 'Rotation analysis by team' })).toHaveAttribute('href', '/rotations');
  });
});
