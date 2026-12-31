/**
 * The route table every end-to-end spec iterates.
 *
 * Kept in one place so adding a page to `app/` means adding one row here and
 * the smoke, accessibility and asset specs all pick it up. A page under `app/`
 * with no row here fails route-coverage.test.tsx (#82).
 *
 * `title` and `heading` were read off a real `next start` build rather than
 * copied from the source, so they double as a record of the live page copy.
 */
export interface RouteSpec {
  path: string;
  /** Substring expected in <title>. */
  title: string;
  /** Substring expected in the page's first <h1>. */
  heading: string;
  /** Text that proves the page's primary data actually rendered. */
  dataMarkers: string[];
  /** Whether the page exposes a text filter input. */
  expectsSearch: boolean;
  /**
   * The elements the search filters, when they are not table rows or cards
   * (interactions.spec.ts counts `tbody tr, [class*="rounded-xl"]` by default).
   */
  resultRows?: string;
  /**
   * A sub-page reached from its parent page rather than from the sidebar
   * (#226: the Momentum Board links its methodology page). The sidebar checks
   * skip it; it must still be linked from `linkedFrom`.
   */
  linkedFrom?: string;
}

export const ROUTES: RouteSpec[] = [
  {
    path: '/',
    title: 'Season Projections & Standings',
    heading: 'NFL Season Projections',
    dataMarkers: ['Super Bowl Favorite', 'Power Rating'],
    expectsSearch: true,
  },
  {
    path: '/matchups',
    title: 'Weekly NFL Matchups',
    heading: 'Weekly Matchup Projections',
    dataMarkers: ['Select Slate', 'Model Win Probability'],
    expectsSearch: true,
  },
  {
    // #305: statically exported and always built, so it renders out of season too;
    // the markers below are the page's static copy, not live data.
    path: '/live-wall',
    title: 'Live wall',
    heading: 'Live wall',
    dataMarkers: ['Ranked best game first', 'Tiles read the live scoreboard only'],
    expectsSearch: false,
  },
  {
    path: '/momentum',
    title: 'Momentum Board',
    heading: 'Momentum Board',
    dataMarkers: ['How this is calculated', 'Games in window'],
    expectsSearch: false,
  },
  {
    path: '/momentum/methodology',
    title: 'Momentum Board Methodology',
    heading: 'Momentum Board methodology',
    // Section headings rendered around data read from momentum_methodology.json.
    dataMarkers: ['Why flags carry no badge', 'Everything the measures study tried'],
    expectsSearch: false,
    linkedFrom: '/momentum',
  },
  {
    path: '/methodology',
    title: 'Methodology',
    heading: 'Methodology',
    dataMarkers: ['Season simulation', 'Methodology by page'],
    expectsSearch: false,
    linkedFrom: '/matchups/methodology',
  },
  {
    path: '/matchups/methodology',
    title: 'Matchups Methodology',
    heading: 'Matchups: methodology',
    dataMarkers: ['Projection models', 'Live win probability'],
    expectsSearch: false,
    linkedFrom: '/matchups',
  },
  {
    path: '/variants/methodology',
    title: 'Model Variants Methodology',
    heading: 'Model Variants: methodology',
    // The second marker is the grading note read from variant_comparison.json.
    dataMarkers: ['How variants are graded', 'walk-forward'],
    expectsSearch: false,
    linkedFrom: '/variants',
  },
  {
    path: '/diagnostics/methodology',
    title: 'Diagnostics Methodology',
    heading: 'Diagnostics: methodology',
    dataMarkers: ['Evaluation cycle cadence'],
    expectsSearch: false,
    linkedFrom: '/diagnostics',
  },
  {
    path: '/playoffs/methodology',
    title: 'Playoffs Methodology',
    heading: 'Playoffs: methodology',
    // The procedure text is read from playoff_picture.json.
    dataMarkers: ['Head-to-Head', 'nfl_tiebreakers.R'],
    expectsSearch: false,
    linkedFrom: '/playoffs',
  },
  {
    path: '/coaches/methodology',
    title: 'Coaches Methodology',
    heading: 'Coaches: methodology',
    dataMarkers: ['PROE', 'nflverse'],
    expectsSearch: false,
    linkedFrom: '/coaches',
  },
  {
    path: '/teams',
    title: 'Team Power Ratings',
    heading: 'Team Ratings',
    dataMarkers: ['Net EPA/Play', 'Explosive %'],
    expectsSearch: true,
  },
  {
    path: '/coaches',
    title: 'Coaching Staffs',
    heading: 'Head Coach Decision Profiles',
    dataMarkers: ['4th-Down Go Rate', 'PROE'],
    expectsSearch: true,
  },
  {
    path: '/cap-sheet',
    title: 'Payroll & Cap',
    heading: 'Positional Cap Allocation',
    dataMarkers: ['Cap Ceiling', 'Top 100 League Contracts'],
    expectsSearch: true,
  },
  {
    path: '/offseason',
    title: 'NFL Offseason',
    heading: 'Offseason',
    dataMarkers: ['Pending free agents', 'cap commitments'],
    expectsSearch: false,
  },
  {
    path: '/playoffs',
    title: 'NFL Playoff Simulator',
    heading: 'Playoff Simulator',
    dataMarkers: ['AFC', 'NFC'],
    expectsSearch: false,
  },
  {
    path: '/postseason',
    title: 'NFL Postseason',
    heading: 'Postseason',
    dataMarkers: ['nflverse'],
    expectsSearch: false,
  },
  {
    path: '/players',
    title: 'Quarterback & Player Analytics',
    heading: 'Quarterback Composite Ratings',
    dataMarkers: ['EPA / Play', 'CPOE'],
    expectsSearch: true,
  },
  {
    path: '/passing',
    title: 'Spatial Charts: QB Throw Maps',
    heading: 'Spatial Charts',
    dataMarkers: ['NextGenStats Throw Canvas', 'EPA / Pass'],
    expectsSearch: true,
    resultRows: 'select[aria-label="Select quarterback"] option',
  },
  {
    path: '/defense',
    title: 'NFL Defense',
    heading: 'Defense',
    dataMarkers: ['Defensive leaders', 'Coverage: corners and safeties'],
    expectsSearch: true,
    resultRows: '[data-testid="coverage-row"]',
  },
  {
    path: '/defense/methodology',
    title: 'Defense Methodology',
    heading: 'Defense: methodology',
    dataMarkers: ['Coverage: corners and safeties', 'Team defense'],
    expectsSearch: false,
    linkedFrom: '/defense',
  },
  {
    path: '/player-dna',
    title: 'Play Style & Similar Players',
    heading: 'Play Style & Similar Players',
    dataMarkers: ['Qualified players', 'Empirical Skill Profiles'],
    expectsSearch: true,
    resultRows: 'div.divide-y > button',
  },
  {
    path: '/clutch',
    title: 'True Clutch Index & Leverage',
    heading: 'True Clutch Index & Pressure Resilience',
    // The per-player 'Clutch EPA vs Baseline' block now lives in the player panel (#285).
    dataMarkers: ['High-Leverage Leaderboard', 'Clutch EPA vs. Baseline Efficiency Matrix'],
    expectsSearch: true,
  },
  {
    path: '/variants',
    title: 'Model Variants',
    heading: 'Multi-Model Architecture',
    dataMarkers: ['Ridge', 'Elo', 'Production Ensemble'],
    expectsSearch: false,
  },
  {
    path: '/diagnostics',
    title: 'Model Diagnostics',
    heading: 'Model Calibration',
    dataMarkers: ['Brier', 'Calibration'],
    expectsSearch: false,
  },
  {
    path: '/gallery',
    title: 'Visual Media Gallery',
    heading: 'Automated Visualizations',
    dataMarkers: ['All Visuals'],
    expectsSearch: true,
  },
];

export const ROUTE_PATHS = ROUTES.map((r) => r.path);

/**
 * #211 kept renamed pages at their old address as forwarding stubs. front-office#267
 * retired the last three (/dna, /coaching, /salary-cap): the audit counted them as
 * dead ends. Every app/<route>/page.tsx must be in ROUTES; route-coverage.test.tsx
 * fails otherwise (#82), and also fails if a retired route comes back.
 */
export const RETIRED_ROUTES: readonly string[] = ['/dna', '/coaching', '/salary-cap'];

/** Console messages that are environmental noise rather than app defects. */
export const IGNORED_CONSOLE_PATTERNS: RegExp[] = [
  /Download the React DevTools/i,
  /\[Fast Refresh\]/i,
  /favicon\.ico/i,
];

export function isRealConsoleError(text: string): boolean {
  return !IGNORED_CONSOLE_PATTERNS.some((p) => p.test(text));
}

/**
 * The basePath the app is built with (next.config.mjs sets `basePath: '/nfl'`,
 * prefixed by PAGES_BASE_PATH when the combined site is published).
 *
 * Specs navigate to bare paths — `page.goto('/teams')` — and the managed server
 * in scripts/serve-export.mjs redirects those under the basePath. But anything
 * that reads a URL BACK out of the page (an href, the address bar) sees the
 * prefixed, trailing-slashed form that Next actually emits: `/nfl/teams/`, not
 * `/teams`. Use linkHref() whenever a route path is compared against the DOM.
 */
export const BASE_PATH = `${process.env.PAGES_BASE_PATH ?? ''}/nfl`;

/** The href Next renders for a route path: basePath-prefixed and trailing-slashed. */
export function linkHref(path: string): string {
  return path === '/' ? `${BASE_PATH}/` : `${BASE_PATH}${path}/`;
}

export const ROUTE_HREFS = ROUTE_PATHS.map(linkHref);

/** Routes linked from their parent page instead of the sidebar (RouteSpec.linkedFrom). */
export const LINKED_ROUTES = ROUTES.filter((r) => r.linkedFrom !== undefined);

/** Routes the sidebar must link to: every route except LINKED_ROUTES. */
export const SIDEBAR_ROUTE_HREFS = ROUTES.filter((r) => r.linkedFrom === undefined).map((r) => linkHref(r.path));

/**
 * Requests that fail for reasons that are not app defects.
 *
 * Next's client router speculatively prefetches the RSC payload (`?_rsc=`) for
 * every visible link, then cancels the ones it no longer needs — on navigation,
 * or when the page is torn down at the end of a test. Those cancellations
 * surface as net::ERR_ABORTED on a URL the server answered 200 for, and which
 * route they land on varies run to run. Treating them as failures made the
 * same specs flaky on different pages each run.
 */
export function isRealRequestFailure(url: string, failureText: string): boolean {
  return !(url.includes('_rsc=') && /ERR_ABORTED/.test(failureText));
}

// ------------------------------------------------------------ PR tiering ------
// front-office#306. On a pull request CI sets E2E_SCOPE=core, and the per-route
// browser loops (smoke, axe, a11y-and-assets, layout, mobile) cover
// CORE_ROUTE_PATHS plus every route whose web/app files the PR changed
// (E2E_CHANGED_APP_PATHS). Anywhere else - a manual dispatch, the nightly
// schedule, a local `npm test` - the scope is full and they cover every route.
// routes-200.spec.ts always requests every route, and route-coverage.test.tsx
// keeps ROUTES equal to every page, so on a PR each page still has a test that
// loads it. Tests that walk every route inside one test (unique titles, footer,
// sidebar links, responsive widths) stay full on every run.

/** Landing, the five most-used pages, the methodology index and one methodology page. */
export const CORE_ROUTE_PATHS: string[] = [
  '/',
  '/players',
  '/matchups',
  '/momentum',
  '/playoffs',
  '/teams',
  '/methodology',
  '/matchups/methodology',
];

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
    for (const r of routes) {
      if (r === '/') continue;
      if (dir === r || dir.startsWith(`${r}/`) || r.startsWith(`${dir}/`)) hit.add(r);
    }
  }
  return routes.filter((r) => hit.has(r));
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
  const keep = new Set([...CORE_ROUTE_PATHS, ...touched]);
  return routes.filter((r) => keep.has(r));
}

/** ROUTES narrowed to this run's scope (see routesInScope). */
export const SCOPED_ROUTES: RouteSpec[] = (() => {
  const keep = new Set(routesInScope(ROUTE_PATHS));
  return ROUTES.filter((r) => keep.has(r.path));
})();

/**
 * The pull-request tier (front-office#306): these specs run on every pull
 * request. They load every route (smoke, routes-200), run axe on the key
 * pages, and check the shared layout, nav and interactions.
 */
export const PR_TIER_SPECS: string[] = [
  'smoke.spec.ts',
  'routes-200.spec.ts',
  'axe.spec.ts',
  'a11y-and-assets.spec.ts',
  'layout.spec.ts',
  'interactions.spec.ts',
  'hubs.spec.ts',
  'sport-switcher.spec.ts',
  'standard-scores-axe.spec.ts',
  // The freshness line on the core pages, with axe on its stale state.
  'data-freshness.spec.ts',
  // The settings store runs on every page, before first paint (NFL_analytics#511).
  'settings-store.spec.ts',
  // The shared footer is on every page (NBA_analytics#645).
  'site-footer.spec.ts',
];

/**
 * Feature specs and the routes whose code they test. On a pull request a
 * feature spec runs only when the pull request changes one of these routes
 * under web/app, the spec itself or a shared e2e file; otherwise it waits for
 * the full tier (push to main, nightly, or a dispatch run on the branch).
 * Every spec in tests/e2e must be in PR_TIER_SPECS or here; a unit test checks.
 */
export const FEATURE_SPEC_ROUTES: Record<string, string[]> = {
  'coverage-defenders.spec.ts': ['/players'],
  'defence-deterrence.spec.ts': ['/passing', '/teams', '/methodology'],
  'detail-panel.spec.ts': ['/matchups', '/teams'],
  'league-leaders.spec.ts': ['/players'],
  'live-cards.spec.ts': ['/matchups'],
  'live-panel.spec.ts': ['/matchups'],
  'live-wp-sparkline.spec.ts': ['/matchups', '/live-wall', '/teams'],
  'mobile.spec.ts': ['/', '/matchups', '/passing', '/teams', '/players', '/cap-sheet', '/diagnostics'],
  'momentum-layout.spec.ts': ['/momentum'],
  'momentum-methodology.spec.ts': ['/momentum'],
  'my-teams.spec.ts': ['/', '/players', '/teams', '/momentum'],
  'players-standard-scores.spec.ts': ['/players'],
  'player-panel.spec.ts': ['/players', '/matchups', '/teams', '/clutch', '/passing', '/player-dna'],
  'rusher-lanes.spec.ts': ['/passing', '/players'],
  // Header site search (front-office#318), on the pages the spec visits. It is in
  // the header of every page, so the push to main and the nightly cover it.
  'site-search.spec.ts': ['/', '/coaches'],
  'team-pages.spec.ts': ['/teams'],
};

/**
 * Feature specs this run leaves to the full tier: none in full scope; on a
 * pull request, those whose routes, spec file and shared e2e files are all
 * unchanged. A change to a shared e2e file (routes.ts, a fixture, a helper),
 * the Playwright config or a file directly in web/app (root layout, global
 * CSS) keeps every spec.
 */
export function specsDeferredToFullTier(env: ScopeEnv = process.env): string[] {
  if (e2eScope(env) === 'full') return [];
  const changed = (env.E2E_CHANGED_APP_PATHS ?? '').split(/\s+/).filter(Boolean).map((p) => p.replace(/\\/g, '/'));
  const e2eDir = 'web/tests/e2e/';
  const sharedE2eChanged = changed.some(
    (p) => p === 'web/playwright.config.ts' || (p.startsWith(e2eDir) && !p.endsWith('.spec.ts')),
  );
  if (sharedE2eChanged) return [];
  return Object.keys(FEATURE_SPEC_ROUTES).filter((spec) => {
    if (changed.includes(`${e2eDir}${spec}`)) return false;
    const touched = routesForChangedPaths(changed, FEATURE_SPEC_ROUTES[spec]);
    return touched !== 'all' && touched.length === 0;
  });
}
