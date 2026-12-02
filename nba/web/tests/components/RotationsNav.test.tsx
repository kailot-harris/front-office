/**
 * Rotations launch (NBA_analytics#323): the sidebar's Rotations entry sits in the
 * Player group straight after True Clutch Index and before Defense, and the
 * /teams standings table links to /rotations.
 */
import { describe, expect, it, vi, beforeEach } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { Sidebar } from '@/components/Sidebar';
import { StandingsClient } from '@/components/StandingsClient';
import { loadAllDatasets } from '../helpers/datasets';

let mockPathname = '/';
vi.mock('next/navigation', () => ({
  usePathname: () => mockPathname,
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: () => new URLSearchParams(),
}));

const { teams, metadata } = loadAllDatasets();

const playerGroupLabels = (aside: HTMLElement): string[] => {
  const button = within(aside).getByRole('button', { name: /^Player$/i });
  const group = button.parentElement!;
  return within(group)
    .getAllByRole('link')
    .map((a) => a.querySelector('.font-semibold')?.textContent ?? '');
};

describe('Rotations navigation', () => {
  beforeEach(() => {
    mockPathname = '/';
    window.localStorage.clear();
  });

  it('the sidebar shows Rotations in the Player group, after True Clutch Index and before Defense', () => {
    mockPathname = '/clutch/';
    const { container } = render(<Sidebar seasonState="regular" />);
    const aside = container.querySelector('aside')!;
    const labels = playerGroupLabels(aside);
    const at = labels.indexOf('Rotations');
    expect(at).toBeGreaterThan(0);
    expect(labels[at - 1]).toBe('True Clutch Index');
    expect(labels[at + 1]).toBe('Defense');
    const link = within(aside).getByRole('link', { name: /Rotations/ });
    expect(link).toHaveAttribute('href', '/rotations');
    expect(link).not.toHaveTextContent(/pilot/i);
  });

  it('the entry is marked current on the rotations page and opens its group', () => {
    mockPathname = '/rotations/';
    const { container } = render(<Sidebar seasonState="regular" />);
    const aside = container.querySelector('aside')!;
    expect(within(aside).getByRole('link', { name: /Rotations/ })).toHaveAttribute('aria-current', 'page');
    expect(within(aside).getByRole('button', { name: /^Player$/i })).toHaveAttribute('aria-expanded', 'true');
  });

  it('the standings table links to /rotations', () => {
    render(<StandingsClient teams={teams} metadata={metadata} initialTab="table" />);
    expect(screen.getByRole('link', { name: 'Rotation analysis by team' })).toHaveAttribute('href', '/rotations');
  });
});
