/**
 * Rotations launch (NBA_analytics#323): the rotations pages sit in the Players hub
 * (front-office#277), and the /teams standings table links to /rotations.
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

describe('Rotations navigation', () => {
  beforeEach(() => {
    mockPathname = '/';
    window.localStorage.clear();
  });

  it('the rotations pages (and team sub-pages) mark the Players hub current', () => {
    for (const path of ['/rotations/', '/rotations/BOS/']) {
      mockPathname = path;
      const { container, unmount } = render(<Sidebar />);
      const aside = container.querySelector('aside')!;
      expect(within(aside).getByRole('link', { name: /^Players$/ })).toHaveAttribute('aria-current', 'page');
      unmount();
    }
  });

  it('the standings table links to /rotations', () => {
    render(<StandingsClient teams={teams} metadata={metadata} initialTab="table" />);
    expect(screen.getByRole('link', { name: 'Rotation analysis by team' })).toHaveAttribute('href', '/rotations');
  });
});
