import fs from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { SPORT_CONFIG } from '@/lib/foSportConfig';
import { NAV_ORDER } from '@/lib/navOrder';

// front-office#267: retired stubs/duplicates (C5) and one name per concept (A7).
describe('front-office#267 routes and names', () => {
  it.each(['offseason-monitor', 'series', 'standings'])('route /%s is retired', (route) => {
    expect(fs.existsSync(path.join(process.cwd(), 'app', route))).toBe(false);
  });

  it('keeps /teams as a real page', () => {
    expect(fs.existsSync(path.join(process.cwd(), 'app', 'teams', 'page.tsx'))).toBe(true);
  });

  it('uses the shared module names in the hub tabs and navOrder', () => {
    const byHref = Object.fromEntries(SPORT_CONFIG.hubs.flatMap((h) => h.tabs).map((t) => [t.href, t.label]));
    expect(byHref['/spatial']).toBe('Spatial Charts');
    expect(byHref['/postseason']).toBe('Postseason');
    expect(byHref['/rotation-bullpen']).toBe('Rotation & Bullpen');
    expect(byHref['/cap-sheet']).toBe('Payroll & Cap');
    expect(NAV_ORDER).not.toContain('Spatial Analytics');
    expect(NAV_ORDER).not.toContain('Postseason & Bullpen');
  });
});
