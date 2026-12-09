import { describe, it, expect } from 'vitest';
import { render, screen, fireEvent, within } from '@testing-library/react';


import { Sidebar } from '@/components/Sidebar';

describe('Sidebar Front Office home link (#220)', () => {
  it('is the first link in the desktop sidebar, pointing to /front-office/', () => {
    const { container } = render(<Sidebar />);
    const first = container.querySelector('aside a');
    expect(first?.textContent).toContain('Front Office home');
    expect(first?.getAttribute('href')).toBe('/front-office/');
    expect(first?.hasAttribute('aria-current')).toBe(false);
    expect(first?.className).not.toMatch(/bg-accent-600/);
  });
  it('is the first link in the phone drawer', () => {
    render(<Sidebar />);
    fireEvent.click(screen.getByLabelText(/toggle navigation menu/i));
    const drawer = screen.getByRole('dialog');
    const first = within(drawer).getAllByRole('link')[0];
    expect(first.textContent).toContain('Front Office home');
    expect(first.getAttribute('href')).toBe('/front-office/');
    expect(first.hasAttribute('aria-current')).toBe(false);
  });
  it('puts the NBA home link straight after the Front Office home link', () => {
    const { container } = render(<Sidebar />);
    const hrefs = Array.from(container.querySelectorAll('aside a'))
      .filter((a) => !a.closest('nav[aria-label="Switch sport"]'))
      .map((a) => a.getAttribute('href'));
    expect(hrefs.slice(0, 3)).toEqual(['/front-office/', '/', '/matchups']);
  });
});
