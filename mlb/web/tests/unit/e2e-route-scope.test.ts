/**
 * PR tiering for the end-to-end specs (front-office#306): which routes a pull
 * request's axe run visits, and that tests/e2e/routes-200.spec.ts requests
 * every page the app exports.
 */
import fs from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { ALL_PAGE_PATHS, CORE_ROUTE_PATHS, routesForChangedPaths, routesInScope } from '../e2e/routes';

const APP_DIR = path.join(__dirname, '..', '..', 'app');

/** Every page.tsx under app/, as a route. */
function appPages(dir = APP_DIR, prefix = ''): string[] {
  const out: string[] = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.isDirectory()) out.push(...appPages(path.join(dir, entry.name), `${prefix}/${entry.name}`));
    else if (entry.name === 'page.tsx') out.push(prefix || '/');
  }
  return out;
}

describe('the page list', () => {
  // A [param] segment under app/ matches any one concrete segment in the list.
  const asPattern = (page: string) => new RegExp(`^${page.replace(/\[[^\]]+\]/g, '[^/]+')}$`);

  it('is exactly the page.tsx files under app/', () => {
    expect(appPages().filter((page) => !ALL_PAGE_PATHS.some((p) => asPattern(page).test(p)))).toEqual([]);
    expect(ALL_PAGE_PATHS.filter((p) => !appPages().some((page) => asPattern(page).test(p)))).toEqual([]);
  });

  it('keeps every core route a real page', () => {
    expect(CORE_ROUTE_PATHS.filter((p) => !ALL_PAGE_PATHS.includes(p))).toEqual([]);
  });
});

describe('routesForChangedPaths', () => {
  const routes = ['/', '/players/', '/matchups/', '/matchups/methodology/', '/teams/'];

  it('maps a page file to its route, keeping the caller\'s spelling', () => {
    expect(routesForChangedPaths(['web/app/players/page.tsx'], routes)).toEqual(['/players/']);
  });

  it('maps a shared layout to the routes nested under it', () => {
    expect(routesForChangedPaths(['web/app/matchups/layout.tsx'], routes)).toEqual([
      '/matchups/',
      '/matchups/methodology/',
    ]);
  });

  it('maps a colocated component to the route it sits in', () => {
    expect(routesForChangedPaths(['web/app/players/_parts/Table.tsx'], routes)).toEqual(['/players/']);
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
    expect(routesForChangedPaths(['web\\app\\teams\\page.tsx'], routes)).toEqual(['/teams/']);
  });
});

describe('routesInScope', () => {
  const axeRoutes = ['/', '/clutch/', '/players/', '/spatial/', '/teams/'];

  it('returns every route outside a pull request', () => {
    expect(routesInScope(axeRoutes, {})).toEqual(axeRoutes);
    expect(routesInScope(axeRoutes, { E2E_SCOPE: 'full' })).toEqual(axeRoutes);
  });

  it('returns the core routes on a pull request that changed no app file', () => {
    expect(routesInScope(axeRoutes, { E2E_SCOPE: 'core', E2E_CHANGED_APP_PATHS: 'web/lib/a.ts' })).toEqual([
      '/',
      '/players/',
      '/teams/',
    ]);
  });

  it('adds the routes a pull request changed', () => {
    const got = routesInScope(axeRoutes, { E2E_SCOPE: 'core', E2E_CHANGED_APP_PATHS: 'web/app/spatial/page.tsx' });
    expect(got).toEqual(['/', '/players/', '/spatial/', '/teams/']);
  });

  it('runs every route when the pull request changed a root app file', () => {
    expect(routesInScope(axeRoutes, { E2E_SCOPE: 'core', E2E_CHANGED_APP_PATHS: 'web/app/layout.tsx' })).toEqual(
      axeRoutes,
    );
  });
});
