import { describe, it, expect, vi } from 'vitest';
import { render, fireEvent, within } from '@testing-library/react';
import { Sidebar } from '@/components/Sidebar';

vi.mock('next/navigation', () => ({
  usePathname: () => '/',
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: () => new URLSearchParams(),
}));

/**
 * Every page in the nav draws a Front Office icon-set icon, not only its lucide fallback.
 * Live wall shipped with no icon-set key, so with icons on it was the one entry without
 * an icon (the landing page already drew one).
 */
describe('Sidebar icon set', () => {
  it('gives every nav entry an icon-set icon', () => {
    const { container } = render(<Sidebar />);
    const aside = container.querySelector('aside')!;
    for (const b of within(aside).getAllByRole('button')) {
      if (b.getAttribute('aria-expanded') === 'false') fireEvent.click(b);
    }
    const entries = within(aside).getAllByRole('link').filter((a) => a.querySelector('svg.fo-lucide'));
    expect(entries.map((a) => a.getAttribute('href'))).toContain('/live-wall');
    const missing = entries.filter((a) => !a.querySelector('svg.fo-icon')).map((a) => a.getAttribute('href'));
    expect(missing).toEqual([]);
    const wall = entries.find((a) => a.getAttribute('href') === '/live-wall')!;
    expect(wall.querySelector('svg.fo-icon')!.getAttribute('data-ic')).toBe('livewall');
  });
});
