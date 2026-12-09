import { describe, it, expect, beforeEach, vi } from 'vitest';
import { render, screen, fireEvent, within } from '@testing-library/react';
import { Sidebar } from '@/components/Sidebar';

let mockPathname = '/';

vi.mock('next/navigation', () => ({
  usePathname: () => mockPathname,
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: () => new URLSearchParams(),
}));

const HUBS = ['Today', 'Standings & Playoffs', 'Players', 'Roster & Payroll', 'Model'];

const hubLinks = (root: HTMLElement) =>
  Array.from(root.querySelectorAll('nav[aria-label="Main navigation"] a[data-hub]')) as HTMLAnchorElement[];

describe('Sidebar hub navigation (front-office#277)', () => {
  beforeEach(() => {
    mockPathname = '/';
    window.localStorage.clear();
  });

  it('shows the sport home link and the 5 hubs in order, with no groups, badges or descriptions', () => {
    const { container } = render(<Sidebar />);
    const aside = container.querySelector('aside')!;
    const home = within(aside).getByTestId('sport-home-link');
    expect(home).toHaveAttribute('href', '/');
    const links = hubLinks(aside);
    expect(links.map((a) => a.textContent?.trim())).toEqual(HUBS);
    expect(links.map((a) => a.getAttribute('href'))).toEqual(['/matchups', '/', '/players', '/cap-sheet', '/diagnostics']);
    expect(within(aside).queryAllByRole('button').filter((b) => b.hasAttribute('aria-expanded'))).toHaveLength(0);
    for (const a of links) expect(a.querySelectorAll('p, small')).toHaveLength(0);
  });

  it.each([
    ['/', 'Standings & Playoffs'],
    ['/methodology/', 'Standings & Playoffs'],
    ['/teams/', 'Standings & Playoffs'],
    ['/live-wall/', 'Today'],
    ['/players/', 'Players'],
    ['/clutch/methodology/', 'Players'],
    ['/rotations/BOS/', 'Players'],
    ['/offseason/', 'Roster & Payroll'],
    ['/gallery/', 'Model'],
  ])('marks the hub of %s (%s) as current', (path, hub) => {
    mockPathname = path;
    const { container } = render(<Sidebar />);
    const active = hubLinks(container.querySelector('aside')!).filter((a) => a.getAttribute('aria-current') === 'page');
    expect(active.map((a) => a.textContent?.trim())).toEqual([hub]);
  });

  it('renders the same hubs in the mobile drawer', () => {
    render(<Sidebar />);
    fireEvent.click(screen.getByLabelText(/toggle navigation menu/i));
    const drawer = screen.getByRole('dialog');
    expect(hubLinks(drawer).map((a) => a.textContent?.trim())).toEqual(HUBS);
  });
});

describe('Sidebar footer badge', () => {
  it('shows no "verified" badge in the desktop sidebar or the mobile drawer', () => {
    const { container } = render(<Sidebar />);
    fireEvent.click(screen.getByLabelText('Toggle navigation menu'));
    expect(screen.queryByText('Pipeline Active')).toBeNull();
    expect(screen.queryByText('v1.2.0')).toBeNull();
    expect(container.textContent).not.toContain('ADR-I Frozen Reference Compliant');
  });
});

describe('Sidebar collapse to an icon rail (desktop)', () => {
  beforeEach(() => {
    mockPathname = '/matchups/';
    window.localStorage.clear();
  });

  it('collapses to one icon per hub with the hub name as tooltip, and expands again', () => {
    const { container } = render(<Sidebar />);
    expect(screen.queryByTestId('sidebar-rail')).toBeNull();
    fireEvent.click(screen.getByTestId('sidebar-collapse'));

    const rail = screen.getByTestId('sidebar-rail');
    expect(container.querySelectorAll('aside')).toHaveLength(1);
    const links = Array.from(rail.querySelectorAll('nav a')) as HTMLAnchorElement[];
    expect(links.map((a) => a.getAttribute('aria-label'))).toEqual(HUBS);
    expect(links.map((a) => a.getAttribute('title'))).toEqual(HUBS);
    const active = links.filter((a) => a.getAttribute('aria-current') === 'page');
    expect(active.map((a) => a.getAttribute('aria-label'))).toEqual(['Today']);
    expect(window.localStorage.getItem('fo-sidebar-collapsed')).toBe('1');

    fireEvent.click(screen.getByTestId('sidebar-expand'));
    expect(screen.queryByTestId('sidebar-rail')).toBeNull();
    expect(screen.getByTestId('sidebar-collapse')).toBeInTheDocument();
    expect(window.localStorage.getItem('fo-sidebar-collapsed')).toBe('0');
  });

  it('remembers the collapsed state across reloads', () => {
    window.localStorage.setItem('fo-sidebar-collapsed', '1');
    render(<Sidebar />);
    expect(screen.getByTestId('sidebar-rail')).toBeInTheDocument();
  });

  it('does not put a collapse button in the phone drawer', () => {
    render(<Sidebar />);
    fireEvent.click(screen.getByLabelText('Toggle navigation menu'));
    expect(screen.getAllByTestId('sidebar-collapse')).toHaveLength(1);
  });
});
