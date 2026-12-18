/**
 * PR tiering for the browser specs (front-office#306): which routes a pull
 * request's smoke and axe run visits, and that the 200 check in
 * tests/e2e/routes-200.spec.ts lists every page the app exports.
 */
import fs from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import {
  ALL_PAGE_PATHS,
  CORE_ROUTE_PATHS,
  FEATURE_SPEC_ROUTES,
  PR_TIER_SPECS,
  ROUTE_PATHS,
  routesForChangedPaths,
  routesInScope,
  specsDeferredToFullTier,
} from '../e2e/routes';

const APP_DIR = path.join(__dirname, '..', '..', 'app');

/** Every page.tsx under app/, as a route; a [param] segment stays as written. */
function appPages(dir = APP_DIR, prefix = ''): string[] {
  const out: string[] = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.isDirectory()) out.push(...appPages(path.join(dir, entry.name), `${prefix}/${entry.name}`));
    else if (entry.name === 'page.tsx') out.push(prefix || '/');
  }
  return out;
}

describe('the 200 check covers every page', () => {
  it('lists a path for every page.tsx under app/', () => {
    const missing = appPages().filter((page) => {
      const pattern = new RegExp(`^${page.replace(/\[[^\]]+\]/g, '[^/]+')}$`);
      return !ALL_PAGE_PATHS.some((p) => pattern.test(p));
    });
    expect(missing, 'add these to ROUTES or OTHER_PAGE_PATHS in tests/e2e/routes.ts').toEqual([]);
  });

  it('lists no path twice', () => {
    expect(new Set(ALL_PAGE_PATHS).size).toBe(ALL_PAGE_PATHS.length);
  });

  it('keeps every core route in ROUTES', () => {
    expect(CORE_ROUTE_PATHS.filter((p) => !ROUTE_PATHS.includes(p))).toEqual([]);
  });
});

describe('routesForChangedPaths', () => {
  const routes = ['/', '/players', '/matchups', '/matchups/methodology', '/teams'];

  it('maps a page file to its route', () => {
    expect(routesForChangedPaths(['web/app/players/page.tsx'], routes)).toEqual(['/players']);
  });

  it('maps a shared layout to the routes nested under it', () => {
    expect(routesForChangedPaths(['web/app/matchups/layout.tsx'], routes)).toEqual([
      '/matchups',
      '/matchups/methodology',
    ]);
  });

  it('maps a colocated component to the route it sits in', () => {
    expect(routesForChangedPaths(['web/app/players/_parts/Table.tsx'], routes)).toEqual(['/players']);
  });

  it('maps the root page.tsx to the landing page only', () => {
    expect(routesForChangedPaths(['web/app/page.tsx'], routes)).toEqual(['/']);
  });

  it('treats any other root app file as touching every route', () => {
    expect(routesForChangedPaths(['web/app/globals.css'], routes)).toBe('all');
    expect(routesForChangedPaths(['web/app/layout.tsx'], routes)).toBe('all');
  });

  it('ignores paths outside web/app and accepts Windows separators', () => {
    expect(routesForChangedPaths(['web/lib/x.ts', 'README.md'], routes)).toEqual([]);
    expect(routesForChangedPaths(['web\\app\\teams\\page.tsx'], routes)).toEqual(['/teams']);
  });
});

describe('routesInScope', () => {
  it('returns every route outside a pull request', () => {
    expect(routesInScope(ROUTE_PATHS, {})).toEqual(ROUTE_PATHS);
    expect(routesInScope(ROUTE_PATHS, { E2E_SCOPE: 'full' })).toEqual(ROUTE_PATHS);
  });

  it('returns the core routes on a pull request that changed no app file', () => {
    expect(routesInScope(ROUTE_PATHS, { E2E_SCOPE: 'core', E2E_CHANGED_APP_PATHS: 'web/lib/a.ts' })).toEqual(
      ROUTE_PATHS.filter((p) => CORE_ROUTE_PATHS.includes(p)),
    );
  });

  it('adds the routes a pull request changed', () => {
    const got = routesInScope(ROUTE_PATHS, { E2E_SCOPE: 'core', E2E_CHANGED_APP_PATHS: 'web/app/shots/page.tsx' });
    expect(got).toContain('/shots');
    expect(got).toContain('/players');
    expect(got).not.toContain('/clutch');
  });

  it('runs every route when the pull request changed a root app file', () => {
    expect(routesInScope(ROUTE_PATHS, { E2E_SCOPE: 'core', E2E_CHANGED_APP_PATHS: 'web/app/layout.tsx' })).toEqual(
      ROUTE_PATHS,
    );
  });
});

describe('specsDeferredToFullTier', () => {
  const e2eDir = path.join(__dirname, '..', 'e2e');
  const specFiles = fs.readdirSync(e2eDir).filter((f) => f.endsWith('.spec.ts')).sort();
  const core = (changed: string[]) => ({ E2E_SCOPE: 'core', E2E_CHANGED_APP_PATHS: changed.join(' ') });

  it('puts every spec in exactly one tier', () => {
    const listed = [...PR_TIER_SPECS, ...Object.keys(FEATURE_SPEC_ROUTES)];
    expect(new Set(listed).size).toBe(listed.length);
    expect([...listed].sort()).toEqual(specFiles);
  });

  it('maps feature specs to real routes', () => {
    const routes = new Set([...ALL_PAGE_PATHS, '/teams', '/live-wall']);
    for (const [spec, specRoutes] of Object.entries(FEATURE_SPEC_ROUTES)) {
      for (const r of specRoutes) expect(routes.has(r), `${spec}: ${r}`).toBe(true);
    }
  });

  it('defers nothing in full scope', () => {
    expect(specsDeferredToFullTier({})).toEqual([]);
    expect(specsDeferredToFullTier({ E2E_SCOPE: 'full' })).toEqual([]);
  });

  it('defers every feature spec on a pull request that changes no route', () => {
    expect(specsDeferredToFullTier(core([]))).toEqual(Object.keys(FEATURE_SPEC_ROUTES));
  });

  it('keeps the specs for a changed route, and a changed spec', () => {
    const deferred = specsDeferredToFullTier(core(['web/app/players/PlayersClient.tsx', 'web/tests/e2e/rotations.spec.ts']));
    for (const spec of ['score-view.spec.ts', 'wpa.spec.ts', 'player-panel.spec.ts', 'mobile.spec.ts', 'rotations.spec.ts']) {
      expect(deferred).not.toContain(spec);
    }
    expect(deferred).toContain('momentum-layout.spec.ts');
  });

  it('keeps everything when a shared e2e file, the config or the root layout changes', () => {
    expect(specsDeferredToFullTier(core(['web/tests/e2e/routes.ts']))).toEqual([]);
    expect(specsDeferredToFullTier(core(['web/playwright.config.ts']))).toEqual([]);
    expect(specsDeferredToFullTier(core(['web/app/layout.tsx']))).toEqual([]);
  });

  it('selects rotations.spec.ts when PlayerName.tsx alone changes (NBA_analytics#541)', () => {
    const deferred = specsDeferredToFullTier(core(['web/components/playerDetail/PlayerName.tsx']));
    expect(deferred).not.toContain('rotations.spec.ts');
    expect(deferred).not.toContain('player-panel.spec.ts');
    expect(deferred).not.toContain('team-pages.spec.ts');
  });

  it('traces route-specific components to their specs without running unrelated specs', () => {
    const deferred = specsDeferredToFullTier(core(['web/components/rotations/RotationMap.tsx']));
    expect(deferred).not.toContain('rotations.spec.ts');
    expect(deferred).toContain('momentum-layout.spec.ts');
  });

  it('keeps everything when fo-shared or root web build/config files change', () => {
    expect(specsDeferredToFullTier(core(['web/components/fo-shared/DetailPanel.tsx']))).toEqual([]);
    expect(specsDeferredToFullTier(core(['web/next.config.mjs']))).toEqual([]);
    expect(specsDeferredToFullTier(core(['web/package.json']))).toEqual([]);
  });
});
