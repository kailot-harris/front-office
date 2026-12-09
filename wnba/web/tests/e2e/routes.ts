/**
 * Page list and PR tiering for the end-to-end specs (front-office#306).
 *
 * On a pull request CI sets E2E_SCOPE=core, and the per-route axe loop in
 * a11y.spec.ts covers CORE_ROUTE_PATHS plus every route whose web/app files the
 * PR changed (E2E_CHANGED_APP_PATHS). Anywhere else - a manual dispatch, the
 * nightly schedule, a local `npm test` - the scope is full and it covers every
 * route. routes-200.spec.ts always requests every page in ALL_PAGE_PATHS, so on
 * a PR each page still has a test that loads it; tests/unit/e2e-route-scope
 * checks that ALL_PAGE_PATHS matches the page.tsx files under app/.
 *
 * Paths here are bare ('/players'); a spec may write them with a trailing
 * slash ('/players/') and the helpers below still match them.
 */

/** The static export is served under the app's basePath. */
export const BASE = `${process.env.PAGES_BASE_PATH ?? ''}/wnba`;

/** The URL a bare route path is served at: basePath-prefixed and trailing-slashed. */
export function pageUrl(path: string): string {
  return path === '/' ? `${BASE}/` : `${BASE}${bare(path)}/`;
}

/** Every page.tsx under web/app, as a route. */
export const ALL_PAGE_PATHS: string[] = [
  '/',
  '/bracket-2026',
  '/bracket-2026/methodology',
  '/cap-sheet',
  '/clutch',
  '/clutch/methodology',
  '/coaches',
  '/coaches/methodology',
  '/defense',
  '/defense/methodology',
  '/diagnostics',
  '/gallery',
  '/matchups',
  '/matchups/methodology',
  '/methodology',
  '/offseason',
  '/offseason/methodology',
  '/player-dna',
  '/players',
  '/playoffs',
  '/retrospective',
  '/shots',
  '/teams',
  '/teams/ATL', // one team page stands in for app/teams/[team]
  '/track-record',
  '/variants',
  '/variants/methodology',
];

/** Landing, the most-used pages, the methodology index and one methodology page. */
export const CORE_ROUTE_PATHS: string[] = [
  '/',
  '/players',
  '/matchups',
  '/playoffs',
  '/teams',
  '/offseason',
  '/methodology',
  '/matchups/methodology',
];

function bare(path: string): string {
  return path === '/' ? '/' : path.replace(/\/+$/, '');
}

export type E2eScope = 'core' | 'full';

/** The two variables CI sets; a plain object in tests. */
export type ScopeEnv = Record<string, string | undefined>;

export function e2eScope(env: ScopeEnv = process.env): E2eScope {
  return env.E2E_SCOPE === 'core' ? 'core' : 'full';
}

/**
 * Routes touched by a set of changed paths (repo-relative, any separator).
 * A file in web/app/<dir>/... affects the route at /<dir>, routes nested under
 * it (a shared layout) and the route it is nested in (colocated components).
 * A file directly in web/app other than page.tsx (the root layout, global CSS,
 * the error page) affects every route, so it returns `all`.
 */
export function routesForChangedPaths(changed: string[], routes: string[]): string[] | 'all' {
  const hit = new Set<string>();
  for (const raw of changed) {
    const p = raw.trim().replace(/\\/g, '/');
    if (!p.startsWith('web/app/')) continue;
    const rel = p.slice('web/app/'.length);
    const slash = rel.lastIndexOf('/');
    if (slash === -1) {
      if (rel === 'page.tsx') hit.add('/');
      else return 'all';
      continue;
    }
    const dir = `/${rel.slice(0, slash)}`;
    for (const route of routes) {
      const r = bare(route);
      if (r === '/') continue;
      if (dir === r || dir.startsWith(`${r}/`) || r.startsWith(`${dir}/`)) hit.add(r);
    }
  }
  return routes.filter((r) => hit.has(bare(r)));
}

/**
 * The routes the per-route browser loops visit in this run: every one of
 * `routes` in full scope; on a PR, the core ones plus the ones the PR changed.
 */
export function routesInScope(routes: string[], env: ScopeEnv = process.env): string[] {
  if (e2eScope(env) === 'full') return routes;
  const changed = (env.E2E_CHANGED_APP_PATHS ?? '').split(/\s+/).filter(Boolean);
  const touched = routesForChangedPaths(changed, routes);
  if (touched === 'all') return routes;
  const keep = new Set([...CORE_ROUTE_PATHS, ...touched].map(bare));
  return routes.filter((r) => keep.has(bare(r)));
}
