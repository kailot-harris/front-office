/**
 * PR tiering for the per-route browser specs (front-office#306): which routes a
 * pull request's run visits. route-coverage.test.tsx (#82) already keeps
 * ROUTES equal to every page, which is what routes-200.spec.ts requests.
 */
import { describe, expect, it } from 'vitest';
import { CORE_ROUTE_PATHS, ROUTE_PATHS, routesForChangedPaths, routesInScope } from '../e2e/routes';

describe('core routes', () => {
  it('are all in ROUTES', () => {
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
    const got = routesInScope(ROUTE_PATHS, { E2E_SCOPE: 'core', E2E_CHANGED_APP_PATHS: 'web/app/passing/page.tsx' });
    expect(got).toContain('/passing');
    expect(got).toContain('/players');
    expect(got).not.toContain('/clutch');
  });

  it('runs every route when the pull request changed a root app file', () => {
    expect(routesInScope(ROUTE_PATHS, { E2E_SCOPE: 'core', E2E_CHANGED_APP_PATHS: 'web/app/layout.tsx' })).toEqual(
      ROUTE_PATHS,
    );
  });
});
