import { beforeEach, describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen, within } from '@testing-library/react';
import { Sidebar } from '../../components/Sidebar';

const { mockPathname } = vi.hoisted(() => ({
  mockPathname: vi.fn(() => '/'),
}));

vi.mock('next/navigation', () => ({
  usePathname: () => mockPathname(),
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: () => new URLSearchParams(),
}));

const HOME = 'Front Office home';
const HUBS = ['Today', 'Standings & Playoffs', 'Players', 'Roster & Payroll', 'Model'];

const hubLinks = (root: HTMLElement) =>
  Array.from(root.querySelectorAll('nav[aria-label="Main navigation"] a[data-hub]')) as HTMLAnchorElement[];

describe('Sidebar Front Office home link (#220)', () => {
  beforeEach(() => {
    mockPathname.mockReturnValue('/');
    window.localStorage.clear();
  });

  it('is the first link, above the sport name, pointing at /front-office/', () => {
    const { container } = render(<Sidebar />);
    const aside = container.querySelector('aside') as HTMLElement;
    const first = aside.querySelector('a') as HTMLAnchorElement;
    expect(first).toHaveTextContent(HOME);
    expect(first.getAttribute('href')).toBe('/front-office/');
    expect(first).not.toHaveAttribute('aria-current');
    const brand = Array.from(aside.querySelectorAll('span')).find((s) => s.textContent === 'NFL') as HTMLElement;
    expect(first.compareDocumentPosition(brand) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  });

  it('also appears in the phone drawer', () => {
    render(<Sidebar />);
    expect(screen.getAllByText(HOME)).toHaveLength(1);
    fireEvent.click(screen.getByLabelText('Toggle navigation menu'));
    const links = screen.getAllByText(HOME).map((el) => el.closest('a') as HTMLAnchorElement);
    expect(links).toHaveLength(2);
    for (const a of links) {
      expect(a.getAttribute('href')).toBe('/front-office/');
      expect(a).not.toHaveAttribute('aria-current');
    }
  });

  it('puts the NFL home link straight after the Front Office home link, then the hubs', () => {
    const { container } = render(<Sidebar />);
    const aside = container.querySelector('aside') as HTMLElement;
    const hrefs = Array.from(aside.querySelectorAll('a'))
      .filter((a) => !a.closest('nav[aria-label="Switch sport"]'))
      .map((a) => a.getAttribute('href'));
    expect(hrefs.slice(0, 3)).toEqual(['/front-office/', '/', '/matchups']);
    const home = screen.getAllByTestId('sport-home-link')[0];
    expect(home).not.toHaveAttribute('aria-label');
    expect(home).toHaveTextContent('NFL ANALYTICS');
  });
});

describe('Sidebar hub navigation (front-office#278)', () => {
  beforeEach(() => {
    mockPathname.mockReturnValue('/');
    window.localStorage.clear();
  });

  it('shows the sport home link and the 5 hubs in order, with no groups, badges or descriptions', () => {
    const { container } = render(<Sidebar />);
    const aside = container.querySelector('aside') as HTMLElement;
    expect(within(aside).getByTestId('sport-home-link')).toHaveAttribute('href', '/');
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
    ['/playoffs/methodology/', 'Standings & Playoffs'],
    ['/live-wall/', 'Today'],
    ['/momentum/methodology/', 'Today'],
    ['/players/', 'Players'],
    ['/passing/', 'Players'],
    ['/coaches/methodology/', 'Roster & Payroll'],
    ['/gallery/', 'Model'],
  ])('marks the hub of %s (%s) as current', (path, hub) => {
    mockPathname.mockReturnValue(path);
    const { container } = render(<Sidebar />);
    const active = hubLinks(container.querySelector('aside') as HTMLElement).filter(
      (a) => a.getAttribute('aria-current') === 'page',
    );
    expect(active.map((a) => a.textContent?.trim())).toEqual([hub]);
  });

  it('renders the same hubs in the mobile drawer', () => {
    const { container } = render(<Sidebar />);
    fireEvent.click(screen.getByLabelText('Toggle navigation menu'));
    const panel = container.querySelector('div[class*="max-w-[85vw]"]') as HTMLElement;
    expect(hubLinks(panel).map((a) => a.textContent?.trim())).toEqual(HUBS);
  });

  it('handles unavailable localStorage gracefully', () => {
    const getSpy = vi.spyOn(Storage.prototype, 'getItem').mockImplementation(() => {
      throw new Error('SecurityError');
    });
    const setSpy = vi.spyOn(Storage.prototype, 'setItem').mockImplementation(() => {
      throw new Error('SecurityError');
    });
    render(<Sidebar />);
    fireEvent.click(screen.getByTestId('sidebar-collapse'));
    expect(screen.getByTestId('sidebar-rail')).toBeInTheDocument();
    getSpy.mockRestore();
    setSpy.mockRestore();
  });
});

describe('Sidebar footer badge', () => {
  it('shows no "verified" badge in the desktop sidebar or the mobile drawer', () => {
    const { container } = render(<Sidebar />);
    fireEvent.click(screen.getByLabelText('Toggle navigation menu'));
    expect(screen.queryByText('Live Pipeline')).toBeNull();
    expect(container.textContent).not.toContain('Walk-Forward Verified');
  });
});

describe('Sidebar collapse to an icon rail (desktop)', () => {
  beforeEach(() => {
    mockPathname.mockReturnValue('/teams/');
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
    expect(active.map((a) => a.getAttribute('aria-label'))).toEqual(['Standings & Playoffs']);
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
