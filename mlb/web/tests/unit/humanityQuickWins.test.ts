import fs from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { NAV_ITEMS } from '@/components/Sidebar';
import { NAV_ORDER } from '@/lib/navOrder';

// front-office#267: retired stubs/duplicates (C5) and one name per concept (A7).
describe('front-office#267 routes and names', () => {
  it.each(['offseason-monitor', 'series', 'standings'])('route /%s is retired', (route) => {
    expect(fs.existsSync(path.join(process.cwd(), 'app', route))).toBe(false);
  });

  it('keeps /teams as a real page', () => {
    expect(fs.existsSync(path.join(process.cwd(), 'app', 'teams', 'page.tsx'))).toBe(true);
  });

  it('uses the shared module names in the sidebar and navOrder', () => {
    const byHref = Object.fromEntries(NAV_ITEMS.map((i) => [i.href, i.label]));
    expect(byHref['/spatial']).toBe('Spatial Charts');
    expect(byHref['/postseason']).toBe('Postseason');
    expect(byHref['/cap-sheet']).toBe('Payroll & Cap');
    for (const item of NAV_ITEMS) expect(NAV_ORDER).toContain(item.label);
    expect(NAV_ORDER).not.toContain('Spatial Analytics');
    expect(NAV_ORDER).not.toContain('Postseason & Bullpen');
  });
});
