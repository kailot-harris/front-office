import { beforeEach, describe, expect, it, vi } from 'vitest';
import { render, screen, fireEvent, within } from '@testing-library/react';
import React from 'react';
import { Sidebar } from '../../components/Sidebar';

let mockPathname = '/';

vi.mock('next/navigation', () => ({
  usePathname: () => mockPathname,
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: () => new URLSearchParams(),
}));

beforeEach(() => {
  window.localStorage.clear();
  mockPathname = '/';
});

const HUBS = ['Today', 'Standings & Playoffs', 'Players', 'Roster & Payroll', 'Model'];

const hubLinks = (root: HTMLElement) =>
  Array.from(root.querySelectorAll('nav[aria-label="Main navigation"] a[data-hub]')) as HTMLAnchorElement[];

describe('Sidebar hub navigation (front-office#279)', () => {
  it('shows the sport home link and the 5 hubs in order, with no groups, badges or descriptions', () => {
    const { container } = render(<Sidebar />);
    const aside = container.querySelector('aside')!;
    const home = within(aside).getByTestId('sport-home-link');
    expect(home).toHaveAttribute('href', '/');
    expect(home.hasAttribute('aria-label')).toBe(false);
    const links = hubLinks(aside);
    expect(links.map((a) => a.textContent?.trim())).toEqual(HUBS);
    expect(links.map((a) => a.getAttribute('href'))).toEqual(['/matchups', '/', '/players', '/cap-sheet', '/diagnostics']);
    expect(within(aside).queryAllByRole('button').filter((b) => b.hasAttribute('aria-expanded'))).toHaveLength(0);
    for (const a of links) expect(a.querySelectorAll('p, small')).toHaveLength(0);
    expect(within(aside).queryByText('Weekly Pulse')).toBeNull();
  });

  it.each([
    ['/', 'Standings & Playoffs'],
    ['/methodology/', 'Standings & Playoffs'],
    ['/teams/', 'Standings & Playoffs'],
    ['/teams/LV/', 'Standings & Playoffs'],
    ['/bracket-2026/methodology/', 'Standings & Playoffs'],
    ['/matchups/', 'Today'],
    ['/players/', 'Players'],
    ['/clutch/methodology/', 'Players'],
    ['/shots/', 'Players'],
    ['/cap-sheet/', 'Roster & Payroll'],
    ['/offseason/', 'Roster & Payroll'],
    ['/retrospective/', 'Model'],
    ['/gallery/', 'Model'],
  ])('marks the hub of %s (%s) as current', (path, hub) => {
    mockPathname = path;
    const { container } = render(<Sidebar />);
    const active = hubLinks(container.querySelector('aside')!).filter((a) => a.getAttribute('aria-current') === 'page');
    expect(active.map((a) => a.textContent?.trim())).toEqual([hub]);
    expect(active[0].className).toContain('bg-accent-600');
  });

  it('marks no hub current on a path outside every hub', () => {
    mockPathname = '/not-a-page/';
    const { container } = render(<Sidebar />);
    expect(hubLinks(container.querySelector('aside')!).filter((a) => a.hasAttribute('aria-current'))).toHaveLength(0);
  });

  it('renders the same hubs in the mobile drawer', () => {
    mockPathname = '/diagnostics/';
    render(<Sidebar />);
    fireEvent.click(screen.getByLabelText('Toggle navigation menu'));
    const drawer = screen.getByRole('dialog');
    const links = hubLinks(drawer);
    expect(links.map((a) => a.textContent?.trim())).toEqual(HUBS);
    expect(links.filter((a) => a.getAttribute('aria-current') === 'page').map((a) => a.textContent?.trim())).toEqual(['Model']);
  });
});

describe('Sidebar Front Office home link (#220)', () => {
  it('is the first link, points at /front-office/ and is never current', () => {
    mockPathname = '/';
    const { container } = render(<Sidebar />);
    const aside = container.querySelector('aside')!;
    const first = aside.querySelector('a')!;
    expect(first.textContent).toContain('Front Office home');
    expect(first.getAttribute('href')).toBe('/front-office/');
    expect(first.hasAttribute('aria-current')).toBe(false);
    expect(first.className).not.toContain('bg-accent-600');
  });

  it('is also first in the phone drawer', () => {
    mockPathname = '/';
    render(<Sidebar />);
    fireEvent.click(screen.getByLabelText('Toggle navigation menu'));
    const drawer = screen.getByRole('dialog');
    const first = drawer.querySelector('a')!;
    expect(first.textContent).toContain('Front Office home');
    expect(first.getAttribute('href')).toBe('/front-office/');
  });

  it('puts the WNBA home link straight after the Front Office home link', () => {
    const { container } = render(<Sidebar />);
    const hrefs = Array.from(container.querySelectorAll('aside a'))
      .filter((a) => !a.closest('nav[aria-label="Switch sport"]'))
      .map((a) => a.getAttribute('href'));
    expect(hrefs.slice(0, 3)).toEqual(['/front-office/', '/', '/matchups']);
  });
});

describe('Sidebar footer badge', () => {
  it('shows no "verified" badge in the desktop sidebar or the mobile drawer', () => {
    const { container } = render(<Sidebar />);
    fireEvent.click(screen.getByLabelText('Toggle navigation menu'));
    expect(screen.queryByText('Live Analytics System')).toBeNull();
    expect(container.textContent).not.toContain('DAG Verified');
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
