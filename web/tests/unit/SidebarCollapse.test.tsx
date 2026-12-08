import { act } from 'react';
import { createRoot, type Root } from 'react-dom/client';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { NAV_ITEMS, Sidebar } from '@/components/Sidebar';

vi.mock('next/navigation', () => ({ usePathname: () => '/matchups/' }));

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

const KEY = 'fo-mlb-sidebar-collapsed';
let host: HTMLDivElement;
let root: Root;

const mount = () => {
  act(() => {
    root.render(<Sidebar seasonState="regular" />);
  });
};
const q = (id: string) => host.querySelector<HTMLElement>(`[data-testid="${id}"]`);
const click = (el: HTMLElement | null) => {
  expect(el).not.toBeNull();
  act(() => {
    el!.click();
  });
};

describe('Sidebar collapse to an icon rail (desktop)', () => {
  beforeEach(() => {
    window.localStorage.clear();
    host = document.createElement('div');
    document.body.appendChild(host);
    root = createRoot(host);
  });

  afterEach(() => {
    act(() => root.unmount());
    host.remove();
  });

  it('collapses on click, keeps every page reachable, and expands again', () => {
    mount();
    expect(q('sidebar-rail')).toBeNull();
    click(q('sidebar-collapse'));

    const rail = q('sidebar-rail');
    expect(rail).not.toBeNull();
    expect(host.querySelectorAll('aside')).toHaveLength(1);
    const links = Array.from(rail!.querySelectorAll('nav a'));
    expect(links).toHaveLength(NAV_ITEMS.length);
    for (const a of links) expect(a.getAttribute('aria-label')).toBeTruthy();
    const active = links.filter((a) => a.getAttribute('aria-current') === 'page');
    expect(active.map((a) => a.getAttribute('aria-label'))).toEqual(['Matchups']);
    expect(window.localStorage.getItem(KEY)).toBe('1');

    click(q('sidebar-expand'));
    expect(q('sidebar-rail')).toBeNull();
    expect(q('sidebar-collapse')).not.toBeNull();
    expect(window.localStorage.getItem(KEY)).toBe('0');
  });

  it('remembers the collapsed state across reloads', () => {
    window.localStorage.setItem(KEY, '1');
    mount();
    expect(q('sidebar-rail')).not.toBeNull();
  });

  it('does not put a collapse button in the phone drawer', () => {
    mount();
    click(host.querySelector<HTMLElement>('[aria-label="Toggle navigation menu"]'));
    expect(host.querySelector('[role="dialog"]')).not.toBeNull();
    expect(host.querySelectorAll('[data-testid="sidebar-collapse"]')).toHaveLength(1);
  });
});
