import { describe, it, expect, vi } from 'vitest';
import { render, within } from '@testing-library/react';
import { Sidebar } from '@/components/Sidebar';
import { SPORT_CONFIG } from '@/lib/foSportConfig';

vi.mock('next/navigation', () => ({
  usePathname: () => '/',
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: () => new URLSearchParams(),
}));

/**
 * Every hub in the nav draws a Front Office icon-set icon (the icon of the hub's first
 * page), not only its lucide fallback.
 */
describe('Sidebar icon set', () => {
  it('gives every hub its icon-set icon', () => {
    const { container } = render(<Sidebar />);
    const aside = container.querySelector('aside')!;
    const entries = within(aside).getAllByRole('link').filter((a) => a.querySelector('svg.fo-lucide'));
    expect(entries).toHaveLength(SPORT_CONFIG.hubs.length);
    expect(entries.map((a) => a.querySelector('svg.fo-icon')?.getAttribute('data-ic'))).toEqual(
      SPORT_CONFIG.hubs.map((h) => h.icon),
    );
  });
});
